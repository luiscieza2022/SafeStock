resource "aws_iam_role" "replenishment_workflow" {
  name = "safestock-replenishment-workflow"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "states.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "replenishment_workflow" {
  name = "safestock-workflow-access"
  role = aws_iam_role.replenishment_workflow.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem"]
        Resource = aws_dynamodb_table.replenishment.arn
      },
      {
        Effect = "Allow"

        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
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
          "lambda:InvokeFunction"
        ]

        Resource = aws_lambda_function.notifications.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = aws_sqs_queue.dlq.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.alerts.arn
      },
      {
        Effect = "Allow"

        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*"
        ]

        Resource = aws_kms_key.main.arn

        Condition = {
          StringEquals = {
            "kms:ViaService" = [
              "sqs.us-east-2.amazonaws.com",
              "sns.us-east-2.amazonaws.com"
            ]
          }
        }
      }

    ]
  })
}

resource "aws_sfn_state_machine" "replenishment" {
  name     = "safestock-replenishment"
  role_arn = aws_iam_role.replenishment_workflow.arn
  type     = "STANDARD"

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.replenishment_workflow.arn}:*"
    include_execution_data = false
    level                  = "ALL"
  }

  tracing_configuration {
    enabled = true
  }

  definition = jsonencode({
    Comment = "SafeStock automatic replenishment"

    StartAt = "ValidateStock"

    States = {
      ValidateStock = {
        Type = "Choice"

        Choices = [{
          Variable            = "$.current_stock"
          NumericLessThanPath = "$.min_stock"
          Next                = "CreateOrder"
        }]

        Default = "NoReplenishment"
      }

      CreateOrder = {
        Type     = "Task"
        Resource = "arn:aws:states:::dynamodb:putItem"

        Parameters = {
          TableName = aws_dynamodb_table.replenishment.name

          Item = {
            business_id = {
              "S.$" = "$.business_id"
            }

            order_id = {
              "S.$" = "$.order_id"
            }

            product_id = {
              "S.$" = "$.product_id"
            }

            product_name = {
              "S.$" = "$.product_name"
            }

            supplier_id = {
              "S.$" = "$.supplier_id"
            }

            supplier_name = {
              "S.$" = "$.supplier_name"
            }

            supplier_email = {
              "S.$" = "$.supplier_email"
            }

            current_stock = {
              "N.$" = "States.Format('{}', $.current_stock)"
            }

            min_stock = {
              "N.$" = "States.Format('{}', $.min_stock)"
            }

            requested_quantity = {
              "N.$" = "States.Format('{}', $.requested_quantity)"
            }

            created_at = {
              "S.$" = "$.created_at"
            }

            status = {
              S = "PENDING"
            }
          }

          ConditionExpression = "attribute_not_exists(order_id)"
        }

        Retry = [{
          ErrorEquals = [
            "DynamoDB.ProvisionedThroughputExceededException",
            "DynamoDB.InternalServerError",
            "DynamoDB.ThrottlingException"
          ]

          IntervalSeconds = 2
          MaxAttempts     = 3
          BackoffRate     = 2
        }]

        Catch = [{
          ErrorEquals = [
            "DynamoDB.ConditionalCheckFailedException"
          ]

          ResultPath = "$.duplicate"
          Next       = "OrderCreated"
        }]

        ResultPath = "$.database_result"
        Next       = "SendNotification"
      }

      SendNotification = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"

        Parameters = {
          FunctionName = aws_lambda_function.notifications.arn

          Payload = {
            "business_id.$" = "$.business_id"
            "order_id.$"    = "$.order_id"
          }
        }

        ResultPath = "$.notification_result"

        Catch = [{
          ErrorEquals = ["States.ALL"]
          ResultPath  = "$.notification_error"
          Next        = "QueueFailedNotification"
        }]

        Next = "OrderCreated"
      }

      QueueFailedNotification = {
        Type     = "Task"
        Resource = "arn:aws:states:::sqs:sendMessage"

        Parameters = {
          QueueUrl = aws_sqs_queue.dlq.url

          MessageBody = {
            event_type      = "NOTIFICATION_FAILED"
            "business_id.$" = "$.business_id"
            "order_id.$"    = "$.order_id"
            "product_id.$"  = "$.product_id"
          }
        }

        ResultPath = "$.queue_result"

        Retry = [{
          ErrorEquals     = ["States.TaskFailed"]
          IntervalSeconds = 2
          MaxAttempts     = 2
          BackoffRate     = 2
        }]

        Next = "PublishAdminAlert"
      }

      PublishAdminAlert = {
        Type     = "Task"
        Resource = "arn:aws:states:::sns:publish"

        Parameters = {
          TopicArn = aws_sns_topic.alerts.arn

          Subject = "SafeStock - Error de notificacion"

          "Message.$" = "States.Format('No se pudo enviar la orden {} del negocio {}. Revisar DynamoDB, CloudWatch y SQS.', $.order_id, $.business_id)"
        }

        ResultPath = "$.alert_result"

        Retry = [{
          ErrorEquals     = ["States.TaskFailed"]
          IntervalSeconds = 2
          MaxAttempts     = 2
          BackoffRate     = 2
        }]

        Next = "NotificationFailed"
      }

      NotificationFailed = {
        Type  = "Fail"
        Error = "NotificationDeliveryFailed"
        Cause = "Order exists but notification requires review"
      }

      OrderCreated = {
        Type = "Succeed"
      }

      NoReplenishment = {
        Type = "Succeed"
      }
    }
  })

  depends_on = [
    aws_iam_role_policy.replenishment_workflow,
    aws_iam_role_policy.workflow_logging,
    aws_iam_role_policy_attachment.workflow_xray
  ]
}

output "replenishment_workflow_arn" {
  value = aws_sfn_state_machine.replenishment.arn
}