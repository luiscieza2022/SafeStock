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
      }
    ]
  })
}

resource "aws_kms_alias" "main" {
  name          = "alias/safestock-main"
  target_key_id = aws_kms_key.main.key_id
}