# Simple API Key protection for admin endpoints
# This is the fastest way to secure your admin API

# Generate a random API key
resource "random_password" "admin_api_key" {
  length  = 32
  special = false
}

# Store API key in Secrets Manager
resource "aws_secretsmanager_secret" "admin_api_key" {
  name        = "${var.project_name}-admin-api-key"
  description = "API key for admin dashboard access"

  tags = {
    Name = "${var.project_name}-admin-api-key"
  }
}

resource "aws_secretsmanager_secret_version" "admin_api_key" {
  secret_id     = aws_secretsmanager_secret.admin_api_key.id
  secret_string = random_password.admin_api_key.result
}

# Lambda function to validate API key
resource "aws_lambda_function" "api_key_authorizer" {
  filename         = data.archive_file.api_key_authorizer.output_path
  function_name    = "${var.project_name}-api-key-authorizer"
  role             = aws_iam_role.api_key_authorizer.arn
  handler          = "index.handler"
  source_code_hash = data.archive_file.api_key_authorizer.output_base64sha256
  runtime          = "nodejs20.x"
  timeout          = 5

  environment {
    variables = {
      API_KEY_SECRET_ARN = aws_secretsmanager_secret.admin_api_key.arn
    }
  }
}

# IAM role for API key authorizer
resource "aws_iam_role" "api_key_authorizer" {
  name = "${var.project_name}-api-key-authorizer-role"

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
}

resource "aws_iam_role_policy" "api_key_authorizer" {
  name = "${var.project_name}-api-key-authorizer-policy"
  role = aws_iam_role.api_key_authorizer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = aws_secretsmanager_secret.admin_api_key.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

# Archive for API key authorizer
data "archive_file" "api_key_authorizer" {
  type        = "zip"
  output_path = "${path.module}/.terraform/archive/api_key_authorizer.zip"

  source {
    content  = <<-EOT
      const { SecretsManagerClient, GetSecretValueCommand } = require('@aws-sdk/client-secrets-manager');
      
      const client = new SecretsManagerClient();
      
      exports.handler = async (event) => {
        const apiKey = event.headers['x-api-key'] || event.headers['X-API-Key'];
        
        if (!apiKey) {
          return {
            isAuthorized: false
          };
        }
        
        try {
          const command = new GetSecretValueCommand({
            SecretId: process.env.API_KEY_SECRET_ARN
          });
          const response = await client.send(command);
          const validKey = response.SecretString;
          
          return {
            isAuthorized: apiKey === validKey
          };
        } catch (error) {
          console.error('Error validating API key:', error);
          return {
            isAuthorized: false
          };
        }
      };
    EOT
    filename = "index.js"
  }
}

# API Gateway authorizer
resource "aws_apigatewayv2_authorizer" "admin_api_key" {
  api_id           = aws_apigatewayv2_api.reviews.id
  authorizer_type  = "REQUEST"
  identity_sources = ["$request.header.x-api-key"]
  name             = "admin-api-key-authorizer"

  authorizer_uri               = aws_lambda_function.api_key_authorizer.invoke_arn
  authorizer_payload_format_version = "2.0"
  enable_simple_responses      = true
}

# Lambda permission for authorizer
resource "aws_lambda_permission" "api_key_authorizer" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api_key_authorizer.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.reviews.execution_arn}/*"
}

# Update admin routes to require API key
resource "aws_apigatewayv2_route" "admin_customers_list_secured" {
  api_id             = aws_apigatewayv2_api.reviews.id
  route_key          = "GET /admin/customers"
  target             = "integrations/${aws_apigatewayv2_integration.admin_lambda.id}"
  authorization_type = "CUSTOM"
  authorizer_id      = aws_apigatewayv2_authorizer.admin_api_key.id
}

# Output the API key
output "admin_api_key" {
  description = "Admin API Key (keep this secret!)"
  value       = random_password.admin_api_key.result
  sensitive   = true
}

output "admin_api_key_header" {
  description = "Add this header to all admin requests"
  value       = "x-api-key: <USE_TERRAFORM_OUTPUT>"
}
