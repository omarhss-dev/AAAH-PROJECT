output "vpc_id" {
  description = "ID du VPC créé"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "IDs des subnets publics"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "IDs des subnets privés"
  value       = module.vpc.private_subnet_ids
}

output "lambda_role_arn" {
  description = "ARN du rôle IAM pour Lambda (Agent IA)"
  value       = module.iam.lambda_role_arn
}

output "lambda_role_name" {
  description = "Nom du rôle IAM pour Lambda"
  value       = module.iam.lambda_role_name
}

output "ec2_instance_profile_name" {
  description = "Nom du Instance Profile pour EC2 (SSM)"
  value       = module.iam.ec2_instance_profile_name
}

output "alb_dns_name" {
  description = "DNS name de l'ALB — pour tester l'app dans le navigateur"
  value       = module.asg.alb_dns_name
}

output "asg_name" {
  description = "Nom de l'Auto Scaling Group"
  value       = module.asg.asg_name
}

output "target_group_arn_suffix" {
  description = "Suffixe ARN du Target Group (requis pour les alarmes CloudWatch ALB)"
  value       = module.asg.target_group_arn_suffix
}

output "alb_arn_suffix" {
  description = "Suffixe ARN de l'ALB (requis pour les alarmes CloudWatch ALB)"
  value       = module.asg.alb_arn_suffix
}

# SNS
output "sns_topic_arn" {
  description = "ARN du topic SNS d'alertes"
  value       = module.sns.topic_arn
}

# CloudWatch Alarms
output "alarm_cpu_high_arn" {
  description = "ARN alarme CPU High"
  value       = module.cloudwatch.alarm_cpu_high_arn
}

output "alarm_service_down_arn" {
  description = "ARN alarme Service Down"
  value       = module.cloudwatch.alarm_service_down_arn
}

output "alarm_high_error_rate_arn" {
  description = "ARN alarme High Error Rate"
  value       = module.cloudwatch.alarm_high_error_rate_arn
}

output "dynamodb_cooldown_table_name" {
  description = "Nom de la table DynamoDB pour les cooldown locks"
  value       = module.dynamodb.table_name
}

# SSM Runbooks — invocables par l'agent IA ou manuellement par un SRE :
# aws ssm start-automation-execution --document-name <nom> --parameters InstanceIds=<id>
output "ssm_restart_service_runbook" {
  description = "Nom du runbook SSM Automation — restart service (cas Service Down)"
  value       = module.ssm.restart_service_document_name
}

output "ssm_cpu_diagnostic_runbook" {
  description = "Nom du runbook SSM Automation — diagnostic CPU (cas CPU High)"
  value       = module.ssm.cpu_diagnostic_document_name
}

output "ssm_error_diagnostic_runbook" {
  description = "Nom du runbook SSM Automation — diagnostic + mitigation erreurs (cas High Error Rate)"
  value       = module.ssm.error_diagnostic_document_name
}

output "ssm_last_good_lt_version_parameter" {
  description = "Nom du paramètre SSM à mettre à jour après validation d'un déploiement sain (référence de rollback)"
  value       = module.ssm.last_good_lt_version_parameter_name
}

# Dashboard opérateur — voir README pour l'avertissement PoC/no-auth
output "dashboard_url" {
  description = "URL du dashboard opérateur (actions, diagnostics, remédiations)"
  value       = module.dashboard.dashboard_url
}





