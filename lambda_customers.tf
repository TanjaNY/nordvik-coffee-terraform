data "aws_caller_identity" "current" {}

# Lambda function for customer management (GDPR-compliant)

# Lambda source code archive
data "archive_file" "customers_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambda_src/customers_function.py"
  output_path = "${path.module}/.terraform/archive/customers_function.zip"
}

# IAM role for customers Lambda
resource "aws_iam_role" "customers_lambda" {
  name = "${var.project_name}-customers-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })

  tags = {
    Name = "${var.project_name}-customers-lambda-role"
  }
}

# Policy for RDS and Secrets Manager access
resource "aws_iam_role_policy" "customers_lambda_rds" {
  name = "${var.project_name}-customers-rds-policy"
  role = aws_iam_role.customers_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = aws_secretsmanager_secret.db_password.arn
      },
      {
        Effect   = "Allow"
        Action   = "rds-db:connect"
        Resource = "arn:aws:rds-db:${var.aws_region}:${data.aws_caller_identity.current.account_id}:dbuser:${aws_db_instance.main.resource_id}/${var.db_app_user}"
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt"
        ]
        Resource = aws_kms_key.rds.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.aws_region}:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:CreateNetworkInterface",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DeleteNetworkInterface"
        ]
        Resource = "*"
      }
    ]
  })
}

# Lambda function for customers
resource "aws_lambda_function" "customers" {
  filename         = data.archive_file.customers_lambda.output_path
  function_name    = "${var.project_name}-customers-handler"
  role             = aws_iam_role.customers_lambda.arn
  handler          = "customers_function.lambda_handler"
  source_code_hash = data.archive_file.customers_lambda.output_base64sha256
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
      DB_HOST = aws_db_instance.main.address
      DB_PORT = tostring(aws_db_instance.main.port)
      DB_NAME = aws_db_instance.main.db_name
      DB_USER = var.db_app_user
    }
  }

  tags = {
    Name = "${var.project_name}-customers-handler"
  }

  depends_on = [
    aws_iam_role_policy.customers_lambda_rds,
    aws_db_instance.main
  ]
}

# CloudWatch Log Group
resource "aws_cloudwatch_log_group" "customers_lambda" {
  name              = "/aws/lambda/${aws_lambda_function.customers.function_name}"
  retention_in_days = 30 # GDPR: Keep audit logs for 30 days

  tags = {
    Name = "${var.project_name}-customers-lambda-logs"
  }
}

# API Gateway integration for customers
resource "aws_apigatewayv2_integration" "customers_lambda" {
  api_id                 = aws_apigatewayv2_api.reviews.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.customers.invoke_arn
  payload_format_version = "2.0"
}

# API Gateway routes for customers
# Registration goes through the queue (see queue.tf) so it works while RDS is stopped
resource "aws_apigatewayv2_route" "customers_post" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "POST /customers"
  target    = "integrations/${aws_apigatewayv2_integration.intake_lambda.id}"
}

resource "aws_apigatewayv2_route" "customers_get" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "GET /customers/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.customers_lambda.id}"
}

resource "aws_apigatewayv2_route" "customers_put" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "PUT /customers/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.customers_lambda.id}"
}

resource "aws_apigatewayv2_route" "customers_delete" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "DELETE /customers/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.customers_lambda.id}"
}

resource "aws_apigatewayv2_route" "customers_export" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "POST /customers/{id}/export"
  target    = "integrations/${aws_apigatewayv2_integration.customers_lambda.id}"
}

resource "aws_apigatewayv2_route" "customers_consent" {
  api_id    = aws_apigatewayv2_api.reviews.id
  route_key = "PUT /customers/{id}/consent"
  target    = "integrations/${aws_apigatewayv2_integration.customers_lambda.id}"
}

# Lambda permission for API Gateway
resource "aws_lambda_permission" "customers_apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.customers.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.reviews.execution_arn}/*/*"
}
