resource "aws_cloudwatch_log_group" "waf" {
  provider = aws.virginia

  name              = "aws-waf-logs-safestock"
  retention_in_days = 30

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

resource "aws_wafv2_web_acl_logging_configuration" "safestock" {
  provider = aws.virginia

  resource_arn = aws_wafv2_web_acl.safestock.arn

  log_destination_configs = [
    aws_cloudwatch_log_group.waf.arn
  ]

  redacted_fields {
    single_header {
      name = "authorization"
    }
  }

  redacted_fields {
    single_header {
      name = "cookie"
    }
  }
}