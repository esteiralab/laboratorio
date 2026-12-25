# Testado em 2026-12-09

Uma execução dos Dias 0 a 2 no mesmo dia. **Só a conversão do banco e a volta atrás tiveram duas rodadas**;
o resto, incluindo a janela do proxy, foi **numa rodada**, e a coluna "Rodadas" diz qual é qual.

| Item | Valor |
|---|---|
| Hospedeiro | Windows 11, PowerShell 5.1, VirtualBox 7.2.22, Vagrant 2.4.9 |
| Box | `bento/ubuntu-24.04` 202510.26.0 (Ubuntu 24.04.5, kernel 6.8.0-86) |
| Zabbix | de **6.0.49** (`1:6.0.49-2+ubuntu24.04`) para **8.0.0** (`2:8.0.0-1+ubuntu24.04`), pacotes oficiais; o `zabbix-agent2` do `upg-db` fica no 6.0 |
| Banco | PostgreSQL 16.16 do Ubuntu, em VM separada |
| Frontend | nginx 1.24.0 (`1.24.0-2ubuntu7.21`), PHP-FPM `8.3.6-0ubuntu0.24.04.14` (o changelog traz `CVE-2026-109618` e `CVE-2026-109619`, com o número 8.3.6) |
| Repositório | `zabbix-release` `1:6.0-10+ubuntu24.04` (o `noble` do 6.0, já em `zabbix.sources`) para `zabbix-release_latest+ubuntu24.04_all.deb` (`2:8.0-1`) |
| Templates 8.0 | `templates_bundles-8.0-nginx.zip`, 4.951.656 bytes; o "Linux by Zabbix agent" está no `templates_bundle-8.0-012.yaml` |

## O 6.0 antes (Dia 0)

| O quê | Valor |
|---|---|
| Hosts de carga | 30 (20 pelo agente do `upg-db`, 10 pelo proxy), 7 dias de histórico (um valor por minuto) gerados pelo `popular.sh` em 1 min 29 s; 19.807 itens no total, 2.070 com valores gerados |
| Banco | **2.250 MB** (2359458839 bytes); `history_uint` 1.116 MB (11,5 milhões de linhas) e `history` 1.023 MB (9,4 milhões) |
| Consumo (`medir.sh M1`) | `upg-app` 504 MB usados (`zabbix_server` 506 MB de RSS somado); `upg-db` postgres 1.360 MB; proxy 394 MB usados, SQLite de 2.973.696 bytes |
| Chaves primárias do histórico | as 7 tabelas (`history`, `history_uint`, `history_str`, `history_log`, `history_text`, `trends`, `trends_uint`) já têm chave primária no 6.0 instalado do zero (consulta em `vm/pre-checagem.sql`) |
| Template mexido | "Linux by Zabbix agent": um item de CPU de 1m para 30s, `{$CPU.UTIL.CRIT}` de 90 para 85, um item `esteiralab.custom[%s]` e um trigger `nodata` próprios |

> **Os números variam de uma execução para outra.** Os 19.807 itens e os 2.250 MB acima são os do teste original.
> A descoberta (`zbx-api.ps1 descobrir`) cria itens que entram no volume; espere um valor na mesma ordem de
> grandeza, não igual. As etapas seguintes (conversão, templates, volta atrás) funcionam igual com o banco
> menor, só os tempos e tamanhos mudam.

## Tempos

| Etapa | Tempo | Rodadas |
|---|---|---|
| `pg_dump -Fc` (banco de 2.250 MB) | 32,6 s e 33,0 s; arquivo de 173.438.436 e 173.352.646 bytes | duas |
| Conversão do banco (log do server: do `Starting Zabbix Server. Zabbix 8.0.0` até `database upgrade fully completed`) | **4,2 s** (r1) e **4,1 s** (r2); `dbversion` de 6000000/6000055 para 8000000/8000000 | duas |
| Fora do ar, do fim do `parar` até a sincronização inicial do 8.0 | 1 min 56 s (r1: um comando por vez, com o `com-hold` que falha e o conserto do agent2 à mão) e **62,8 s** (r2: em sequência). **Medem coisas diferentes**; os dois incluem o `pg_dump` | duas, sem comparar |
| Janela do proxy 6.0 com o server 8.0 | **30 min 24 s** (server 8.0 pronto às 16:45:10; proxy atualizado a partir das 17:15:34); **618 valores** dos hosts do proxy (só itens calculados pelo server), contra ~574 por minuto em regime; nenhum valor de item de agente | **numa rodada** |
| Proxy 8.0 depois de atualizar | o SQLite foi apagado e recriado; 458 valores em 17:16 e ~570 por minuto a partir de 17:19 | numa rodada |
| `pg_restore` do dump | 31,1 s (r1) e 24,7 s (r2); banco de 1.837 e 1.836 MB depois, `dbversion` 6000000/6000055 | duas |
| Do `parar` até a API do 6.0.49 respondendo, com o `upg-app` pelo snapshot | 89,9 s (r1) e 81,9 s (r2) | duas |
| Snapshot das 3 VMs (`snap.ps1 restaurar antes-15`) | `restore` de 0,1 s por VM; `vagrant halt` das 3 em ~76 s; `vagrant up` das 3 em ~96 a 100 s; **do `halt` até a API do 6.0: 171,9 s (r1) e 176,5 s (r2)** | duas |
| Server morto (`kill -9`) a 40% da conversão | `dbversion` ficou em 6050079/6050079; o systemd religou em 10 s e a conversão retomou e terminou em 4,9 s | **numa rodada** |

## O que quebrou (mensagens reais)

| Onde | Mensagem | Conserto |
|---|---|---|
| `--only-upgrade` com o `hold` | `E: Held packages were changed and -y was used without --allow-change-held-packages.` | `apt-mark unhold`, atualizar, `hold` de novo |
| agent2 8.0 (também no proxy) | `Cannot register plugins: failed to register metrics of plugin "MongoDB": ... Zabbix agent 2 protocol version 6.4.0 does not match plugins 'MongoDB' protocol version 6.0.13.` | atualizar também o `zabbix-agent2-plugin-mongodb`; `dpkg --configure --force-depends` nos plugins e depois `dpkg --configure zabbix-agent2` |
| Conversão, gatilho com função de parâmetro longo | `DBpatch_6050165(): cannot save in DB function parameter: resulting size 377 is longer than the maximum 255.` e `MANUAL INTERVENTION IS REQUIRED !` (a conversão termina) | reduzir o parâmetro com uma macro |
| Server 8.0 com o proxy 6.0 | `Proxy "upg-proxy" version 6.0.49 is not supported by server version 8.0.0.` (a cada 5 min); no proxy: `cannot send heartbeat message to server ... SSL_read() TLS connection has been closed during read` | atualizar o proxy |
| API, script do estilo 6.0 | `user.login` com `user`: `Invalid parameter "/": unexpected parameter "user".`; `auth` no corpo: `unexpected parameter "auth".`; `Method not found. Incorrect method "host.massupdate".` e `"hostinterface.update"`; `proxy.get` com `output: host`: `value must be one of "proxyid", "name", "proxy_groupid", ...`; `template.create` com grupo de hosts: `object does not exist, or you have no permissions to it.` | `username`, cabeçalho `Authorization: Bearer`, `host.update`, `name`, grupo de templates |
| `selectGroups`, `selectRights` | **nenhum erro**: a resposta vem sem os grupos nem os direitos | `selectHostGroups`, `selectHostGroupRights` |
| API do 6.0 com `Bearer` | `Invalid params. Not authorized.` | no 6.0, `auth` no corpo |
| Ação com macros antigas | `{HOSTNAME}`, `{IPADDRESS}`, `{STATUS}` e `{TRIGGER.COMMENT}` saem literais, sem erro | `{HOST.HOST}`, `{HOST.IP}`, `{TRIGGER.STATUS}`, `{TRIGGER.DESCRIPTION}` |
| Webhook com `CurlHttpRequest` | `ReferenceError: identifier 'CurlHttpRequest' undefined` | `HttpRequest` |
| `zabbix[history]` | item não suportado: `Invalid first parameter.` | tirar o item e o gatilho |
| Papel de API com lista vazia | o upgrade põe `api.method.0 = *`; os papéis padrão ficam com `api.access=1` | rever o papel depois de atualizar |
| Importar os templates do 8.0 pela API, com painéis | `Invalid parameter "/2": value (dashboardid)=(317) already exists.` (causa não investigada) | importar com `-SemPaineis` |
| Template de SO 8.0 em agente 6.0 | `Unknown metric net.if.get`, `Unknown metric vfs.dev.get`, `Unknown metric system.sw.packages.get`, `Invalid number of parameters.` (`vfs.fs.get` com parâmetros) | atualizar o agente antes |
| `pg_restore --clean --create` | `database "zabbix" is being accessed by other users` (sessão `zbx_monitor`, o plugin PostgreSQL do agent2 do `upg-db`) | `systemctl stop zabbix-agent2` no `upg-db` antes |

Erros dos scripts do lab na primeira execução (corrigidos nos arquivos): o caminho do esquema (`ls` com
`pipefail`), a falta de `ANALYZE` (primeiro `host.create` com mais de 2 min, depois 9 s), BOM na PSK e na
senha, a consulta de barras invertidas com `LIKE '%\%'` e o stderr do `VBoxManage` no PowerShell 5.1.

## Templates (o "Linux by Zabbix agent" mexido)

| | 6.0 | Importado com as regras da tela (sem apagar), sem painéis | Importado com as regras do pacote (`deleteMissing`), sem painéis |
|---|---|---|---|
| Itens / protótipos / triggers | 43 / 22 / 15 | 47 / 30 / 17 | 46 / 30 / 16 |
| Chaves que existiam e sumiram | — | — | `esteiralab.custom[%s]` (o item próprio), `system.sw.packages` e `vm.memory.utilization` |

## Volta atrás (Dia 2)

| Teste | Resultado |
|---|---|
| `pg_restore` (banco) mais o `upg-app` pelo snapshot | ver Tempos; 19.807 itens depois, igual à medida do Dia 0; o banco restaurado tem 1.837 MB, menos que os 2.250 MB do Dia 0 (**causa não investigada**) |
| Snapshot das 3 | o dump de `/var/tmp` deixa de existir; `dbversion` 6000000/6000055; proxy 6.0.49 ativo |
| Server morto a 40% | frontend: `Database error The Zabbix database version does not match current requirements. Your database version: 6050079. Required version: 8000000.`; a API responde `Internal error.` com a mesma frase; o `Restart=on-failure` do systemd religa o server e a conversão continua de onde parou |

## "Default access to API" no 8.0 (nota de versão), conferido no banco convertido

Num 8.0 **atualizado** do 6.0, um papel novo criado pela API com só `name` e `type` nasce com `api.access = 0`;
os papéis que vieram do 6.0 ficam como estavam (User, Admin e Super admin com `api.access = 1`, Guest com 0).
**Não conferido neste lab:** a frase da nota "para instalações novas, todos desligados" (o lab 15 não instala o
8.0 do zero): é nota da documentação, sem prova aqui.

## Não medido

- Voltar o `upg-app` ao 6.0 pelos pacotes (`apt install` com a versão fixa): só pelo snapshot.
- O dado que o 6.0 deixa de receber entre o dump e a volta.
- Por que o `restore` do snapshot leva décimos de segundo (a hipótese é a dos discos diferenciais do VirtualBox).
- A causa da recusa dos painéis dos templates na importação.
