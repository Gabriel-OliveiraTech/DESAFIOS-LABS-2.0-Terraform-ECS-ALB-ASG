# BIA AWS Lab Environment

> Lançar a aplicação BIA 2026 com Terraform, rodando no Amazon ECS em dois modelos: **sem ALB** e **com ALB + domínio próprio com HTTPS**.

![Demo da aplicação](docs/images/demo.gif)

## Objetivos do Desafio

| # | Objetivo | Onde | Status |
|---|---|---|---|
| 1 | BIA no ECS **sem ALB**, acessada pelo IP público da EC2 | [`sem-alb/`](sem-alb/) | ✅ |
| 2 | BIA no ECS **com ALB**, 2 tasks em 2 AZs com Auto Scaling Group | [`com-alb/`](com-alb/) | ✅ |
| 3 | **Domínio próprio com HTTPS** (`https://gabrieloliveira-cloud.com.br`) no ALB | ACM + Route 53 + listener 443 | ✅ (configurado no console) |

| Sem ALB (IP público, HTTP) | Com ALB + domínio (HTTPS) |
|---|---|
| ![BIA sem ALB](docs/images/sem-alb-app-ip-direto-info.png) | ![BIA com ALB e HTTPS](docs/images/com-alb-app-https-dominio.png) |

## Visão Geral

O **BIA 2026** é um gerenciador de tarefas com frontend web (React/Vite) e backend Node.js/Express, empacotados em uma única imagem Docker. A infraestrutura roda na AWS (`us-east-1`), é provisionada via Terraform e usa:

- **ECS com EC2 launch type** + capacity provider ligado a um Auto Scaling Group
- **RDS PostgreSQL** Multi-AZ
- **Application Load Balancer** distribuindo entre duas zonas de disponibilidade
- **ACM + Route 53** para o domínio com HTTPS
- **Secrets Manager** para as credenciais do banco, lidas pela aplicação em runtime
- **ECR** para a imagem e **CloudWatch Logs** para os logs dos containers
- **S3** como backend remoto do state do Terraform

---

## Estrutura do Repositório

```
.
├── Comece-aqui/        # Passo 0: cria o bucket S3 do state remoto (state local)
├── com-alb/            # Cenário com ALB: ECS + ALB + ASG (infraestrutura principal)
│   └── user_data.sh    # Bootstrap da EC2 de desenvolvimento (Docker, Node, AWS CLI, uv)
├── sem-alb/            # Cenário sem ALB (depende do com-alb/ já aplicado)
├── bia/                # Código da aplicação BIA (Node.js + React, Dockerfile)
└── docs/images/        # Screenshots usados neste README
```

| Diretório | State (no bucket `SEU-BUCKET-DE-STATE`) | Recursos |
|---|---|---|
| `Comece-aqui/` | local (`Comece-aqui/terraform.tfstate`) | 2 |
| `com-alb/` | `terraform.tfstate` | 36 |
| `sem-alb/` | `sem-alb/terraform.tfstate` | 18 |

### Arquivos Terraform do `com-alb/`

| Arquivo | Conteúdo |
|---|---|
| `main.tf` | Provider AWS `~> 6.0`, região `us-east-1`, profile |
| `backend.tf` | Backend S3 com `use_lockfile = true` |
| `VPC.tf` | VPC, subnets, Internet Gateway, route table, default SG |
| `EC2.tf` | EC2 de desenvolvimento + todos os Security Groups |
| `IAM.tf` | Role e instance profile das EC2 (`bia-dev-role`) |
| `ECS_role.tf` | Execution/task role das tasks + policy de leitura do secret |
| `ECS.tf` | Cluster, service, task definition, capacity provider, ASG, launch template |
| `alb.tf` | ALB, target group, listener HTTP:80 e output `alb_dns_name` |
| `RDS_bia.tf` | Instância PostgreSQL 18.4 e subnet group |
| `ECR.tf`, `CloudWatch.tf`, `Secrets.tf` | Repositório, log group e data source do secret |
| `locals.tf`, `variables.tf`, `outputs.tf` | IDs reutilizados, tags padrão e outputs |
| `user_data.sh` | Script de bootstrap da EC2 de desenvolvimento, lido por `EC2.tf` |

---

## Diagrama de Arquitetura (com ALB + HTTPS)

```mermaid
graph TD
    User["Usuário"] -->|"https://gabrieloliveira-cloud.com.br"| R53["Route 53
    Alias para o ALB"]
    R53 --> ALB["ALB - bia-alb
    HTTPS:443 (cert ACM) + HTTP:80"]
    ACM["ACM
    certificado do domínio"] -.-> ALB
    ALB -->|Forward| TG["Target Group
    bia-tg - HTTP"]
    TG --> ECS1["ECS Task 1
    bia-container:8080
    us-east-1a"]
    TG --> ECS2["ECS Task 2
    bia-container:8080
    us-east-1b"]
    ECS1 & ECS2 --> RDS[("RDS PostgreSQL
    bia-db-tf
    Multi-AZ")]
    ECS1 & ECS2 --> SM["Secrets Manager
    DB Credentials"]
    ECS1 & ECS2 --> CW["CloudWatch Logs
    /aws/ecs/bia"]
    EC2["EC2 Dev
    BIA-Dev-terraform
    t3a.micro"] --> RDS
    ASG["Auto Scaling Group
    bia-asg - 2x t3.micro"] -->|Hosts| ECS1 & ECS2
    ECR["ECR
    bia-ecr-repo"] -->|Image pull| ECS1 & ECS2

    subgraph VPC["VPC - 172.50.16.0/27"]
        subgraph AZ_A["us-east-1a - subnet-1"]
            ECS1
            EC2
        end
        subgraph AZ_B["us-east-1b - subnet-2"]
            ECS2
        end
        ALB
        RDS
    end
```

---

## Pré-requisitos

- Terraform >= 1.10 (necessário para `use_lockfile` no backend S3)
- AWS CLI v2 configurado com um profile
- Docker, para gerar e publicar a imagem
- Permissões de administrador na conta AWS
- Para o HTTPS: um domínio com hosted zone no Route 53

### Configuração inicial (preencha com os seus dados)

Antes do primeiro `terraform init`, troque os placeholders abaixo pelos seus valores:

| Placeholder | Arquivos | O que colocar |
|---|---|---|
| `SEU_PROFILE_AWS` | `Comece-aqui/main.tf`, `com-alb/main.tf`, `com-alb/backend.tf`, `sem-alb/main.tf`, `sem-alb/backend.tf`, `sem-alb/outputs.tf` | Nome do seu profile do AWS CLI |
| `SEU-BUCKET-DE-STATE` | `Comece-aqui/S3-state.tf`, `com-alb/backend.tf`, `sem-alb/backend.tf` | Nome do bucket do state (o mesmo nos três) |
| `SEU_NOME` | `Comece-aqui/variable.tf`, `com-alb/variables.tf`, `sem-alb/variables.tf` | Valor da tag `Owner` |
| `VITE_API_URL` | `bia/Dockerfile`, passado com `--build-arg` no build | Endereço da aplicação (veja o [passo 2](#2-publicar-a-imagem-no-ecr)) |

```bash
# lista onde ainda há placeholders
grep -rn "SEU_PROFILE_AWS\|SEU-BUCKET-DE-STATE\|SEU_NOME" --include=*.tf .
```

> **Nome do bucket:** nomes de bucket S3 são globais. Escolha um nome único, por exemplo `bia-tfstate-<seu-nome>-<numero>`.

---

## Passo a Passo

### 0. Backend S3 (apenas na primeira vez)

```bash
cd Comece-aqui
terraform init && terraform apply
```

Cria o bucket `SEU-BUCKET-DE-STATE` com versionamento habilitado. O state deste passo fica **local**, nesta pasta.

### 1. Infraestrutura base com ALB (`com-alb/`)

O `com-alb/` cria a VPC e o RDS, que o cenário sem ALB também usa. Por isso ele é aplicado primeiro.

```bash
cd ../com-alb
terraform init
terraform plan
terraform apply
```

![Terraform Plan - 36 recursos](docs/images/terraform-plan-36-resources.png)

![Terraform Apply com outputs](docs/images/terraform-apply-outputs.png)

> É esperado que o banco de dados demore alguns minutos para ficar disponível. O Terraform só termina quando o RDS estiver `available`.

### 2. Publicar a imagem no ECR

Cada cenário tem o próprio repositório: `bia-ecr-repo` no `com-alb/` e `bia-sem-alb` no `sem-alb/`. Sem a imagem `:latest`, as tasks não sobem.

![Repositórios ECR dos dois cenários](docs/images/ecr-repositorios-cenarios.png)

```bash
# a partir de com-alb/ ou sem-alb/ se estiver realizando o deploy do cenário sem ALB

ECR_URL=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password --region us-east-1 --profile <SEU_PROFILE> \
  | docker login --username AWS --password-stdin "${ECR_URL%%/*}"

cd ../bia
docker build --build-arg VITE_API_URL=<ENDERECO_DA_APLICACAO> -t "$ECR_URL:latest" .
docker push "$ECR_URL:latest"

# Força o ECS a subir tasks com a nova imagem:

# Força o ECS a subir tasks no cenário com ALB
aws ecs update-service --cluster bia-ecs-cluster --service bia-service \
  --force-new-deployment --profile <SEU_PROFILE>

OU

# Força o ECS a subir tasks no cenário sem ALB
aws ecs update-service --cluster cluster-bia-SEM-ALB --service service-bia \
  --force-new-deployment --profile <SEU_PROFILE>  
```

> `VITE_API_URL` é o endereço por onde a aplicação será acessada e fica fixo no frontend durante o build. Use o domínio (`https://seu-dominio.com.br`), o DNS do ALB (`http://<alb_dns_name>`) ou, no cenário sem ALB, o IP da EC2 (`http://<IP_PUBLICO_EC2>`). Sem o `--build-arg`, a imagem usa o placeholder `http://SEU_DOMINIO_OU_IP` e o frontend não alcança a API.

> Após finalizar os passos anteriores, você pode acessar a aplicação pelo **domínio com HTTPS** (se o listener 443 foi criado no console) ou pelo **DNS do ALB** (HTTP:80).

### 3. Rodar as migrações do banco

Ao acessar a aplicação pela primeira vez, será notado que o registro de tarefas não funcionará. Isso acontece porque o banco está vazio e precisa das tabelas criadas pelas migrações do backend.

1. Acesse a EC2 de desenvolvimento `(BIA-Dev-terraform) via SSM Session Manager (sem chave SSH) na console.
2. Rode o comando abaixo para executar:

```bash
sudo su && cd ~ && git clone https://github.com/henrylle/bia && cd bia 
```
3. Alterar o compose.yaml para apontar para o banco correto (o mesmo usado pelo ECS). O endpoint do RDS está disponível no output ou console 

4. Altere a seguintes variaveis do compose.yaml, usando o editor de sua preferencia (vim, nano, etc):

```yaml
    -DB_USER: postgres
    -DB_PWD: "<SENHA_DO_BANCO>" Pode pegar na console do Secrets Manager. Se senha tiver um `$` adicione mais um `$` antes, ex: `$$`
    -DB_HOST: <ENDERECO_DO_RDS> Pode pegar na console do RDS ou no output do terraform  
    -DB_PORT: 5432
```
5. Salve e saia do editor, depois rode o comando abaixo para subir o container e executar as migrações:

```bash

docker compose up -d
docker compose exec server bash -c 'npx sequelize db:create && npx sequelize db:migrate'
```

### 4. Cenário sem ALB (`sem-alb/`)

```bash
cd ../sem-alb
terraform init && terraform apply
# publique a imagem no repositório bia-sem-alb (utilizando o passo 2 novamente) e depois:
eval "$(terraform output -raw comando_ips_cluster)"
curl http://<IP_PUBLICO_EC2>
```

Detalhes em [`sem-alb/README.md`](sem-alb/README.md).

### 5. Domínio com HTTPS (console)

> Esta etapa foi feita **manualmente no console** e **não está no Terraform**. Ao destruir o ALB, o listener 443 e o registro DNS que aponta para ele precisam ser recriados.

1. **ACM:** solicitar um certificado público para o seu domínio (aqui, `gabrieloliveira-cloud.com.br`), com validação por DNS. O registro CNAME de validação é criado na hosted zone do Route 53.
2. **ALB:** adicionar um listener **HTTPS:443** no `bia-alb` usando o certificado do ACM, com ação *forward* para o target group `bia-tg`. O SG `bia-alb` já libera a porta 443.
3. **Route 53:** criar um registro **A (Alias)** do seu domínio apontando para o `bia-alb`.
4. **Imagem:** gerar a imagem com `--build-arg VITE_API_URL=https://<seu-dominio>` e fazer um novo deploy do service.

![Certificado ACM emitido para o domínio](docs/images/acm-certificado-dominio.png)

![Resource map do bia-alb: listeners HTTPS:443 e HTTP:80, target group com 2 targets healthy](docs/images/com-alb-listeners-http-https.png)

```bash
curl -I https://<seu-dominio>/api/versao
```

---

## Cenários

### Com ALB (`com-alb/`)

Duas instâncias no ASG, uma task por AZ, com porta de host dinâmica (`hostPort = 0`) registrada no target group. O acesso é pelo ALB, por HTTP:80 ou HTTPS:443 no domínio.

![bia-service: deploy concluído com 2 tasks running e targets registrados no target group](docs/images/com-alb-service-deployment.png)

![BIA via domínio com HTTPS](docs/images/com-alb-app-https-dominio.png)

### Sem ALB (`sem-alb/`)

Uma instância no ASG e uma task com porta fixa (`hostPort = 80`). O acesso é direto pelo IP público da EC2, só por HTTP.

![Task do service-bia: role bia-ecs-task-execution-role-sem-alb, rede bridge e IP público da EC2](docs/images/sem-alb-task-networking.png)

![BIA acessada pelo IP público](docs/images/sem-alb-app-ip-publico.png)

### Comparação

| Item | Com ALB (`com-alb/`) | Sem ALB (`sem-alb/`) |
|---|---|---|
| Acesso | `https://gabrieloliveira-cloud.com.br` ou DNS do ALB | `http://<IP_PUBLICO_EC2>` |
| HTTPS | sim (ACM no listener 443) | não |
| ALB / Target Group / Listener | sim | não |
| VPC / subnets | criadas | reaproveitadas via `data` |
| SG das EC2 do cluster | `bia-ec2` (tráfego vindo do ALB) | `bia-web` (porta 80 pública) |
| Porta do host | dinâmica (`0`) | fixa (`80`) |
| Cluster | `bia-ecs-cluster` | `cluster-bia-SEM-ALB` |
| Service / Task Def | `bia-service` / `bia-task-family` | `service-bia` / `task-def-bia` |
| ASG | `bia-asg` (2x t3.micro) | `bia-asg-sem-alb` (1x t3.micro) |
| Alta disponibilidade | 2 AZs | 1 instância (o IP muda se ela for trocada) |
| RDS | `bia-db-tf` (criado aqui) | o mesmo `bia-db-tf` (lido via `data`) |
| Nomes globais (IAM, ECR, logs) | `bia-*` | sufixo `-sem-alb` |

Os dois cenários podem rodar ao mesmo tempo, como mostram os prints de [ECS](#ecs---elastic-container-service), [Auto Scaling Group](#auto-scaling-group) e [EC2](#ec2---máquina-de-desenvolvimento).

**O `sem-alb/` depende do `com-alb/` aplicado**: ele lê a VPC, as subnets, o SG `bia-web` e o RDS em `sem-alb/data.tf`. Por isso, destrua o `sem-alb/` **antes** do `com-alb/`.

---

## Componentes

### Rede (VPC)

- VPC `BIA-Dev-VPC` com CIDR `172.50.16.0/27` (32 IPs)
- 2 subnets públicas `/28`: `subnet-1` (us-east-1a, `172.50.16.0/28`) e `subnet-2` (us-east-1b, `172.50.16.16/28`)
- Internet Gateway + route table padrão com rota `0.0.0.0/0`
- Security Groups:

| SG | Entrada | Uso |
|---|---|---|
| `bia-alb` | 80 e 443 de `0.0.0.0/0` | ALB |
| `bia-ec2` | todo tráfego vindo de `bia-alb` | EC2 do cluster (com ALB) |
| `bia-web` | 80 de `0.0.0.0/0` | EC2 do cluster (sem ALB) |
| `bia-dev` | nenhuma | origem para o banco |
| `bia-db` | 5432 vindo de `bia-dev`, `bia-ec2`, `bia-web` e default SG | RDS |

---

### EC2 - Máquina de Desenvolvimento

- Instância `BIA-Dev-terraform`: `t3a.micro`, Amazon Linux 2023, volume gp3 de 20 GB
- `user_data.sh` instala Docker, Docker Compose, Git, jq, AWS CLI v2, Node.js 21 e `uv`, além de criar swap de 4 GB
- Acesso via SSM Session Manager (sem chave SSH), usando o mesmo instance profile das EC2 do cluster

![EC2 de desenvolvimento BIA-Dev-terraform junto com as instâncias dos clusters](docs/images/ec2-instancias-cenarios.png)

---

### ECS - Elastic Container Service

- Cluster `bia-ecs-cluster` com capacity provider EC2 `bia-capacity-provider`
- Serviço `bia-service`: 2 tasks desejadas, distribuídas por AZ (`spread`), deploy com 50%/100%
- Task definition `bia-task-family` (network mode `bridge`):
  - Container `bia-container` na porta 8080, porta do host dinâmica
  - 1024 CPU units, 400 MB de memória reservada
  - Imagem do ECR (`bia-ecr-repo:latest`)
  - Variáveis de ambiente: `DB_HOST`, `DB_PORT`, `DB_SECRET_NAME`, `DB_REGION`, `DEBUG_SECRET`
  - Logs no CloudWatch via driver `awslogs`

![Clusters bia-ecs-cluster (2 tasks, 2 EC2) e cluster-bia-SEM-ALB (1 task, 1 EC2) com capacity provider ASG](docs/images/ecs-clusters-cenarios.png)

---

### Auto Scaling Group

- ASG `bia-asg`: min 2, max 2 instâncias `t3.micro` nas duas subnets
- Launch template com AMI ECS-optimized (Amazon Linux 2) obtida via SSM Parameter Store e disco gp3 de 35 GB
- O `user_data` grava `ECS_CLUSTER=bia-ecs-cluster` em `/etc/ecs/ecs.config` para a instância entrar no cluster
- Capacity provider com managed scaling (target 100%) e managed draining

![bia-asg (2/2 healthy) e bia-asg-sem-alb (1/1 healthy) na capacidade desejada](docs/images/asg-cenarios.png)

---

### Application Load Balancer (ALB)

- ALB `bia-alb`: internet-facing, 2 AZs
- Listener **HTTP:80** criado pelo Terraform e listener **HTTPS:443** com certificado ACM criado no console. Os dois fazem *forward* para o target group
- Target group (`target_type = instance`) com health check em `GET /api/versao` (HTTP 200)
- 2 targets healthy, um container por instância EC2 do ASG

O resource map com os dois listeners e os 2 targets healthy está no [passo 4](#4-domínio-com-https-console).

---

### Domínio e HTTPS (ACM + Route 53)

- Hosted zone pública `gabrieloliveira-cloud.com.br` no Route 53
- Certificado público do ACM em `us-east-1`, com validação por DNS
- Registro Alias apontando o domínio para o ALB
- **Fora do Terraform**: configurado no console (veja o [passo 4](#4-domínio-com-https-console))

---

### RDS - Banco de Dados

- PostgreSQL **18.4**, instância `db.m5.large`, Multi-AZ, 10 GB
- Banco `bia_db`, usuário `postgres`
- Senha gerenciada pelo RDS no Secrets Manager (`manage_master_user_password = true`)
- `skip_final_snapshot = true`: **o destroy não gera snapshot**, e os dados são perdidos
- `publicly_accessible = true`, mas o acesso continua limitado pelo SG `bia-db`

![RDS bia-db-tf disponível (PostgreSQL, db.m5.large)](docs/images/rds-available.png)

---

### ECR - Container Registry

- Repositório `bia-ecr-repo` (com ALB) e `bia-sem-alb` (sem ALB), com tags mutáveis
- `force_delete = true`, para o destroy apagar o repositório mesmo com imagens

---

### Secrets Manager

- Secret criado automaticamente pelo RDS com as credenciais do banco
- As tasks leem as credenciais pelo AWS SDK em runtime, sem expor a senha em variáveis de ambiente
- A policy `get-secret-value-policy` libera `secretsmanager:GetSecretValue` apenas nesse secret

> Por segurança, mantenha `DEBUG_SECRET=false` fora do laboratório: com ele ativo, a aplicação imprime as credenciais do banco nos logs.

---

### CloudWatch Logs

- Log group `/aws/ecs/bia` com retenção de 7 dias (`/aws/ecs/bia-sem-alb` no cenário sem ALB)

---

### IAM

Todas as roles abaixo são roles do IAM. O que muda é quem assume cada uma:

| Role | Assumida por | Policies | Para que serve |
|---|---|---|---|
| `bia-dev-role` (via `bia-dev-instance-profile`) | `ec2.amazonaws.com` | `AmazonEC2ContainerServiceforEC2Role`, `AmazonSSMManagedInstanceCore`, `AmazonEC2ContainerRegistryPowerUser` | Agent ECS, SSM e pull do ECR nas instâncias |
| `bia-ecs-task-execution-role` | `ecs-tasks.amazonaws.com` | `AmazonECSTaskExecutionRolePolicy`, `get-secret-value-policy` | Usada como **execution role** (pull da imagem, logs) e como **task role** (app lendo o secret) |

> **Melhoria sugerida (menor privilégio):** separar a task role da execution role, deixando na task role apenas a `get-secret-value-policy`.

---

## Destruindo o Ambiente

Ordem recomendada:

```bash
# 1. Cenário sem ALB (depende do com-alb/)
cd sem-alb && terraform destroy

# 2. Infraestrutura principal
#    Se o listener HTTPS:443 foi criado no console, remova-o antes: o Terraform não o conhece
cd ../com-alb && terraform destroy

# 3. (Opcional) bucket do state, só depois que os outros states estiverem vazios
cd ../Comece-aqui && terraform destroy
```

> Ao apagar o ALB, o registro Alias do Route 53 fica apontando para um ALB inexistente. Remova ou atualize esse registro. O certificado do ACM e a hosted zone podem ser mantidos para a próxima vez.
>
> O bucket tem versionamento habilitado. Se o destroy do `Comece-aqui` falhar com `BucketNotEmpty`, apague as versões dos objetos antes.

---

## Conferindo em Qual Ambiente Você Está

Os dois cenários têm recursos com o mesmo endereço no Terraform (por exemplo, `aws_iam_role.bia_dev_role`), mas com nomes diferentes na AWS. Antes de qualquer `apply` ou `destroy`:

```bash
pwd
terraform state list | head                                # o que este diretório gerencia
terraform state show aws_iam_role.bia_dev_role | grep name  # bia-dev-role ou bia-dev-role-sem-alb?
grep -E '"bucket"|"key"' .terraform/terraform.tfstate       # qual state remoto está em uso
```

No `plan`, confira os nomes: se aparecer `-sem-alb` e você queria mexer no `com-alb/`, cancele.

---

## Evolução do Deploy

| Etapa | Screenshot |
|---|---|
| 1. ECS sem ALB, pelo IP público da EC2 (HTTP) | ![](docs/images/sem-alb-app-ip-publico.png) |
| 2. ECS sem ALB, ambiente "IP Direto" na BIA 4.3.0 | ![](docs/images/sem-alb-app-ip-direto-info.png) |
| 3. ECS com ALB + domínio com HTTPS (estado final) | ![](docs/images/com-alb-app-https-dominio.png) |

---

## Outputs

### `com-alb/`

| Output | Descrição |
|---|---|
| `alb_dns_name` | DNS público do ALB |
| `ec2_instance_id` | ID da instância EC2 de desenvolvimento |
| `ec2_instance_public_ip` | IP público da EC2 de desenvolvimento |
| `db_endpoint` | Endpoint do RDS |
| `ecr_repository_url` | URL do repositório ECR |
| `db_credentials_secret_name` | Nome do secret no Secrets Manager |

### `sem-alb/`

| Output | Descrição |
|---|---|
| `db_endpoint` | Endpoint do RDS compartilhado |
| `ecr_repository_url` | URL do repositório `bia-sem-alb` |
| `db_credentials_secret_name` | Nome do secret no Secrets Manager |
| `comando_ips_cluster` | Comando AWS CLI que lista os IPs públicos das EC2 do cluster |

---

## Custos

Este é um ambiente de laboratório. **Destrua tudo ao terminar.** O item mais caro é o RDS `db.m5.large` Multi-AZ, cobrado por hora mesmo sem uso. Além dele, há cobrança de ALB, instâncias EC2, IPs públicos IPv4 e hosted zone do Route 53. O certificado público do ACM não tem custo.

---

## Tags Padrão

Todos os recursos recebem as tags da variável `default`, em `com-alb/variables.tf` e `sem-alb/variables.tf`:

```hcl
Environment = "dev"
ManagedBy   = "terraform"
Owner       = "SEU_NOME"
```

---

## Créditos

Este laboratório foi desenvolvido a partir do desafio proposto por **Henrylle Maia**, criador da aplicação **BIA** usada aqui.

- Repositório original da aplicação: [github.com/henrylle/bia](https://github.com/henrylle/bia)
- O código em `bia/` é uma cópia desse repositório, com um ajuste no `Dockerfile` (`VITE_API_URL` passado como `--build-arg`).

Obrigado ao Henrylle pelo conteúdo e pela proposta do lab.

---

# Contato

Se quiser me contatar, meu Linkedin é:

Linkedin: [https://www.linkedin.com/in/gabrieloliveira-cloud](https://www.linkedin.com/in/gabrieloliveira-cloud)