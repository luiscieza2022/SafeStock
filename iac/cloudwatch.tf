locals {
  monitored_functions = {
    business_logic  = aws_lambda_function.business_logic.function_name
    stock_processor = aws_lambda_function.stock_processor.function_name
    notifications   = aws_lambda_function.notifications.function_name
  }
}

# Errores de las funciones Lambda

resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  for_each = local.monitored_functions

  alarm_name = "safestock-${each.key}-errors"

  alarm_description = "Lambda execution errors: ${each.value}"

  namespace   = "AWS/Lambda"
  metric_name = "Errors"

  comparison_operator = "GreaterThanOrEqualToThreshold"

  statistic          = "Sum"
  period             = 300
  evaluation_periods = 1
  threshold          = 1

  dimensions = {
    FunctionName = each.value
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

# Solicitudes limitadas por concurrencia

resource "aws_cloudwatch_metric_alarm" "lambda_throttles" {
  for_each = local.monitored_functions

  alarm_name = "safestock-${each.key}-throttles"

  alarm_description = "Lambda throttled requests"

  namespace   = "AWS/Lambda"
  metric_name = "Throttles"

  comparison_operator = "GreaterThanOrEqualToThreshold"

  statistic          = "Sum"
  period             = 300
  evaluation_periods = 1
  threshold          = 1

  dimensions = {
    FunctionName = each.value
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]
}

# Errores del servidor en API Gateway

resource "aws_cloudwatch_metric_alarm" "api_errors" {
  alarm_name        = "safestock-api-errors"
  alarm_description = "HTTP API server errors"

  namespace   = "AWS/ApiGateway"
  metric_name = "5xx"

  comparison_operator = "GreaterThanOrEqualToThreshold"

  statistic          = "Sum"
  period             = 300
  evaluation_periods = 1
  threshold          = 1

  dimensions = {
    ApiId = aws_apigatewayv2_api.safestock.id
    Stage = aws_apigatewayv2_stage.dev.name
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]
}

# Latencia de API Gateway

resource "aws_cloudwatch_metric_alarm" "api_latency" {
  alarm_name        = "safestock-api-latency"
  alarm_description = "API p95 latency above 800 ms"

  namespace   = "AWS/ApiGateway"
  metric_name = "Latency"

  comparison_operator = "GreaterThanThreshold"

  extended_statistic = "p95"
  period             = 300
  evaluation_periods = 2
  threshold          = 800

  evaluate_low_sample_count_percentiles = "ignore"

  dimensions = {
    ApiId = aws_apigatewayv2_api.safestock.id
    Stage = aws_apigatewayv2_stage.dev.name
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]
}

# Fallos de Step Functions

resource "aws_cloudwatch_metric_alarm" "workflow_failures" {
  alarm_name        = "safestock-workflow-failures"
  alarm_description = "Failed replenishment executions"

  namespace   = "AWS/States"
  metric_name = "ExecutionsFailed"

  comparison_operator = "GreaterThanOrEqualToThreshold"

  statistic          = "Sum"
  period             = 300
  evaluation_periods = 1
  threshold          = 1

  dimensions = {
    StateMachineArn = aws_sfn_state_machine.replenishment.arn
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]
}

# Mensajes pendientes en SQS

resource "aws_cloudwatch_metric_alarm" "dlq_messages" {
  alarm_name        = "safestock-dlq-messages"
  alarm_description = "Failed notifications require review"

  namespace   = "AWS/SQS"
  metric_name = "ApproximateNumberOfMessagesVisible"

  comparison_operator = "GreaterThanOrEqualToThreshold"

  statistic          = "Maximum"
  period             = 300
  evaluation_periods = 1
  threshold          = 1

  dimensions = {
    QueueName = aws_sqs_queue.dlq.name
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]
}

# Retraso de procesamiento de DynamoDB Streams

resource "aws_cloudwatch_metric_alarm" "stream_delay" {
  alarm_name        = "safestock-stream-delay"
  alarm_description = "Delayed inventory stream processing"

  namespace   = "AWS/Lambda"
  metric_name = "IteratorAge"

  comparison_operator = "GreaterThanThreshold"

  statistic          = "Maximum"
  period             = 300
  evaluation_periods = 1
  threshold          = 60000

  dimensions = {
    FunctionName = aws_lambda_function.stock_processor.function_name
  }

  treat_missing_data = "notBreaching"

  alarm_actions = [
    aws_sns_topic.alerts.arn
  ]
}

resource "aws_cloudwatch_dashboard" "safestock" {
  dashboard_name = "SafeStock-Monitoring"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6

        properties = {
          title  = "Lambda invocations"
          region = "us-east-2"
          stat   = "Sum"
          period = 300
          view   = "timeSeries"

          metrics = [
            [
              "AWS/Lambda",
              "Invocations",
              "FunctionName",
              aws_lambda_function.business_logic.function_name
            ],
            [
              "AWS/Lambda",
              "Invocations",
              "FunctionName",
              aws_lambda_function.stock_processor.function_name
            ],
            [
              "AWS/Lambda",
              "Invocations",
              "FunctionName",
              aws_lambda_function.notifications.function_name
            ]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6

        properties = {
          title  = "Lambda errors"
          region = "us-east-2"
          stat   = "Sum"
          period = 300
          view   = "timeSeries"

          metrics = [
            [
              "AWS/Lambda",
              "Errors",
              "FunctionName",
              aws_lambda_function.business_logic.function_name
            ],
            [
              "AWS/Lambda",
              "Errors",
              "FunctionName",
              aws_lambda_function.stock_processor.function_name
            ],
            [
              "AWS/Lambda",
              "Errors",
              "FunctionName",
              aws_lambda_function.notifications.function_name
            ]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6

        properties = {
          title  = "API Gateway p95 latency"
          region = "us-east-2"
          stat   = "p95"
          period = 300

          metrics = [
            [
              "AWS/ApiGateway",
              "Latency",
              "ApiId",
              aws_apigatewayv2_api.safestock.id,
              "Stage",
              aws_apigatewayv2_stage.dev.name
            ]
          ]

          annotations = {
            horizontal = [{
              label = "Target: 800 ms"
              value = 800
            }]
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6

        properties = {
          title  = "API Gateway requests"
          region = "us-east-2"
          stat   = "Sum"
          period = 300

          metrics = [
            [
              "AWS/ApiGateway",
              "Count",
              "ApiId",
              aws_apigatewayv2_api.safestock.id,
              "Stage",
              aws_apigatewayv2_stage.dev.name
            ]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 12
        height = 6

        properties = {
          title  = "Replenishment executions"
          region = "us-east-2"
          stat   = "Sum"
          period = 300

          metrics = [
            [
              "AWS/States",
              "ExecutionsSucceeded",
              "StateMachineArn",
              aws_sfn_state_machine.replenishment.arn
            ],
            [
              "AWS/States",
              "ExecutionsFailed",
              "StateMachineArn",
              aws_sfn_state_machine.replenishment.arn
            ]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 12
        width  = 12
        height = 6

        properties = {
          title  = "Pending DLQ messages"
          region = "us-east-2"
          stat   = "Maximum"
          period = 300

          metrics = [
            [
              "AWS/SQS",
              "ApproximateNumberOfMessagesVisible",
              "QueueName",
              aws_sqs_queue.dlq.name
            ]
          ]
        }
      }
    ]
  })
}

output "cloudwatch_dashboard_url" {
  value = "https://console.aws.amazon.com/cloudwatch/home?region=us-east-2#dashboards:name=SafeStock-Monitoring"
}