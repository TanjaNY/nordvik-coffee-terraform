# Temporary Lambda function to initialize the database schema
# Run once and then remove this file

data "archive_file" "init_db_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambda_src/init_db.py"
  output_path = "${path.module}/.terraform/archive/init_db.zip"
}

resource "aws_lambda_function" "init_db" {
  filename         = data.archive_file.init_db_lambda.output_path
  function_name    = "${var.project_name}-init-db"
  role             = aws_iam_role.customers_lambda.arn
  handler          = "init_db.lambda_handler"
  source_code_hash = data.archive_file.init_db_lambda.output_base64sha256
  runtime          = "python3.12"
  timeout          = 60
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
      DB_APP_USER   = var.db_app_user
    }
  }

  depends_on = [
    aws_iam_role_policy.customers_lambda_rds,
    aws_db_instance.main
  ]
}

output "init_db_function" {
  value       = aws_lambda_function.init_db.function_name
  description = "Lambda function to initialize database schema"
}

# IMPORTANT: After running the init Lambda once, delete this file
# and run terraform apply to remove the temporary function
