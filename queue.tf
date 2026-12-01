# Registration queue: POST /customers is accepted 24/7 even while RDS is stopped
# (scheduler stops RDS nights/weekends). The customers Lambda drains the queue
# into RDS whenever the database is running; unavailable DB -> message retried.
#
#   Frontend -> API GW -> intake Lambda (no VPC) -> SQS -> customers Lambda (VPC) -> RDS

resource "aws_sqs_queue" "registrations_dlq" {
  name                      = "${var.project_name}-registrations-dlq"
  message_retention_seconds = 1209600 # 14 days
  sqs_managed_sse_enabled   = true    # registrations contain personal data

  tags = {
    Name = "${var.project_name}-registrations-dlq"
  }
}

resource "aws_sqs_queue" "registrations" {
  name                       = "${var.project_name}-registrations"
  message_retention_seconds  = 1209600 # 14 days (covers long weekends/holidays)
  visibility_timeout_seconds = 900     # retry every 15 min while RDS is stopped
  receive_wait_time_seconds  = 20      # long polling, fewer (billed) requests
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.registrations_dlq.arn
    maxReceiveCount     = 480 # 480 x 15 min = 5 days of retries before DLQ
  })

  tags = {
    Name = "${var.project_name}-registrations"
  }
}

# ---------- Intake Lambda (outside VPC, always available) ----------

data "archive_file" "intake_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambda_src/intake_function.py"
  output_path = "${path.module}/.terraform/archive/intake_function.zip"
}

resource "aws_iam_role" "intake_lambda" {
  name = "${var.project_name}-intake-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "intake_lambda" {
  name = "${var.project_name}-intake-lambda-policy"
  role = aws_iam_role.intake_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.registrations.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.intake_lambda.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "intake" {
  filename         = data.archive_file.intake_lambda.output_path
  function_name    = "${var.project_name}-registration-intake"
  role             = aws_iam_role.intake_lambda.arn
  handler          = "intake_function.lambda_handler"
  source_code_hash = data.archive_file.intake_lambda.output_base64sha256
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      QUEUE_URL = aws_sqs_queue.registrations.url
    }
  }

  tags = {
    Name = "${var.project_name}-registration-intake"
  }
}

resource "aws_cloudwatch_log_group" "intake_lambda" {
  name              = "/aws/lambda/${var.project_name}-registration-intake"
  retention_in_days = 30
}

resource "aws_apigatewayv2_integration" "intake_lambda" {
  api_id                 = aws_apigatewayv2_api.reviews.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.intake.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_lambda_permission" "intake_apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvokeIntake"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.intake.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.reviews.execution_arn}/*/*"
}

# ---------- Consumer: customers Lambda reads the queue ----------
# The Lambda service polls SQS on the function's behalf, so the VPC Lambda
# needs no SQS endpoint / NAT.

resource "aws_iam_role_policy" "customers_lambda_sqs" {
  name = "${var.project_name}-customers-sqs-policy"
  role = aws_iam_role.customers_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "sqs:ReceiveMessage",
        "sqs:DeleteMessage",
        "sqs:GetQueueAttributes"
      ]
      Resource = aws_sqs_queue.registrations.arn
    }]
  })
}

resource "aws_lambda_event_source_mapping" "registrations" {
  event_source_arn        = aws_sqs_queue.registrations.arn
  function_name           = aws_lambda_function.customers.arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]

  scaling_config {
    maximum_concurrency = 2 # protect the db.t4g.micro from too many connections
  }

  depends_on = [aws_iam_role_policy.customers_lambda_sqs]
}

output "registration_queue_url" {
  description = "SQS queue holding registrations until RDS is available"
  value       = aws_sqs_queue.registrations.url
}

output "registration_dlq_url" {
  description = "Dead-letter queue: registrations that could not be stored after 5 days of retries"
  value       = aws_sqs_queue.registrations_dlq.url
}
