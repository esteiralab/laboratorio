# Lab 01: Zabbix 8.0 LTS com pacotes oficiais (servidor e frontend numa VM, PostgreSQL em outra)

Laboratório do **artigo 1**. É a instalação como as empresas fazem: pacotes do
repositório oficial do Zabbix, numa VM, com o banco PostgreSQL em outra VM.

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend do Zabbix | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2. Senha de laboratório | PostgreSQL, papel `zabbix` | `zabbix` | `LAB_SENHA` do [`lab.env.example`](../../lab.env.example) | [PostgreSQL, CREATE ROLE](https://www.postgresql.org/docs/16/sql-createrole.html) |
| Padrão do Vagrant | SSH nas VMs | `vagrant` | `vagrant ssh <vm>` (chave do Vagrant; a senha da box é `vagrant`) | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

`<senha>` nos comandos abaixo é a **senha de laboratório**: o valor de `LAB_SENHA` no
[`lab.env.example`](../../lab.env.example) (copie para `lab.env` e use o que estiver lá). Ela só vale
neste laboratório local.

**Troque a senha padrão do `Admin` assim que sair do laboratório**, e use uma senha forte e um cofre de
segredos fora dele. A senha de laboratório da tabela nunca serve fora do laboratório.

> **Testado em 2026-11-24** (Zabbix 8.0.0, PostgreSQL 16.15, Ubuntu 24.04, VirtualBox 7.2.22,
> Vagrant 2.4.9). Resultados, tempos e consumo em [`TESTADO-EM.md`](TESTADO-EM.md).
> Os trechos de configuração em [`config/`](config/) são os que foram usados.

## VMs (em [`infra/local`](../../infra/local/Vagrantfile))

| VM | Papel | IP | vCPU | RAM |
|---|---|---|---|---|
| zabbix-db | PostgreSQL 16 | 192.168.56.22 | 2 | 2 GB |
| zabbix-app | Zabbix server, frontend (nginx + PHP-FPM) e agent2 | 192.168.56.21 | 2 | 2 GB |
| host-01 | Primeiro host monitorado (zabbix-agent2) | 192.168.56.41 | 1 | 1 GB |

Total: 5 GB de RAM. Deixe pelo menos **9 GB livres** no computador antes de subir.
O Vagrant só prepara o básico (fuso, atualização, relógio): **o Zabbix e o PostgreSQL
são instalados à mão**, pelos passos abaixo.

```powershell
cd infra\local
vagrant up zabbix-db zabbix-app host-01
```

Versões: [`infra/local/versoes.env`](../../infra/local/versoes.env) (Zabbix 8.0.0,
PostgreSQL 16 do Ubuntu 24.04, box `bento/ubuntu-24.04` 202510.26.0).

## Passos (modelo)

### 1. zabbix-db: PostgreSQL

```bash
sudo apt install postgresql-16
sudo -u postgres createuser --pwprompt zabbix      # pede a senha duas vezes: use a senha de laboratório
sudo -u postgres createdb -O zabbix -E Unicode -T template0 zabbix
```

Em script, sem prompt: crie o papel sem senha e defina com `ALTER ROLE zabbix PASSWORD '...'`
enviado ao `psql` pela entrada padrão (a senha não fica na linha de comando).

Editar `/etc/postgresql/16/main/postgresql.conf` e `/etc/postgresql/16/main/pg_hba.conf`
como em [`config/postgresql.conf.trecho`](config/postgresql.conf.trecho) e
[`config/pg_hba.conf.trecho`](config/pg_hba.conf.trecho), e então:

```bash
sudo systemctl restart postgresql
ss -ltnp | grep 5432
sudo ufw allow OpenSSH
sudo ufw allow from 192.168.56.21 to any port 5432 proto tcp
sudo ufw enable
```

### 2. zabbix-app: repositório e pacotes

```bash
wget https://repo.zabbix.com/zabbix/8.0/release/ubuntu/pool/main/z/zabbix-release/zabbix-release_latest_8.0+ubuntu24.04_all.deb
sudo dpkg -i zabbix-release_latest_8.0+ubuntu24.04_all.deb
sudo apt update
sudo apt install zabbix-server-pgsql zabbix-frontend-php php8.3-pgsql zabbix-nginx-conf \
  zabbix-sql-scripts zabbix-agent2 zabbix-get postgresql-client-16
sudo apt-mark hold zabbix-server-pgsql zabbix-frontend-php zabbix-nginx-conf zabbix-sql-scripts zabbix-agent2 zabbix-get
```

O `apt-mark hold` impede que um `apt upgrade` leve do 8.0.0 ao 8.0.1 sem planejamento.
Para atualizar de propósito: `apt-mark unhold`, parar o server, atualizar e conferir o log.

### 3. Teste de rede e schema (do zabbix-app)

```bash
# Senha só no ~/.pgpass (600), nunca na linha de comando
echo '192.168.56.22:5432:zabbix:zabbix:<senha>' > ~/.pgpass && chmod 600 ~/.pgpass
pg_isready -h 192.168.56.22
psql -h 192.168.56.22 -U zabbix -c 'select version()'
dpkg -L zabbix-sql-scripts | grep server.sql
zcat /usr/share/zabbix/sql-scripts/postgresql/server.sql.gz | psql -q -h 192.168.56.22 -U zabbix zabbix
rm ~/.pgpass
```

No teste: 230 tabelas, dono `zabbix`, banco com 84 MB, import em 7,9 s pela rede host-only.
A página de download do Zabbix importa com `sudo -u zabbix psql zabbix` porque supõe o banco
na mesma máquina; com o banco separado, o import é feito do app com `psql -h`.

### 4. zabbix-app: server

Editar `/etc/zabbix/zabbix_server.conf` como em [`config/zabbix_server.conf.trecho`](config/zabbix_server.conf.trecho).
No 8.0, `DBName` e `DBUser` já vêm como `zabbix`: só mudam as linhas comentadas
`# DBHost=localhost` e `# DBPassword=` (cuidado com `sed` amplo, que duplica as linhas de exemplo).
O pacote deixa o arquivo com permissão `600 root:root`. Os dois ajustes, em um comando
cada (a senha é lida sem aparecer na tela, e fica só no arquivo; digite a `LAB_SENHA` do `lab.env`):

```bash
sudo sed -i 's/^# DBHost=localhost$/DBHost=192.168.56.22/' /etc/zabbix/zabbix_server.conf
read -rsp 'LAB_SENHA: ' S; echo
sudo sed -i "s|^# DBPassword=\$|DBPassword=$S|" /etc/zabbix/zabbix_server.conf; unset S
sudo grep -E '^(DBHost|DBName|DBUser)=' /etc/zabbix/zabbix_server.conf
sudo grep -c '^DBPassword=.' /etc/zabbix/zabbix_server.conf
```

O primeiro `grep` deve mostrar `DBHost=192.168.56.22`, `DBName=zabbix` e `DBUser=zabbix`; o segundo,
`1`. Se algum não bater, edite à mão como no trecho. Depois:

```bash
sudo systemctl enable --now zabbix-server
sudo tail -n 20 /var/log/zabbix/zabbix_server.log
```

### 5. zabbix-app: frontend

```bash
ls -l /etc/nginx/conf.d/
# editar /etc/zabbix/nginx.conf como em config/nginx.conf.trecho (comando abaixo)
sudo rm /etc/nginx/sites-enabled/default
sudo nginx -t
# fuso: o pool /etc/zabbix/php-fpm.conf do 8.0 não traz a linha; acrescente (config/php-fpm.conf.trecho)
sudo locale-gen pt_BR.UTF-8
sudo systemctl restart nginx php8.3-fpm
sudo ufw allow OpenSSH
sudo ufw allow from 192.168.56.0/24 to any port 80 proto tcp
sudo ufw allow from 192.168.56.0/24 to any port 10051 proto tcp
sudo ufw enable
```

O arquivo do pacote traz as duas linhas **comentadas** e com espaços de alinhamento
(`#        listen          8080;` e `#        server_name     example.com;`). Este `sed` aceita qualquer
quantidade de espaços e as deixa ativas, com a porta 80 e o IP do `zabbix-app`:

```bash
sudo sed -i -E   -e 's/^#[[:space:]]*listen[[:space:]]+8080;/        listen          80;/'   -e 's/^#[[:space:]]*server_name[[:space:]]+example\.com;/        server_name     192.168.56.21;/'   /etc/zabbix/nginx.conf
grep -nE '^[[:space:]]*(listen|server_name)' /etc/zabbix/nginx.conf
```

O `grep` deve mostrar exatamente uma linha `listen          80;` e uma `server_name     192.168.56.21;`.
Se mostrar outra coisa (o texto do pacote mudou), abra o arquivo (`sudo nano /etc/zabbix/nginx.conf`) e troque
à mão as duas linhas comentadas pelas duas do [`config/nginx.conf.trecho`](config/nginx.conf.trecho).
(O `sed` foi escrito contra o texto do pacote descrito no teste, não reexecutado contra o arquivo real.)

Assistente em `http://192.168.56.21/`: banco em `192.168.56.22`, banco e usuário `zabbix`.
No 8.0, **"Database TLS encryption" vem marcado**; no laboratório (rede host-only) ele foi
desmarcado. O PostgreSQL do Ubuntu já sobe com `ssl = on`, então ligar o TLS é um passo pequeno.
O assistente grava `/etc/zabbix/web/zabbix.conf.php` (a pasta da interface tem um link para ele);
gerar esse arquivo a partir do `zabbix.conf.php.example` do pacote tem o mesmo efeito.
No laboratório, o usuário inicial do frontend (`Admin`) fica com a senha padrão. **Fora do laboratório,
troque a senha dele no primeiro login** (ou pela API, `user.update` com `current_passwd`).

### 6. host-01: primeiro host

Repositório como no passo 2, depois:

```bash
sudo apt install zabbix-agent2 && sudo apt-mark hold zabbix-agent2
# editar /etc/zabbix/zabbix_agent2.conf como em config/zabbix_agent2.conf.trecho
sudo systemctl restart zabbix-agent2
sudo ufw allow OpenSSH
sudo ufw allow from 192.168.56.21 to any port 10050 proto tcp
sudo ufw enable
nc -zv 192.168.56.21 10051          # ativo: host-01 -> app
```

No zabbix-app: `zabbix_get -s 192.168.56.41 -k agent.version` (passivo). No frontend,
criar o host `host-01` (interface de agente 192.168.56.41:10050, grupo "Linux servers",
template "Linux by Zabbix agent"); pela API é o `host.create` com os mesmos campos. No teste,
o primeiro valor chegou 14 s depois do cadastro. O host "Zabbix server" (o próprio app)
funciona sem ajuste, com o agent2 local em 127.0.0.1.

Na API, os grupos de usuários são `usergroup.*`, já desde o 7.0. Chamar `usrgrp.*` responde
"Method not found": `usrgrp` é só a forma curta do campo `usrgrpid` e do parâmetro `selectUsrgrps`.

## Medição

[`medir.sh`](medir.sh) mostra memória (total e por processo), CPU (1 minuto), disco e
o tamanho do banco:

```powershell
vagrant upload ..\..\labs\01-zabbix-8-pacotes\medir.sh /tmp/medir.sh zabbix-app
vagrant ssh zabbix-app -c 'sudo bash /tmp/medir.sh M0'
```

## No fim

```powershell
vagrant halt
```

As VMs ficam paradas (não destruídas): o artigo 2 (DR) parte delas.
