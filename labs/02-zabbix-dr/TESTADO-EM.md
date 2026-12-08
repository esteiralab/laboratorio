# Testado em

**Situação:** executado em **2026-11-24**, das 21:25 às 23:05 (horário de Brasília), sobre as VMs do
artigo 1, com os dados dele.

| Campo | Valor |
|---|---|
| VMs | zabbix-db e zabbix-app com 2 vCPU e 2 GB; host-01 e zabbix-bkp com 1 vCPU e 1 GB (VirtualBox, hospedeiro Windows) |
| Recomendação para o leitor | pelo menos 10 GB de RAM livres no computador para as 4 VMs |
| VirtualBox / Vagrant / PowerShell | 7.2.22 / 2.4.9 / Windows PowerShell 5.1 |
| Zabbix | 8.0.0 (`2:8.0.0-1+ubuntu24.04`) |
| PostgreSQL | 16.15 (banco e cliente do bkp) |
| Tamanho do banco no dia | 81 MB (`pg_database_size`), 13 mil linhas em `history` e 6 mil em `history_uint` |

## Backups (pull a cada 15 minutos)

| Item | Medido |
|---|---|
| Dump (`pg_dump -Fc`, papel `zbx_bckp`) | 5,5 a 5,6 MB, 1 a 2 s |
| Artefatos do banco (globals + configuração) | 12,9 KB |
| Artefatos do app (configuração + pacotes) | 28,1 KB |
| CPU da zabbix-db durante o dump | pico de 15% por cerca de 2 s (normal: 0 a 2%) |
| Teste de restauração antes do desastre | 3 s; tabelas, hosts, itens e usuários iguais à produção |
| Ciclos | 6 bons e 2 falhas seguras durante o desastre (nenhum backup ruim gravado) |
| Disco usado no bkp | 28 MB (8 cópias de retenção) |
| Depois do DR | o ciclo seguinte (23:02) rodou com 0 falhas, já nas VMs recriadas |

## Cenário A: perda total da VM do banco

| Fase | Duração |
|---|---|
| Reação (desastre até começar a reconstrução) | 49 s |
| `vagrant up` com reinstalação do PostgreSQL | 2 min 50 s |
| Parada do zabbix-server com o banco fora | **15 min 27 s** (travou; veja abaixo) |
| SIGKILL do server e transferência do backup (`scp -3`) | 10 s |
| Restauração (globals + `pg_restore -j 2` + ANALYZE) | 8 s |
| Server de volta ("server #0 started") | 13 s |
| **RTO (desastre até o server no ar com os dados)** | **19 min 36 s** |

- **Sem a parada travada, o RTO fica em 4 min 37 s**: medido no reteste abaixo, com o
  `dr-reconstruir.ps1` corrigido.
- **RPO:** 79 valores do contador perdidos (do 229 ao 307), **cerca de 13 min 15 s**: o desastre veio
  13 minutos depois do último backup. Pelo relógio, do último dado restaurado (22:17:02) ao
  desastre (22:30:24): 13 min 22 s.
- Configuração igual antes e depois: hosts, templates, itens, triggers, usuários e tipos de mídia
  (contagens e hashes). A sessão do Admin voltou junto com o banco.

### Reteste do cenário A (23:17, script corrigido, sem nenhuma intervenção)

| Fase | 1ª rodada | Reteste |
|---|---|---|
| Reação | 49 s | 13 s |
| Pausa do timer de backup | — | 4 s |
| Parada do zabbix-server | 15 min 27 s (travou) | 64 s (prazo de 60 s e SIGKILL) |
| VM nova com o PostgreSQL | 2 min 50 s | 2 min 48 s |
| Transferência do backup | 10 s | 9 s |
| Restauração | 8 s | 7 s |
| Server de volta | 13 s | 12 s |
| **RTO** | **19 min 36 s** | **4 min 37 s** |

- **RPO do reteste:** 4 valores (cerca de 40 s): o desastre veio 48 s depois do backup das 23:17.
  Na primeira rodada, 13 min depois: o RPO depende de onde o desastre cai no intervalo de 15 min.
- Configuração idêntica antes e depois; o timer de backup foi pausado e religado pelo script.
- A parada do server ainda roda em série com o `vagrant up`; em paralelo, o RTO cairia cerca de
  1 minuto (melhoria anotada).

## Variante B: perda total da VM do app

| Fase | Duração |
|---|---|
| Reação | 18 s |
| `vagrant up` com reinstalação do Zabbix (versão exata) | 3 min 06 s |
| Transferência e aplicação da configuração | 19 s |
| Server e frontend no ar (sem o assistente) | 4 s |
| **RTO (desastre até o frontend responder)** | **3 min 48 s** |

- **RPO: zero** (o banco não foi perdido).
- **Lacuna de coleta:** 3 min 52 s, com 22 envios do contador recusados e perdidos (o
  `zabbix_sender` não guarda nem reenvia). Não é perda de backup: é tempo sem coletar.

## Consumo com o backup no ar (4 VMs)

| VM | Memória usada | CPU (1 min) |
|---|---|---|
| zabbix-db (2 GB) | 508 MB | 0,2% |
| zabbix-app (2 GB) | 479 MB | 0,0% |
| host-01 (1 GB) | 317 MB | 0,8% |
| zabbix-bkp (1 GB) | 319 MB | 0,5% |
| Computador hospedeiro | as 4 VMs ocuparam cerca de 6 GB da memória livre | |

## Problemas que apareceram (resumo)

- **O trapper novo do Zabbix 8.0 só aceita envio local**: "Allowed hosts" vem como
  `{$TRAPPER.ALLOWED_HOSTS}` (`127.0.0.1,::1`). Preencha com o IP de quem envia.
- **`systemctl stop zabbix-server` não termina com o banco fora**: a unidade tem
  `TimeoutStopSec=infinity`. Pare com prazo e use `systemctl kill`.
- **Com o banco fora, o server responde `processed: 1` e guarda no cache**; ao matar o server,
  esses valores se perdem.
- **`psql` pelo `vagrant ssh -c` cai no paginador** (`less`) e espera tecla: use `-X -P pager=off`.
- Durante o desastre, os ciclos de backup falharam sem gravar nada ruim; mesmo assim, pause o timer
  de backup durante a restauração.

## Histórico

| Data | O que mudou |
|---|---|
| 2026-11-24 | Lab preparado a partir do roteiro do artigo |
| 2026-11-24 | Primeira execução (cenário A uma vez e variante B). Correções depois da execução: RPO pelo `rpo.sql`, pager do psql, comparação de pacotes, parada do server com prazo e pausa do backup durante o DR |
| 2026-11-24 | Reteste do cenário A com o script corrigido: RTO 4 min 37 s, sem intervenção. Corrigida a contagem de envios durante a queda no `dr-validar.ps1` |
