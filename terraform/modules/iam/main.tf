# ═══════════════════════════════════════════════════════
# MODULE IAM — AAAH Project
# Principe : Moindre Privilège strict
# Crée :
#   - Rôle Lambda (Agent IA)
#   - Rôle EC2 (SSM Agent + CloudWatch Agent)
#   - Instance Profile EC2
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ═══════════════════════════════════════════════════════
# RÔLE LAMBDA — Agent IA (Orchestrateur)
# ═══════════════════════════════════════════════════════

# Trust Policy : seul Lambda peut assumer ce rôle
data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_aiops" {
  name               = "${local.name_prefix}-lambda-aiops-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  description        = "Role IAM pour le Lambda Agent IAPoC AAAH"

  tags = {
    Name = "${local.name_prefix}-lambda-aiops-role"
  }
}

# ─────────────────────────────────────────
# POLICY 1 — AWS Bedrock (Claude 3 uniquement)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "bedrock_access" {
  statement {
    sid    = "BedrockInvokeModel"
    effect = "Allow"

    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream"
    ]

    # Restreint aux modèles Claude 3 uniquement
    resources = [
      "arn:aws:bedrock:${var.aws_region}::foundation-model/anthropic.claude-3-sonnet-20240229-v1:0",
      "arn:aws:bedrock:${var.aws_region}::foundation-model/anthropic.claude-3-haiku-20240307-v1:0"
    ]
  }
}

resource "aws_iam_policy" "bedrock_access" {
  name        = "${local.name_prefix}-bedrock-access"
  description = "Acces Bedrock restreint aux modeles Claude 3"
  policy      = data.aws_iam_policy_document.bedrock_access.json
}

# ─────────────────────────────────────────
# POLICY 2 — CloudWatch Logs (écriture Lambda + lecture métriques)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "cloudwatch_access" {
  # Écriture des logs Lambda
  statement {
    sid    = "LambdaLogging"
    effect = "Allow"

    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]

    resources = [
      "arn:aws:logs:${var.aws_region}:${var.account_id}:log-group:/aws/lambda/${local.name_prefix}-*"
    ]
  }

  # Lecture des logs CloudWatch pour le diagnostic RCA
  statement {
    sid    = "CloudWatchLogsRead"
    effect = "Allow"

    actions = [
      "logs:GetLogEvents",
      "logs:FilterLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams"
    ]

    resources = [
      "arn:aws:logs:${var.aws_region}:${var.account_id}:log-group:*"
    ]
  }

  # Lecture des métriques CloudWatch (vérification post-action)
  statement {
    sid    = "CloudWatchMetricsRead"
    effect = "Allow"

    actions = [
      "cloudwatch:GetMetricData",
      "cloudwatch:GetMetricStatistics",
      "cloudwatch:DescribeAlarms",
      "cloudwatch:SetAlarmState" # Pour reset l'alarme après remédiation
    ]

    resources = ["*"]
  }
}

resource "aws_iam_policy" "cloudwatch_access" {
  name        = "${local.name_prefix}-cloudwatch-access"
  description = "Accès CloudWatch pour lecture logs/métriques et écriture logs Lambda"
  policy      = data.aws_iam_policy_document.cloudwatch_access.json
}

# ─────────────────────────────────────────
# POLICY 3 — SSM (exécution de commandes sur EC2)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "ssm_access" {
  statement {
    sid    = "SSMRunCommand"
    effect = "Allow"

    actions = [
      "ssm:SendCommand",
      "ssm:GetCommandInvocation",
      "ssm:ListCommandInvocations",
      "ssm:DescribeInstanceInformation"
    ]

    # Restreint aux instances taggées avec le projet
    resources = [
      "arn:aws:ec2:${var.aws_region}:${var.account_id}:instance/*",
      "arn:aws:ssm:${var.aws_region}::document/AWS-RunShellScript",
      "arn:aws:ssm:${var.aws_region}:${var.account_id}:document/${local.name_prefix}-*"
    ]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = [var.project_name]
    }
  }

  # Exécution des runbooks SSM Automation (StartAutomationExecution ne
  # supporte pas les conditions sur les tags de ressource : le scoping se
  # fait via le pattern d'ARN restreint au projet)
  statement {
    sid    = "SSMAutomationExecution"
    effect = "Allow"

    actions = [
      "ssm:StartAutomationExecution",
      "ssm:GetAutomationExecution",
      "ssm:StopAutomationExecution"
    ]

    resources = [
      "arn:aws:ssm:${var.aws_region}:${var.account_id}:automation-definition/${local.name_prefix}-*:*",
      "arn:aws:ssm:${var.aws_region}:${var.account_id}:automation-execution/*"
    ]
  }

  # Lecture du paramètre "last known good" pour le rollback automatique
  statement {
    sid    = "SSMGetLastGoodVersionParameter"
    effect = "Allow"

    actions = [
      "ssm:GetParameter"
    ]

    resources = [
      "arn:aws:ssm:${var.aws_region}:${var.account_id}:parameter/aaah/${var.environment}/*"
    ]
  }
}

resource "aws_iam_policy" "ssm_access" {
  name        = "${local.name_prefix}-ssm-access"
  description = "Acces SSM Run Command restreint aux instances du projet"
  policy      = data.aws_iam_policy_document.ssm_access.json
}

# ─────────────────────────────────────────
# POLICY 4 — DynamoDB (Cooldown Lock + Historique des actions)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "dynamodb_access" {
  statement {
    sid    = "DynamoDBCooldownLock"
    effect = "Allow"

    actions = [
      "dynamodb:PutItem",
      "dynamodb:GetItem",
      "dynamodb:DeleteItem",
      "dynamodb:UpdateItem"
    ]

    # Restreint à la table de cooldown uniquement
    resources = [
      "arn:aws:dynamodb:${var.aws_region}:${var.account_id}:table/${local.name_prefix}-cooldown-locks"
    ]
  }

  # Écriture de l'historique des actions (pour le dashboard opérateur) —
  # écriture uniquement, la Lambda orchestrateur ne lit jamais cette table
  statement {
    sid    = "DynamoDBActionsHistoryWrite"
    effect = "Allow"

    actions = [
      "dynamodb:PutItem"
    ]

    resources = [
      "arn:aws:dynamodb:${var.aws_region}:${var.account_id}:table/${local.name_prefix}-actions-history"
    ]
  }
}

resource "aws_iam_policy" "dynamodb_access" {
  name        = "${local.name_prefix}-dynamodb-access"
  description = "Acces DynamoDB restreint aux tables cooldown-locks et actions-history"
  policy      = data.aws_iam_policy_document.dynamodb_access.json
}

# ─────────────────────────────────────────
# POLICY 5 — Auto Scaling (Scale Out uniquement)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "autoscaling_access" {
  statement {
    sid    = "ASGScaleOut"
    effect = "Allow"

    actions = [
      "autoscaling:SetDesiredCapacity",
      "autoscaling:DescribeAutoScalingGroups",
      "autoscaling:DescribeScalingActivities"
    ]

    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "autoscaling:ResourceTag/Project"
      values   = [var.project_name]
    }
  }

  # Rollback automatique : repointer l'ASG sur une version antérieure du
  # Launch Template et déclencher le remplacement rolling des instances
  statement {
    sid    = "ASGRollback"
    effect = "Allow"

    actions = [
      "autoscaling:UpdateAutoScalingGroup",
      "autoscaling:StartInstanceRefresh",
      "autoscaling:DescribeInstanceRefreshes"
    ]

    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "autoscaling:ResourceTag/Project"
      values   = [var.project_name]
    }
  }
}

resource "aws_iam_policy" "autoscaling_access" {
  name        = "${local.name_prefix}-autoscaling-access"
  description = "Accès ASG — Scale Out uniquement sur les ASG du projet"
  policy      = data.aws_iam_policy_document.autoscaling_access.json
}

# ─────────────────────────────────────────
# POLICY 6 — Secrets Manager (webhooks Slack, token Jira)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "secrets_access" {
  statement {
    sid    = "SecretsManagerRead"
    effect = "Allow"

    actions = [
      "secretsmanager:GetSecretValue"
    ]

    resources = [
      "arn:aws:secretsmanager:${var.aws_region}:${var.account_id}:secret:${local.name_prefix}/*"
    ]
  }
}

resource "aws_iam_policy" "secrets_access" {
  name        = "${local.name_prefix}-secrets-access"
  description = "Lecture Secrets Manager — uniquement les secrets du projet"
  policy      = data.aws_iam_policy_document.secrets_access.json
}

# ─────────────────────────────────────────
# POLICY 7 — EC2 Read (metadata instances)
# ─────────────────────────────────────────
data "aws_iam_policy_document" "ec2_read" {
  statement {
    sid    = "EC2DescribeInstances"
    effect = "Allow"

    actions = [
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus"
    ]

    resources = ["*"]
  }
}

resource "aws_iam_policy" "ec2_read" {
  name        = "${local.name_prefix}-ec2-read"
  description = "Lecture metadata EC2 DescribeInstances uniquement"
  policy      = data.aws_iam_policy_document.ec2_read.json
}

# ─────────────────────────────────────────
# ATTACHEMENT DES POLICIES AU RÔLE LAMBDA
# ─────────────────────────────────────────
resource "aws_iam_role_policy_attachment" "lambda_bedrock" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.bedrock_access.arn
}

resource "aws_iam_role_policy_attachment" "lambda_cloudwatch" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.cloudwatch_access.arn
}

resource "aws_iam_role_policy_attachment" "lambda_ssm" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.ssm_access.arn
}

resource "aws_iam_role_policy_attachment" "lambda_dynamodb" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.dynamodb_access.arn
}

resource "aws_iam_role_policy_attachment" "lambda_autoscaling" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.autoscaling_access.arn
}

resource "aws_iam_role_policy_attachment" "lambda_secrets" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.secrets_access.arn
}

resource "aws_iam_role_policy_attachment" "lambda_ec2_read" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.ec2_read.arn
}

# VPC Access pour Lambda (si déployée dans le VPC)
resource "aws_iam_role_policy_attachment" "lambda_vpc_access" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# ═══════════════════════════════════════════════════════
# RÔLE EC2 — SSM Agent + CloudWatch Agent
# ═══════════════════════════════════════════════════════

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2_ssm" {
  name               = "${local.name_prefix}-ec2-ssm-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
  description        = "Role EC2 SSM Agent and CloudWatch Agent"

  tags = {
    Name = "${local.name_prefix}-ec2-ssm-role"
  }
}

# Managed policies AWS pour SSM et CloudWatch Agent
resource "aws_iam_role_policy_attachment" "ec2_ssm_core" {
  role       = aws_iam_role.ec2_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "ec2_cloudwatch_agent" {
  role       = aws_iam_role.ec2_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

# Instance Profile (nécessaire pour attacher un rôle à EC2)
resource "aws_iam_instance_profile" "ec2_ssm" {
  name = "${local.name_prefix}-ec2-instance-profile"
  role = aws_iam_role.ec2_ssm.name

  tags = {
    Name = "${local.name_prefix}-ec2-instance-profile"
  }
}

# ═══════════════════════════════════════════════════════
# RÔLE SSM AUTOMATION — Exécution des runbooks (Restart/CPU/Error)
# Rôle assumé par le service SSM lui-même pendant l'exécution d'un
# document Automation (paramètre AutomationAssumeRole des runbooks).
# ═══════════════════════════════════════════════════════

data "aws_iam_policy_document" "ssm_automation_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ssm.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ssm_automation" {
  name               = "${local.name_prefix}-ssm-automation-role"
  assume_role_policy = data.aws_iam_policy_document.ssm_automation_assume_role.json
  description        = "Role assume par SSM pour executer les runbooks Automation AAAH"

  tags = {
    Name = "${local.name_prefix}-ssm-automation-role"
  }
}

# Réutilise la policy ssm_access existante (SendCommand + Automation),
# déjà scopée aux instances/documents du projet — pas de doc dupliqué.
resource "aws_iam_role_policy_attachment" "ssm_automation_ssm_access" {
  role       = aws_iam_role.ssm_automation.name
  policy_arn = aws_iam_policy.ssm_access.arn
}

# ─────────────────────────────────────────
# POLICY 8 — PassRole (Lambda → rôle SSM Automation)
# Requis pour que le Lambda puisse démarrer une exécution Automation
# avec AutomationAssumeRole=ssm_automation.arn
# ─────────────────────────────────────────
data "aws_iam_policy_document" "ssm_automation_passrole" {
  statement {
    sid    = "PassRoleToSSMAutomation"
    effect = "Allow"

    actions = ["iam:PassRole"]

    resources = [aws_iam_role.ssm_automation.arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ssm.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "ssm_automation_passrole" {
  name        = "${local.name_prefix}-ssm-automation-passrole"
  description = "Autorise le Lambda a passer le role d'execution des runbooks SSM Automation"
  policy      = data.aws_iam_policy_document.ssm_automation_passrole.json
}

resource "aws_iam_role_policy_attachment" "lambda_ssm_automation_passrole" {
  role       = aws_iam_role.lambda_aiops.name
  policy_arn = aws_iam_policy.ssm_automation_passrole.arn
}

# ═══════════════════════════════════════════════════════
# RÔLE DASHBOARD API — Lambda de lecture seule (historique des actions)
# ═══════════════════════════════════════════════════════

resource "aws_iam_role" "dashboard_api" {
  name               = "${local.name_prefix}-dashboard-api-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  description        = "Role IAM pour la Lambda de lecture du dashboard operateur AAAH"

  tags = {
    Name = "${local.name_prefix}-dashboard-api-role"
  }
}

data "aws_iam_policy_document" "dashboard_api_dynamodb_read" {
  statement {
    sid    = "DynamoDBActionsHistoryRead"
    effect = "Allow"

    actions = [
      "dynamodb:Query"
    ]

    resources = [
      "arn:aws:dynamodb:${var.aws_region}:${var.account_id}:table/${local.name_prefix}-actions-history"
    ]
  }
}

resource "aws_iam_policy" "dashboard_api_dynamodb_read" {
  name        = "${local.name_prefix}-dashboard-api-dynamodb-read"
  description = "Lecture seule de la table actions-history pour le dashboard operateur"
  policy      = data.aws_iam_policy_document.dashboard_api_dynamodb_read.json
}

resource "aws_iam_role_policy_attachment" "dashboard_api_dynamodb_read" {
  role       = aws_iam_role.dashboard_api.name
  policy_arn = aws_iam_policy.dashboard_api_dynamodb_read.arn
}

resource "aws_iam_role_policy_attachment" "dashboard_api_logs" {
  role       = aws_iam_role.dashboard_api.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}
