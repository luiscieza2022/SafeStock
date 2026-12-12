resource "aws_cloudfront_origin_access_control" "safestock" {
  name                              = "safestock-oac"
  description                       = "Private access to SafeStock S3"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "safestock" {
  enabled             = true
  is_ipv6_enabled     = true
  comment             = "SafeStock Web Application"
  default_root_object = "index.html"
  price_class         = "PriceClass_100"
  http_version        = "http2"

  origin {
    domain_name              = aws_s3_bucket.web.bucket_regional_domain_name
    origin_id                = "SafeStockS3Origin"
    origin_access_control_id = aws_cloudfront_origin_access_control.safestock.id
  }

  web_acl_id = aws_wafv2_web_acl.safestock.arn

  default_cache_behavior {
    target_origin_id = "SafeStockS3Origin"

    allowed_methods = ["GET", "HEAD"]
    cached_methods  = ["GET", "HEAD"]

    viewer_protocol_policy = "redirect-to-https"

    cache_policy_id = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

    response_headers_policy_id = "67f7725c-6f97-4210-82d7-5512b31e9d03"

    compress = true
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

resource "aws_s3_bucket_policy" "web_cloudfront" {
  bucket = aws_s3_bucket.web.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid    = "AllowCloudFrontReadOnly"
        Effect = "Allow"

        Principal = {
          Service = "cloudfront.amazonaws.com"
        }

        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.web.arn}/*"

        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.safestock.arn
          }
        }
      }
    ]
  })
}

output "frontend_url" {
  description = "Public HTTPS URL of SafeStock"
  value       = "https://${aws_cloudfront_distribution.safestock.domain_name}"
}

output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.safestock.id
}

output "frontend_bucket_name" {
  value = aws_s3_bucket.web.id
}