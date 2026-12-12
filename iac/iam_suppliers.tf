resource "aws_iam_role_policy" "lambda_suppliers" {
  name = "safestock-suppliers-access"
  role = aws_iam_role.lambda_business.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:Query"
        ]

        Resource = aws_dynamodb_table.suppliers.arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:Query"]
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
      }
    ]
  })
}
