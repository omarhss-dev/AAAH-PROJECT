output "table_name" {
  description = "Nom de la table DynamoDB cooldown locks"
  value       = aws_dynamodb_table.cooldown_locks.name
}

output "table_arn" {
  description = "ARN de la table DynamoDB"
  value       = aws_dynamodb_table.cooldown_locks.arn
}

output "actions_history_table_name" {
  description = "Nom de la table DynamoDB d'historique des actions"
  value       = aws_dynamodb_table.actions_history.name
}

output "actions_history_table_arn" {
  description = "ARN de la table DynamoDB d'historique des actions"
  value       = aws_dynamodb_table.actions_history.arn
}
