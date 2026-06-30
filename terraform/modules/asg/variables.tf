variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "vpc_id" {
  description = "ID du VPC (depuis le module VPC)"
  type        = string
}

variable "public_subnet_ids" {
  description = "IDs des subnets publics (depuis le module VPC)"
  type        = list(string)
}

variable "launch_template_id" {
  description = "ID du Launch Template (depuis le module EC2)"
  type        = string
}

variable "launch_template_version" {
  description = "Version du Launch Template à utiliser"
  type        = string
  default     = "$Latest"
}

variable "min_size" {
  description = "Nombre minimum d'instances dans l'ASG"
  type        = number
  default     = 1
}

variable "max_size" {
  description = "Nombre maximum d'instances dans l'ASG"
  type        = number
  default     = 4
}

variable "desired_capacity" {
  description = "Nombre d'instances souhaité au démarrage"
  type        = number
  default     = 2
}
