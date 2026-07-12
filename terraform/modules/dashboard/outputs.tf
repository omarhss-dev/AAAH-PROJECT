output "dashboard_url" {
  description = "URL du dashboard opérateur (site statique S3)"
  value       = "http://${aws_s3_bucket_website_configuration.dashboard.website_endpoint}"
}

output "dashboard_api_url" {
  description = "URL de l'API de lecture de l'historique des actions"
  value       = "${aws_apigatewayv2_stage.default.invoke_url}actions"
}
