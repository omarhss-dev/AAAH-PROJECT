output "lambda_role_arn" {
  description = "ARN du rôle IAM pour Lambda (Agent IA)"
  value       = aws_iam_role.lambda_aiops.arn
}

output "lambda_role_name" {
  description = "Nom du rôle IAM pour Lambda"
  value       = aws_iam_role.lambda_aiops.name
}

output "ec2_role_arn" {
  description = "ARN du rôle IAM pour EC2"
  value       = aws_iam_role.ec2_ssm.arn
}

output "ec2_role_name" {
  description = "Nom du rôle IAM pour EC2"
  value       = aws_iam_role.ec2_ssm.name
}

output "ec2_instance_profile_name" {
  description = "Nom du Instance Profile EC2"
  value       = aws_iam_instance_profile.ec2_ssm.name
}

output "ec2_instance_profile_arn" {
  description = "ARN du Instance Profile EC2"
  value       = aws_iam_instance_profile.ec2_ssm.arn
}

output "ssm_automation_role_arn" {
  description = "ARN du rôle assumé par SSM pour exécuter les runbooks Automation"
  value       = aws_iam_role.ssm_automation.arn
}

output "dashboard_api_role_arn" {
  description = "ARN du rôle IAM pour la Lambda dashboard_api"
  value       = aws_iam_role.dashboard_api.arn
}
