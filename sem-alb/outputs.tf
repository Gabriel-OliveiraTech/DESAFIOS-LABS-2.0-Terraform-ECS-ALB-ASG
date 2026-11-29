output "db_endpoint" {
  description = "Endpoint da instância RDS (banco da versão com ALB)"
  value       = data.aws_db_instance.bia.endpoint
}

output "ecr_repository_url" {
  description = "URL do repositório ECR"
  value       = aws_ecr_repository.bia_ecr_repo.repository_url
}

output "db_credentials_secret_name" {
  description = "Nome do segredo do AWS Secrets Manager para a senha do banco de dados"
  value       = data.aws_secretsmanager_secret.bia_db_credentials.name
}

# Sem ALB, a aplicação é acessada pelo IP público de cada EC2 do cluster (porta 80)
output "comando_ips_cluster" {
  description = "Comando para listar os IPs públicos das EC2 do cluster-bia"
  value       = "aws ec2 describe-instances --filters Name=tag:aws:autoscaling:groupName,Values=${aws_autoscaling_group.bia_asg.name} Name=instance-state-name,Values=running --query 'Reservations[].Instances[].PublicIpAddress' --output text --profile SEU_PROFILE_AWS"
}
