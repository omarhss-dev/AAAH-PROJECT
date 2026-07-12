# ═══════════════════════════════════════════════════════
# MODULE DYNAMODB — Cooldown Lock (Anti-Flapping)
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

resource "aws_dynamodb_table" "cooldown_locks" {
  name         = "${local.name_prefix}-cooldown-locks"
  billing_mode = "PAY_PER_REQUEST" # Pas de coût fixe pour un PoC

  # Clé de partition : identifiant unique du lock
  # Format : "{alarm_name}:{resource_id}"
  # Exemple : "aaah-cpu-high:aaah-poc-asg"
  hash_key = "lock_id"

  # Clé de tri : timestamp de création (pour debug/historique)
  range_key = "created_at"

  attribute {
    name = "lock_id"
    type = "S"
  }

  attribute {
    name = "created_at"
    type = "N"
  }

  # TTL automatique — les entrées expirent après X secondes
  # AWS les supprime automatiquement, pas besoin de cleanup
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  tags = {
    Name    = "${local.name_prefix}-cooldown-locks"
    Project = var.project_name
  }
}

# ═══════════════════════════════════════════════════════
# TABLE — Historique des actions (pour le dashboard opérateur)
# Partition key fixe : au volume d'un PoC, ça donne une requête
# "N dernières actions" bon marché (Query + ScanIndexForward=false)
# sans avoir besoin d'un GSI.
# ═══════════════════════════════════════════════════════
resource "aws_dynamodb_table" "actions_history" {
  name         = "${local.name_prefix}-actions-history"
  billing_mode = "PAY_PER_REQUEST"

  hash_key  = "pk" # toujours "ACTION"
  range_key = "sk" # "{iso_timestamp}#{uuid8}" — trie chronologiquement

  attribute {
    name = "pk"
    type = "S"
  }

  attribute {
    name = "sk"
    type = "S"
  }

  # TTL — purge automatique après 30 jours
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  tags = {
    Name    = "${local.name_prefix}-actions-history"
    Project = var.project_name
  }
}

# CloudWatch Alarm pour surveiller les throttles (optionnel mais recommandé)
resource "aws_cloudwatch_metric_alarm" "dynamodb_throttles" {
  alarm_name          = "${local.name_prefix}-dynamodb-throttles"
  alarm_description   = "DynamoDB throttles detected on cooldown table"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  metric_name         = "ConsumedReadCapacityUnits"
  namespace           = "AWS/DynamoDB"
  period              = 300
  statistic           = "Sum"
  dimensions = {
    TableName = aws_dynamodb_table.cooldown_locks.name
  }
  alarm_actions = [var.sns_topic_arn]

  tags = {
    Name    = "${local.name_prefix}-dynamodb-throttles"
    Project = var.project_name
  }
}
