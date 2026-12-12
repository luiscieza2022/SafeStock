resource "aws_backup_vault" "safestock" {
  name        = "safestock-backup-vault"
  kms_key_arn = aws_kms_key.main.arn

  tags = {
    Project = "SafeStock"
  }
}

resource "aws_iam_role" "backup" {
  name = "safestock-backup-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        Service = "backup.amazonaws.com"
      }

      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  role = aws_iam_role.backup.name

  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role = aws_iam_role.backup.name

  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_iam_role_policy" "backup_kms" {
  name = "safestock-backup-kms"
  role = aws_iam_role.backup.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Action = [
        "kms:Decrypt",
        "kms:Encrypt",
        "kms:GenerateDataKey*",
        "kms:DescribeKey",
        "kms:CreateGrant",
        "kms:ReEncrypt*"
      ]

      Resource = aws_kms_key.main.arn
    }]
  })
}

resource "aws_backup_plan" "safestock" {
  name = "safestock-daily-backup"

  rule {
    rule_name         = "DailyBackup"
    target_vault_name = aws_backup_vault.safestock.name

    schedule = "cron(0 7 * * ? *)"

    start_window      = 60
    completion_window = 180

    lifecycle {
      delete_after = 7
    }
  }

  tags = {
    Project = "SafeStock"
  }
}

resource "aws_backup_selection" "safestock" {
  name         = "safestock-dynamodb-tables"
  plan_id      = aws_backup_plan.safestock.id
  iam_role_arn = aws_iam_role.backup.arn

  resources = [
    aws_dynamodb_table.inventory.arn,
    aws_dynamodb_table.suppliers.arn,
    aws_dynamodb_table.replenishment.arn,
    aws_dynamodb_table.sales.arn
  ]

  depends_on = [
    aws_iam_role_policy_attachment.backup,
    aws_iam_role_policy_attachment.restore,
    aws_iam_role_policy.backup_kms
  ]
}

output "backup_vault_name" {
  value = aws_backup_vault.safestock.name
}

output "backup_role_arn" {
  value = aws_iam_role.backup.arn
}