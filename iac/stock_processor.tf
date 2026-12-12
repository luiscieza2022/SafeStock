data "archive_file" "stock_processor" {
  type        = "zip"
  source_file = "${path.module}/stock_processor/index.py"
  output_path = "${path.module}/stock_processor.zip"
}

resource "aws_iam_role" "stock_processor" {
  name = "safestock-stock-processor"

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

resource "aws_iam_role_policy_attachment" "stock_processor_logs" {
  role = aws_iam_role.stock_processor.name

  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "stock_processor" {
  name = "safestock-stock-processor-access"
  role = aws_iam_role.stock_processor.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "dynamodb:DescribeStream",
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:ListStreams"
        ]

        Resource = [
          aws_dynamodb_table.inventory.arn,
          "${aws_dynamodb_table.inventory.arn}/stream/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["states:StartExecution"]
        Resource = aws_sfn_state_machine.replenishment.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = aws_sqs_queue.dlq.arn
      },
      {
        Effect = "Allow"

        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]

        Resource = aws_kms_key.main.arn
      },
      {
        Effect = "Allow"

        Action = [
          "dynamodb:Scan",
          "dynamodb:GetItem"
        ]

        Resource = aws_dynamodb_table.inventory.arn
      },
      {
        Effect = "Allow"

        Action = [
          "dynamodb:Query",
          "dynamodb:GetItem"
        ]

        Resource = aws_dynamodb_table.replenishment.arn
      },
      {
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem"
        ]

        Resource = aws_dynamodb_table.suppliers.arn
      }
    ]
  })
}

resource "aws_lambda_function" "stock_processor" {
  function_name = "safestock-stock-processor"

  filename         = data.archive_file.stock_processor.output_path
  source_code_hash = data.archive_file.stock_processor.output_base64sha256

  role    = aws_iam_role.stock_processor.arn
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
      STATE_MACHINE_ARN   = aws_sfn_state_machine.replenishment.arn
      INVENTORY_TABLE     = aws_dynamodb_table.inventory.name
      REPLENISHMENT_TABLE = aws_dynamodb_table.replenishment.name
      SUPPLIERS_TABLE     = aws_dynamodb_table.suppliers.name
    }
  }

  depends_on = [
    aws_iam_role_policy.stock_processor,
    aws_iam_role_policy_attachment.stock_processor_logs,
    aws_iam_role_policy_attachment.stock_processor_xray
  ]
}

resource "aws_lambda_event_source_mapping" "inventory_stream" {
  event_source_arn = aws_dynamodb_table.inventory.stream_arn
  function_name    = aws_lambda_function.stock_processor.arn

  starting_position = "LATEST"
  batch_size        = 1

  maximum_retry_attempts         = 3
  bisect_batch_on_function_error = true

  destination_config {
    on_failure {
      destination_arn = aws_sqs_queue.dlq.arn
    }
  }

  depends_on = [
    aws_iam_role_policy.stock_processor
  ]
}

resource "aws_cloudwatch_log_group" "stock_processor" {
  name              = "/aws/lambda/${aws_lambda_function.stock_processor.function_name}"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.main.arn
}