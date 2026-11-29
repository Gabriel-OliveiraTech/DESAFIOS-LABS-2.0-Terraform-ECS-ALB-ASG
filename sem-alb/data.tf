# Recursos que já existem na versão com ALB (diretório com-alb/).
# A versão sem ALB roda na mesma VPC e reaproveita o banco bia-db-tf.

data "aws_vpc" "bia" {
  tags = {
    Name = "BIA-Dev-VPC"
  }
}

data "aws_subnet" "sub_1" {
  vpc_id            = data.aws_vpc.bia.id
  availability_zone = "us-east-1a"
  tags = {
    Name = "subnet-1"
  }
}

data "aws_subnet" "sub_2" {
  vpc_id            = data.aws_vpc.bia.id
  availability_zone = "us-east-1b"
  tags = {
    Name = "subnet-2"
  }
}

# bia-web: porta 80 pública e já liberado como origem no bia-db
data "aws_security_group" "bia_web" {
  vpc_id = data.aws_vpc.bia.id
  name   = "bia-web"
}

data "aws_db_instance" "bia" {
  db_instance_identifier = "bia-db-tf"
}
