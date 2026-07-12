# ═══════════════════════════════════════════════════════
# MODULE DASHBOARD — Dashboard opérateur AAAH
# DynamoDB (actions-history, cf module dynamodb) → Lambda de lecture
# → API Gateway HTTP API → site statique S3
#
# ⚠️ PoC : API et site S3 accessibles sans authentification, cohérent
# avec l'ALB déjà public en HTTP. Une mise en prod ajouterait
# Cognito/IAM auth + CloudFront/HTTPS.
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ─────────────────────────────────────────
# PACKAGING — Lambda dashboard_api (package séparé et minimal)
# ─────────────────────────────────────────
data "archive_file" "dashboard_api" {
  type        = "zip"
  output_path = "${path.module}/dashboard_api.zip"
  source_dir  = var.dashboard_api_source_dir

  excludes = [
    "*.pyc",
    "__pycache__/",
    "dashboard.html.tpl"
  ]
}

resource "aws_lambda_function" "dashboard_api" {
  function_name = "${local.name_prefix}-dashboard-api"

  filename         = data.archive_file.dashboard_api.output_path
  source_code_hash = data.archive_file.dashboard_api.output_base64sha256

  handler = "handler.lambda_handler"
  runtime = "python3.11"

  role = var.dashboard_api_role_arn

  timeout     = 10
  memory_size = 128

  environment {
    variables = {
      ACTIONS_HISTORY_TABLE_NAME = var.actions_history_table_name
    }
  }

  tags = {
    Name    = "${local.name_prefix}-dashboard-api"
    Project = var.project_name
  }
}

resource "aws_cloudwatch_log_group" "dashboard_api" {
  name              = "/aws/lambda/${aws_lambda_function.dashboard_api.function_name}"
  retention_in_days = 14

  tags = {
    Name    = "${local.name_prefix}-dashboard-api-logs"
    Project = var.project_name
  }
}

# ─────────────────────────────────────────
# API GATEWAY — HTTP API (v2), route unique GET /actions
# ─────────────────────────────────────────
resource "aws_apigatewayv2_api" "dashboard" {
  name          = "${local.name_prefix}-dashboard-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = ["*"]
    allow_methods = ["GET"]
    allow_headers = ["*"]
  }

  tags = {
    Name    = "${local.name_prefix}-dashboard-api"
    Project = var.project_name
  }
}

resource "aws_apigatewayv2_integration" "dashboard_api" {
  api_id                 = aws_apigatewayv2_api.dashboard.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.dashboard_api.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "get_actions" {
  api_id    = aws_apigatewayv2_api.dashboard.id
  route_key = "GET /actions"
  target    = "integrations/${aws_apigatewayv2_integration.dashboard_api.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.dashboard.id
  name        = "$default"
  auto_deploy = true

  tags = {
    Name    = "${local.name_prefix}-dashboard-stage"
    Project = var.project_name
  }
}

resource "aws_lambda_permission" "apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.dashboard_api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.dashboard.execution_arn}/*/*"
}

# ─────────────────────────────────────────
# S3 — Site statique du dashboard
# ─────────────────────────────────────────
resource "aws_s3_bucket" "dashboard" {
  bucket = "${local.name_prefix}-dashboard-${var.account_id}"

  tags = {
    Name    = "${local.name_prefix}-dashboard"
    Project = var.project_name
  }
}

resource "aws_s3_bucket_public_access_block" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_website_configuration" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id

  index_document {
    suffix = "index.html"
  }
}

resource "aws_s3_bucket_policy" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PublicReadGetObject"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.dashboard.arn}/*"
      }
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.dashboard]
}

resource "aws_s3_object" "dashboard_html" {
  bucket       = aws_s3_bucket.dashboard.id
  key          = "index.html"
  content_type = "text/html"

  content = templatefile(var.dashboard_html_template, {
    api_url = "${aws_apigatewayv2_stage.default.invoke_url}actions"
  })
}
