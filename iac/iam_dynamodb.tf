resource "aws_iam_role_policy" "lambda_dynamodb" {
  name = "safestock-dynamodb-access"
  role = aws_iam_role.lambda_business.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid    = "DynamoDBAccess"
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Query",
          "dynamodb:TransactWriteItems"
        ]

        Resource = aws_dynamodb_table.inventory.arn
      },
      {
        Sid    = "KMSAccessForDynamoDB"
        Effect = "Allow"

        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey",
          "kms:CreateGrant"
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
