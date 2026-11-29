# BIA - ECS sem ALB (Cenário 1)

Versão do Terraform sem Application Load Balancer. A aplicação é acessada
direto pelo IP público da EC2 do cluster, na porta 80.

> Este diretório **depende** da infraestrutura do diretório [`com-alb/`](../com-alb/) (versão com ALB)
> já aplicada. Veja o [README principal](../README.md).

## Arquitetura

```mermaid
graph TD
    Internet -->|HTTP:80| EC2["EC2 do ASG
    bia-asg-sem-alb - 1x t3.micro
    SG bia-web"]
    EC2 -->|hostPort 80 -> 8080| Task["ECS Task
    container bia
    cluster-bia-SEM-ALB"]
    Task --> RDS[("RDS PostgreSQL
    bia-db-tf
    criado no com-alb/")]
    Task --> SM["Secrets Manager
    secret do RDS"]
    Task --> CW["CloudWatch Logs
    /aws/ecs/bia-sem-alb"]
    ECR["ECR
    bia-sem-alb"] -->|Image pull| Task

    subgraph VPC["BIA-Dev-VPC - 172.50.16.0/27 (criada no com-alb/)"]
        EC2
        Task
        RDS
    end
```

## O que este diretório cria

18 recursos, com state em `sem-alb/terraform.tfstate` no bucket `SEU-BUCKET-DE-STATE`:

| Tipo | Nome na AWS |
|---|---|
| ECS Cluster | `cluster-bia-SEM-ALB` |
| ECS Service | `service-bia` (1 task, deploy 0%/100%) |
| Task Definition | `task-def-bia` (container `bia`, `hostPort = 80`) |
| Capacity Provider | `bia-capacity-provider-sem-alb` |
| Auto Scaling Group | `bia-asg-sem-alb` (min/max/desired = 1, `t3.micro`) |
| Launch Template | `bia-lt-sem-alb-*` (AMI ECS-optimized Amazon Linux 2, gp3 35 GB) |
| ECR | `bia-sem-alb` (`force_delete = true`) |
| CloudWatch Log Group | `/aws/ecs/bia-sem-alb` (7 dias) |
| IAM Role (EC2) | `bia-dev-role-sem-alb` + instance profile `bia-dev-instance-profile-sem-alb` |
| IAM Role (tasks) | `bia-ecs-task-execution-role-sem-alb` |
| IAM Policy | `get-secret-value-policy-sem-alb` |

## O que é reaproveitado do `com-alb/` (`data.tf`)

| Recurso | Como é lido |
|---|---|
| VPC `BIA-Dev-VPC` | pela tag `Name` |
| Subnets `subnet-1` (us-east-1a) e `subnet-2` (us-east-1b) | pela tag `Name` e AZ |
| Security Group `bia-web` | pelo nome (porta 80 pública, já liberado no SG `bia-db`) |
| RDS `bia-db-tf` e seu secret | pelo identificador da instância |

## Diferenças para a versão com ALB

| Item | Com ALB (`com-alb/`) | Sem ALB (este diretório) |
|---|---|---|
| ALB / Target Group / Listener | sim | **não** |
| VPC / subnets | criadas | **reaproveitadas** |
| SG das EC2 do cluster | `bia-ec2` (tráfego vindo de `bia-alb`) | `bia-web` (porta 80 pública) |
| Porta do host | dinâmica (`hostPort = 0`) | fixa (`hostPort = 80`) |
| Instâncias no ASG | 2 | 1 |
| Tasks | 2 (uma por AZ) | 1 |
| Deploy | 50% / 100% | 0% / 100% (queda curta a cada deploy) |
| Cluster / Service / Task Def | `bia-ecs-cluster` / `bia-service` / `bia-task-family` | `cluster-bia-SEM-ALB` / `service-bia` / `task-def-bia` |
| RDS | `bia-db-tf` (criado) | o mesmo `bia-db-tf` (lido via `data`) |
| EC2 de desenvolvimento | criada | não cria (usa a do `com-alb/`) |
| Nomes globais (IAM, ECR, logs, ASG) | `bia-*` | sufixo `-sem-alb` |
| State | `terraform.tfstate` | `sem-alb/terraform.tfstate` |

> **Por que só 1 task por instância?** Com `hostPort = 80` fixo, duas tasks não
> conseguem usar a mesma porta na mesma EC2. Por isso o deploy usa 0%/100%: o
> ECS para a task antiga antes de subir a nova.

## Como usar

### 1. Aplicar

Com o `com-alb/` já aplicado:

```bash
cd sem-alb
# preencha SEU_PROFILE_AWS, SEU-BUCKET-DE-STATE e SEU_NOME (veja o README principal)
terraform init
terraform plan
terraform apply
```

### 2. Publicar a imagem no ECR

A task usa `bia-sem-alb:latest`. Até a imagem existir, ela falha ao iniciar.

```bash
ECR_URL=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password --region us-east-1 --profile <SEU_PROFILE> \
  | docker login --username AWS --password-stdin "${ECR_URL%%/*}"

cd ../bia
docker build --build-arg VITE_API_URL=http://<IP_PUBLICO_EC2> -t "$ECR_URL:latest" .
docker push "$ECR_URL:latest"
cd ../sem-alb

aws ecs update-service --cluster cluster-bia-SEM-ALB --service service-bia \
  --force-new-deployment --profile <SEU_PROFILE>
```

> `VITE_API_URL` fica fixo no frontend durante o build. Para acessar pelo IP da
> EC2, passe `--build-arg VITE_API_URL=http://<IP_PUBLICO_EC2>`.

### 3. Testar

```bash
# Lista os IPs públicos das EC2 do cluster
eval "$(terraform output -raw comando_ips_cluster)"

curl http://<IP_PUBLICO_EC2>/api/versao
```

> O IP público muda sempre que o ASG troca a instância.

## Outputs

| Output | Descrição |
|---|---|
| `db_endpoint` | Endpoint do RDS compartilhado `bia-db-tf` |
| `ecr_repository_url` | URL do repositório `bia-sem-alb` |
| `db_credentials_secret_name` | Nome do secret do RDS no Secrets Manager |
| `comando_ips_cluster` | Comando AWS CLI que lista os IPs públicos das EC2 do cluster |

## Destruindo

Destrua este diretório **antes** do `com-alb/`. Ele depende da VPC, das subnets, do
SG `bia-web` e do RDS criados lá.

```bash
cd sem-alb
terraform destroy
```

### Ordem de destruição e o "Agent disconnected"

O `aws_launch_template.bia_lt` tem `depends_on` nas policies da
`bia-dev-role-sem-alb`, e o `aws_ecs_service` tem `depends_on` nas policies da
execution role. Isso garante que as permissões só sejam removidas **depois**
das instâncias:

```
service → capacity provider → ASG (instâncias) → launch template → policies da role
```

Sem esse `depends_on`, o Terraform remove as policies no começo do destroy. O
agent ECS perde a permissão e aparece como **Agent disconnected**. O service fica
preso em `DRAINING` e o destroy não termina.

**Se um destroy já travou nesse estado**, recrie as policies **neste diretório** e
rode o destroy de novo:

```bash
terraform apply -target=aws_iam_role_policy_attachment.ecs_ec2_role \
                -target=aws_iam_role_policy_attachment.ssm \
                -target=aws_iam_role_policy_attachment.ecr_read_only
# aguarde o agent reconectar (alguns minutos); se não reconectar, reinicie a instância
terraform destroy
```

## Conferindo em qual ambiente você está

Este diretório e o `com-alb/` usam os **mesmos endereços** no Terraform (por exemplo,
`aws_iam_role.bia_dev_role`), mas com **nomes diferentes** na AWS. Um `apply`
rodado na pasta errada mexe no ambiente errado. Antes de `apply` ou `destroy`:

```bash
pwd
terraform state show aws_iam_role.bia_dev_role | grep name  # aqui deve ser bia-dev-role-sem-alb
grep -E '"bucket"|"key"' .terraform/terraform.tfstate       # aqui deve ser sem-alb/terraform.tfstate
```

No `plan`, confira se os nomes têm o sufixo `-sem-alb`.
