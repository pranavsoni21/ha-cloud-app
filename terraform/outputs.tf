output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer"
  value       = module.alb.alb_dns_name
}

output "vpc_id" {
  description = "ID of the created VPC"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "IDs of the public subnets"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "IDs of the private subnets"
  value       = module.vpc.private_subnet_ids
}

output "asg_name" {
  description = "Name of the Auto Scaling Group"
  value       = module.compute.asg_name
}

output "db_endpoint" {
  description = "RDS endpoint (connects to primary or promoted standby automatically)"
  value       = module.database.db_endpoint
  sensitive   = true
}

output "db_secret_name" {
  description = "AWS Secrets Manager secret name for DB credentials"
  value       = module.database.secret_name
}
