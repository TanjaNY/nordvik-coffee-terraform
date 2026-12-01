# IP Whitelist for Admin API
# Only allow access from specific IP addresses

# Variable for allowed IPs
variable "admin_allowed_ips" {
  description = "List of IP addresses allowed to access admin API"
  type        = list(string)
  default     = [
    # Add your IP addresses here
    # Get your IP: https://whatismyipaddress.com/
    # Format: "1.2.3.4/32"
  ]
}

# WAF Web ACL for IP filtering
resource "aws_wafv2_web_acl" "admin_api" {
  name  = "${var.project_name}-admin-api-acl"
  scope = "REGIONAL"

  default_action {
    block {}
  }

  rule {
    name     = "AllowAdminIPs"
    priority = 1

    action {
      allow {}
    }

    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.admin_allowed.arn
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AllowAdminIPs"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "AdminAPIACL"
    sampled_requests_enabled   = true
  }

  tags = {
    Name = "${var.project_name}-admin-api-acl"
  }
}

# IP Set for allowed addresses
resource "aws_wafv2_ip_set" "admin_allowed" {
  name               = "${var.project_name}-admin-allowed-ips"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  addresses          = var.admin_allowed_ips

  tags = {
    Name = "${var.project_name}-admin-allowed-ips"
  }
}

# Associate WAF with API Gateway
resource "aws_wafv2_web_acl_association" "admin_api" {
  resource_arn = aws_apigatewayv2_stage.default.arn
  web_acl_arn  = aws_wafv2_web_acl.admin_api.arn
}

# Output instructions
output "admin_ip_whitelist_instructions" {
  value = <<-EOT
    Admin API is now protected by IP whitelist.
    
    To add your IP address:
    1. Find your IP: https://whatismyipaddress.com/
    2. Add to variables.tf: admin_allowed_ips = ["YOUR.IP.ADDRESS/32"]
    3. Run: terraform apply
    
    Current allowed IPs: ${jsonencode(var.admin_allowed_ips)}
  EOT
}
