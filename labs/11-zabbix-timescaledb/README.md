# Lab 11: TimescaleDB no Zabbix 8 (particionamento, compressão e o housekeeper que não acompanha)

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).
> **A migração para o TimescaleDB não tem volta pelo próprio TimescaleDB**: no laboratório a volta
> é o snapshot das VMs (passo 8); fora dele, o `pg_dump`.

Laboratório do **artigo 11**. Liga o **TimescaleDB 2.29.3** (Community Edition) num Zabbix **8.0.0**
que já tem dados, instalado como no lab 01 (pacotes oficiais, server e frontend numa VM, PostgreSQL 16
do Ubuntu em outra), e mede o mesmo banco antes e depois:

| Fase | O que mede |
|---|---|
| PostgreSQL puro | disco da `history_uint` com 45 dias de histórico; o housekeeper apagando linha a linha depois de reduzir o histórico global para 14 dias |
| Migração | `pg_dump`, parada do Zabbix, `schema.sql` do TimescaleDB |
| TimescaleDB | o mesmo corte para 14 dias saindo em fatias inteiras; a compressão; as mesmas consultas nas três fases |

> Os 300 itens de carga são **cadastros, não coleta**: 3 hosts `l11-serie-01..03` com 100 itens
> trapper cada. O histórico deles (45 dias, 1 valor por minuto, 19,4 milhões de linhas) é **gerado por
> SQL** direto no banco. Vale para o volume e para o comportamento do housekeeper e do TimescaleDB, não
> para a taxa de compressão de um dado real, que depende da forma do dado.

> Resultados, tempos e mensagens em [`TESTADO-EM.md`](TESTADO-EM.md).

O passo a passo com as explicações está no artigo
[TimescaleDB no Zabbix 8: particionamento, compressão e o housekeeper que não acompanha](https://esteiralab.com.br/artigos/timescaledb-zabbix-8-compressao-housekeeper/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend e API do Zabbix (VMs do [lab 01](../01-zabbix-8-pacotes/README.md)) | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2. Senha de laboratório | PostgreSQL, papel `zabbix` (o `migrar-app.sh schema` lê a senha do `DBPassword` do `zabbix_server.conf`, nunca a imprime) | `zabbix` | `LAB_SENHA` do [`lab.env.example`](../../lab.env.example) | [PostgreSQL, CREATE ROLE](https://www.postgresql.org/docs/16/sql-createrole.html) |
| 2b. Chave que o laboratório gera | Token da API (usuário `esteiralab-automacao`) | | gerado pelo `criar-acesso-api.ps1` do [lab 04](../04-zabbix-autorregistro/README.md), nunca mostrado | [Zabbix, tokens da API](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/api_tokens) |
| Padrão do Vagrant | SSH nas VMs | `vagrant` | `vagrant ssh <vm>` (chave do Vagrant) | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

**Troque a senha padrão do `Admin` e use outra senha no banco assim que sair do laboratório.**

## O que você precisa

- As VMs **`zabbix-db`** e **`zabbix-app`** do **lab 01**, com o Zabbix 8.0.0 e o PostgreSQL 16 do
  Ubuntu (16.15 ou mais novo). Este lab não cria VM. O `host-01` não é usado.
- **4 GB de RAM** para as duas VMs; uns **6 GB livres na raiz do `zabbix-db`** (histórico gerado,
  cópia da migração, `pg_dump` e WAL) e espaço para os snapshots no hospedeiro.
- Acesso à internet no `zabbix-db` para o repositório da Timescale (packagecloud): três pacotes, ~61 MiB.
- Windows PowerShell 5.1 e o `ssh`/`scp` do Windows.
- Um token da API do Zabbix na variável de usuário `ESTEIRALAB_ZBX_TOKEN`, com `hostgroup.create/get`,
  `host.create/get/delete`, `item.create/get/update/delete` e `history.get` (o papel do lab 04,
  `criar-acesso-api.ps1`, já tem todos). O token é lido a cada chamada (variável de ambiente, `lab.env` ou variável de usuário do Windows) e nunca é mostrado.
- O nome `zabbix.esteiralab.test` apontando para `192.168.56.21` no `hosts` do Windows, e o Admin do
  frontend (a configuração de Limpeza de dados é feita pela tela: o token não tem `housekeeping.*`).

## Versões fixadas (e por quê)

| Pacote | Versão | Motivo |
|---|---|---|
| `timescaledb-2-postgresql-16` e `timescaledb-2-loader-postgresql-16` | `2.29.3~ubuntu24.04-1615` | o Zabbix **8.0.0** vai até a 2.29.X; as 2.30 a 2.32 são suportadas **a partir do 8.0.1** (manual, requisitos). O build `-1615` aceita o PostgreSQL 16.15 ou mais novo (o Ubuntu entregava o 16.15 na data do teste e hoje entrega o 16.16); o `-1616` exige o 16.16 e o `apt` recusa onde o Ubuntu ainda tem o 16.15 |
| `timescaledb-tools` | `0.19.1~ubuntu24.04` | o `timescaledb-tune`, usado só com `--dry-run` |

As três linhas estão em [`versoes.env`](versoes.env), nesta pasta (`TIMESCALEDB_VERSAO`,
`TIMESCALEDB_PACOTE`, `TIMESCALEDB_TOOLS`). Depois de instalar, os três ficam em `apt-mark hold`.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `ps/lab11-comum.ps1` | Funções comuns: comando remoto em base64, cópia de arquivos para `/tmp/l11` nas VMs, API com o token do registro, `tempos.csv`. Saídas em `LAB11_SAIDAS` ou em `saidas/` (fora do Git) |
| `ps/snap.ps1` | Snapshots de `zabbix-db`, `zabbix-app` e `host-01` desligadas (`tirar`, `restaurar`, `apagar`, `listar`); recusa qualquer outra VM |
| `ps/carga.ps1` | `Criar` (grupo "Carga lab 11", 3 hosts `l11-serie-NN`, 300 itens trapper, numérico sem sinal, histórico 90d, tendência 365d), `Contar`, `Historico` (muda o histórico de um item), `ApagarItem` e `Apagar` |
| `ps/consultas.ps1` | As consultas de histórico pela API (`history.get`), 5 rodadas, CSV |
| `vm/estado-db.sh`, `vm/estado-app.sh` | Estado antes de mexer (versões, parâmetros, `settings` de limpeza, tamanhos, disco), só leitura e sem senha |
| `vm/timescaledb-instalar.sh` | `simular` e `instalar`: repositório da Timescale, `apt-get install -s` antes, versão exata, `--no-install-recommends`, `hold`, bibliotecas que o pacote traz. Recusa se a simulação mexer no `postgresql-16` |
| `vm/gerar-historico.sql`, `vm/gerar-tendencias.sql` | O histórico sintético (`generate_series`, 1 valor por minuto em `[ini, fim)`) e as tendências por hora agregadas dele |
| `vm/medir-banco.sh` | Tamanhos (banco, tabela, índices; com o TimescaleDB, `hypertable_detailed_size`, fatias e compressão), tuplas mortas, `min(clock)` por item, jobs e o `df` da raiz |
| `vm/consultas.sh` | As quatro consultas SQL com janelas fixas, mediana de 5, e o `EXPLAIN (ANALYZE, BUFFERS)` |
| `vm/hk-ciclo.sh` | `executar` (`zabbix_server -R housekeeper_execute` e espera a linha de fim do ciclo no log), `esperar` (o ciclo automático) e `log` |
| `vm/migrar-db.sh` | `dump` (`pg_dump -Fc`), `conf` (`conf.d/timescaledb.conf` com `shared_preload_libraries` e a telemetria desligada; `timescaledb-tune --dry-run`; restart) e `extensao` (`CREATE EXTENSION`, versão e licença) |
| `vm/migrar-app.sh` | `parar` (server, nginx, php-fpm), `schema` (o `schema.sql` do TimescaleDB contra o banco na outra VM, cronometrado, com a senha num `.pgpass` temporário) e `subir` |

## Passos

```powershell
cd infra\local
vagrant halt zabbix-db zabbix-app
cd ..\..\labs\11-zabbix-timescaledb\ps
.\snap.ps1 tirar antes-11 -Vms zabbix-db,zabbix-app   # a volta atrás do laboratório
cd ..\..\..\infra\local
vagrant up zabbix-db zabbix-app
.\vagrant-lab.ps1 upload ..\..\labs\11-zabbix-timescaledb\vm /tmp/l11 zabbix-db
.\vagrant-lab.ps1 upload ..\..\labs\11-zabbix-timescaledb\vm /tmp/l11 zabbix-app
```

Os comandos `bash` abaixo rodam nas VMs, com os arquivos de `vm/` copiados para `/tmp/l11` pelos dois
`upload` acima (feitos em `infra\local`, e de novo se você mudar algum arquivo de `vm/`). Entre nas VMs com
`.\vagrant-lab.ps1 ssh zabbix-db` e `.\vagrant-lab.ps1 ssh zabbix-app`, e rode `cd /tmp/l11` antes dos `bash`.

1. **Estado e instalação (sem carregar a extensão).** `sudo bash estado-db.sh` e `sudo bash estado-app.sh`:
   pare se o server não for o 8.0.0 ou o PostgreSQL não for o 16.15 ou mais novo (o Ubuntu 24.04 já entrega o 16.16; o pino `-1615` serve aos dois). No `zabbix-db`,
   `sudo bash timescaledb-instalar.sh simular` e, se a simulação não mexer no `postgresql-16`,
   `sudo bash timescaledb-instalar.sh instalar`.
2. **Carga.** No Windows, `.\carga.ps1 Criar`. No `zabbix-db`, gere **1 dia** para calibrar e depois o resto,
   com `ini` e `fim` em epoch (o fim numa hora cheia):
   `sudo -u postgres psql -X -v ini=<ini> -v fim=<fim> -f /tmp/l11/gerar-historico.sql zabbix`, depois o
   `gerar-tendencias.sql` com a mesma janela e um `ANALYZE`. Meça: `sudo bash medir-banco.sh M1` e
   `sudo bash consultas.sh pg <fim>`; no Windows, `.\consultas.ps1 -Fase pg -Fim <fim>`.
3. **O housekeeper no PostgreSQL.** Suba o server e, em Administração > Limpeza de dados, ligue
   "Substituir o período de histórico do item" com **14d**. No `zabbix-app`,
   `sudo bash hk-ciclo.sh executar` três vezes (o `-R` foi aceito 3,5 min depois do start; o ciclo
   automático só sai 30 min depois). Entre os ciclos, `sudo bash medir-banco.sh hkN`.
4. **Migração.** No `zabbix-db`, `sudo bash migrar-db.sh dump`. No `zabbix-app`,
   `sudo bash migrar-app.sh parar`. No `zabbix-db`, `sudo bash migrar-db.sh conf` e
   `sudo bash migrar-db.sh extensao`. No `zabbix-app`, `sudo bash migrar-app.sh schema` e
   `sudo bash migrar-app.sh subir`. **A compressão roda sozinha logo depois de o server subir**: o
   `schema.sql` liga a compressão com 7 dias.
5. **Medir sem compressão (só para o laboratório).** Para comparar o mesmo dado sem compressão, no
   `zabbix-db`:
   `sudo -u postgres psql -X zabbix -c "select count(decompress_chunk(c, if_compressed => true)) from show_chunks('history_uint') c"`
   (e o mesmo com `trends_uint`), depois `medir-banco.sh` e `consultas.sh`.
6. **O corte no TimescaleDB.** Desligue a compressão no bloco de compressão de Limpeza de dados
   ("Enable compression", no manual) e espere um ciclo do
   housekeeper (`hk-ciclo.sh esperar` ou `executar`): as fatias com mais de 14 dias saem inteiras.
   **A linha do log diz `deleted 0 hist/trends`**: a fatia derrubada não entra na contagem; confira pelo
   `medir-banco.sh` (fatias, linhas, `df`).
7. **A compressão.** Religue a compressão (registros com mais de 7 dias) e rode `hk-ciclo.sh executar`. O housekeeper recria
   os jobs de compressão. Se um job não rodar (`failed to start job`), veja o id em
   `timescaledb_information.jobs` e chame `CALL run_job(<id>);` como `postgres`. Meça de novo.
8. **No fim.** `.\carga.ps1 Apagar` (o grupo "Carga lab 11" sai pelo frontend: o token não tem
   `hostgroup.delete`), `vagrant halt zabbix-db zabbix-app`. Para voltar o banco ao PostgreSQL puro, sem
   o repositório da Timescale: `.\snap.ps1 restaurar antes-11 -Vms zabbix-db,zabbix-app` e
   `.\snap.ps1 apagar antes-11 -Vms zabbix-db,zabbix-app`.

## Avisos

- **A migração para o Zabbix.** Server e frontend ficam parados enquanto o `schema.sql` roda (aqui,
  48 s para ~2 GB). O tempo cresce com o histórico.
- **Não há caminho de volta pelo TimescaleDB.** A volta é o `pg_dump` (no laboratório, o snapshot).
- **Com o override de histórico ligado, o período de cada item deixa de valer**: um item com 3 dias ou
  com 90 dias passa a guardar o global.
- **Não rode `ALTER EXTENSION timescaledb UPDATE`** sem conferir no manual a versão que o seu Zabbix
  suporta. O `hold` segura a atualização do pacote.
- **Vários clones do repositório no mesmo computador:** o vínculo do Vagrant pode ficar fora do
  repositório (variável `ESTEIRALAB_VAGRANT_DOTFILE`); use então `infra\local\vagrant-lab.ps1` no
  lugar de `vagrant` (veja o [README da raiz](../../README.md)). Com um clone só, use o `vagrant`
  comum: os scripts deste lab acham o vínculo em `infra\local\.vagrant`.
