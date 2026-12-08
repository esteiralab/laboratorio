# Testado em

**Situação:** executado em **2026-11-26**, das 05:20 às 06:19 (horário de Brasília), com o server e o
banco dos artigos 1 e 2.

| Campo | Valor |
|---|---|
| VMs locais | zabbix-db e zabbix-app com 2 vCPU e 2 GB (VirtualBox, hospedeiro Windows) |
| Recomendação para o leitor | pelo menos 8 GB de RAM livres no computador para as 2 VMs |
| EC2 | t3.micro (2 vCPU, 1 GiB), crédito de CPU "standard", gp3 de 10 GB criptografado, IMDSv2, sa-east-1 |
| AMI | `ami-08de2f6a34b7e4b24` (`ubuntu-noble-24.04-amd64-server-20261120`) |
| OpenTofu / provider AWS | 1.13.9 / hashicorp/aws 6.74.0 |
| Zabbix proxy, agent2, get, sender | 8.0.0 (`2:8.0.0-1+ubuntu24.04`), `zabbix-proxy-sqlite3` |
| Server | 8.0.0, dos artigos 1 e 2 |

## Subida

| Etapa | Duração |
|---|---|
| `tofu apply` (instância criada em 13 s) | 20 s |
| cloud-init até o proxy instalado | cerca de 4 min |
| PSK, configuração e proxy no ar | 2 s |
| Do cadastro pela API ao proxy visto pelo server | menos de 1 min |
| Latência do server (casa) até a 10051 do proxy | 36 a 38 ms (`curl -w '%{time_connect}'`) |

- O proxy aparece em **Administração > Proxies** como **Passivo**, criptografia **PSK**, **Online**,
  visto há poucos segundos, com 126 itens e 1,71 valores por segundo necessários.
- O host `proxy-aws` ficou com o ZBX verde, monitorado pelo proxy.

## Consumo da EC2

| Medida | M0 (logo depois de subir) | M1 (30 min) | M2 (depois da queda) |
|---|---|---|---|
| Memória usada (de 909 MB) | 458 MB | 518 MB | 549 MB |
| CPU média de 1 minuto | 0,0% | 0,0% | 0,1% |
| Disco usado | 2,3 GB | 2,3 GB | 2,3 GB |
| SQLite do proxy | 3,4 MB | 3,4 MB | 3,5 MB |

- **Transferência:** cerca de 1,8 MB enviados pela EC2 em 29 minutos, uns **3,7 MB por hora**, para
  126 itens. Fica longe dos 100 GB grátis por mês.
- A t3.micro bastou: sobraram uns 360 MB de memória disponível no pior momento.
- Computador hospedeiro: as 2 VMs locais ocuparam cerca de 4 GB da memória livre.

## Queda do link (10 minutos)

O caminho do server até a 10051 do proxy foi cortado no `ufw` da zabbix-app (`link.sh cair`), das
**06:02:51 às 06:12:59** (10 min 8 s). O contador mandava um número a cada 10 s, da própria EC2 para
o proxy. No meio da queda, às 06:07:57, o proxy foi reiniciado.

| Medida | Resultado |
|---|---|
| Envios do contador durante a queda | 60, todos aceitos pelo proxy (do 190 ao 249) |
| **Valores perdidos** | **0**: os 60 chegaram ao banco do server, sem buraco |
| **Pico do buffer** (`zabbix[proxy_history]`) | **1.051 valores** às 06:12:38 (cerca de 105 por minuto) |
| Buffer em memória antes do reinício | 89 KB de 16 MB |
| Depois do reinício | memória vazia e 559 linhas pendentes no SQLite, subindo para 756 |
| `zabbix[proxy_buffer,state,current]` | 0 (disco) depois do reinício; 1 (memória) de novo depois da entrega |
| **Tempo de drenagem** | **até 4 s**: na primeira consulta depois da volta, o banco já tinha o 249 |
| Maior atraso de um dado | cerca de 10 minutos (o primeiro valor da queda) |
| `zabbix[proxy_history]` | voltou a 0 na coleta seguinte |

- **O reinício no meio da queda não perdeu nada:** no modo `hybrid`, o proxy despejou a memória no
  SQLite ao parar e continuou gravando em disco até entregar tudo.
- **O gatilho "Zabbix proxy last seen" não abriu:** ele dispara acima de `{$ZABBIX.PROXY.LAST_SEEN.MAX}`,
  600 s por padrão, e o `last_seen` chegou a 565 s. Para quedas de 10 minutos, baixe a macro.
  Na lista de proxies, o proxy aparece **Offline** com o "visto pela última vez" crescendo.
- **Abriu outro gatilho:** "Utilization of proxy poller processes over 75%", às 06:10:45. Com o link
  fora, o único proxy poller do server fica preso esperando as conexões darem tempo.

## Custo da sessão

| Item | Conta | Custo |
|---|---|---|
| t3.micro | 0,95 h × US$ 0,0168 | US$ 0,016 |
| IPv4 público | 0,95 h × US$ 0,005 | US$ 0,005 |
| gp3 de 10 GB | 10 × US$ 0,152 × 0,95/730 | US$ 0,002 |
| Saída de dados | uns 3 MB | dentro dos 100 GB grátis |
| **Total** | instância das 05:20 às 06:17 | **cerca de US$ 0,02**, pago pelos créditos do Free plan |

No fim, `tofu destroy` (44 s) e conferência pela CLI: nenhuma instância ativa, volume, security group
do laboratório, par de chaves, IP elástico, interface de rede ou snapshot. Custo parado: zero.

## Problemas que apareceram (resumo)

- **A política IAM negou o `CreateSecurityGroup`:** a AWS confere a permissão também na **VPC**, e a
  condição `aws:RequestTag` não vale para ela. A [política](iam/politica-minima.json) ganhou a
  instrução `SecurityGroupNaVpcPadrao`.
- **No PowerShell 5.1, o `tofu` morria no meio do apply:** com `$ErrorActionPreference = 'Stop'`, a
  primeira linha no stderr vira erro e interrompe o script. O [`aws-lab.ps1`](ps/aws-lab.ps1) roda o
  programa com `Continue`.
- **Filtro do AWS CLI vazio no PowerShell:** `--filters Name=tag:Projeto,Values=esteiralab` sem
  aspas vira dois argumentos. Use aspas simples.
- **`awk ... exit` com `pipefail` mata o script calado** (código 141, SIGPIPE do `apt-cache madison`).
  Corrigido no `comum.sh` do artigo 2 e no `instalar-proxy.sh`.
- **O item `zabbix[proxy_buffer,state,current]` já vem no template "Zabbix proxy health"**: o cadastro
  pela API não pode alterá-lo (item herdado), e o script de cadastro da época parou antes de criar
  no server os itens `zabbix[proxy,proxy-aws,delay]` e `lastaccess`. O atraso foi medido direto no
  banco, a cada 5 s, e o server já cria sozinho o `zabbix.proxy.last_seen[proxy-aws]` pelo
  discovery de proxies. Neste repositório o cadastro do proxy é feito pela interface (veja o README).
- O `atualizar-ip-casa.ps1` não foi exercitado: o IP de casa não mudou durante o teste.
- **Resolvido na reexecução de 2026-11-27 (artigo 5):**
  - o cadastro do proxy pela API foi refeito, sem a senha do Admin, e criou os itens `delay` e
    `lastaccess` no server (este laboratório não traz esse script: use a interface);
  - o `atualizar-ip-casa.ps1` rodou de verdade (13 s; proxy Online 10 s depois);
  - **o IP de casa vai no `user_data`, e o provider AWS para e religa a instância quando o
    `user_data` muda** (o IP público troca). Com o código do artigo 3, o script teria religado o
    proxy. O `main.tf` ganhou `lifecycle { ignore_changes = [user_data] }`, e o `plan` confirma que
    agora só o security group muda.

## Histórico

| Data | O que mudou |
|---|---|
| 2026-11-25 | Lab preparado a partir do roteiro aprovado |
| 2026-11-26 | Primeira execução completa, com a queda de 10 minutos e o reinício do proxy no meio |
| 2026-11-27 | Artigo 5: proxy recriado com o mesmo módulo, `ignore_changes` no `user_data`, registro com token e troca do IP de casa testada |
