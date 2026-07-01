variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "sns_topic_arn" {
  description = "ARN du topic SNS pour les alertes (optionnel)"
  type        = string
  default     = ""
}
