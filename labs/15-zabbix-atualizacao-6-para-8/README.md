# Lab 15: atualizar o Zabbix 6.0 LTS direto para o 8.0 LTS (banco, proxy e o que quebrou)

Laboratório do **artigo 15**. Monta um Zabbix **6.0.49** como o do lab 01 (pacotes oficiais, server e
frontend numa VM, PostgreSQL 16 em outra, `apt-mark hold` e o `nginx.conf` editado à mão), com um
proxy 6.0 (SQLite3, PSK), 30 hosts de carga, um template padrão mexido, papéis, uma ação com macros
antigas, um webhook antigo, itens e gatilhos que o 8.0 não aceita e uma semana de histórico gerado.
Depois atualiza **direto para o 8.0.0**, sem passar pelo 7.0, pelo procedimento oficial, e registra o
que quebra, com a mensagem. No fim, mede a janela em que o proxy 6.0 fica sem mandar dado e testa a
volta atrás por `pg_restore` e por snapshot.

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS (a PSK do proxy é a
> exceção), sem alta disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que
> muda do laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend e API do Zabbix | `Admin` | `zabbix` (este lab **não troca** a senha do `Admin`; **troque-a fora do laboratório**) | [Zabbix, primeiro login](https://www.zabbix.com/documentation/6.0/en/manual/quickstart/login) |
| 2. Senha de laboratório | PostgreSQL, papéis `zabbix` e `zbx_monitor` | `zabbix`, `zbx_monitor` | `LAB_SENHA` do [`lab.env.example`](../../lab.env.example) | [PostgreSQL, CREATE ROLE](https://www.postgresql.org/docs/16/sql-createrole.html) |
| 2. Senha de laboratório | Usuários do Zabbix criados por `zbx-api.ps1 configurar` | `ops`, `leitura`, `api-integra` | `LAB_SENHA` | [Zabbix, usuários](https://www.zabbix.com/documentation/6.0/en/manual/web_interface/frontend_sections/administration/users) |
| 2b. Chave que o laboratório gera | PSK do proxy ativo | identidade `PSK-upg-proxy` | `zbx-api.ps1 psk` (32 bytes em hexadecimal, o mesmo que `openssl rand -hex 32`); fica em `saidas\lab15\`, que o Git ignora | [Zabbix, chaves pré-compartilhadas](https://www.zabbix.com/documentation/6.0/en/manual/encryption/using_pre_shared_keys) |
| Gerado na hora | Token de API do `Admin` | (token) | `zbx-api.ps1 inicial` grava **só** na variável de usuário `ESTEIRALAB_LAB15_TOKEN` (validade de 72 h) e `zbx-api.ps1 apagar` a apaga, no Zabbix e na variável | [Zabbix, tokens de API](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/api_tokens) |
| Padrão do Vagrant | SSH nas VMs | `vagrant` | chave do Vagrant; a senha da box é `vagrant` | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

Copie o [`lab.env.example`](../../lab.env.example) para `lab.env` (na raiz do repositório): os scripts leem a
`LAB_SENHA` de lá. A senha só vale neste laboratório local. Nesta tabela e nos passos, `<senha de laboratório>`
é esse valor. O token de API não aparece na tela nem em arquivo: nunca cole o valor num chat ou num commit.

## Aviso nas VMs e o marcador

Toda VM criada pelo Vagrant mostra "LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO" a cada login e ganha o arquivo
`/etc/esteiralab-lab`. Os scripts de `vm/` deste lab (todos, porque criam credencial, atualizam ou apagam
dado) **param** com a mensagem `PAROU` e código 3 se a máquina não tem esse marcador. Para forçar numa VM
descartável, de propósito: `sudo LAB_IGNORAR_MARCADOR=sim bash <script>`. VM criada antes do marcador:
`vagrant provision <vm> --provision-with base`.

> Os 30 hosts de carga são **30 cadastros lendo dois agentes** (20 no agent2 do `upg-db`, 10 no do
> `upg-proxy`), não 30 máquinas. Valem para o volume de itens e o tamanho do banco (2,2 GB), não para o
> comportamento de 30 servidores.

> Resultados, tempos, consumo e mensagens em [`TESTADO-EM.md`](TESTADO-EM.md).

## O que você precisa

- VirtualBox 7.2 e Vagrant 2.4, a box `bento/ubuntu-24.04` e **5 GB de RAM** para as três VMs.
- Uns **20 GB** de disco: as três VMs, o banco de 2,2 GB, o dump e o snapshot.
- Windows PowerShell 5.1 (API e snapshots) e um shell com `ssh` (o Git Bash serve).
- O `lab.env` (cópia do `lab.env.example`) com a senha de laboratório. A PSK do proxy e o token de API
  são gerados por `zbx-api.ps1 psk` e `zbx-api.ps1 inicial`: a PSK fica em `saidas\lab15\gerados.env`
  (ignorado pelo Git; outro arquivo: parâmetro `-Gerados` ou variável `LAB15_GERADOS`), e o token, só na
  variável de usuário. Nada disso é mostrado na tela.
- **Se você já fez o lab 08**, as três VMs `upg-*` dele têm os mesmos nomes e IPs: desligue-as e destrua-as
  antes (`vagrant destroy upg-db upg-app upg-proxy`, na pasta `infra\local`). Só um dos dois labs de
  atualização existe por vez. **Não rode com outro lab ligado.**

## VMs

| VM (VirtualBox) | Papel | IP | vCPU | RAM |
|---|---|---|---|---|
| `esteiralab-upg-app` | server e frontend (nginx + PHP-FPM 8.3), agent2 | 192.168.56.31 | 2 | 2 GB |
| `esteiralab-upg-db` | PostgreSQL 16, agent2 (fica no 6.0 até o fim, de propósito) | 192.168.56.32 | 2 | 2 GB |
| `esteiralab-upg-proxy` | proxy ativo com SQLite3 e PSK, agent2 | 192.168.56.33 | 1 | 1 GB |

As três têm `autostart: false`: um `vagrant up` sem nome não as sobe. Use sempre os nomes.

## Portas e firewall (`ufw`) de cada VM

Todas as VMs ligam o `ufw` com a política padrão (entrada negada, saída liberada) e abrem só o que a tabela
mostra. A rede é a host-only `192.168.56.0/24` do VirtualBox.

| VM | Porta | Quem pode chegar | Para quê |
|---|---|---|---|
| `upg-app` (.31) | 22/tcp (`OpenSSH`) | qualquer origem (a rede host-only) | SSH do Vagrant e o seu; a regra é criada **antes** de ligar o `ufw`, para não perder o acesso |
| `upg-app` (.31) | 80/tcp | `192.168.56.0/24` | frontend; é por aqui também que a API (`/api_jsonrpc.php`) é chamada |
| `upg-app` (.31) | 10051/tcp | `192.168.56.0/24` | o **proxy ativo** conecta no server para mandar os valores e pedir a configuração |
| `upg-db` (.32) | 22/tcp (`OpenSSH`) | qualquer origem | SSH |
| `upg-db` (.32) | 5432/tcp | só `192.168.56.31` | PostgreSQL: só o `upg-app` conecta |
| `upg-db` (.32) | 10050/tcp | só `192.168.56.31` | o server consulta o agent2 do banco (modo passivo): `upg-db` e 20 dos hosts de carga |
| `upg-proxy` (.33) | 22/tcp (`OpenSSH`) | qualquer origem | SSH |
| `upg-proxy` (.33) | 10050/tcp | só `192.168.56.33` (a própria VM) | o proxy consulta o agent2 local (modo passivo): `upg-proxy` e 10 dos hosts de carga |

A conexão do proxy para o server (`192.168.56.31:10051`) é de saída do proxy e não precisa de regra
no `upg-proxy`. O agent2 do `upg-app` fala só com o server dentro da própria VM (`127.0.0.1`).

## Arquivos

| Arquivo | Para quê |
|---|---|
| `versoes.env` | Versões: `ZABBIX60_VERSAO=6.0.49`, `ZABBIX80_DESTINO=8.0.0` e a URL do pacote de templates do 8.0 |
| `vm/comum.sh` | Funções comuns; o instalador do repositório do 6.0 (estrutura antiga, `.../zabbix/6.0/ubuntu/`, sem `release/`) |
| `vm/db-60.sh`, `vm/app-60.sh`, `vm/proxy-60.sh` | O 6.0.49 como no lab 01, com as senhas pela entrada padrão |
| `vm/popular.sh` | Gera N dias de histórico e tendências para os hosts de carga (server parado) |
| `vm/pre-checagem.sql` | A leitura de antes de atualizar: versões, tamanho do banco, protótipos de host (7.4), mídia "Push notification", ações com macros removidas, papéis de API com lista vazia, funções com barra invertida, grupos com hosts e templates, chaves primárias do histórico |
| `vm/atualizar-app.sh` | O procedimento oficial em etapas (`backup`, `parar`, `repo`, `com-hold`, `pacotes`, `conserto-agent2`, `subir`, `hold`), com a hora de cada uma |
| `vm/atualizar-proxy.sh` | Proxy e agent2 (e os plugins) do 6.0 para o 8.0 (o SQLite é apagado e recriado) |
| `vm/janela-proxy.sh` | A janela do proxy: conta, minuto a minuto, os valores dos hosts do proxy no banco |
| `vm/medir.sh` | Memória, CPU, disco, tamanho das tabelas e `dbversion` |
| `ps/zbx-api.ps1` | API: `psk`, `inicial`, `apagar`, `configurar` (o 6.0 do Dia 0), `descobrir`, `retrato` de um template e `importar` (regras da tela ou do pacote; `-SemPaineis`) |
| `ps/api-legado-60.ps1` | Um "script de cliente" no estilo do 6.0; com `-Isolado`, entra do jeito do 8.0 e roda cada chamada antiga sozinha; com `-Corrigido`, o mesmo do jeito que o 8.0 aceita (**não** roda no 6.0: o `Bearer` só existe do 6.4 em diante) |
| `ps/snap.ps1` | Snapshots das três VMs (recusa qualquer VM que não seja `upg-*`) |

## Preparar as VMs

```powershell
cd infra\local
vagrant up upg-db upg-app upg-proxy
New-Item -ItemType Directory -Force ..\..\saidas\lab15 | Out-Null
vagrant ssh-config upg-db upg-app upg-proxy | Out-File -Encoding ascii ..\..\saidas\lab15\ssh.cfg
# copie os scripts de vm\ para ~/lab15/ nas três VMs (o /tmp some no boot):
foreach ($vm in 'upg-db', 'upg-app', 'upg-proxy') {
  ssh -F ..\..\saidas\lab15\ssh.cfg $vm 'mkdir -p ~/lab15'
  foreach ($f in Get-ChildItem ..\..\labs\15-zabbix-atualizacao-6-para-8\vm -File) {
    scp -F ..\..\saidas\lab15\ssh.cfg $f.FullName "${vm}:lab15/"
  }
}
```

Se o `vagrant up` travar no boot de uma VM (a tela do VirtualBox mostra `rcu: INFO: rcu_preempt
detected stalls` ou o comando termina em *timeout*), é um travamento do convidado, não do lab: rode
`vagrant halt -f <vm>` e depois `vagrant up <vm>` de novo; se a VM subir sem o marcador
`/etc/esteiralab-lab`, rode também `vagrant provision <vm> --provision-with base` e refaça o
`ssh-config` acima (a chave SSH da VM muda).

Daqui em diante, **todos os comandos `ssh` e `scp` rodam a partir da raiz do repositório**, com
`-F saidas\lab15\ssh.cfg` e o nome da VM (`upg-db`, `upg-app` ou `upg-proxy`). Para entrar numa VM
e rodar comandos à mão: `ssh -F saidas\lab15\ssh.cfg upg-db`. Cada passo abaixo diz **em qual VM** roda.

> **Pegadinha do PowerShell 5.1:** ao mandar texto por um pipe (`"..." | ssh ...`), ele pode colocar um
> BOM (3 bytes) no começo. Os scripts de `vm/` tiram o BOM das senhas e da PSK que leem; se você
> montar um comando seu, rode antes `$OutputEncoding = New-Object System.Text.UTF8Encoding($false)` ou
> use o Git Bash. E comando remoto com aspas dentro do PowerShell 5.1 também quebra: prefira o Git Bash.

## Passos

Os scripts `db-60.sh`, `app-60.sh` e `proxy-60.sh` leem os segredos **pela entrada padrão**, uma linha cada.
No PowerShell, a partir da raiz do repositório (o `upg-db` lê duas linhas: a senha do papel `zabbix` e a do
`zbx_monitor`):

```powershell
. .\scripts\lib\lab-env.ps1
$s = Get-LabValor -Nome LAB_SENHA
.\labs\15-zabbix-atualizacao-6-para-8\ps\zbx-api.ps1 psk
"$s`n$s`n" | ssh -F saidas\lab15\ssh.cfg upg-db 'sudo bash ~/lab15/db-60.sh 6.0.49'
"$s`n"     | ssh -F saidas\lab15\ssh.cfg upg-app 'sudo bash ~/lab15/app-60.sh 6.0.49'
Get-Content saidas\lab15\proxy.psk | ssh -F saidas\lab15\ssh.cfg upg-proxy 'sudo bash ~/lab15/proxy-60.sh 6.0.49'
```

### Dia 0: o 6.0

1. Os três comandos acima (banco, app e proxy), nessa ordem. O `app-60.sh` importa o esquema do 6.0 e roda
   um `ANALYZE`: sem ele, o primeiro `host.create` com template pode passar de 2 minutos.
2. `zbx-api.ps1 inicial` (cria o token), `zbx-api.ps1 configurar` (proxy, hosts, usuários, papéis, ação,
   webhook e as armadilhas do 6.0) e `zbx-api.ps1 descobrir` (cria os itens das regras de descoberta;
   espere eles aparecerem antes do `popular.sh`, ou o banco fica menor).
3. O histórico, com o server parado (o `popular.sh` roda **no `upg-db`**, que é quem escreve no banco):
   ```powershell
   ssh -F saidas\lab15\ssh.cfg upg-app 'sudo systemctl stop zabbix-server'
   ssh -F saidas\lab15\ssh.cfg upg-db 'sudo bash ~/lab15/popular.sh 7'
   ssh -F saidas\lab15\ssh.cfg upg-app 'sudo systemctl start zabbix-server'
   ```
4. Espere uns 100 s e rode `sudo bash ~/lab15/medir.sh M1` em cada VM (a medida do "antes").
5. A leitura do banco, **no `upg-db`** (o usuário `postgres` não lê o seu `~`, por isso o arquivo entra
   pela entrada padrão):
   ```bash
   sudo -u postgres psql -d zabbix < ~/lab15/pre-checagem.sql
   ```
6. Desligue (`vagrant halt upg-db upg-app upg-proxy`, na pasta `infra\local`) e tire o snapshot
   `.\labs\15-zabbix-atualizacao-6-para-8\ps\snap.ps1 tirar antes-15`. Ligue as três de novo
   (`vagrant up ...`) e espere o server voltar.

### Dia 1: a atualização

1. **Antes:** `.\labs\15-zabbix-atualizacao-6-para-8\ps\api-legado-60.ps1` (o script de cliente do estilo 6.0:
   tudo funciona). Anote as horas.
2. **O que se faz com o server parado, no `upg-app`** (`ssh -F saidas\lab15\ssh.cfg upg-app`, e
   `sudo bash ~/lab15/atualizar-app.sh <etapa>`): `backup`, depois `parar` (o relógio do "fora do ar" começa).
3. **O dump, no `upg-db`**, logo depois de parar:
   ```bash
   sudo -u postgres pg_dump -Fc -f /var/tmp/zabbix-60.dump zabbix
   ls -l /var/tmp/zabbix-60.dump
   ```
   Copie o dump para fora da VM. Ele contém a PSK do proxy e os hashes das senhas: guarde-o fora do
   repositório.
4. `atualizar-app.sh repo` (o `zabbix-release` do 8.0), `com-hold` (falha de propósito: o `hold` do lab 01),
   `pacotes` (tira o `hold`, atualiza e instala o `zabbix-nginx-conf`) e `conserto-agent2`. **O `pacotes`
   deixa o agent2 em "iF" até o `conserto-agent2`**, porque o plugin do MongoDB (`zabbix-agent2-plugin-mongodb`)
   do 6.0 vem instalado junto e não está na lista do `--only-upgrade`.
5. **O nginx (a pasta do frontend mudou no 7.2):** edite o arquivo real, `/etc/zabbix/nginx.conf`, não o
   link simbólico `/etc/nginx/conf.d/zabbix.conf` (o `sed -i` troca o link por um arquivo comum). Troque o
   caminho nas 4 linhas e aumente o limite de envio, para importar os templates do 8.0:
   ```bash
   sudo sed -i -E 's#/usr/share/zabbix([;$])#/usr/share/zabbix/ui\1#' /etc/zabbix/nginx.conf
   sudo sed -i -E 's#^([[:space:]]*)(root[[:space:]]+/usr/share/zabbix/ui;)#\1client_max_body_size 8m;\n\1\2#' /etc/zabbix/nginx.conf
   sudo nginx -t && sudo systemctl restart nginx php8.3-fpm
   ```
6. `atualizar-app.sh subir` (a conversão do banco; olhe o log em outra sessão:
   `sudo tail -f /var/log/zabbix/zabbix_server.log`) e `hold`.
7. **O que quebrou:** `ps\api-legado-60.ps1` (sem opção, e com `-Isolado`); a ação com as macros antigas, o
   webhook e o `zabbix[history]` (olhe a tabela `alerts` e os itens não suportados no frontend).
8. **A janela do proxy:** o proxy 6.0 fica ligado, mandando para o server 8.0, por cerca de 30 minutos. Para
   contar o que chegou, no `upg-db`, com os dois instantes em `epoch` (do server 8.0 pronto ao início da
   atualização do proxy): `sudo bash ~/lab15/janela-proxy.sh <início> <fim>`.
9. **O proxy:** `sudo bash ~/lab15/atualizar-proxy.sh` no `upg-proxy`.
10. **Templates** (os comandos de `zbx-api.ps1` rodam no Windows, a partir da raiz do repositório). Baixe e
    extraia o pacote de templates do 8.0 (a URL e o tamanho esperado, 4.951.656 bytes, estão no
    [`versoes.env`](versoes.env)):
    ```powershell
    $url = (Select-String -Path labs\15-zabbix-atualizacao-6-para-8\versoes.env -Pattern '^TEMPLATES80_URL=').Line.Split('=', 2)[1]
    curl.exe -L -o saidas\lab15\templates.zip $url
    (Get-Item saidas\lab15\templates.zip).Length
    Expand-Archive saidas\lab15\templates.zip -DestinationPath saidas\lab15\templates -Force
    $yaml = (Get-ChildItem saidas\lab15\templates -Recurse -Filter 'templates_bundle-8.0-012.yaml').FullName
    $api = '.\labs\15-zabbix-atualizacao-6-para-8\ps\zbx-api.ps1'
    & $api retrato -Template 'Linux by Zabbix agent' -Arquivo saidas\lab15\antes.json
    & $api importar -Arquivo $yaml -Regras tela -SemPaineis
    & $api retrato -Template 'Linux by Zabbix agent' -Arquivo saidas\lab15\depois-tela.json
    ```
    O `-SemPaineis` existe porque, neste banco convertido, a importação **com** os painéis dos templates foi
    recusada (`value (dashboardid)=(317) already exists.`); a causa não foi investigada. Compare os dois
    `.json`; depois `& $api importar -Arquivo $yaml -Regras pacote -SemPaineis` (apaga o que não está no
    arquivo) e um terceiro `retrato`.

### Dia 2: a volta atrás

Antes de cada volta por snapshot, **copie para fora da VM o que precisa sobreviver** (o dump): o snapshot
devolve a VM ao estado de antes, sem o dump e sem os scripts corrigidos depois dele (copie `vm\*` de novo
para `~/lab15` depois de cada `restaurar`).

1. **Segunda rodada da conversão:** `snap.ps1 restaurar antes-15` (VMs desligadas), `vagrant up`, e os passos
   `parar`, dump, `repo`, `pacotes`, `conserto-agent2`, nginx e `subir` em sequência (sem o `com-hold`).
2. **O server cai no meio da conversão (B1):** partindo do `antes-15`, faça o `parar`, o `repo`, os
   `pacotes`, o `conserto-agent2` e o nginx **sem subir o server**. A conversão dura só uns 4 s, então o corte
   pede um vigia que olhe o log sem parar. No teste, um laço olhou o log do server a cada instante e, ao ver
   a linha `completed 40% of database upgrade` (na 68ª olhada), mandou o corte. Os dois comandos foram estes
   (o segundo, só no ponto em que se quer cortar):
   ```bash
   sudo systemctl start zabbix-server
   sudo pkill -9 -x zabbix_server
   ```
   O código desse laço não foi guardado. Para repetir, escreva o seu (o log está em arquivo que só o `root`
   lê, então a leitura pede `sudo`) ou rode o `pkill` à mão depois de ver o `completed 40%` no `tail -f`. Depois olhe `dbversion`, o frontend e a
   API sem autorização, e espere o systemd religar o server (10 s).
3. **`pg_restore` (banco) mais o app pelo snapshot:** com o `zabbix-server`, o nginx e o php-fpm do `upg-app`
   parados **e o `zabbix-agent2` do `upg-db` parado** (ele mantém uma sessão aberta no banco, e o
   `pg_restore --create` recusa), no `upg-db`:
   ```bash
   sudo -u postgres pg_restore --clean --if-exists --create --exit-on-error -d postgres /var/tmp/zabbix-60.dump
   ```
   O `upg-app` volta ao 6.0 pelo snapshot (`snap.ps1 restaurar antes-15 upg-app`, com a VM desligada) e
   `vagrant up upg-app`. Religue o `zabbix-agent2` do `upg-db` e confira `apiinfo.version` = 6.0.49. Voltar o
   app **pelos pacotes** (`apt install` do 6.0 com a versão fixa) não foi testado.
4. **Snapshot das três:** na pasta `infra\local`, `vagrant halt upg-proxy upg-app upg-db`; depois
   `snap.ps1 restaurar antes-15` e `vagrant up upg-db upg-app upg-proxy`.
5. **"Default access to API" (8.0):** no banco convertido, crie um papel só com `name` e `type` pela API
   (`role.create`) e leia o `api.access` dele e o dos papéis que já existiam.
6. **No fim:** `.\labs\15-zabbix-atualizacao-6-para-8\ps\zbx-api.ps1 apagar` (apaga o token no Zabbix e a
   variável), `vagrant halt upg-db upg-app upg-proxy` e confira que nenhuma `esteiralab-upg-*` ficou ligada
   (`VBoxManage list runningvms`).

## Avisos

- **Faça o ensaio numa cópia.** Snapshot ou clone da VM e do banco antes; o Zabbix não desce de versão: o
  dump com o server parado é a volta.
- **O proxy 6.0 não é aceito pelo server 8.0:** o server avisa no log (`version 6.0.49 is not supported`) e
  os valores dos agentes do proxy não chegam. Atualize o proxy logo depois do server, e conte com a perda.
- **Liste os plugins do agent2 antes** (`dpkg-query -W -f='${Package} ${Version}\n' 'zabbix-agent2*'`): o do
  MongoDB fica para trás e trava o agent2 8.0.
- **"Apagar ausentes" na importação** (as regras do `import_templates.sh` oficial) apaga o item e o
  trigger que você criou dentro do template padrão, com o histórico. Guarde mudanças locais num
  template próprio.
- **Atualize os agentes antes de importar os templates de SO do 8.0:** as chaves novas (`net.if.get`,
  `vfs.dev.get`, `system.sw.packages.get` e o `vfs.fs.get` com parâmetros) ficam sem suporte no agente 6.0.
- **Snapshot de VM ligada com banco não é backup:** o `snap.ps1` só tira com a VM desligada.
- O dump do banco contém a PSK do proxy e os hashes das senhas. Guarde-o fora do repositório.
