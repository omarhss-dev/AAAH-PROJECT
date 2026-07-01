output "function_name" {
  description = "Nom de la fonction Lambda"
  value       = aws_lambda_function.agent.function_name
}

output "function_arn" {
  description = "ARN de la fonction Lambda"
  value       = aws_lambda_function.agent.arn
}

output "log_group_name" {
  description = "Nom du log group CloudWatch de la Lambda"
  value       = aws_cloudwatch_log_group.lambda.name
}