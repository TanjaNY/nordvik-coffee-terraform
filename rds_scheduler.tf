# RDS Start/Stop Scheduler for Cost Optimization
# Database runs only during configured hours (e.g., 8 AM - 8 PM)

# Lambda function to start/stop RDS
data "archive_file" "rds_scheduler_lambda" {
  type        = "zip"
  output_path = "${path.module}/.terraform/archive/rds_scheduler.zip"

  source {
    content  = <<-EOF
      import boto3
      import os

      rds = boto3.client('rds')
      DB_INSTANCE_ID = os.environ['DB_INSTANCE_ID']

      def lambda_handler(event, context):
          action = event.get('action', 'start')
          
          try:
              if action == 'start':
                  print(f"Starting RDS instance: {DB_INSTANCE_ID}")
                  rds.start_db_instance(DBInstanceIdentifier=DB_INSTANCE_ID)
                  return {'statusCode': 200, 'body': f'Started {DB_INSTANCE_ID}'}
              elif action == 'stop':
                  print(f"Stopping RDS instance: {DB_INSTANCE_ID}")
                  rds.stop_db_instance(DBInstanceIdentifier=DB_INSTANCE_ID)
                  return {'statusCode': 200, 'body': f'Stopped {DB_INSTANCE_ID}'}
          except rds.exceptions.InvalidDBInstanceStateFault as e:
              print(f"Instance already in desired state: {e}")
              return {'statusCode': 200, 'body': 'Already in desired state'}
          except Exception as e:
              print(f"Error: {e}")
              return {'statusCode': 500, 'body': str(e)}
    EOF
    filename = "index.py"
  }
}

# IAM role for scheduler Lambda
resource "aws_iam_role" "rds_scheduler_lambda" {
  name = "${var.project_name}-rds-scheduler-role"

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

# Policy for RDS start/stop
resource "aws_iam_role_policy" "rds_scheduler_policy" {
  name = "${var.project_name}-rds-scheduler-policy"
  role = aws_iam_role.rds_scheduler_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "rds:StartDBInstance",
          "rds:StopDBInstance",
          "rds:DescribeDBInstances"
        ]
        Resource = aws_db_instance.main.arn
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

# Lambda function for RDS scheduler
resource "aws_lambda_function" "rds_scheduler" {
  filename         = data.archive_file.rds_scheduler_lambda.output_path
  function_name    = "${var.project_name}-rds-scheduler"
  role             = aws_iam_role.rds_scheduler_lambda.arn
  handler          = "index.lambda_handler"
  source_code_hash = data.archive_file.rds_scheduler_lambda.output_base64sha256
  runtime          = "python3.12"
  timeout          = 60

  environment {
    variables = {
      DB_INSTANCE_ID = aws_db_instance.main.identifier
    }
  }

  tags = {
    Name = "${var.project_name}-rds-scheduler"
  }
}

# CloudWatch Log Group for scheduler
resource "aws_cloudwatch_log_group" "rds_scheduler" {
  name              = "/aws/lambda/${aws_lambda_function.rds_scheduler.function_name}"
  retention_in_days = 7

  tags = {
    Name = "${var.project_name}-rds-scheduler-logs"
  }
}

# EventBridge rule to START RDS
resource "aws_cloudwatch_event_rule" "rds_start" {
  count               = var.rds_scheduler_enabled ? 1 : 0
  name                = "${var.project_name}-rds-start"
  description         = "Start RDS instance (configurable schedule)"
  schedule_expression = var.rds_start_schedule

  tags = {
    Name = "${var.project_name}-rds-start-rule"
  }
}

# EventBridge rule to STOP RDS
resource "aws_cloudwatch_event_rule" "rds_stop" {
  count               = var.rds_scheduler_enabled ? 1 : 0
  name                = "${var.project_name}-rds-stop"
  description         = "Stop RDS instance (configurable schedule)"
  schedule_expression = var.rds_stop_schedule

  tags = {
    Name = "${var.project_name}-rds-stop-rule"
  }
}

# EventBridge target for START
resource "aws_cloudwatch_event_target" "rds_start" {
  count     = var.rds_scheduler_enabled ? 1 : 0
  rule      = aws_cloudwatch_event_rule.rds_start[0].name
  target_id = "RDSStartTarget"
  arn       = aws_lambda_function.rds_scheduler.arn

  input = jsonencode({
    action = "start"
  })
}

# EventBridge target for STOP
resource "aws_cloudwatch_event_target" "rds_stop" {
  count     = var.rds_scheduler_enabled ? 1 : 0
  rule      = aws_cloudwatch_event_rule.rds_stop[0].name
  target_id = "RDSStopTarget"
  arn       = aws_lambda_function.rds_scheduler.arn

  input = jsonencode({
    action = "stop"
  })
}

# Lambda permission for EventBridge START rule
resource "aws_lambda_permission" "allow_eventbridge_start" {
  count         = var.rds_scheduler_enabled ? 1 : 0
  statement_id  = "AllowExecutionFromEventBridgeStart"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.rds_scheduler.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.rds_start[0].arn
}

# Lambda permission for EventBridge STOP rule
resource "aws_lambda_permission" "allow_eventbridge_stop" {
  count         = var.rds_scheduler_enabled ? 1 : 0
  statement_id  = "AllowExecutionFromEventBridgeStop"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.rds_scheduler.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.rds_stop[0].arn
}
