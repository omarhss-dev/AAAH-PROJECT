variable "aws_region" {
  description = "AWS region pour le déploiement"
  type        = string
  default     = "eu-west-1"
}

variable "project_name" {
  description = "Nom du projet (utilisé pour le nommage des ressources)"
  type        = string
  default     = "aaah"
}

variable "environment" {
  description = "Environnement de déploiement"
  type        = string
  default     = "poc"

  validation {
    condition     = contains(["poc", "dev", "staging", "prod"], var.environment)
    error_message = "L'environnement doit être poc, dev, staging ou prod."
  }
}

variable "vpc_cidr" {
  description = "CIDR block du VPC principal"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "Liste des AZ à utiliser"
  type        = list(string)
  default     = ["eu-west-1a", "eu-west-1b"]
}

variable "public_subnets" {
  description = "CIDR des subnets publics (EC2, ALB)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnets" {
  description = "CIDR des subnets privés (RDS)"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

# ─────────────────────────────────────────
# EC2 / ASG
# ─────────────────────────────────────────
variable "ec2_instance_type" {
  description = "Type d'instance EC2 pour l'ASG"
  type        = string
  default     = "t3.medium"
}

variable "asg_min_size" {
  description = "Taille minimum de l'ASG"
  type        = number
  default     = 1
}

variable "asg_max_size" {
  description = "Taille maximum de l'ASG"
  type        = number
  default     = 4
}

variable "asg_desired_capacity" {
  description = "Capacité désirée initiale de l'ASG"
  type        = number
  default     = 2
}

variable "alert_email" {
  description = "Adresse email pour les alertes SNS (confirmation requise)"
  type        = string
}
