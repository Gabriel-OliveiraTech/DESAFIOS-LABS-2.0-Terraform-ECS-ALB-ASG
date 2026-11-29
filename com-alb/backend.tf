terraform {
  backend "s3" {
    bucket       = "SEU-BUCKET-DE-STATE" # o mesmo criado no Comece-aqui/
    key          = "terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
    profile      = "SEU_PROFILE_AWS"
  }
}