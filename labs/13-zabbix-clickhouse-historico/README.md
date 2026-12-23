# Lab 13: ClickHouse como histórico no Zabbix 8 (disco e consulta contra o PostgreSQL)

> **LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

Laboratório do **artigo 13**: [ClickHouse como histórico no Zabbix 8](https://esteiralab.com.br/artigos/zabbix-8-clickhouse-historico/).
Ele coloca o mesmo histórico, **25,9 milhões de valores**, no PostgreSQL do lab 01 e no ClickHouse, e mede:

| Medida | Como sai |
|---|---|
| Disco | bytes de cada banco para as **mesmas linhas** (`pg_total_relation_size` no PostgreSQL, `system.parts` no ClickHouse) |
| Consulta | o mesmo pedido, frio (3 repetições) e quente (5): `history.get` da API, o gráfico do frontend e uma consulta SQL direta |
| Migração | o tempo dos scripts oficiais do Zabbix 8.0 e a conferência de contagem e soma dos dois lados |
| Bordas | trends, ClickHouse fora do ar, TTL, housekeeper, versão fora da faixa, só alguns tipos de valor, senha errada e `sortfield=ns` |

> Os dados são **gerados, não coletados**: 600 itens trapper, um valor por minuto, durante 30 dias
> (`contador` soma acumulada, `medidor` soma de duas senoides com ruído, `estado` alterna poucos valores). A
> compressão que você vai ver vale para esse dado, não é uma promessa para o seu.

Resultados, tempos e mensagens: [`TESTADO-EM.md`](TESTADO-EM.md).

## O que você precisa

- O **lab 01** pronto: as VMs `zabbix-db` e `zabbix-app` com o Zabbix 8.0.0 e o PostgreSQL 16, o frontend
  abrindo em `http://192.168.56.21/`. Este lab cadastra objetos nelas (prefixo `l13-`, grupo "Carga lab 13") e
  grava 25,9 milhões de linhas no PostgreSQL. Ele **muda a memória do `zabbix-db`** e, na troca do histórico, dois
  arquivos de configuração (com cópia de segurança). Tudo isso volta no fim (passo 14).
- **Uma VM nova**, `ch-historico`, do bloco do lab 13 (`vagrant.rb` desta pasta, carregado pelo `Vagrantfile`):

  | VM | Papel | IP | vCPU | RAM |
  |---|---|---|---|---|
  | `ch-historico` | ClickHouse (série 26.8, canal `lts`) | 192.168.56.71 | 2 | 3 GB |

- **9 GB de RAM livres** no computador (as três VMs somam 8 GB; o `zabbix-db` sobe de 2 para 3 GB) e uns
  **20 GB de disco**. O ClickHouse recomenda 8 GB ou mais de RAM até para volume pequeno: aqui são 3 GB, porque é
  um laboratório.
- Windows PowerShell 5.1, VirtualBox 7.2, Vagrant 2.4 e o `ssh` do Windows.
- Internet nas VMs: repositório do Ubuntu, do Zabbix e do ClickHouse (uns 240 MB só do ClickHouse).
- Copie o arquivo de valores: `Copy-Item lab.env.example lab.env` (na raiz do repositório).

**Dois terminais PowerShell.** O `vagrant` roda em `infra\local` (como no lab 01); os scripts
`.\nome.ps1` rodam em `labs\13-zabbix-clickhouse-historico\ps`. Quem mantém várias cópias do repositório e definiu
`ESTEIRALAB_VAGRANT_DOTFILE` usa `infra\local\vagrant-lab.ps1` no lugar de `vagrant` (mesmos argumentos), como diz o
[README da raiz](../../README.md).

## Senhas e usuários (3 níveis)

| Nível | O que é | Valor |
|---|---|---|
| 1. Padrão do programa | login do frontend do Zabbix | `Admin` / `zabbix` ([documentação oficial do Zabbix](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login)) |
| 2. Do laboratório | usuário `zabbix` do ClickHouse e o `zabbix` do PostgreSQL já criado no lab 01 | a `LAB_SENHA` do [`lab.env.example`](../../lab.env.example) |
| 3. Serviço externo | token da API do Zabbix | gerado por `acesso-api.ps1`, só na variável de usuário `ESTEIRALAB_LAB13_TOKEN` (nunca em arquivo) |

Fora do laboratório, troque tudo isso. O usuário `default` do ClickHouse **não é tocado por este lab, e o teste
não conferiu se ele aceita conexão pela rede**: o firewall da VM só libera a porta 8123 para o `zabbix-app` e para o
Windows. Confira o seu e ponha senha nele.

## Versões fixadas (e por quê)

| Pacote | Versão | Motivo |
|---|---|---|
| Zabbix server, frontend e `zabbix-sql-scripts` | `2:8.0.0-1+ubuntu24.04` (os do lab 01) | o pacote `zabbix-sql-scripts` traz os scripts do ClickHouse e da migração |
| `clickhouse-server`, `clickhouse-client`, `clickhouse-common-static` | série **26.8**, build **58.3**, canal **`lts`**, em `apt-mark hold` | o Zabbix 8.0 suporta as séries 26.3 a 26.9. **O canal `stable` está na série 26.11, fora da faixa**: o server recusa subir (borda B6) |

A série e o build ficam em [`versoes.env`](versoes.env) (`CLICKHOUSE_SERIE` e `CLICKHOUSE_BUILD`).

## Arquivos

| Arquivo | Para quê |
|---|---|
| `vagrant.rb`, `versoes.env` | a VM `ch-historico` e a versão do ClickHouse |
| `ps/lab13-comum.ps1` | funções comuns: valores por `scripts/lib/lab-env.ps1`, comando remoto em base64 pela entrada padrão do `ssh`, API com o token, `tempos.csv`. Saídas em `LAB13_SAIDAS` ou em `saidas\lab13` (fora do Git) |
| `ps/estado.ps1` | só leitura: versões, contagens, o que sobrou de outros labs, disco e memória (`free -m`) de cada VM |
| `ps/snap.ps1`, `ps/memoria.ps1` | snapshots (`tirar`, `restaurar`, `apagar`, `listar`) e memória das VMs; só as três VMs do lab, desligadas |
| `ps/acesso-api.ps1` | confere a API, cria o token "lab13" do `Admin` (30 dias) e o grava na variável `ESTEIRALAB_LAB13_TOKEN`; `-Apagar` no fim |
| `ps/ch-instalar.ps1` | instala o ClickHouse (simula antes) e cria banco e usuário `zabbix`; com `-Esquema`, cria as 6 tabelas com TTL de 90 dias |
| `ps/carga.ps1` | `-Criar` (cadastra e gera o histórico e as tendências), `-Contar`, `-Vivo ligar` ou `desligar`, `-Apagar` |
| `ps/medir.ps1` | `-Fase pg` ou `-Fase ch`: disco e as cinco perguntas, frio e quente; grava `medidas-<fase>.csv` e `disco-<fase>.txt` |
| `ps/config-server.ps1` | `-Ligar` põe o `HistoryProvider` no server e o `$HISTORY_PROVIDERS` no frontend; `-Desligar` tira os dois |
| `ps/migrar-historico.ps1` | exporta do PostgreSQL e importa no ClickHouse com os scripts oficiais, e confere contagem e soma |
| `ps/consultar.ps1` | só leitura: o que a API devolve para o item antigo e para os itens vivos |
| `ps/bordas.ps1` | `-Borda 1` a `8` (veja os avisos) |
| `ps/investigar-q1.ps1` | a investigação da consulta fria mais lenta no ClickHouse (opcional) |
| `vm/*.sh`, `vm/*.sql` | o que roda **dentro** das VMs; os `.ps1` enviam. Os scripts que criam credencial ou apagam dado exigem o marcador `/etc/esteiralab-lab` |

## Passos

Cada passo diz onde roda e o que esperar. Os tempos são os do teste.

1. **VM nova** (em `infra\local`): `vagrant up ch-historico`. Esperado: `vagrant status` mostra `ch-historico` em `running`.
2. **Marcador de laboratório nas VMs do lab 01.** Ligue as duas (`vagrant up zabbix-db zabbix-app`) e confira:
   ```powershell
   vagrant ssh zabbix-db -c 'test -f /etc/esteiralab-lab && echo marcador-ok || echo sem-marcador'
   vagrant ssh zabbix-app -c 'test -f /etc/esteiralab-lab && echo marcador-ok || echo sem-marcador'
   ```
   Se as duas disserem `marcador-ok`, pule para o passo 3. Se faltar, o provisionador `base` coloca o marcador **e roda
   `apt upgrade`**, que não tem volta. Por isso, antes dele: `vagrant halt zabbix-db zabbix-app`, depois, em `ps`,
   `.\snap.ps1 tirar pre-base-13 -Vms zabbix-db,zabbix-app`, depois `vagrant up zabbix-db zabbix-app` e
   `vagrant provision zabbix-db --provision-with base` (e o mesmo para o `zabbix-app`), e repita a conferência.
   *No teste, este passo foi feito sem o snapshot `pre-base-13`; o provisionador levou 43 s no `zabbix-db` e 40 s no `zabbix-app`.*
3. **Snapshot `antes-13` e 3 GB de RAM no `zabbix-db`.** Desligue as duas (`vagrant halt zabbix-db zabbix-app`, em `infra\local`) e, em `ps`:
   ```powershell
   .\snap.ps1 tirar antes-13 -Vms zabbix-db,zabbix-app
   .\memoria.ps1 -Vm zabbix-db -MB 3072
   ```
   **Ligue o `zabbix-db` pelo VirtualBox, e não pelo `vagrant up`:** o `vagrant up` reaplica os 2.048 MB do
   `Vagrantfile` por cima do que você acabou de mudar (erro 8 do teste). O `zabbix-app` pode subir pelo Vagrant.
   ```powershell
   & "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe" startvm esteiralab-zabbix-db --type headless
   ```
   E, no terminal da pasta `infra\local`:
   ```powershell
   vagrant up zabbix-app
   ```
   (Se você mudou o prefixo das VMs, troque `esteiralab-` pelo seu.) **Confira a memória antes de medir:**
   `.\estado.ps1 -Vm zabbix-db` (em `ps`) deve mostrar no `free -m` um total de uns **2.970 MB**. Com os 2 GB do `Vagrantfile`
   ele mostra uns 1.970 MB (1.967 no teste), e a medida do PostgreSQL não é a mesma.
4. **Acesso à API** (em `ps`). **No lab 01 novo a API vem desligada**, inclusive para o Super admin. Ligue no frontend:
   *Usuários > Papéis de usuário > Super admin role*, no campo "Acesso à API" marque "Habilitado", em "Métodos da API" escolha
   **Allow list** (lista de permissão) e escreva `*`, que libera todos os métodos (com **Deny list** valeria o contrário), e salve. Depois: `.\acesso-api.ps1`. Esperado: `token gravado (64 caracteres) e a API respondendo`.
   Se aparecer "No permissions to call the method", a API ainda está desligada.
   *No teste a API do computador já estava ligada; este passo vem do manual do 8.0 e não foi exercido.*
5. **ClickHouse** (em `ps`): `.\ch-instalar.ps1` (leva uns 30 s). Esperado: `simulação: 3 pacotes a instalar, 0 a remover`,
   `versão:` com a série 26.8, `escuta: 0.0.0.0:8123` e `ping local: Ok.`. Depois, com a VM desligada (`vagrant halt ch-historico`),
   `.\snap.ps1 tirar limpo-13 -Vms ch-historico` e ligue de novo (`vagrant up ch-historico`). O `limpo-13` serve para repetir a
   migração sem reinstalar e é **necessário para a borda B6** (passo 13).
6. **Esquema** (em `ps`): `.\ch-instalar.ps1 -Esquema`. Esperado: as 6 tabelas (`history`, `history_json`, `history_log`,
   `history_str`, `history_text`, `history_uint`) e o `TTL clock_ns + toIntervalSecond(7776000)` (90 dias; o padrão do
   Zabbix é 31 dias e apagaria o histórico do lab em poucos dias).
7. **Carga** (em `ps`): `.\carga.ps1 -Criar` (uns 90 s) e `.\carga.ps1 -Contar`. Esperado: `history_uint` 15.552.000 e `history`
   10.368.000 linhas `l13`, `trends` 172.800 e `trends_uint` 259.200.
8. **Medidas com o PostgreSQL puro** (em `ps`): `.\medir.ps1 -Fase pg` (uns 4 minutos). Esperado: `disco-pg.txt` e
   `medidas-pg.csv` nas saídas. Se as linhas de outros labs passarem de 1% do total, o script mede o disco numa cópia só
   com as linhas `l13` e a apaga.
9. **Trocar o histórico sem migrar** (em `ps`): `.\config-server.ps1 -Ligar` (uns 10 s), `.\carga.ps1 -Vivo ligar`, espere 2 minutos e
   rode `.\consultar.ps1`. Esperado: no log, `history provider "clickhouse" version` com a série 26.8; o item antigo com
   **0 linhas** (o histórico continua no PostgreSQL, mas o Zabbix deixou de olhar para lá); os itens vivos com valores novos.
10. **Migrar** (em `ps`): `.\migrar-historico.ps1` (uns 35 s). Esperado: o `tempo` de cada etapa e, no fim, `history_uint ... IGUAL`
    e `history ... IGUAL`. Rode `.\consultar.ps1` de novo: o item antigo volta a ter linhas.
11. **Medidas com o ClickHouse** (em `ps`): `.\medir.ps1 -Fase ch`. Esperado: `disco-ch.txt` e `medidas-ch.csv` (o disco é medido antes e
    depois de `OPTIMIZE TABLE ... FINAL`).
12. **Voltar ao PostgreSQL** (opcional, em `ps`): `.\config-server.ps1 -Desligar`, `.\consultar.ps1`; para voltar ao ClickHouse, `-Ligar`
    (a configuração é arquivo, não banco). Os valores que o ClickHouse recebeu **não voltam** para o PostgreSQL.
13. **Bordas** (opcional, uma por vez, em `ps`): `.\bordas.ps1 -Borda 1` (trends), `-Borda 3 -ConfirmarVm ch-historico` (ClickHouse
    parado por 3 minutos), `-Borda 4 -ConfirmarVm ch-historico` (TTL), `-Borda 7 -ConfirmarVm zabbix-app`, `-Borda 8`. A `-Borda 5 -ConfirmarVm zabbix-db`
    **apaga linhas do PostgreSQL**; a `-Borda 6` instala o ClickHouse do canal `stable` (uns 273 MB de pacotes), em execuções separadas, cada uma
    com `-Borda 6 -ConfirmarVm ch-historico` e uma destas etapas, nesta ordem: `-Etapa preparar`, `-Etapa testar` e `-Etapa voltar`
    (`-Etapa refazer` repete o `testar`). A etapa `preparar` tira sozinha o snapshot `completo-13` (ClickHouse 26.8 com o histórico migrado) e volta ao
    `limpo-13`; a etapa `voltar` restaura o `completo-13`. Para a B6, faça antes os passos 6 a 11.
14. **No fim** (em `ps`): `.\config-server.ps1 -Desligar`, `.\carga.ps1 -Apagar`, `.\acesso-api.ps1 -Apagar` (com o server ainda no ar, para o
    token sair do Zabbix). Depois `vagrant halt zabbix-db zabbix-app ch-historico` e, em `ps`, `.\snap.ps1 restaurar antes-13 -Vms zabbix-db,zabbix-app`
    (devolve o banco e a memória de antes) e `.\snap.ps1 apagar antes-13 -Vms zabbix-db,zabbix-app`. Por fim `vagrant destroy ch-historico` e, se
    tirou o `pre-base-13`, `.\snap.ps1 apagar pre-base-13 -Vms zabbix-db,zabbix-app`.

## Se der erro (os do teste)

| Mensagem ou sintoma | Causa | O que fazer |
|---|---|---|
| `ssh: connect to host 192.168.56.21 port 22: Connection timed out` logo depois do `vagrant up` | a rede host-only da VM ainda não respondia | espere uns 30 s e repita |
| `VM fora do lab 13: zabbix-db,zabbix-app` | o PowerShell 5.1 entrega a lista com vírgula como uma string só quando se usa `powershell -File` | o `snap.ps1` já separa por vírgula; rode como `.\snap.ps1 ...` |
| `Falhou na ch-historico (código 141)` | o `head` fecha o pipe e o `set -o pipefail` vira falha | já corrigido nos scripts; se você mexer no `.sh`, use `sed -n '1,20p'` |
| `chart.php` devolve sempre a última hora, ou um PNG de uns 2 KB | sem `profileIdx` e `profileIdx2` o `chart.php` ignora `from` e `to`; o `Invoke-WebRequest` do 5.1 não guarda o cookie de sessão | o `medir.ps1` já usa o `curl.exe` com os dois parâmetros |
| o `ssh` devolve o próprio texto em base64 e sai com código 0 | a linha de comando do Windows é cortada perto de 8 KB | os scripts mandam o texto pela entrada padrão |
| o server não sobe depois de `AllowUnsupportedDBVersions=1   # comentário` | o `zabbix_server.conf` não aceita comentário no fim da linha de parâmetro | ponha o parâmetro sozinho na linha |
| a medida do PostgreSQL saiu com 2 GB de RAM | o `vagrant up` reaplicou a memória do `Vagrantfile` | passo 3: ligue o `zabbix-db` pelo `VBoxManage` e confira o `free -m` |

## Avisos

- **Trends não vão para o ClickHouse.** O Zabbix grava `trends` e `trends_uint` no PostgreSQL, mesmo com o histórico no ClickHouse.
- **O housekeeper não limpa o ClickHouse.** Quem apaga é o TTL da tabela (31 dias no padrão do Zabbix; 90 dias neste lab).
- **O server confere a versão do ClickHouse na partida.** Fora da faixa 26.3 a 26.9, ele recusa subir.
- **Server e frontend precisam dos mesmos tipos** em `HistoryProvider` e `$HISTORY_PROVIDERS`.
- **Sem criptografia** entre server, frontend e ClickHouse: a rede é host-only. Fora do laboratório, use as opções `ssl_*` do
  `HistoryProvider`.
- **Memória:** o ClickHouse recomenda 8 GB ou mais; o laboratório usa 3 GB.
- **No computador de quem mantém várias cópias**, use `infra\local\vagrant-lab.ps1` no lugar de `vagrant`.
