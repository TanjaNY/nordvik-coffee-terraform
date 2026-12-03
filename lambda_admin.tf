# Admin Lambda function for customer database management
# Read-only access with statistics and search capabilities

# Lambda source code archive
data "archive_file" "admin_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambda_src/admin_function.py"
  output_path = "${path.module}/.terraform/archive/admin_function.zip"
}

# Lambda function for admin operations
resource "aws_lambda_function" "admin" {
  filename         = data.archive_file.admin_lambda.output_path
  function_name    = "${var.project_name}-admin-handler"
  role             = aws_iam_role.customers_lambda.arn
  handler          = "admin_function.lambda_handler"
  source_code_hash = data.archive_file.admin_lambda.output_base64sha256
  runtime          = "python3.12"
  timeout          = 30
  memory_size      = 256
  
  # Public psycopg2 layer for Python 3.12
  layers = ["arn:aws:lambda:eu-central-1:770693421928:layer:Klayers-p312-psycopg2-binary:3"]

  vpc_config {
    subnet_ids         = aws_subnet.private[*].id
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      DB_SECRET_ARN = aws_secretsmanager_secret.db_password.arn
    }
  }

  tags = {
    Name = "${var.project_name}-admin-handler"
  }

  depends_on = [
    aws_iam_role_policy.customers_lambda_rds,
    aws_db_instance.main
  ]
}

# CloudWatch Log Group
resource "aws_cloudwatch_log_group" "admin_lambda" {
  name              = "/aws/lambda/${aws_lambda_function.admin.function_name}"
  retention_in_days = 30

  tags = {
    Name = "${var.project_name}-admin-lambda-logs"
  }
}

# API Gateway integration for admin
resource "aws_apigatewayv2_integration" "admin_lambda" {
  api_id                 = aws_apigatewayv2_api.reviews.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.admin.invoke_arn
  payload_format_version = "2.0"
}

# API Gateway routes for admin (protected by the token authorizer in admin_auth.tf)
resource "aws_apigatewayv2_route" "admin_customers_list" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "GET /admin/customers"
  target    = "integrations/${aws_apigatewayv2_integration.admin_lambda.id}"

  authorization_type = "CUSTOM"
  authorizer_id      = aws_apigatewayv2_authorizer.admin.id
}

resource "aws_apigatewayv2_route" "admin_customers_get" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "GET /admin/customers/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.admin_lambda.id}"

  authorization_type = "CUSTOM"
  authorizer_id      = aws_apigatewayv2_authorizer.admin.id
}

resource "aws_apigatewayv2_route" "admin_stats" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "GET /admin/stats"
  target    = "integrations/${aws_apigatewayv2_integration.admin_lambda.id}"

  authorization_type = "CUSTOM"
  authorizer_id      = aws_apigatewayv2_authorizer.admin.id
}

resource "aws_apigatewayv2_route" "admin_search" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "GET /admin/search"
  target    = "integrations/${aws_apigatewayv2_integration.admin_lambda.id}"

  authorization_type = "CUSTOM"
  authorizer_id      = aws_apigatewayv2_authorizer.admin.id
}

# Lambda permission for API Gateway
resource "aws_lambda_permission" "admin_apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvokeAdmin"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.admin.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.reviews.execution_arn}/*/*"
}
