
variable "project_name" {
  description = "Nom du projet (prefix des ressources)"
  type        = string
}



variable "alert_email" {
  description = "Adresse email pour recevoir les alertes SNS"
  type        = string
}
