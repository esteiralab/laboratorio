# Variáveis do proxy do artigo 3. Preencha num terraform.tfvars (fica no .gitignore)
# ou passe com -var. Há um modelo em terraform.tfvars.example.

variable "regiao" {
  description = "Região da AWS. A política IAM de exemplo trava em sa-east-1."
  type        = string
  default     = "sa-east-1"
}

variable "meu_ip_cidr" {
  description = "IP público de casa em /32 (https://checkip.amazonaws.com). Único endereço aceito na 22 e na 10051."
  type        = string
  validation {
    condition     = can(regex("^\\d{1,3}(\\.\\d{1,3}){3}/32$", var.meu_ip_cidr))
    error_message = "Use um IPv4 com /32, por exemplo 203.0.113.10/32."
  }
}

variable "chave_publica_ssh" {
  description = "Caminho da chave pública ed25519 usada no SSH da EC2."
  type        = string
}

variable "tipo_instancia" {
  description = "t3.micro (1 GiB). Troque para t3.small (2 GiB) se a memória apertar."
  type        = string
  default     = "t3.micro"
  validation {
    condition     = contains(["t3.micro", "t3.small"], var.tipo_instancia)
    error_message = "Só t3.micro ou t3.small (o que a política IAM de exemplo libera)."
  }
}

variable "disco_gb" {
  description = "Tamanho do disco gp3, em GB."
  type        = number
  default     = 10
}

variable "zabbix_linha" {
  description = "Linha do repositório do Zabbix."
  type        = string
  default     = "8.0"
}

variable "zabbix_versao" {
  description = "Versão exata do proxy e do agent2. Deve ser a mesma do server."
  type        = string
  default     = "8.0.0"
}

# --- Artigo 5 ---------------------------------------------------------------------

variable "artigo" {
  description = "Valor da tag Artigo em todos os recursos."
  type        = string
  default     = "03"
}

variable "agentes_linux" {
  description = "Nomes das instâncias Linux com agente ativo que se registram pelo proxy (artigo 5). Vazia: só o proxy."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for n in var.agentes_linux : can(regex("^[a-z0-9][a-z0-9-]{0,30}$", n))])
    error_message = "Nomes em minúsculas, números e hífen, até 31 caracteres."
  }
}

variable "trava_horas" {
  description = "Trava de custo: as instâncias se desligam e são terminadas sozinhas depois de N horas (0 = sem trava)."
  type        = number
  default     = 0
  validation {
    condition     = var.trava_horas >= 0 && var.trava_horas <= 12
    error_message = "Entre 0 e 12 horas."
  }
}
