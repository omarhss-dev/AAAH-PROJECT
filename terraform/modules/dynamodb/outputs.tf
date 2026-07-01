output "table_name" {
  description = "Nom de la table DynamoDB cooldown locks"
  value       = aws_dynamodb_table.cooldown_locks.name
}

output "table_arn" {
  description = "ARN de la table DynamoDB"
  value       = aws_dynamodb_table.cooldown_locks.arn
}
