output "website_url" {
  description = "Custom domain URL with HTTPS"
  value       = "https://${var.domain_name}"
}

output "cloudfront_url" {
  description = "CloudFront distribution URL"
  value       = "https://${aws_cloudfront_distribution.site.domain_name}"
}

output "s3_bucket_url" {
  description = "Direct S3 bucket URL (not publicly accessible)"
  value       = "s3://${aws_s3_bucket.site.id}"
}

output "api_endpoint" {
  description = "Base invoke URL of the reviews API"
  value       = local.reviews_api_url
}

output "bucket_name" {
  description = "Name of the S3 bucket hosting the site"
  value       = aws_s3_bucket.site.id
}

output "dynamodb_table_name" {
  description = "Name of the DynamoDB table storing reviews"
  value       = aws_dynamodb_table.reviews.name
}

output "lambda_function_name" {
  description = "Name of the reviews Lambda function"
  value       = aws_lambda_function.reviews.function_name
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID (for cache invalidation)"
  value       = aws_cloudfront_distribution.site.id
}

output "rds_endpoint" {
  description = "RDS PostgreSQL endpoint"
  value       = aws_db_instance.main.endpoint
  sensitive   = true
}

output "rds_database_name" {
  description = "RDS database name"
  value       = aws_db_instance.main.db_name
}

output "customers_api_endpoints" {
  description = "Customer API endpoints for registration and management"
  value = {
    create         = "${local.reviews_api_url}/customers"
    get            = "${local.reviews_api_url}/customers/{id}"
    update         = "${local.reviews_api_url}/customers/{id}"
    delete         = "${local.reviews_api_url}/customers/{id}"
    export         = "${local.reviews_api_url}/customers/{id}/export"
    update_consent = "${local.reviews_api_url}/customers/{id}/consent"
  }
}

output "db_secret_arn" {
  description = "ARN of the Secrets Manager secret containing database credentials"
  value       = aws_secretsmanager_secret.db_password.arn
  sensitive   = true
}

output "rds_scheduler_info" {
  description = "RDS automated scheduler information"
  value = var.rds_scheduler_enabled ? {
    enabled       = true
    start_schedule = var.rds_start_schedule
    stop_schedule  = var.rds_stop_schedule
    lambda_function = aws_lambda_function.rds_scheduler.function_name
    start_time_cet = "9 AM CET (Mon-Fri)"
    stop_time_cet  = "9 PM CET (Mon-Fri)"
    uptime_hours   = "60 hours/week"
    cost_savings   = "~54% reduction"
  } : {
    enabled = false
    message = "RDS runs 24/7 (no scheduler)"
  }
}

output "admin_api_endpoints" {
  description = "Admin API endpoints for database management"
  value = {
    list_customers = "${local.reviews_api_url}/admin/customers?limit=50&offset=0"
    get_customer   = "${local.reviews_api_url}/admin/customers/{id}"
    search         = "${local.reviews_api_url}/admin/search?email={email}"
    statistics     = "${local.reviews_api_url}/admin/stats"
  }
}
