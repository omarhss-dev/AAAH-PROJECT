output "alarm_cpu_high_arn" {
  description = "ARN de l'alarme CPU High"
  value       = aws_cloudwatch_metric_alarm.cpu_high.arn
}

output "alarm_service_down_arn" {
  description = "ARN de l'alarme Service Down"
  value       = aws_cloudwatch_metric_alarm.service_down.arn
}

output "alarm_high_error_rate_arn" {
  description = "ARN de l'alarme High Error Rate"
  value       = aws_cloudwatch_metric_alarm.high_error_rate.arn
}
