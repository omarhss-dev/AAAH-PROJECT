output "topic_arn" {
  description = "ARN du topic SNS d'alertes"
  value       = aws_sns_topic.alerts.arn
}

output "topic_name" {
  description = "Nom du topic SNS"
  value       = aws_sns_topic.alerts.name
}
