# ---------------------------------------------------------------------------
# Admin API protection (no Cognito)
#
# - A random admin token is generated and stored in Secrets Manager.
# - A small Lambda authorizer checks "Authorization: Bearer <token>" on every
#   /admin/* request. Without a valid token API Gateway returns 403 and the
#   admin Lambda (and RDS) is never invoked.
# - Get the token after apply:
#     aws secretsmanager get-secret-value \
#       --secret-id nordvik-coffee-admin-api-token \
#       --query SecretString --output text
# - Rotate it:  terraform apply -replace=random_password.admin_api_token
# ---------------------------------------------------------------------------

resource "random_password" "admin_api_token" {
  length  = 48
  special = false # URL/header-safe
}

resource "aws_secretsmanager_secret" "admin_api_token" {
  name                    = "${var.project_name}-admin-api-token"
  description             = "Bearer token for the /admin/* API routes"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}-admin-api-token"
  }
}

resource "aws_secretsmanager_secret_version" "admin_api_token" {
  secret_id     = aws_secretsmanager_secret.admin_api_token.id
  secret_string = random_password.admin_api_token.result
}

# --- Authorizer Lambda ------------------------------------------------------

data "archive_file" "admin_authorizer" {
  type        = "zip"
  source_file = "${path.module}/lambda_src/admin_authorizer.py"
  output_path = "${path.module}/.terraform/archive/admin_authorizer.zip"
}

resource "aws_iam_role" "admin_authorizer" {
  name = "${var.project_name}-admin-authorizer-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "admin_authorizer" {
  name = "${var.project_name}-admin-authorizer-policy"
  role = aws_iam_role.admin_authorizer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = aws_secretsmanager_secret.admin_api_token.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.admin_authorizer.arn}:*"
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "admin_authorizer" {
  name              = "/aws/lambda/${var.project_name}-admin-authorizer"
  retention_in_days = 30
}

# Runs outside the VPC on purpose: it only needs Secrets Manager, and this
# keeps it fast and free of NAT/VPC-endpoint costs.
resource "aws_lambda_function" "admin_authorizer" {
  filename         = data.archive_file.admin_authorizer.output_path
  function_name    = "${var.project_name}-admin-authorizer"
  role             = aws_iam_role.admin_authorizer.arn
  handler          = "admin_authorizer.lambda_handler"
  source_code_hash = data.archive_file.admin_authorizer.output_base64sha256
  runtime          = "python3.12"
  timeout          = 5
  memory_size      = 128

  environment {
    variables = {
      ADMIN_TOKEN_SECRET_ARN = aws_secretsmanager_secret.admin_api_token.arn
    }
  }

  tags = {
    Name = "${var.project_name}-admin-authorizer"
  }

  depends_on = [
    aws_iam_role_policy.admin_authorizer,
    aws_cloudwatch_log_group.admin_authorizer
  ]
}

resource "aws_apigatewayv2_authorizer" "admin" {
  api_id                            = aws_apigatewayv2_api.reviews.id
  name                              = "${var.project_name}-admin-token"
  authorizer_type                   = "REQUEST"
  authorizer_uri                    = aws_lambda_function.admin_authorizer.invoke_arn
  authorizer_payload_format_version = "2.0"
  enable_simple_responses           = true
  identity_sources                  = ["$request.header.Authorization"]
  authorizer_result_ttl_in_seconds  = 300
}

resource "aws_lambda_permission" "admin_authorizer_apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvokeAdminAuthorizer"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.admin_authorizer.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.reviews.execution_arn}/authorizers/${aws_apigatewayv2_authorizer.admin.id}"
}

output "admin_api_token_secret_name" {
  description = "Secrets Manager secret holding the admin dashboard token"
  value       = aws_secretsmanager_secret.admin_api_token.name
}
