variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "instance_type" {
  description = "Type d'instance EC2"
  type        = string
  default     = "t3.medium"
}

variable "key_name" {
  description = "Nom de la Key Pair SSH (optionnel — SSM est préféré, laisser vide)"
  type        = string
  default     = ""
}

variable "ec2_security_group_id" {
  description = "ID du Security Group EC2 (depuis le module VPC)"
  type        = string
}

variable "ec2_instance_profile_name" {
  description = "Nom de l'Instance Profile IAM (depuis le module IAM)"
  type        = string
}
