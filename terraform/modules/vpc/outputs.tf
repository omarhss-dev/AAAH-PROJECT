output "vpc_id" {
  description = "ID du VPC"
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "IDs des subnets publics"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "IDs des subnets privés"
  value       = aws_subnet.private[*].id
}

output "ec2_security_group_id" {
  description = "ID du Security Group EC2"
  value       = aws_security_group.ec2.id
}

output "rds_security_group_id" {
  description = "ID du Security Group RDS"
  value       = aws_security_group.rds.id
}

output "lambda_security_group_id" {
  description = "ID du Security Group Lambda"
  value       = aws_security_group.lambda.id
}
