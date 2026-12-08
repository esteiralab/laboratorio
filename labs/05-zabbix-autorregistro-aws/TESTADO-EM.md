# Testado em

Execução de 2026-11-26 (Dia 0, sem custo) e 2026-11-27 (Dia 1). Números do dia, sem IP nem segredo.

## Versões

| Item | Versão |
|---|---|
| Zabbix server, frontend, proxy (SQLite) e agent2 | 8.0.0 (`2:8.0.0-1+ubuntu24.04`) |
| AMI | `ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-20261120` (kernel `7.0.0-1018-aws`) |
| OpenTofu / provider AWS | 1.13.9 / hashicorp/aws 6.74.0 (`tofu init -plugin-dir`, sem download) |
| AWS CLI | 2.36.46 |
| Região / tipo | sa-east-1 / 2 × t3.micro, gp3 10 GB criptografado, IPv4 público |
| Windows hospedeiro | Windows PowerShell 5.1 |

## Dia 0 (sem custo)

- **Política IAM pelo simulador** (`conferir-iam.ps1`): 37 linhas, 0 divergências. No `Revoke*`, a AWS não confere o recurso `security-group-rule` (provado com `apply` real nos grupos).
- **Ensaio:** `apply -target` do par de chaves e dos dois security groups (10 s), `plan` com IP falso (só o grupo do proxy muda), `destroy` (7 s), AWS vazia.
- **PSK pela entrada padrão:** o PowerShell 5.1 põe um BOM UTF-8 na frente do que manda ao `ssh.exe`. Os scripts do Linux tiram o BOM e o `\r` antes de conferir.

## Dia 1

| Etapa | Tempo |
|---|---|
| `tofu apply` (5 recursos) | 49 s |
| cloud-init até o fim (proxy) | ~2 min 10 s depois do apply |
| PSK do proxy, configuração e proxy no ar | 2 s |
| cadastro do proxy (pela API, na época) até o proxy Online | ~25 s |
| `tofu destroy` (5 recursos) | 60 s |

### Autorregistro pelo proxy (relógio do banco)

| Rodada | Gatilho | Host | 1º dado |
|---|---|---|---|
| R1 | instalação do agente | 1,9 s | 37,9 s |
| R2 | `host.delete` + reinício do agente | 124,8 s | 154,8 s |
| R3 | idem | 33,7 s | 67,7 s |
| B1-AWS-1 | `host.delete` com o agente vivo | 75,8 s | 133,8 s |
| B1-AWS-2 | idem | 29,7 s | 41,7 s |
| RL1 | `host.delete` + `proxy_config_cache_reload` + reinício | 65,5 s | 81,5 s |
| RL2 | idem | 65,3 s | 92,3 s |
| V1a | como R2, `ProxyConfigFrequency=60` | 16,3 s | 67,3 s |
| V1b | idem | 38,2 s | 72,2 s |
| B2-AWS (conserto) | `host.delete` depois do clone | 160,9 s | 217,9 s |
| B7 | link fora por 5 min; T0 = volta do link | 23,0 s | 58,0 s |

- Direto no server (artigo 4): 2 a 3 s até o host. Pelo proxy, depois de um `host.delete`: de 30 s a 2 min 5 s nas rodadas normais (16 s numa rodada com `ProxyConfigFrequency=60`; 2 min 41 s na volta depois do clone). O `proxy_config_cache_reload` não encurta. A documentação do 8.0 cita um intervalo de 120 s para o autorregistro do agente ativo, no server e no proxy.
- O `clock` do evento de autorregistro que chega pelo proxy é o do proxy (no B7, o evento tem a hora do pedido, com o link ainda fora).
- V2 (`ProxyDataFrequency=10`) não rodou (opcional).

### Testes de borda

- **B6, metadado que mente:** `falso-aws-01` (casa, direto no server, `amb=aws`) entrou só com `Servidores/Linux` e `os=linux`. A ação AWS (metadado **e** proxy) não rodou.
- **B2-AWS, mesmo nome em casa e na AWS:** em 18 s o host passou a "monitorado pelo server", com o IP de casa, e manteve o grupo e a tag da AWS. A EC2 ficou 10 min recebendo "host not found" do proxy, sem voltar. Sem mistura de dados (uma série de `system.uptime`). Não se conserta sozinho; `host.delete` resolve (161 s pelo proxy).
- **T-IP, troca do IP de casa:** com IP falso no security group, o proxy fica offline em ~60 s. `atualizar-ip-casa.ps1`: 13 s; proxy Online 10 s depois; **IP público do proxy igual** (graças ao `ignore_changes = [user_data]`; sem ele, o `plan` mostra a instância "updated in-place", o stop/start do provider).
- **B7, instância que nasce com o link fora:** o proxy guardou 2 pedidos de autorregistro no SQLite; host 23 s depois da volta do link.

### Consumo

| | M1 (07:33) | M2 (08:37) |
|---|---|---|
| Agente (srv-aws-01) | 27,2 MB | 27,4 MB |
| Memória usada na EC2 do agente | 321 de 909 MB | 325 de 909 MB |
| Memória usada na EC2 do proxy | 408 de 909 MB | 436 de 909 MB |
| SQLite do proxy | 3,5 MB | 3,7 MB |
| CPU do agente / do proxy | 0,1 % / 0,1 % | 0,1 % / 0,1 % |

Rede da EC2 do proxy em 1 h 11 min: 64 MB recebidos (quase tudo `apt`), 4,9 MB enviados.

### Custo

Instâncias de pé por 1 h 14 min: 2 × t3.micro (US$ 0,0168/h) + 2 × IPv4 (US$ 0,005/h) + 20 GB gp3: **cerca de US$ 0,06** (devem sair dos créditos do plano gratuito; a API do plano não devolveu o saldo).

### Fim

`remover-proxy.ps1`: ação AWS, hosts `srv-aws-01` e `proxy-aws`, 2 itens internos e o proxy apagados pela API, sem recusa (o `proxy.delete` não leva os itens internos do host "Zabbix server"). Os itens descobertos pelo template "Zabbix server health" para o `proxy-aws` ficam "não suportados" até a regra de descoberta os apagar (recursos perdidos). `tofu destroy` e `conferir-aws-vazia.ps1`: tudo zero; us-east-1 negada.
