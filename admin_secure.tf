# Secure Admin Dashboard with Cognito Authentication
# This creates a password-protected admin interface

# S3 bucket for admin dashboard
resource "aws_s3_bucket" "admin_dashboard" {
  bucket = "${var.project_name}-admin-dashboard"

  tags = {
    Name = "${var.project_name}-admin-dashboard"
  }
}

# Block public access (we'll use CloudFront)
resource "aws_s3_bucket_public_access_block" "admin_dashboard" {
  bucket = aws_s3_bucket.admin_dashboard.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Upload admin dashboard
resource "aws_s3_object" "admin_dashboard_html" {
  bucket       = aws_s3_bucket.admin_dashboard.id
  key          = "index.html"
  source       = "${path.module}/admin_dashboard.html"
  content_type = "text/html"
  etag         = filemd5("${path.module}/admin_dashboard.html")
}

# Cognito User Pool for admin authentication
resource "aws_cognito_user_pool" "admin" {
  name = "${var.project_name}-admin-pool"

  password_policy {
    minimum_length    = 12
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = true
  }

  mfa_configuration = "OPTIONAL"

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  tags = {
    Name = "${var.project_name}-admin-pool"
  }
}

# Cognito User Pool Client
resource "aws_cognito_user_pool_client" "admin" {
  name         = "${var.project_name}-admin-client"
  user_pool_id = aws_cognito_user_pool.admin.id

  generate_secret                      = false
  explicit_auth_flows                  = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email"]
  allowed_oauth_flows_user_pool_client = true
  callback_urls                        = ["https://admin-${var.domain_name}"]
  logout_urls                          = ["https://admin-${var.domain_name}"]
  supported_identity_providers         = ["COGNITO"]
}

# CloudFront OAC for admin dashboard
resource "aws_cloudfront_origin_access_control" "admin" {
  name                              = "${var.project_name}-admin-oac"
  description                       = "Admin dashboard OAC"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# CloudFront distribution for admin dashboard
resource "aws_cloudfront_distribution" "admin" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  aliases             = ["admin.${var.domain_name}"]

  origin {
    domain_name              = aws_s3_bucket.admin_dashboard.bucket_regional_domain_name
    origin_id                = "S3-admin"
    origin_access_control_id = aws_cloudfront_origin_access_control.admin.id
  }

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-admin"

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    viewer_protocol_policy = "redirect-to-https"
    min_ttl                = 0
    default_ttl            = 3600
    max_ttl                = 86400
    compress               = true

    # Lambda@Edge for Cognito authentication
    lambda_function_association {
      event_type   = "viewer-request"
      lambda_arn   = aws_lambda_function.admin_auth.qualified_arn
      include_body = false
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate.site.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = {
    Name = "${var.project_name}-admin-cloudfront"
  }
}

# S3 bucket policy for CloudFront
resource "aws_s3_bucket_policy" "admin_cloudfront" {
  bucket = aws_s3_bucket.admin_dashboard.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudFrontServicePrincipal"
        Effect = "Allow"
        Principal = {
          Service = "cloudfront.amazonaws.com"
        }
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.admin_dashboard.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.admin.arn
          }
        }
      }
    ]
  })
}

# Route53 record for admin subdomain
resource "aws_route53_record" "admin" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "admin.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.admin.domain_name
    zone_id                = aws_cloudfront_distribution.admin.hosted_zone_id
    evaluate_target_health = false
  }
}

# Output admin URLs
output "admin_dashboard_url" {
  description = "Admin dashboard URL (requires authentication)"
  value       = "https://admin.${var.domain_name}"
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID for admin users"
  value       = aws_cognito_user_pool.admin.id
}

output "create_admin_user_command" {
  description = "Command to create an admin user"
  value       = "aws cognito-idp admin-create-user --user-pool-id ${aws_cognito_user_pool.admin.id} --username admin@nordvik-coffee.click --user-attributes Name=email,Value=admin@nordvik-coffee.click --temporary-password 'TempPassword123!'"
}
