output "asg_name" {
  description = "Nom de l'Auto Scaling Group"
  value       = aws_autoscaling_group.app.name
}

output "asg_arn" {
  description = "ARN de l'Auto Scaling Group"
  value       = aws_autoscaling_group.app.arn
}

output "alb_dns_name" {
  description = "DNS name de l'ALB — pour tester l'app dans le navigateur"
  value       = aws_lb.app.dns_name
}

output "target_group_arn" {
  description = "ARN du Target Group — utilisé par les alarmes CloudWatch"
  value       = aws_lb_target_group.app.arn
}

output "alb_arn_suffix" {
  description = "Suffixe ARN de l'ALB — requis pour les métriques CloudWatch ALB"
  value       = aws_lb.app.arn_suffix
}

output "target_group_arn_suffix" {
  description = "Suffixe ARN du Target Group — requis pour les métriques CloudWatch"
  value       = aws_lb_target_group.app.arn_suffix
}
