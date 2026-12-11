resource "aws_wafv2_web_acl" "safestock" {
  provider = aws.virginia

  name        = "safestock-web-acl"
  description = "SafeStock CloudFront protection"
  scope       = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # Reglas administradas de seguridad

  rule {
    name     = "AWSCommonRules"
    priority = 1

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "SafeStockCommonRules"
      sampled_requests_enabled   = true
    }
  }

  # Solicitudes potencialmente maliciosas

  rule {
    name     = "AWSKnownBadInputs"
    priority = 2

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "SafeStockBadInputs"
      sampled_requests_enabled   = true
    }
  }

  # Limitar solicitudes excesivas por IP

  rule {
    name     = "RateLimit"
    priority = 3

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit              = 1000
        aggregate_key_type = "IP"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "SafeStockRateLimit"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "SafeStockWebACL"
    sampled_requests_enabled   = true
  }

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

output "waf_acl_arn" {
  value = aws_wafv2_web_acl.safestock.arn
}