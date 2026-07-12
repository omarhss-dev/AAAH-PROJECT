output "restart_service_document_name" {
  description = "Nom du runbook SSM Automation — restart du service (cas Service Down)"
  value       = aws_ssm_document.restart_service.name
}

output "cpu_diagnostic_document_name" {
  description = "Nom du runbook SSM Automation — diagnostic CPU (cas CPU High)"
  value       = aws_ssm_document.cpu_diagnostic.name
}

output "error_diagnostic_document_name" {
  description = "Nom du runbook SSM Automation — diagnostic + mitigation erreurs (cas High Error Rate)"
  value       = aws_ssm_document.error_diagnostic.name
}
