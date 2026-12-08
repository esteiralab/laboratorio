# Testado em

**Situação:** executado em **2026-11-24**, das 19:37 às 20:56 (horário de Brasília).

| Campo | Valor |
|---|---|
| VMs | zabbix-db e zabbix-app com 2 vCPU e 2 GB; host-01 com 1 vCPU e 1 GB (VirtualBox, hospedeiro Windows) |
| Recomendação para o leitor | pelo menos 9 GB de RAM livres no computador para as 3 VMs |
| VirtualBox / Vagrant | 7.2.22 / 2.4.9 |
| Box | bento/ubuntu-24.04 202510.26.0 (Ubuntu 24.04.5, kernel 6.8.0-86) |
| Zabbix (server, frontend, agent2, get) | 8.0.0 (`2:8.0.0-1+ubuntu24.04`, repositório oficial) |
| PostgreSQL | 16.15 (`16.15-0ubuntu0.24.04.1`, pacote do Ubuntu) |
| PHP / nginx | 8.3.6 (`8.3.6-0ubuntu0.24.04.14`) / 1.24.0 |
| Pré-requisitos do frontend | todos OK |

## Consumo medido

`free -m` dentro de cada VM ("usado") e CPU média de 1 minuto (`vmstat 5 12`).

| VM (RAM) | M0, logo depois da instalação | M1, 30 min depois de cadastrar o host-01 |
|---|---|---|
| zabbix-db (2 GB) | 528 MB usados, CPU 0,4%, disco 5,1 GB, banco 79 MB | 546 MB, CPU 0,2%, banco 80 MB |
| zabbix-app (2 GB) | 467 MB usados, CPU 0,5%, disco 4,9 GB | 537 MB, CPU 0,5% |
| host-01 (1 GB) | 341 MB usados, CPU 0,9%, disco 4,7 GB | 351 MB, CPU 1,0% |
| Computador hospedeiro | as 3 VMs ocuparam cerca de 4,1 GB da memória livre | sem mudança |

- Carga do Zabbix no M1: 2 hosts, 268 itens ativos, cerca de 3,3 valores novos por segundo,
  8.107 valores gravados em `history` e `history_uint`.
- A soma do RSS por processo (no `medir.sh`) passa do "usado" porque conta mais de uma vez a
  memória compartilhada (no postgres: 893 MB somados contra 546 MB usados na VM).
- O dimensionamento "Small" da documentação (2 vCPU, 8 GB, 1.000 métricas) é para produção; com
  dois hosts, 2 GB por VM sobram.

## Tempos

| Etapa | Duração |
|---|---|
| `vagrant up` das 3 VMs (box em cache, com `apt upgrade`) | cerca de 5 min por VM |
| PostgreSQL na zabbix-db | 59 s |
| Repositório e pacotes no app (`apt install` dos pacotes: 32 s) | 42 s |
| Import do schema pela rede | 7,9 s |
| Do cadastro do host-01 ao primeiro valor | 14 s |

## Problemas que apareceram (resumo)

- **Primeiro boot de uma VM travado** ("rcu_preempt detected expedited stalls"): desligar e subir
  de novo resolveu. Aconteceu logo depois de atualizar o VirtualBox.
- **`sed` amplo no `zabbix_server.conf` duplica `DBName` e `DBUser`**: no 8.0 elas já vêm prontas;
  troque só `# DBHost=localhost` e `# DBPassword=`.
- **"Database TLS encryption" vem marcado** no assistente do 8.0.
- **O pool do PHP-FPM do 8.0 não traz o fuso** e o **pt_BR não vem instalado**.
- **Grupos de usuários na API são `usergroup.*`**, já desde o 7.0. O `usrgrp.get` do nosso script era um nome errado, e não uma mudança do 8.0 (corrigido em 2026-11-29).
- Erros reproduzidos de propósito, com as mensagens: PostgreSQL só em localhost
  (`Connection refused`), sem linha no `pg_hba.conf` (`no pg_hba.conf entry for host`) e `Server=`
  errado no agente (`connection ... rejected, allowed hosts`). O server se recupera sozinho
  quando o banco volta; o host volta a ficar disponível cerca de 2 minutos depois de corrigir o agente.

## Histórico

| Data | O que mudou |
|---|---|
| 2026-11-24 | Lab preparado a partir do roteiro do artigo |
| 2026-11-24 | Primeira execução completa; README e trechos de configuração atualizados com o que foi testado |
