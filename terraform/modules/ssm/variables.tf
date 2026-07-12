variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "automation_role_arn" {
  description = "ARN du rôle IAM assumé par SSM pour exécuter les runbooks Automation"
  type        = string
}

variable "initial_lt_version" {
  description = "Version initiale du Launch Template — valeur de départ du paramètre last_good_lt_version"
  type        = string
}
