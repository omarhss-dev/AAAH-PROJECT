output "launch_template_id" {
  description = "ID du Launch Template"
  value       = aws_launch_template.app.id
}

output "launch_template_latest_version" {
  description = "Dernière version du Launch Template"
  value       = aws_launch_template.app.latest_version
}

output "ami_id" {
  description = "ID de l'AMI utilisée"
  value       = data.aws_ami.amazon_linux_2023.id
}
