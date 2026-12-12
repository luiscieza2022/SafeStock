resource "aws_cloudwatch_log_group" "api_gateway" {
  name              = "/aws/apigateway/safestock-api"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.main.arn
}

resource "aws_apigatewayv2_api" "safestock" {
  name          = "safestock-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = [
      "http://localhost:8000",
      "http://127.0.0.1:8000",
      "https://${aws_cloudfront_distribution.safestock.domain_name}"
    ]

    allow_methods = [
      "GET",
      "POST",
      "OPTIONS"
    ]

    allow_headers = [
      "authorization",
      "content-type"
    ]

    max_age = 3600
  }

  tags = {
    Project     = "SafeStock"
    Environment = "Development"
  }
}

resource "aws_apigatewayv2_integration" "lambda" {
  api_id = aws_apigatewayv2_api.safestock.id

  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.business_logic.invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
  timeout_milliseconds   = 10000
}

resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id = aws_apigatewayv2_api.safestock.id

  name            = "safestock-cognito-authorizer"
  authorizer_type = "JWT"

  identity_sources = [
    "$request.header.Authorization"
  ]

  jwt_configuration {
    audience = [
      aws_cognito_user_pool_client.safestock.id
    ]

    issuer = "https://${aws_cognito_user_pool.safestock.endpoint}"
  }
}

resource "aws_apigatewayv2_route" "inventory" {
  api_id = aws_apigatewayv2_api.safestock.id

  route_key = "POST /inventory"

  target = "integrations/${aws_apigatewayv2_integration.lambda.id}"

  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_apigatewayv2_route" "health" {
  api_id = aws_apigatewayv2_api.safestock.id

  route_key = "GET /health"

  target = "integrations/${aws_apigatewayv2_integration.lambda.id}"

  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_apigatewayv2_stage" "dev" {
  api_id = aws_apigatewayv2_api.safestock.id

  name        = "dev"
  auto_deploy = true

  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway.arn

    format = jsonencode({
      requestId        = "$context.requestId"
      ip               = "$context.identity.sourceIp"
      requestTime      = "$context.requestTime"
      httpMethod       = "$context.httpMethod"
      routeKey         = "$context.routeKey"
      status           = "$context.status"
      protocol         = "$context.protocol"
      responseLength   = "$context.responseLength"
      responseLatency  = "$context.responseLatency"
      integrationError = "$context.integrationErrorMessage"
    })
  }
}

resource "aws_lambda_permission" "api_gateway" {
  statement_id  = "AllowSafeStockAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.business_logic.function_name
  principal     = "apigateway.amazonaws.com"

  source_arn = "${aws_apigatewayv2_api.safestock.execution_arn}/dev/*/*"
}

output "api_url" {
  value = aws_apigatewayv2_stage.dev.invoke_url
}