resource "aws_apigatewayv2_api" "reviews" {
  name          = "${var.project_name}-reviews-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = [
      "https://${var.domain_name}",
      "https://www.${var.domain_name}",
      "https://admin.${var.domain_name}",
      "https://${aws_cloudfront_distribution.site.domain_name}",
      "https://${aws_cloudfront_distribution.student_admin.domain_name}"
    ]
    allow_methods = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
    allow_headers = ["content-type", "authorization"]
  }
}

resource "aws_apigatewayv2_integration" "reviews_lambda" {
  api_id                 = aws_apigatewayv2_api.reviews.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.reviews.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.reviews_lambda.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.reviews.id
  name        = "$default"
  auto_deploy = true

  # Rate limiting for every route: caps how often anyone can invoke the
  # Lambdas (and RDS) behind this API, so abuse can't run up the bill.
  # Requests above the limit get HTTP 429.
  default_route_settings {
    throttling_rate_limit  = var.api_throttle_rate_limit
    throttling_burst_limit = var.api_throttle_burst_limit
  }
}
