# Testado em 2026-11-30 e 2026-12-01

| Item | Valor |
|---|---|
| Hospedeiro | Windows 11, PowerShell 5.1, VirtualBox 7.2.22, Vagrant 2.4.9 |
| VMs | as do lab 01 (`zabbix-app` e `zabbix-db`, 2 vCPU e 2 GB cada) e as três novas deste lab (`gp-proxy-01` e `-02` com 1 vCPU e 768 MB, `gp-agente` com 1 vCPU e 512 MB), Ubuntu 24.04.5 LTS, kernel 6.8.0-86-generic, box `bento/ubuntu-24.04` 202510.26.0 |
| Zabbix | **8.0.0** em tudo (`2:8.0.0-1+ubuntu24.04`): server e frontend do lab 01; `zabbix-proxy-sqlite3` (com `sqlite3` 3.45.1) nos dois proxies; `zabbix-agent2`, `zabbix-get` e `zabbix-sender` no `gp-agente`, sem plugin; todos em `hold`. O repositório do 8.0 só tinha o 8.0.0 |
| Banco do server | PostgreSQL 16.15 com TimescaleDB 2.29.3 (o lab 11 migrou o banco antes); o grupo de proxy não depende disso |
| Proxies | ativos, `ProxyBufferMode=hybrid`, `ProxyMemoryBufferSize=16M`, `ProxyOfflineBuffer=1`; sem criptografia (rede host-only) |
| Agente | `Server=192.168.56.61,192.168.56.62`, `ServerActive=192.168.56.61;192.168.56.62`, `Hostname` com os 12 `l12-at-*` |
| Grupo | `gp-local`, "Failover period" 1m (e 10s nas quedas C e nas bordas), "Minimum number of proxies" 1 |

## Instalação e cadastro

| O quê | Valor |
|---|---|
| Subir as 3 VMs novas (box já baixada, `apt upgrade` do provisionamento) | 7 min 30 s, sem erro |
| Permissão do `zabbix_proxy.conf` no pacote | `600 root:root`; o script deixa `640 root:zabbix` antes de subir o proxy |
| Dependências do proxy | 16 pacotes além dele (fping, libsnmp40t64, libopenipmi0t64, libodbc2, libgrpc29t64 e outros) |
| Métodos do token | 43 antes; faltavam `proxygroup.*` e `hostgroup.delete`; 48 depois |
| Cadastro até o grupo Online e os hosts divididos | ~15 s no primeiro cadastro; **~73 s** ao recriar os proxies com o mesmo nome (o server os marcou Offline na hora e só os viu Online ~65 s depois) |
| Divisão inicial | alternando os proxies pela ordem do cadastro: com passivos e ativos intercalados, um proxy ficou com os 12 ativos e o outro com os 12 passivos; criando os 12 passivos antes, 6 e 6 de cada tipo em cada proxy |
| Linhas do log do server (nível padrão) | `proxy "gp-proxy-01" changed state from online to offline` e `proxy group "gp-local" changed state from recovering to online` |

## Base: 15 min sem queda

| Medida | Valor |
|---|---|
| Valores por item em 840 s | 84 a 85 (esperado ~84): nenhuma perda |
| Atraso (chegada ao banco menos o `clock`), passivo | mediana 2,7 s, máximo 4,6 s |
| Atraso, ativo | mediana 4,1 s, máximo 8,4 s (o agent2 manda em lote) |

## Quedas do `gp-proxy-01` (segundos desde o comando de queda)

| | A1 | A2 | A3 | VM | Rede | C1 | C2 | C3 |
|---|---|---|---|---|---|---|---|---|
| "Failover period" | 1m | 1m | 1m | 1m | 1m | 10s | 10s | 10s |
| Proxy Offline e os 12 hosts no outro proxy | 66,4 | 66,0 | 64,4 | 61,8 | 62,0 | 14,2 | 12,5 | 13,7 |
| Passivos movidos: valores perdidos (12 itens) | 80 de 360 | 100 de 372 | 95 de 372 | 81 de 336 | 93 de 324 | 23 de 252 | 30 de 252 | 35 de 264 |
| Ativos movidos: valores perdidos | 0 de 360 | 19 de 372 | 21 de 372 | 0 de 336 | **111 de 324** | 2 de 252 | 4 de 252 | 17 de 264 |
| Ativos movidos: maior atraso (máximo) | 128,9 | 130,4 | 132,7 | 95,1 | 7,5 | 38,4 | 35,8 | 42,0 |
| Proxy de volta a Online, desde o comando de volta | 67,7 | 66,2 | 66,6 | 91,0 (boot) | 66,1 | 15,2 | 14,6 | 15,8 |
| Rebalanceamento, desde o Online | 599,1 | 599,0 | 599,0 | 600,8 | 598,9 | 100,2 | 100,1 | 100,1 |
| Valores em dobro | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

- Os 12 hosts mudam de proxy no mesmo ciclo de 2 s em que o proxy vira Offline.
- O `l12-fixo-01` ("Monitored by: Proxy" `gp-proxy-01`) não muda de proxy e fica sem dado a queda toda
  (buraco de 120 s nas quedas A); no corte de rede, não perdeu nada e chegou com até 94,3 s de atraso.
- **Rede:** o `iptables` pegou na hora, sem precisar apagar o conntrack. O proxy isolado seguiu recebendo
  dos agentes; às 00:01:43 respondeu `cannot send list of active checks to "192.168.56.63": host
  "l12-at-10" redirected address is being reset`. Na volta, o que ele guardou do host fixo chegou; o que
  recebeu dos ativos que já tinham mudado de proxy, não.
- **Boot:** ligando as cinco VMs juntas, o primeiro proxy Online levou os 24 hosts, e o segundo recebeu a
  metade ~600 s depois de ficar Online (01/12: Online às 07:54:46, 12/12 às 08:04:49; o mesmo na volta do
  lab em 30/11, 22:43 a 22:53).

## Bordas (01/12)

| # | Borda | Resultado |
|---|---|---|
| B1 | Item "SNMP trap" (`snmptrap.fallback`) num host do grupo | a API aceitou, sem aviso; o host recebeu proxy e o item ficou "normal", sem valor (sem `snmptrapd`). O manual: "SNMP traps are not supported by proxies in proxy group" |
| B2 | `ServerActive=192.168.56.61` (só o proxy que cai), 10s | os 6 ativos que já estavam no `-02` seguiram normais; os 6 movidos ficaram **sem nenhum valor** os 160 s da queda (`cannot connect to [192.168.56.61:10051] ... connection refused` a cada 30 s) e perderam 234 de 456 valores: o agent2 entregou o buffer ao `.61` na volta, e esses hosts já não eram dele |
| B3 | Autorregistro com a condição "proxy group" (nova no 8.0) | o host criado nasce "Monitored by: Proxy group" `gp-local`; duas quedas (ida e rebalanceamento) e **0 eventos novos** de autorregistro: a ZBX-25089 (7.0.3) não aparece no 8.0.0. Mudar o `HostMetadata` refez o autorregistro dos 12 `l12-at-*` |
| B4 | "Minimum number of proxies" 2 com 2 proxies, 10s | grupo `online to degrading` em 3 s e `degrading to offline` em 8 s (Degrading só no log); **nenhum host mudou de proxy**; passivos do `-01` sem coleta ~160 s (181 de 432 perdidos); ativos sem perda, com até 189,3 s de atraso |
| B5 | Host com proxy fixo | ver as quedas acima |
| B6 | 8 hosts no grupo (16 fora), 10s | o proxy que voltou recebeu hosts de novo **100,2 s** depois do Online, abaixo do "at least 10 hosts and a factor of 2" do manual. Com os 16 só desativados (no grupo), eles também mudaram de proxy e voltaram |
| B7 | `zabbix[proxy group,gp-local,state]` num host do grupo | "NÃO SUPORTADO": `Can be monitored only by server.`; no `l12-observador` (server), normal |
| B8 | `ServerActive=192.168.56.61,192.168.56.62`, sem queda | **54 valores em vez de 27** por host em 272 s, todos em dobro; os proxies registraram `cannot send list of active checks to "192.168.56.63": host "l12-at-0N" is monitored by another proxy`. Com `;`, nenhum dobro |

## Fim (M5, M9)

| O quê | Valor |
|---|---|
| `zabbix[process,proxy group manager,avg,busy]` | máximo 0,1 % em 1.113 leituras, todas as quedas incluídas |
| Memória usada / disponível (MB) | `gp-proxy-01` 330 / 379; `gp-proxy-02` 325 / 384; `gp-agente` 170 / 288; `zabbix-app` 434 / 1.533; `zabbix-db` 494 / 1.473 |
| Disco usado | 4,7 GB por VM nova (de 31 GB) |
| Limpeza | `carga.ps1 -Acao Apagar`: "objetos l12-/gp- que sobraram: 0"; autorregistro de volta a só PSK; VMs desligadas sem forçar |

## O que aconteceu fora do previsto

- **`set -o pipefail` com `apt-cache madison ... | awk '...; exit'`** deu SIGPIPE (código 141) nos três
  scripts de instalação: o `awk` agora lê até o fim.
- **O `VBoxManage controlvm ... poweroff` escreve o progresso no stderr**, e o PowerShell 5.1 com
  `$ErrorActionPreference = 'Stop'` abortou o `queda.ps1` depois de desligar a VM: o modo `vm` confere pelo
  código de saída.
- **A coleta caiu na largada** (`Impossível conectar-se ao servidor remoto`) logo depois do `vagrant up`:
  espere a API responder.
- **Host desativado continua no grupo** (B6, primeira tentativa): o `carga.ps1 -Acao Desligar` passou a
  tirar os hosts do grupo.
- **As ações de autorregistro do lab 04** (quarentena) também pegaram o metadado `l12-auto` e desativaram
  os hosts: o B3 foi refeito reativando o `l12-auto-01`.
- **O manual do 8.0, na página de grupos de proxy, ainda diz** que a saúde do grupo pode ser vista por item
  interno "by any host assigned to a proxy group"; o "What's new" do 8.0 e o laboratório dizem que não.
