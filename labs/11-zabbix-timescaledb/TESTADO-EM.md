# Testado em 2026-11-30

Números de bytes acima de 1 bilhão estão escritos sem separador de milhar (por exemplo, 2077924375).

| Item | Valor |
|---|---|
| Hospedeiro | Windows 11, PowerShell 5.1, VirtualBox 7.2.22, Vagrant 2.4.9 |
| VMs | as do lab 01 (`zabbix-app` 2 vCPU e 2 GB, `zabbix-db` 2 vCPU e 2 GB), Ubuntu 24.04, com os dados dos artigos 1 a 10; snapshot "antes-11" das duas |
| Zabbix | **8.0.0** (`2:8.0.0-1+ubuntu24.04`, revisão `c81e276e505`), pacotes oficiais; o repositório do 8.0 só tinha o 8.0.0 em 30/11 |
| Banco | PostgreSQL **16.15** do Ubuntu (`16.15-0ubuntu0.24.04.1`), no `zabbix-db`; `max_worker_processes` 8, `shared_buffers` 128 MB (padrões) |
| TimescaleDB | **2.29.3**, build `~ubuntu24.04-1615`, Community (`SHOW timescaledb.license` = `timescale`), do packagecloud da Timescale; `timescaledb-tools` 0.19.1; os três em `hold` |
| `zabbix_server.conf` | `HousekeepingFrequency`, `MaxHousekeeperDelete` e `AllowUnsupportedDBVersions` no padrão (1, 5000, 0) |

## Instalação e carga

| O quê | Valor |
|---|---|
| Versões no repositório da Timescale | até a 2.32.1; a 2.29.3 em dois builds, `-1615` (PostgreSQL ≥ 16.15) e `-1616` (≥ 16.16) |
| Simulação (`apt-get install -s`) | 3 pacotes novos, nenhuma linha do `postgresql-16` |
| Instalação | 9 s |
| Bibliotecas no pacote | `timescaledb-2.15.0.so` a `timescaledb-2.29.3.so` (e as `-tsl`), 118 scripts de atualização da extensão |
| Carga | 3 hosts `l11-serie-01..03`, 300 itens trapper (histórico 90d, tendência 365d) |
| Histórico gerado | 16/10/2026 17h a 30/11/2026 17h (-03), 1 valor por minuto: **19.440.000 linhas**; calibração (1 dia) 432.000 linhas em 0,93 s; os 44 dias restantes em ~47 s |
| Tendências | 324.000 linhas em 16,2 s |

## Antes: PostgreSQL puro (M1)

| Medida | Bytes |
|---|---|
| Banco | 2077924375 |
| `history_uint` (tabela e índices) | 1917214720 (tabela 1172889600, índices 743.997.440), 22.474.849 linhas |
| `trends_uint` | 30.203.904 |

## O housekeeper no PostgreSQL (M3), histórico global de 90 para 14 dias

| Ciclo (`-R housekeeper_execute`) | Linha do log | Linhas `l11` apagadas | `min(clock)` de cada item |
|---|---|---|---|
| 1 | `deleted 2610941 hist/trends ... in 32.829940 sec` | 72.000 (o resto: ~2,5 milhões de 500 itens apagados num lab anterior; o `MaxHousekeeperDelete`, 5.000 linhas por tarefa da tabela `housekeeper` e por ciclo) | +4 h |
| 2 | `deleted 556000 hist/trends ... in 1.633871 sec` | 72.000 | +4 h |
| 3 | `deleted 72000 hist/trends ... in 0.410098 sec` | 72.000 | +4 h |

- **O teto de 4 × `HousekeepingFrequency` horas por item vale com o override ligado:** 300 itens × 240
  valores = 72.000 por ciclo.
- **Projeção:** 734 h de atraso por item; 4 h apagadas por ciclo de 1 h e 1 h a mais de atraso por hora
  = 3 h líquidas por ciclo: **~245 ciclos, ~10,2 dias** para alcançar o corte.
- Um item com histórico próprio de 3 dias andou as mesmas 4 h por ciclo que os de 90 dias: com o
  override, o período do item não conta.
- **Disco:** a `history_uint` ficou com o mesmo tamanho depois dos ciclos e depois de um `VACUUM`
  (`pages: 0 removed, 143175 remain`, 3.206.968 identificadores mortos removidos, 2 s): 1917272064.
- O `-R housekeeper_execute` foi aceito 3,5 min depois do start do server ("forced execution of the
  housekeeper"); os 30 min de espera valem só para o ciclo automático.

## Migração

| Passo | Valor |
|---|---|
| `pg_dump -Fc` (M4) | 11,2 s, 77.550.611 bytes |
| Parada do Zabbix (M5, do stop ao `server #0 started`) | **48 s** |
| `schema.sql` | 41,5 s, código 0; 6 × `migrating data to chunks` e 8 `WARNING` de "best practices" (a página do manual manda ignorar) |
| Restart do PostgreSQL com `shared_preload_libraries` | 2,5 s |
| `CREATE EXTENSION` | 0,2 s; versão 2.29.3, licença `timescale` |
| Server ao subir | sem recusar a versão (`current database version (mandatory/optional): 08000000/08000000`) |
| `timescaledb-tune --dry-run` | mudaria paralelismo, WAL (`min_wal_size` 512MB), `random_page_cost` 1.1, `max_connections` 25, `autovacuum_max_workers` 10, `jit` off e outros. **Não aplicado** |

## Depois: TimescaleDB

| Fase | `history_uint` | Banco | Observação |
|---|---|---|---|
| M6a, logo depois de subir | 45 fatias, **37 comprimidas**: 1549393920 → 74.293.248 bytes nas comprimidas; hypertable 410.476.544 | 567.827.479 | **a compressão rodou sozinha** segundos depois do start: o `schema.sql` liga a compressão com 7 dias |
| Descompressão (para medir) | 37 fatias em 32.763,8 ms | — | `decompress_chunk` |
| M6b, sem compressão | 45 fatias, 1816223744 (tabela 1022615552, índices 793.608.192) | 1984879639 | já sem 216.000 linhas `l11` e ~3 milhões dos itens apagados |
| M7, corte para 14 dias (o ciclo automático das 21:03:37) | **45 → 15 fatias**, 578.420.736; linhas `l11` 19.224.000 → 5.976.000 | 743.447.575 | linha do log: `deleted 0 hist/trends ... in 0.106685 sec`; raiz da VM **−1,26 GB** |
| M8, compressão religada | 6 de 15 fatias comprimidas: 242.368.512 → 12.189.696 (~20×); total 348.356.608 | 501.136.407 | o job da `trends_uint` falhou ao iniciar (abaixo) |

- **A linha do log diz `deleted 0`** quando o housekeeper derruba fatias: a contagem é de linhas
  apagadas, e a fatia inteira não entra. A prova é o banco: fatias, linhas e `df`.
- **Com a compressão desligada, os 10 jobs de compressão sumiram**; religada, o housekeeper criou jobs
  novos (`history_uint` 1011, `trends_uint` 1018).
- **Job 1018:** `failed to start job Job 1018 ("Columnstore Policy [1018]") failed to start` (XX000).
  `timescaledb.max_background_workers` 16 e `max_worker_processes` 8 (padrão do PostgreSQL): causa
  provável, não confirmada. Resolvido com `CALL run_job(1018)` (83 ms; `trends_uint` 12.967.936 →
  647.168 na fatia comprimida).

## Consultas (mediana de 5, ms)

| Consulta | PostgreSQL (M2) | TimescaleDB sem compressão (M6b) | TimescaleDB 14 dias e compressão (M8) |
|---|---|---|---|
| q1: 1 item, 24 h (SQL / API) | 2,943 / 86,5 | 2,969 / 61 | 4,236 / 106,3 |
| q2: 1 item, 7 dias (SQL / API) | 4,173 / 383,7 | 6,052 / 331,7 | 10,439 / 519,3 |
| q3: média de 300 itens num dia, 10 a 9 dias antes do fim (SQL) | 117,325 | 74,441 | 105,403 (dia comprimido) |
| q4: 300 itens, últimas 2 h (SQL / API) | 14,438 / 1.438,9 | 10,037 / 1.292,3 | 14,482 / 1.660,9 |

A API (`history.get`, do Windows) inclui a rede e o frontend. Com este volume, as consultas ficaram na
mesma ordem de grandeza nas três fases.

## Bordas

| # | Borda | Resultado |
|---|---|---|
| B1 | Item com período próprio (3 dias) | com o override, segue o global: mesmas 4 h por ciclo no PostgreSQL e o mesmo corte no TimescaleDB |
| B2 | Item apagado depois da migração | o gatilho do 8.0 criou a tarefa na tabela `housekeeper`; o ciclo seguinte a consumiu, e as 19.920 linhas de histórico e 1.080 de tendência **ficaram**: saem quando a fatia vencer |
| B3 | Atualizar o TimescaleDB depois | `apt-get -s upgrade`: os dois pacotes da Timescale em "kept back"; candidato 2.32.1 build `-1616` (exige o PostgreSQL 16.16, e o 8.0.0 não suporta a 2.32) |
| B4 | Dado atrasado em fatia comprimida | não testado (corte do roteiro) |
| B5 | Override de histórico desligado com fatias comprimidas | Informação do sistema: "Limpeza de dados / Substituir o período de histórico do item / Essa configuração deve ser ativada, pois as tabelas de histórico contêm blocos compactados." |

## Fim (M9)

Hosts `l11-` e o grupo apagados; `postgresql.conf` e Limpeza de dados como a migração deixou.
`zabbix-app` 461 MB usados de 1.967; `zabbix-db` 540 MB de 1.967. VMs desligadas.

## O que aconteceu fora do previsto

- **A compressão na subida** (M6a): o "TimescaleDB sem compressão" só existiu depois do
  `decompress_chunk`.
- **O `ssh` no `zabbix-app` logo depois do `vagrant up` deu "Connection timed out"** (a interface
  host-only ainda subindo): repetido ~10 s depois, funcionou.
- **`set -o pipefail` com `apt-cache ... | head`** deu SIGPIPE (código 141) e derrubou o script de
  instalação: o `timescaledb-instalar.sh` roda sem `pipefail`.
- **No 8.0.0, o manual online já fala do 8.0.1** (TimescaleDB 2.30 a 2.32 "since Zabbix 8.0.1"),
  que não estava no repositório.
