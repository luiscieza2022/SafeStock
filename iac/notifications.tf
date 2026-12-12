data "archive_file" "notifications" {
  type        = "zip"
  source_file = "${path.module}/notifications/index.py"
  output_path = "${path.module}/notifications.zip"
}

resource "aws_iam_role" "notifications" {
  name = "safestock-notifications"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        Service = "lambda.amazonaws.com"
      }

      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "notifications_logs" {
  role = aws_iam_role.notifications.name

  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "notifications" {
  name = "safestock-notifications-access"
  role = aws_iam_role.notifications.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem",
          "dynamodb:UpdateItem"
        ]

        Resource = aws_dynamodb_table.replenishment.arn
      },
      {
        Effect = "Allow"

        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey*",
          "kms:DescribeKey",
          "kms:ReEncrypt*"
        ]

        Resource = aws_kms_key.main.arn

        Condition = {
          StringEquals = {
            "kms:ViaService" = "dynamodb.us-east-2.amazonaws.com"
          }
        }
      },
      {
        Effect = "Allow"

        Action = [
          "ses:SendEmail",
          "ses:SendRawEmail"
        ]

        Resource = aws_ses_email_identity.safestock.arn

        Condition = {
          StringEquals = {
            "ses:FromAddress" = var.notification_email
          }

          "ForAllValues:StringEquals" = {
            "ses:Recipients" = [
              var.notification_email
            ]
          }
        }
      }
    ]
  })
}

resource "aws_lambda_function" "notifications" {
  function_name = "safestock-notifications"

  filename         = data.archive_file.notifications.output_path
  source_code_hash = data.archive_file.notifications.output_base64sha256

  role    = aws_iam_role.notifications.arn
  handler = "index.handler"
  runtime = "python3.12"

  timeout                        = 30
  memory_size                    = 128
  reserved_concurrent_executions = -1

  kms_key_arn = aws_kms_key.main.arn

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      SENDER_EMAIL        = var.notification_email
      REPLENISHMENT_TABLE = aws_dynamodb_table.replenishment.name
    }
  }

  depends_on = [
    aws_iam_role_policy.notifications,
    aws_iam_role_policy_attachment.notifications_logs,
    aws_iam_role_policy_attachment.notifications_xray
  ]
}

resource "aws_cloudwatch_log_group" "notifications" {
  name              = "/aws/lambda/${aws_lambda_function.notifications.function_name}"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.main.arn
}
