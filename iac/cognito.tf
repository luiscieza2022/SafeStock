resource "aws_cognito_user_pool" "safestock" {
  name = "safestock-users"

  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  password_policy {
    minimum_length                   = 8
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }

  schema {
    name                = "business_id"
    attribute_data_type = "String"
    mutable             = false
    required            = false

    string_attribute_constraints {
      min_length = 1
      max_length = 100
    }
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

resource "aws_cognito_user_pool_client" "safestock" {
  name         = "safestock-web-client"
  user_pool_id = aws_cognito_user_pool.safestock.id

  generate_secret               = false
  prevent_user_existence_errors = "ENABLED"

  explicit_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_USER_SRP_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH"
  ]

  access_token_validity  = 60
  id_token_validity      = 60
  refresh_token_validity = 7

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }

  read_attributes = [
    "email",
    "email_verified",
    "custom:business_id"
  ]

  write_attributes = [
    "email"
  ]

  enable_token_revocation = true
}

output "cognito_user_pool_id" {
  value = aws_cognito_user_pool.safestock.id
}

output "cognito_client_id" {
  value = aws_cognito_user_pool_client.safestock.id
}