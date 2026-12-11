resource "aws_dynamodb_table" "suppliers" {
  name         = "safestock-suppliers"
  billing_mode = "PAY_PER_REQUEST"

  hash_key  = "business_id"
  range_key = "supplier_id"

  attribute {
    name = "business_id"
    type = "S"
  }

  attribute {
    name = "supplier_id"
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
