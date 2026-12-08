# Esteira Lab, artigos 3 e 5: Zabbix proxy passivo numa EC2, falando com o server de casa,
# e (artigo 5) instâncias Linux que se registram sozinhas pelo proxy.
#
# O server (em casa, atrás do NAT) conecta no proxy pela porta 10051. Em casa nada
# é aberto. O security group do proxy aceita 22 e 10051 só do IP público de casa e,
# com agentes (artigo 5), a 10051 da faixa da VPC padrão.
#
# Os agentes (var.agentes_linux, vazia por padrão: o artigo 3 fica igual) não têm porta
# aberta para a internet. O SSH chega só a partir do proxy (ssh -J), e a saída é pelo
# IPv4 público da própria instância (para o apt e o repositório do Zabbix).
#
# Credenciais: só no processo do tofu (veja labs/03-zabbix-proxy-aws/ps/aws-lab.ps1).
# Nunca neste arquivo nem em *.tfvars versionado. Só em conta pessoal.
#
# Estado fora do repositório (guarda o IP de casa e os da EC2):
#   tofu init -backend-config="path=<pasta de saídas>/estado/terraform.tfstate"
# (a pasta saidas/ na raiz do repositório serve: o Git a ignora; veja o README do lab 03)
#
# Todo recurso criado leva a tag Projeto=esteiralab, que a política IAM mínima
# (labs/03-zabbix-proxy-aws/iam/politica-minima.json) exige na criação e na remoção.

terraform {
  required_version = ">= 1.8"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "local" {}
}

provider "aws" {
  region = var.regiao
  default_tags {
    tags = local.tags
  }
}

locals {
  tags = {
    Projeto = "esteiralab"
    Artigo  = var.artigo
  }
  ip_casa     = split("/", var.meu_ip_cidr)[0]
  com_agentes = length(var.agentes_linux) > 0
  # Trava de custo: a instância se apaga sozinha (shutdown + terminate) depois de N minutos.
  trava_min = var.trava_horas * 60
}

# --- Rede: VPC padrão ----------------------------------------------------------
data "aws_vpc" "padrao" {
  default = true
}

# Regras dentro do próprio security group (e não em aws_vpc_security_group_*_rule):
# assim as regras não recebem tag, e a política não precisa liberar CreateTags
# para AuthorizeSecurityGroupIngress.
resource "aws_security_group" "proxy" {
  name        = "esteiralab-proxy"
  description = "Esteira Lab: Zabbix proxy passivo, so a partir do IP de casa"
  vpc_id      = data.aws_vpc.padrao.id

  ingress {
    description = "SSH de casa"
    cidr_blocks = [var.meu_ip_cidr]
    protocol    = "tcp"
    from_port   = 22
    to_port     = 22
  }

  ingress {
    description = "Zabbix server de casa para o proxy passivo"
    cidr_blocks = [var.meu_ip_cidr]
    protocol    = "tcp"
    from_port   = 10051
    to_port     = 10051
  }

  # Artigo 5: agentes ativos da VPC falando com o IP privado do proxy. A origem é a faixa
  # da VPC, e não o security group dos agentes: o grupo dos agentes já aponta para este
  # (SSH pela ponte), e a referência nos dois sentidos criaria um ciclo. Numa empresa,
  # a origem seria o security group dos agentes, com regras separadas.
  dynamic "ingress" {
    for_each = local.com_agentes ? [1] : []
    content {
      description = "Agentes ativos da VPC para o proxy"
      cidr_blocks = [data.aws_vpc.padrao.cidr_block]
      protocol    = "tcp"
      from_port   = 10051
      to_port     = 10051
    }
  }

  egress {
    description = "Saida para o apt e o repositorio do Zabbix"
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
  }
}

# Artigo 5: agentes sem nenhuma entrada da internet. A 22 vem só do proxy (ponte do SSH).
resource "aws_security_group" "agente" {
  count       = local.com_agentes ? 1 : 0
  name        = "esteiralab-agente"
  description = "Esteira Lab: agentes Zabbix ativos, sem entrada da internet"
  vpc_id      = data.aws_vpc.padrao.id

  ingress {
    description     = "SSH so a partir do proxy (ssh -J)"
    security_groups = [aws_security_group.proxy.id]
    protocol        = "tcp"
    from_port       = 22
    to_port         = 22
  }

  egress {
    description = "Saida para o apt, o repositorio do Zabbix e o proxy"
    cidr_blocks = ["0.0.0.0/0"]
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
  }
}

# --- Instâncias ----------------------------------------------------------------
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_key_pair" "proxy" {
  key_name   = "esteiralab-proxy"
  public_key = file(pathexpand(var.chave_publica_ssh))
}

resource "aws_instance" "proxy" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.tipo_instancia
  key_name                    = aws_key_pair.proxy.key_name
  vpc_security_group_ids      = [aws_security_group.proxy.id]
  associate_public_ip_address = true # IPv4 público: US$ 0,005 por hora

  # Com a trava de custo, o "shutdown" do cloud-init termina a instância (e para de cobrar).
  instance_initiated_shutdown_behavior = local.trava_min > 0 ? "terminate" : "stop"

  user_data = templatefile("${path.module}/cloud-init-proxy.yaml", {
    ip_casa        = local.ip_casa
    zabbix_linha   = var.zabbix_linha
    zabbix_versao  = var.zabbix_versao
    script_b64     = filebase64("${path.module}/instalar-proxy.sh")
    configurar_b64 = filebase64("${path.module}/../../../labs/03-zabbix-proxy-aws/vm/proxy-configurar.sh")
    trava_min      = local.trava_min
  })

  # Credit specification: sem isso a família t3 sobe em "unlimited", que cobra CPU acima do crédito.
  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.disco_gb
    encrypted             = true
    delete_on_termination = true
  }

  volume_tags = merge(local.tags, { Name = "esteiralab-proxy" })

  tags = {
    Name = "esteiralab-proxy"
  }

  # O IP de casa entra no user_data. Sem isto, trocar o meu_ip_cidr (atualizar-ip-casa.ps1)
  # faria o provider PARAR e RELIGAR a instância, que ganharia outro IPv4 público. O
  # user_data só vale no primeiro boot: o Server= do proxy é reescrito pelo script, por SSH.
  lifecycle {
    ignore_changes = [user_data]
  }
}

resource "aws_instance" "agente" {
  for_each                    = toset(var.agentes_linux)
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.tipo_instancia
  key_name                    = aws_key_pair.proxy.key_name
  vpc_security_group_ids      = [aws_security_group.agente[0].id]
  subnet_id                   = aws_instance.proxy.subnet_id # mesma zona do proxy, sem tráfego entre zonas
  associate_public_ip_address = true                         # só para a saída; nenhuma porta aberta para a internet

  instance_initiated_shutdown_behavior = local.trava_min > 0 ? "terminate" : "stop"

  # Só os agentes (var.agentes_linux, vazia por padrão) usam o script_b64; o proxy do artigo 3 não.
  # try(): se o script do lab 04 não estiver nesta cópia, o plan e o validate seguem sem ele.
  # Sem PSK e sem configuração do agente: elas chegam por SSH, pela entrada padrão.
  user_data = templatefile("${path.module}/cloud-init-agente.yaml", {
    zabbix_linha  = var.zabbix_linha
    zabbix_versao = var.zabbix_versao
    script_b64    = try(filebase64("${path.module}/../../../labs/04-zabbix-autorregistro/vm/agente-linux.sh"), "")
    trava_min     = local.trava_min
  })

  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.disco_gb
    encrypted             = true
    delete_on_termination = true
  }

  volume_tags = merge(local.tags, { Name = "esteiralab-${each.key}" })

  tags = {
    Name = "esteiralab-${each.key}"
  }

  lifecycle {
    ignore_changes = [user_data]
  }
}
