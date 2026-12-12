data "aws_caller_identity" "kms_account" {}

resource "aws_kms_key" "main" {
  description             = "Clave central SafeStock (cifrado en reposo)"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid    = "EnableIAMUserPermissions"
        Effect = "Allow"

        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.kms_account.account_id}:root"
        }

        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowCloudWatchAlarmEncryption"
        Effect = "Allow"

        Principal = {
          Service = "cloudwatch.amazonaws.com"
        }

        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*"
        ]

        Resource = "*"
      },
      {
        Sid    = "AllowSNSEncryption"
        Effect = "Allow"

        Principal = {
          Service = "sns.amazonaws.com"
        }

        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*"
        ]

        Resource = "*"

        Condition = {
          StringEquals = {
            "kms:EncryptionContext:aws:sns:topicArn" = "arn:aws:sns:us-east-2:${data.aws_caller_identity.kms_account.account_id}:safestock-critical-alerts"
          }
        }
      },
      {
        Sid    = "AllowCloudFrontRead"
        Effect = "Allow"

        Principal = {
          Service = "cloudfront.amazonaws.com"
        }

        Action   = ["kms:Decrypt"]
        Resource = "*"

        Condition = {
          StringEquals = {
            "aws:SourceArn" = aws_cloudfront_distribution.safestock.arn
          }
        }
      },
      {
        Sid    = "AllowCloudWatchLogsEncryption"
        Effect = "Allow"

        Principal = {
          Service = "logs.us-east-2.amazonaws.com"
        }

        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]

        Resource = "*"

        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = [
              "arn:aws:logs:us-east-2:${data.aws_caller_identity.kms_account.account_id}:log-group:/aws/lambda/safestock-*",
              "arn:aws:logs:us-east-2:${data.aws_caller_identity.kms_account.account_id}:log-group:/aws/apigateway/safestock-*",
              "arn:aws:logs:us-east-2:${data.aws_caller_identity.kms_account.account_id}:log-group:/aws/states/safestock-*",
              "arn:aws:logs:us-east-2:${data.aws_caller_identity.kms_account.account_id}:log-group:/aws/cloudtrail/safestock-*"
            ]
          }
        }
      },
      {
        Sid    = "AllowCloudTrailEncryption"
        Effect = "Allow"

        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }

        Action = [
          "kms:GenerateDataKey*",
          "kms:Decrypt"
        ]

        Resource = "*"

        Condition = {
          StringEquals = {
            "aws:SourceArn" = "arn:aws:cloudtrail:us-east-2:${data.aws_caller_identity.kms_account.account_id}:trail/safestock-audit-trail"
          }
        }
      },
      {
        Sid    = "AllowCloudTrailDescribeKey"
        Effect = "Allow"

        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }

        Action   = "kms:DescribeKey"
        Resource = "*"
      }
    ]
  })
}

resource "aws_kms_alias" "main" {
  name          = "alias/safestock-main"
  target_key_id = aws_kms_key.main.key_id
}