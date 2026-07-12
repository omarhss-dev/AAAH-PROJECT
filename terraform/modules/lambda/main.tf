# ═══════════════════════════════════════════════════════
# MODULE LAMBDA — Agent IA Orchestrator
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ─────────────────────────────────────────
# PACKAGING — Zip le code Python de l'agent
# ─────────────────────────────────────────
data "archive_file" "agent" {
  type        = "zip"
  output_path = "${path.module}/agent.zip"

  # Exclure les fichiers de test et les artefacts
  excludes = [
    "tests/",
    "*.pyc",
    "__pycache__/",
    ".venv/",
    "venv/",
    "*.zip"
  ]

  source_dir = var.agent_source_dir
}

# ─────────────────────────────────────────
# LAMBDA FUNCTION
# ─────────────────────────────────────────
resource "aws_lambda_function" "agent" {
  function_name = "${local.name_prefix}-aiops-agent"

  filename         = data.archive_file.agent.output_path
  source_code_hash = data.archive_file.agent.output_base64sha256

  handler = "lambda_handler.lambda_handler"
  runtime = "python3.11"

  role = var.lambda_role_arn

  # 5 minutes max : Bedrock + SSM peuvent être lents
  timeout = 300

  # 512 MB : suffisant pour le parsing JSON et l'appel Bedrock
  memory_size = 512

  # Variables d'environnement — injectées depuis les autres modules
  environment {
    variables = {
      PROJECT_NAME                   = var.project_name
      ENVIRONMENT                    = var.environment
      ASG_NAME                       = var.asg_name
      ALB_ARN_SUFFIX                 = var.alb_arn_suffix
      TG_ARN_SUFFIX                  = var.tg_arn_suffix
      DYNAMODB_TABLE_NAME            = var.dynamodb_table_name
      BEDROCK_MODEL_ID               = var.bedrock_model_id
      BEDROCK_MAX_TOKENS             = "2000"
      SLACK_WEBHOOK_SECRET           = "${local.name_prefix}/slack-webhook"
      LOG_LEVEL                      = "INFO"
      SSM_RESTART_DOCUMENT           = var.ssm_restart_document
      SSM_CPU_DIAGNOSTIC_DOCUMENT    = var.ssm_cpu_diagnostic_document
      SSM_ERROR_DIAGNOSTIC_DOCUMENT  = var.ssm_error_diagnostic_document
      SSM_LAST_GOOD_LT_VERSION_PARAM = var.ssm_last_good_lt_version_param
    }
  }

  # Tags
  tags = {
    Name    = "${local.name_prefix}-aiops-agent"
    Project = var.project_name
  }
}

# ─────────────────────────────────────────
# LOG GROUP — Logs de la Lambda
# ─────────────────────────────────────────
resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${aws_lambda_function.agent.function_name}"
  retention_in_days = 14 # Garder 14 jours pour le debug du PoC

  tags = {
    Name    = "${local.name_prefix}-lambda-logs"
    Project = var.project_name
  }
}

# ─────────────────────────────────────────
# SNS → LAMBDA TRIGGER
# Autorise le topic SNS a invoquer la Lambda
# ─────────────────────────────────────────
resource "aws_lambda_permission" "sns" {
  statement_id  = "AllowSNSInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.agent.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = var.sns_topic_arn
}

# Abonne la Lambda au topic SNS (en plus de l'email existant)
resource "aws_sns_topic_subscription" "lambda" {
  topic_arn = var.sns_topic_arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.agent.arn
}