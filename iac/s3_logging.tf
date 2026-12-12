resource "aws_s3_bucket" "access_logs" {
  bucket = "safestock-access-logs-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  rule {
    id     = "ExpireOldAccessLogs"
    status = "Enabled"

    filter {}

    expiration {
      days = 30
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [
    aws_s3_bucket_versioning.access_logs
  ]
}

resource "aws_s3_bucket_policy" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Sid    = "AllowS3AccessLogDelivery"
      Effect = "Allow"

      Principal = {
        Service = "logging.s3.amazonaws.com"
      }

      Action = "s3:PutObject"

      Resource = [
        "${aws_s3_bucket.access_logs.arn}/audit/*",
        "${aws_s3_bucket.access_logs.arn}/web/*"
      ]

      Condition = {
        ArnLike = {
          "aws:SourceArn" = [
            aws_s3_bucket.audit.arn,
            aws_s3_bucket.web.arn
          ]
        }

        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

resource "aws_s3_bucket_logging" "audit" {
  bucket = aws_s3_bucket.audit.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "audit/"

  depends_on = [
    aws_s3_bucket_policy.access_logs
  ]
}

resource "aws_s3_bucket_logging" "web" {
  bucket = aws_s3_bucket.web.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "web/"

  depends_on = [
    aws_s3_bucket_policy.access_logs
  ]
}
