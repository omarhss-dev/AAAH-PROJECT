variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "account_id" {
  description = "AWS Account ID — utilisé pour garantir l'unicité du nom du bucket S3"
  type        = string
}

variable "dashboard_api_source_dir" {
  description = "Chemin vers le dossier source de la Lambda dashboard_api (relatif au module)"
  type        = string
  default     = "../../../agent/dashboard_api"
}

variable "dashboard_html_template" {
  description = "Chemin vers le template HTML du dashboard (relatif au module)"
  type        = string
  default     = "../../../agent/dashboard_api/dashboard.html.tpl"
}

variable "dashboard_api_role_arn" {
  description = "ARN du rôle IAM pour la Lambda dashboard_api (depuis le module IAM)"
  type        = string
}

variable "actions_history_table_name" {
  description = "Nom de la table DynamoDB d'historique des actions (depuis le module DynamoDB)"
  type        = string
}
