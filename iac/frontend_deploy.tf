locals {
  frontend_files = {
    "index.html" = "text/html; charset=utf-8"
    "styles.css" = "text/css; charset=utf-8"
    "app.js"     = "application/javascript; charset=utf-8"
  }
}

resource "aws_s3_object" "frontend" {
  for_each = local.frontend_files

  bucket = aws_s3_bucket.web.id
  key    = each.key

  source = "${path.module}/../frontend/${each.key}"

  source_hash = filemd5(
    "${path.module}/../frontend/${each.key}"
  )

  content_type           = each.value
  server_side_encryption = "aws:kms"
  kms_key_id             = aws_kms_key.main.arn

  cache_control = "no-cache"

  depends_on = [
    aws_s3_bucket_server_side_encryption_configuration.web,
    aws_s3_bucket_policy.web_cloudfront
  ]
}