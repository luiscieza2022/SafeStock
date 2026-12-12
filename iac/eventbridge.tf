resource "aws_iam_role" "inventory_scheduler" {
  name = "safestock-inventory-scheduler"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        Service = "scheduler.amazonaws.com"
      }

      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "inventory_scheduler" {
  name = "safestock-scheduler-access"
  role = aws_iam_role.inventory_scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect   = "Allow"
        Action   = ["lambda:InvokeFunction"]
        Resource = aws_lambda_function.stock_processor.arn
      }
    ]
  })
}

resource "aws_scheduler_schedule" "inventory_check" {
  name        = "safestock-inventory-check"
  description = "Periodic low stock verification"

  schedule_expression = "rate(5 minutes)"
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.stock_processor.arn
    role_arn = aws_iam_role.inventory_scheduler.arn

    input = jsonencode({
      action = "check_inventory"
      id     = "<aws.scheduler.scheduled-time>"
    })

    retry_policy {
      maximum_event_age_in_seconds = 86400
      maximum_retry_attempts       = 3
    }
  }

  depends_on = [
    aws_iam_role_policy.inventory_scheduler
  ]
}
