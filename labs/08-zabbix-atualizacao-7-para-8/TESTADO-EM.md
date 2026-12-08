# Testado em 2026-11-29 e 2026-11-30

| Item | Valor |
|---|---|
| Hospedeiro | Windows 11, PowerShell 5.1, VirtualBox 7.2.22, Vagrant 2.4.9 |
| Box | `bento/ubuntu-24.04` 202510.26.0 (Ubuntu 24.04) |
| Zabbix | de **7.0.32** (`1:7.0.32-2+ubuntu24.04`) para **8.0.0** (`2:8.0.0-1+ubuntu24.04`), pacotes oficiais |
| Banco | PostgreSQL 16.15 do Ubuntu, em VM separada |
| Frontend | nginx 1.24.0, PHP-FPM `8.3.6-0ubuntu0.24.04.14` (o changelog traz `CVE-2026-109618_109619`, com o número 8.3.6) |
| Repositório | `zabbix-release` 7.0-5 (já em `zabbix.sources`, deb822) para `zabbix-release_latest+ubuntu24.04_all.deb` (8.0-1) |
| Templates 8.0 | `templates_bundles-8.0-nginx.zip`, 4.951.656 bytes; o "Linux by Zabbix agent" está no `templates_bundle-8.0-012.yaml` (1.010.984 bytes, 7 templates) |

## O 7.0 antes (Dia 0)

| O quê | Valor |
|---|---|
| Hosts | 33 (30 de carga: 20 pelo agente do `upg-db`, 10 pelo proxy), 2.988 itens, 37 valores/s, fila 0 |
| Banco | **2.463 MB**; `history` 9,4 mi e `history_uint` 13,0 mi de linhas (7 dias gerados pelo `popular.sh` em 2 min) |
| Template mexido | "Linux by Zabbix agent": o item "CPU system time" de 1m para 30s, `{$CPU.UTIL.CRIT}` de 90 para 85, um item `esteiralab.custom[%s]` e um trigger `nodata` próprios |

> **Os números variam de uma execução para outra.** Os 2.988 itens e os 2.463 MB acima são os do teste original. Nas reexecuções do zero, com o mesmo roteiro, deu: **1.595 itens e 1.279 MB** em 05/12/2026 (sem o `zbx-api.ps1 descobrir`) e **2.564 itens e 2.051 MB** em 07/12/2026 (com o `descobrir`). A diferença vem da descoberta: o `descobrir` ("Executar agora" nas regras dos hosts de carga) cria os itens descobertos, e sem ele o `popular.sh` não gera histórico para eles. Mesmo com o `descobrir`, o total não bateu com o do teste original, então espere um valor na mesma ordem de grandeza, não igual. Rode o `descobrir` e espere os itens aparecerem antes do `popular.sh`. As etapas seguintes (conversão, templates, volta atrás) funcionam igual com o banco menor, só os tempos e tamanhos mudam.

## Tempos

| Etapa | Tempo |
|---|---|
| `pg_dump -Fc` (2,46 GB no banco) | 34,2 s, arquivo de 182.958.086 bytes. Feito com o server 7.0 ainda ligado (erro de ordem: a doc manda parar antes); ~1 min 30 s de coleta ficaram fora do dump |
| Conversão do banco (log do server) | **1,3 s** (`starting automatic database upgrade` 20:21:37.421, `database upgrade fully completed` 20:21:38.741) |
| Fora do ar: `stop` do server até o frontend 8.0 abrir | 2 min 50 s (com o impasse do agent2 e o conserto do nginx no meio) |
| Importar o `templates_bundle-8.0-012.yaml` pela API | 3,2 s (regras da tela), 3,4 s (regras do pacote) |
| Proxy 8.0: do início até receber a configuração | 10 s (o 7.0 nunca mais recebeu depois do server 8.0) |
| Item novo num host do proxy 8.0 até o primeiro valor | 25 s |
| Restaurar snapshot (por VM, desligada) | 0,1 s, mais ~1 min 20 s para ligar app e banco |
| `pg_restore -j 2` do dump (B2) | **21,6 s** (banco de 1.977 MB depois) |

## O que quebrou (mensagens reais)

| Onde | Mensagem | Conserto |
|---|---|---|
| Proxy 7.0.32-2, instalação limpa | `cannot open config file "/etc/zabbix/zabbix_proxy.conf": [13] Permission denied` | o pacote traz o arquivo `0600 root:root`; `chown root:zabbix` e `chmod 640` |
| `--only-upgrade` com o `hold` | `E: Held packages were changed and -y was used without --allow-change-held-packages.` | `apt-mark unhold`, atualizar, `hold` de novo |
| agent2 com o plugin do PostgreSQL | `Cannot register plugins: failed to register metrics of plugin "PostgreSQL": ... fork/exec /usr/sbin/zabbix-agent2-plugin/zabbix-agent2-plugin-postgresql: no such file or directory` | `dpkg --configure --force-depends zabbix-agent2-plugin-postgresql` e `dpkg --configure zabbix-agent2` (o binário foi para `/usr/libexec/zabbix/`) |
| Frontend com o `nginx.conf` mexido | HTTP 404 com a página do `zabbix-nginx-conf` e o `sed` do conserto | `sed` no `/etc/zabbix/nginx.conf` (4 linhas); o `sed -i` no link `/etc/nginx/conf.d/zabbix.conf` troca o link por arquivo comum |
| Frontend antes da conversão | `The Zabbix database version does not match current requirements. Your database version: 7000000. Required version: 8000000.` | subir o server |
| API com `auth` no corpo | `Invalid parameter "/": unexpected parameter "auth".` (o `user.login` funciona) | `Authorization: Bearer` |
| `selectGroups`, `selectRights` | **nenhum erro**: o campo some da resposta | `selectHostGroups`, `selectHostGroupRights` |
| `host.massupdate`, `hostinterface.update` | `Method not found. Incorrect method "host.massupdate".` | `host.update` (com `interfaces`) |
| SQL direto na `config` | `ERROR: relation "config" does not exist` | tabela `settings` (`name`, `value_str`) |
| Ação com macros antigas | `{HOSTNAME}`, `{IPADDRESS}`, `{STATUS}`, `{TRIGGER.COMMENT}` saem literais | `{HOST.HOST}`, `{HOST.IP}`, `{TRIGGER.STATUS}`, `{TRIGGER.DESCRIPTION}` |
| `UserParameter` com `%` no agent2 8.0 | `Special characters ... % ... are not allowed in the parameters.` | `UnsafeUserParameters=1` ou tirar o `%` |
| Papel de API com lista vazia | ganhou `*` (qualquer método) | rever o papel depois de atualizar |
| Importar o template pela API | `413 Request Entity Too Large` (nginx/1.24.0) | `client_max_body_size 8m;` |
| Template 8.0 em agente 7.0 | `vfs.fs.get[short]`: "Invalid number of parameters." | atualizar o agente antes |
| Proxy 8.0 com o SQLite do 7.0 | `Zabbix does not support SQLite3 database upgrade.` e o arquivo recriado | nada: é o comportamento esperado |

## Templates (o "Linux by Zabbix agent" mexido)

| | Regras da tela (sem apagar) | Regras do pacote (`deleteMissing`) |
|---|---|---|
| "CPU system time" 30s | voltou para 1m | — |
| `{$CPU.UTIL.CRIT}` 85 | voltou para 90 | — |
| item e trigger próprios | ficaram | **apagados** (em todos os hosts ligados ao template, com o histórico) |
| item antigo `vfs.fs.get` | ficou | **apagado** |
| novos | `kernel.openfiles`, `vfs.dev.get[disk_stats,.*]`, `agent.variant`, `net.if.get`; descobertas `net.if.get.discovery`, `vfs.dev.dependent.discovery`, `vfs.fs.get[short]` | — |
| Total do template | 48 itens, 17 triggers | 46 itens, 16 triggers |

## Volta atrás (Dia 2)

| Teste | Resultado |
|---|---|
| B3: server 7.0 com o banco 8.0 | recusa: `The server does not match Zabbix database. Current database version (mandatory/optional): 08000000/08000000. Required mandatory version: 07000000.`; o systemd tenta de novo a cada ~12 s; **nada é escrito** no banco |
| B2: volta pelo dump | `pg_restore` em 21,6 s, server 7.0 e frontend de volta; perdidos ~50 min de coleta no 8.0 (92.819 linhas de histórico, 133 eventos, 11 alertas) e toda configuração feita depois do dump |
| B1: `kill -9` em 20% da conversão | `dbversion` parou em 07030028; o systemd religou em 10 s e a conversão **continuou de onde parou** (1,4 s), terminando em 8000000 |

## Consumo (medir.sh)

| VM | 7.0 (M0) | 8.0 depois de 30 min (M2) |
|---|---|---|
| app (2 GB) | 523 MB usados; server 595 MB, PHP-FPM 265 MB (RSS somado); CPU 1,1% | 481 MB; server 563 MB, PHP-FPM 286 MB; CPU 0,9% |
| banco (2 GB) | 629 MB usados; banco 2.463 MB; CPU 1,3% | 590 MB; banco 2.481 MB; CPU 1,0% |
| proxy (1 GB) | 438 MB usados; proxy 363 MB; CPU 1,1% | 387 MB; proxy 330 MB; CPU 0,9% |

O RSS somado conta a memória compartilhada várias vezes; vale para comparar, não como total.

## Prints

Pelo Edge headless com perfil temporário (1366×768). As telas logadas usam um login pela API web,
com o cookie de sessão passado ao Edge pelo protocolo de depuração; a senha do Admin (a padrão do
Zabbix) não aparece em linha de comando.
