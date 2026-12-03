# Student Admin Dashboard - Public Access for Educational Use
# Students can access via admin.nordvik-coffee.click with username/password

# S3 bucket for student admin dashboard
resource "aws_s3_bucket" "student_admin" {
  bucket = "${var.project_name}-student-admin"

  tags = {
    Name        = "${var.project_name}-student-admin"
    Purpose     = "Educational"
    Environment = "Learning"
  }
}

# Block direct public access (use CloudFront)
resource "aws_s3_bucket_public_access_block" "student_admin" {
  bucket = aws_s3_bucket.student_admin.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Upload student admin dashboard
resource "aws_s3_object" "student_admin_html" {
  bucket       = aws_s3_bucket.student_admin.id
  key          = "index.html"
  source       = "${path.module}/admin_dashboard_secure.html"
  content_type = "text/html"
  etag         = filemd5("${path.module}/admin_dashboard_secure.html")

  tags = {
    Name = "student-admin-dashboard"
  }
}

# CloudFront OAC for student admin
resource "aws_cloudfront_origin_access_control" "student_admin" {
  name                              = "${var.project_name}-student-admin-oac"
  description                       = "Student admin dashboard OAC"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# CloudFront distribution for student admin
resource "aws_cloudfront_distribution" "student_admin" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  comment             = "Student Admin Dashboard - Educational Use"
  price_class         = "PriceClass_100"
  
  aliases = ["admin.${var.domain_name}"]

  origin {
    domain_name              = aws_s3_bucket.student_admin.bucket_regional_domain_name
    origin_id                = "S3-student-admin"
    origin_access_control_id = aws_cloudfront_origin_access_control.student_admin.id
  }

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD", "OPTIONS"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-student-admin"

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    viewer_protocol_policy = "redirect-to-https"
    min_ttl                = 0
    default_ttl            = 300  # 5 minutes (short cache for updates)
    max_ttl                = 3600
    compress               = true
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
    Name        = "${var.project_name}-student-admin-cloudfront"
    Purpose     = "Educational"
    Environment = "Learning"
  }
}

# S3 bucket policy for CloudFront
resource "aws_s3_bucket_policy" "student_admin_cloudfront" {
  bucket = aws_s3_bucket.student_admin.id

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
        Resource = "${aws_s3_bucket.student_admin.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.student_admin.arn
          }
        }
      }
    ]
  })
}

# Route53 record for student admin subdomain
resource "aws_route53_record" "student_admin" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "admin.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.student_admin.domain_name
    zone_id                = aws_cloudfront_distribution.student_admin.hosted_zone_id
    evaluate_target_health = false
  }
}

# Output student admin URLs
output "student_admin_url" {
  description = "Student admin dashboard URL"
  value       = "https://admin.${var.domain_name}"
}

output "student_admin_cloudfront_url" {
  description = "Direct CloudFront URL (works immediately)"
  value       = "https://${aws_cloudfront_distribution.student_admin.domain_name}"
}

output "student_credentials" {
  description = "Student login credentials"
  value = <<-EOT
    
    🎓 STUDENT ACCESS CREDENTIALS
    ==============================
    
    URL: https://admin.${var.domain_name}
    (or: https://${aws_cloudfront_distribution.student_admin.domain_name})
    
    Access token (no passwords in code):
    ------------------------------------
    Get the current token with:
      aws secretsmanager get-secret-value \
        --secret-id ${aws_secretsmanager_secret.admin_api_token.name} \
        --query SecretString --output text
    Rotate it: terraform apply -replace=random_password.admin_api_token
    
    ⚠️  IMPORTANT FOR STUDENTS:
    - This is test data only (no real customers)
    - Full CRUD access: Create, Read, Update, Delete
    - Practice GDPR compliance features
    - Experiment freely - it's for learning!
    
    What students can do:
    - ✅ View all customer data
    - ✅ Add new test customers
    - ✅ Edit customer information
    - ✅ Delete customers (GDPR erasure)
    - ✅ Search and filter data
    - ✅ Export to CSV
    - ✅ View audit logs
    
  EOT
}
