variable "project_name" {
  description = "Nom du projet (prefix des ressources)"
  type        = string
}

variable "sns_topic_arn" {
  description = "ARN du topic SNS pour les notifications d'alarme"
  type        = string
}

variable "asg_name" {
  description = "Nom de l'Auto Scaling Group (pour la dimension CPUUtilization)"
  type        = string
}

variable "alb_arn_suffix" {
  description = "Suffix ARN de l'ALB "
  type        = string
}

variable "target_group_arn_suffix" {
  description = "Suffix ARN du Target Group (format: targetgroup/nom/id)"
  type        = string
}
