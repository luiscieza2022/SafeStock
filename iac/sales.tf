resource "aws_dynamodb_table" "sales" {
  name         = "safestock-sales"
  billing_mode = "PAY_PER_REQUEST"

  hash_key  = "business_id"
  range_key = "sale_id"

  attribute {
    name = "business_id"
    type = "S"
  }

  attribute {
    name = "sale_id"
    type = "S"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.main.arn
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

resource "aws_iam_role_policy" "lambda_sales" {
  name = "safestock-sales-access"
  role = aws_iam_role.lambda_business.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:Query"
        ]

        Resource = aws_dynamodb_table.sales.arn
      },
      {
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem",
          "dynamodb:UpdateItem"
        ]

        Resource = aws_dynamodb_table.replenishment.arn
      }
    ]
  })
}
