variable "monthly_budget_usd" {
  description = "Monthly AWS account budget in USD"
  type        = number
  default     = 15
}

resource "aws_budgets_budget" "safestock" {
  name         = "safestock-monthly-budget"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = [50, 80, 100]

    content {
      comparison_operator = "GREATER_THAN"
      threshold           = notification.value
      threshold_type      = "PERCENTAGE"
      notification_type   = "ACTUAL"

      subscriber_email_addresses = [
        var.notification_email
      ]
    }
  }

  notification {
    comparison_operator = "GREATER_THAN"
    threshold           = 100
    threshold_type      = "PERCENTAGE"
    notification_type   = "FORECASTED"

    subscriber_email_addresses = [
      var.notification_email
    ]
  }
}