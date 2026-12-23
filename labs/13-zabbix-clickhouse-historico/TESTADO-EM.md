# Testado em 2026-12-07

Os números vêm do registro da execução do dia (medidas, logs e saídas dos scripts), sem arredondar para melhor. Horas de Brasília.

| Item | Valor |
|---|---|
| Hospedeiro | Windows 11, 31,4 GB de RAM (7,8 GB livres com as três VMs ligadas), Windows PowerShell 5.1, VirtualBox 7.2.22, Vagrant 2.4.9 |
| VMs | `zabbix-app` (2 vCPU, 2 GB) e `zabbix-db` (2 vCPU, **3 GB** nas medidas) do lab 01; `ch-historico` (2 vCPU, 3 GB). Ubuntu 24.04, box `bento/ubuntu-24.04` 202510.26.0 |
| Zabbix | **8.0.0** (`2:8.0.0-1+ubuntu24.04`), server, frontend e `zabbix-sql-scripts`; o repositório do 8.0 só tinha essa versão |
| PostgreSQL | 16.15 (`16.15-0ubuntu0.24.04.1`), `shared_buffers` 128 MB (padrão); a atualização de pacotes do provisionador `base` não mudou a versão |
| ClickHouse | série 26.8, build 58.3, canal `lts`, 3 pacotes em `apt-mark hold`; sem ajuste de configuração além da escuta na rede |
| Carga | 3 hosts `l13-serie-01` a `03` (200 itens trapper cada: 80 `contador`, 80 `medidor`, 40 `estado`) e `l13-vivo` (6 itens de 10 s), 30 dias terminando em 07/12 às 16h, 1 valor por minuto: **25.920.000 linhas** (`history_uint` 15.552.000 e `history` 10.368.000) e 432.000 tendências |

**Passos que o teste não exerceu como estão escritos no README:** o snapshot `pre-base-13` (o provisionador `base` já tinha rodado
sem ele); o passo do frontend que liga a API no Super admin (a API do computador de teste já estava ligada); e o usuário `default`
do ClickHouse (não foi conferido se aceita conexão pela rede). O README usa `vagrant`; o teste rodou pelo `vagrant-lab.ps1`.

## Instalação e carga

| O quê | Valor |
|---|---|
| `vagrant up` das duas VMs do lab 01 | ~3 min (o SSH do `zabbix-app` deu `Connection timed out` por algumas dezenas de segundos) |
| Provisionador `base` | `zabbix-db` 43 s, `zabbix-app` 40 s |
| ClickHouse: simulação / instalação / total do script | 3 pacotes e nenhum removido / 17 s / 26 s |
| Esquema (`history_all.sh`, `--ttl 7776000`) | 2 s; 6 tabelas; `MergeTree`, partição por dia, `PRIMARY KEY (itemid, clock_ns)` |
| Carga: calibração de 1 dia / restante / tendências / total | 864.000 linhas em 5 s (86 bytes por linha no PostgreSQL, com índices) / 60 s / 16 s / 83 s |
| Memória do ClickHouse parado | 2.972 MB no total, 482 MB usados |
| Linhas de outros labs em `history` e `history_uint` | 10,87% do total: por isso o disco do PostgreSQL é medido numa cópia só com as linhas `l13` |

## Disco (mesmas linhas, dado gerado)

| | PostgreSQL | ClickHouse |
|---|---|---|
| Cópia só `l13` (25.920.000 linhas) | **2253905920 bytes** (2,10 GiB; 86,96 bytes por linha, com os índices) | **132.309.524 bytes** (126,2 MiB; 5,10 bytes por linha), depois de `OPTIMIZE TABLE ... FINAL` |
| Sem compressão | | 622.080.000 bytes (24 bytes por linha) |
| Tabela inteira, com as linhas de outros labs | 2558083072 bytes | 164.404.712 bytes |
| Relação, cópia contra cópia | | **17,0 vezes** menos; tabela inteira, 15,6 vezes |
| `trends` + `trends_uint` (432.000 linhas sintéticas incluídas) | 17.702.912 + 25.616.384 bytes | não existem |

O dado é **gerado**; ele comprime muito melhor do que a média de um ambiente real. O `OPTIMIZE ... FINAL` não reduziu o disco da cópia `l13`.

## Consultas (ms; mediana, mínimo e máximo; 3 frias e 5 quentes; os dois bancos com 3 GB de RAM)

| Pergunta | PostgreSQL frio | ClickHouse frio | PostgreSQL quente | ClickHouse quente |
|---|---|---|---|---|
| Q1 `history.get`, 1 item, 24 h (1.440 linhas) | 100,6 (76,4 a 144,8) | 315,4 (245,2 a 318,9) | 52,6 (48,1 a 62,5) | 67,5 (61,8 a 77,2) |
| Q2 `history.get`, 1 item, 30 dias (43.200) | 864,5 (854,8 a 946,8) | 1.068,4 (982,7 a 1.355,9) | 799,8 (768,4 a 977,2) | 875,3 (833,5 a 946,7) |
| Q3 `history.get`, 100 itens, 24 h (144.000) | 3.032,0 (2.876,5 a 3.427,2) | 2.802,4 (2.609,0 a 3.468,9) | 2.661,8 (2.552,2 a 2.990,6) | 2.726,3 (2.523,8 a 2.953,7) |
| Q4 SQL direto, média e máximo por item, 7 dias, 600 itens | 3.217,7 (3.196,1 a 3.432,4) | **228,5** (215,0 a 240,8) | 1.396,8 (1.329,4 a 1.444,3) | **153,6** (148,1 a 171,1) |
| Q5 gráfico de 24 h (PNG) | 132,5 (127,6 a 177,0) | 284,6 (116,1 a 293,9) | 71,2 (68,7 a 88,3) | 84,2 (78,1 a 133,7) |
| Q5 gráfico de 72 h (PNG) | 120,0 (108,8 a 135,6) | 314,5 (99,6 a 418,2) | 67,2 (61,7 a 69,1) | 85,6 (78,1 a 141,7) |

- Pelo `history.get`, o tempo está no PHP e no JSON: Q2 quente e Q3 empatam (as faixas se cruzam); no Q2 frio o PostgreSQL é mais rápido (as faixas não se cruzam).
- Gráfico: empate no de 24 h (quente e frio) e no de 72 h a frio (as faixas se cruzam). No de 72 h a quente o PostgreSQL é mais rápido (61,7 a 69,1 contra 78,1 a 141,7 ms: as faixas não se cruzam). Com o Q1 e o Q2 a frio, são três casos piores com o ClickHouse.
- Só no SQL direto (Q4) o ClickHouse é claramente mais rápido: 9,1 vezes a quente e 14,1 vezes a frio.
- "Frio" vale para o banco (reinicia o serviço e esvazia o cache do sistema); o `php-fpm` não é reiniciado entre as repetições.
- Q1 frio no ClickHouse: a primeira consulta depois de reiniciar o serviço é a mais lenta (com ~3 s de espera depois do `ping`, 179 ms e depois 90 ms). A causa interna **não foi confirmada**.
- Uma primeira rodada com o `zabbix-db` a 2 GB, por engano, deu números parecidos (Q2 frio 1.049,5 e quente 871,3 ms no PostgreSQL; disco 2253897728 bytes, 8 KB a menos, origem não conferida); a rodada de 3 GB, acima, é a que vale.

## Troca do histórico e migração

| O quê | Resultado |
|---|---|
| `config-server.ps1 -Ligar` | 9 s; o server loga `retrieving history provider "clickhouse" information` e `history provider "clickhouse" version` com a série 26.8 |
| Depois da troca, sem migrar | `history.get` do item antigo: **0 linhas**; gráfico: "[não há dados]"; os itens vivos gravam no ClickHouse; a tela "Últimos dados" dos itens de série fica vazia nos dois bancos (são trapper com histórico gerado por SQL) |
| Administração > Limpeza de dados | ganha a seção "ClickHouse data storage period", com os 6 tipos em `12s 6d` (90 dias; no 8.0 em português o "s" é semana) |
| Migração oficial (export / import) | 34 s no total, 29,08 milhões de linhas: `history_uint` 12 s + 8 s (CSV de 615.060.146 bytes), `history` 6 s + 4 s (CSV de 355.448.817 bytes) |
| Conferência dos 600 itens `l13-serie` | `history_uint` 15.552.000 linhas, soma 133071916394292 nos dois bancos; `history` 10.368.000 linhas, soma igual com tolerância de 1e-9 relativa |
| Voltar ao PostgreSQL | 9 s; o histórico antigo volta; o que o ClickHouse gravou (10 minutos do item vivo) **não aparece** na tela do PostgreSQL |

## Bordas

| # | Borda | Resultado |
|---|---|---|
| B1 | trends do item novo | `trends` e `trends_uint` continuam no PostgreSQL; o ClickHouse só tem as 6 tabelas `history*` |
| B3 | ClickHouse parado por 180 s | o server não parou; log `ClickHouse database is down: reconnecting in 10 seconds` e depois `ClickHouse database connection re-established`; cache do histórico chegou a 463 valores (0,2% do cache de 16 MB); **sem buraco**: 18 valores por item nos 6 itens; `history.get` devolve erro e `item.get` devolve `lastclock=0` durante a parada |
| B4 | TTL | o padrão do `history_all.sh` é 31 dias; uma linha mais velha que o TTL **não aparece** logo depois do `INSERT`; o `ALTER TABLE ... MODIFY TTL` só aparece na tela depois de reiniciar o `zabbix-server` |
| B5 | housekeeper com 7 dias | apagou 298 e 77 linhas do PostgreSQL por ciclo, nenhuma do histórico gerado `l13-serie`, e **não tocou no ClickHouse**; causa não investigada |
| B6 | ClickHouse do canal `stable` (série 26.11) | o server **recusa subir**: `Unsupported DB! ClickHouse version 26011013 is newer than 26009999`; com `AllowUnsupportedDBVersions=1` sobe com aviso e **grava normalmente** (27 linhas em cada tabela em 80 s); nada além disso foi testado na série 26.11 |
| B7 | tipos e senha | com `value_types="uint,dbl"` o item de texto grava no PostgreSQL, sem aviso; com senha errada o server **não sobe** (`Authentication failed`) e o `history.get` do frontend falha com o mesmo erro |
| B8 | `sortfield=ns` | não dá erro e devolve linhas fora de ordem, diferentes nos dois bancos |

Fora do que foi medido: parada longa do ClickHouse (cache cheio), cluster, TLS, o proxy (não grava no ClickHouse), trends no ClickHouse, e o ClickHouse da série 26.11 além da primeira gravação.
