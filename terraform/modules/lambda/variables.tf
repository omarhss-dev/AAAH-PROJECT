variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "agent_source_dir" {
  description = "Chemin vers le dossier source de l'agent Python (relatif au module)"
  type        = string
  default     = "../../../agent"
}

variable "lambda_role_arn" {
  description = "ARN du role IAM pour la Lambda (depuis le module IAM)"
  type        = string
}

variable "sns_topic_arn" {
  description = "ARN du topic SNS (depuis le module SNS)"
  type        = string
}

variable "asg_name" {
  description = "Nom de l'ASG (depuis le module ASG)"
  type        = string
}

variable "alb_arn_suffix" {
  description = "Suffixe ARN de l'ALB (depuis le module ASG)"
  type        = string
}

variable "tg_arn_suffix" {
  description = "Suffixe ARN du Target Group (depuis le module ASG)"
  type        = string
}

variable "dynamodb_table_name" {
  description = "Nom de la table DynamoDB cooldown (depuis le module DynamoDB)"
  type        = string
}

variable "bedrock_model_id" {
  description = "ID du modele Bedrock a utiliser"
  type        = string
  default     = "anthropic.claude-3-sonnet-20240229-v1:0"
}

variable "ssm_restart_document" {
  description = "Nom du runbook SSM Automation — restart service (depuis le module SSM)"
  type        = string
}

variable "ssm_cpu_diagnostic_document" {
  description = "Nom du runbook SSM Automation — diagnostic CPU (depuis le module SSM)"
  type        = string
}

variable "ssm_error_diagnostic_document" {
  description = "Nom du runbook SSM Automation — diagnostic + mitigation erreurs (depuis le module SSM)"
  type        = string
}

variable "ssm_last_good_lt_version_param" {
  description = "Nom du paramètre SSM référençant la version de Launch Template connue saine (depuis le module SSM)"
  type        = string
}