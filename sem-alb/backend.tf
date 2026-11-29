terraform {
  backend "s3" {
    bucket       = "SEU-BUCKET-DE-STATE" # o mesmo criado no Comece-aqui/
    key          = "sem-alb/terraform.tfstate" # state separado da versão com ALB
    region       = "us-east-1"
    use_lockfile = true
    profile      = "SEU_PROFILE_AWS"
  }
}
