# Lab 08: atualizar o Zabbix 7.0 LTS para o 8.0 LTS (banco, templates e o que quebrou)

Laboratório do **artigo 8**. Monta um Zabbix **7.0.32** como o do lab 01 (pacotes oficiais, server e
frontend numa VM, PostgreSQL 16 em outra, `apt-mark hold` e o `nginx.conf` editado à mão), com um
proxy 7.0 (SQLite3), 30 hosts de carga, um template padrão mexido, papéis, uma ação com macros
antigas e uma semana de histórico gerado. Depois atualiza para o **8.0.0** pelo procedimento
oficial e registra o que quebra, com a mensagem. No fim, três testes de volta atrás.

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend e API do Zabbix | `Admin` | `zabbix` (este lab **não troca** a senha do `Admin`) | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2. Senha de laboratório | PostgreSQL, papéis `zabbix` e `zbx_monitor` | `zabbix`, `zbx_monitor` | `LAB_SENHA` do [`lab.env.example`](../../lab.env.example) | [PostgreSQL, CREATE ROLE](https://www.postgresql.org/docs/16/sql-createrole.html) |
| 2. Senha de laboratório | Usuários do Zabbix criados por `zbx-api.ps1 configurar` | `ops`, `leitura`, `api-integra` | `LAB_SENHA` | [Zabbix, usuários](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/user_list) |
| 2b. Chave que o laboratório gera | PSK do proxy ativo | identidade `PSK-upg-proxy` | `zbx-api.ps1 psk` (32 bytes em hexadecimal, o mesmo que `openssl rand -hex 32`); fica em `saidas\lab08\`, que o Git ignora | [Zabbix, chaves pré-compartilhadas](https://www.zabbix.com/documentation/8.0/en/manual/security/using_pre_shared_keys) |
| Gerado na hora | Token de API do `Admin` | (token) | `zbx-api.ps1 inicial` grava em `saidas\lab08\gerados.env` | [Zabbix, tokens de API](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/api_tokens) |
| Padrão do Vagrant | SSH nas VMs | `vagrant` | chave do Vagrant; a senha da box é `vagrant` | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

Copie o [`lab.env.example`](../../lab.env.example) para `lab.env` (na raiz do repositório): os scripts leem a
`LAB_SENHA` de lá. A senha só vale neste laboratório local. Nesta tabela e nos passos, `<senha de laboratório>`
é esse valor.

## Aviso nas VMs e o marcador

Toda VM criada pelo Vagrant mostra "LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO" a cada login e ganha o arquivo
`/etc/esteiralab-lab`. Os scripts de `vm/` deste lab (todos, porque criam credencial, atualizam ou apagam
dado) **param** com a mensagem `PAROU` e código 3 se a máquina não tem esse marcador. Para forçar numa VM
descartável, de propósito: `sudo LAB_IGNORAR_MARCADOR=sim bash <script>`. VM criada antes do marcador:
`vagrant provision <vm> --provision-with base`.

> Os 30 hosts de carga são **30 cadastros lendo dois agentes**, não 30 máquinas. Valem para o
> volume de itens e o tamanho do banco (2,4 GB), não para o comportamento de 30 servidores.

> Resultados, tempos, consumo e mensagens em [`TESTADO-EM.md`](TESTADO-EM.md).

## O que você precisa

- VirtualBox 7.2 e Vagrant 2.4, a box `bento/ubuntu-24.04` e **5 GB de RAM** para as três VMs.
- Uns **20 GB** de disco: as três VMs, o banco de 2,4 GB, o dump e três snapshots.
- Windows PowerShell 5.1 (API e snapshots) e um shell com `ssh` (o Git Bash serve).
- O `lab.env` (cópia do `lab.env.example`) com a senha de laboratório. A PSK do proxy e o token de API
  são gerados por `zbx-api.ps1 psk` e `zbx-api.ps1 inicial` e ficam em `saidas\lab08\gerados.env`
  (ignorado pelo Git; outro arquivo: parâmetro `-Gerados` ou variável `LAB08_GERADOS`). Nada disso é
  mostrado na tela.

## VMs

| VM (VirtualBox) | Papel | IP | vCPU | RAM |
|---|---|---|---|---|
| `esteiralab-upg-app` | server, frontend (nginx + PHP-FPM 8.3), agent2 | 192.168.56.31 | 2 | 2 GB |
| `esteiralab-upg-db` | PostgreSQL 16, agent2 (fica no 7.0 até o fim, de propósito) | 192.168.56.32 | 2 | 2 GB |
| `esteiralab-upg-proxy` | proxy ativo com SQLite3 e PSK, agent2 | 192.168.56.33 | 1 | 1 GB |

As três têm `autostart: false`: um `vagrant up` sem nome não as sobe. Use sempre os nomes.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `vm/comum.sh` | Funções comuns; o instalador do repositório do 7.0 (estrutura antiga, sem `release/`) |
| `vm/db-70.sh`, `vm/app-70.sh`, `vm/proxy-70.sh` | O 7.0.32 como no lab 01, com as senhas pela entrada padrão |
| `vm/popular.sh` | Gera N dias de histórico e tendências para os hosts de carga (server parado) |
| `vm/pre-checagem.sql` | A leitura de antes de atualizar: versões, protótipos de host (nota do 7.4), mídia "Push notification", ação com macros removidas, papel de API com lista vazia |
| `vm/atualizar-app.sh` | O procedimento oficial em etapas (`backup`, `parar`, `repo`, `com-hold`, `pacotes`, `subir`, `hold`), com a hora de cada uma |
| `vm/atualizar-proxy.sh` | Proxy e agent2 do 7.0 para o 8.0 (o SQLite é apagado e recriado) |
| `vm/medir.sh` | Memória, CPU, disco, tamanho das tabelas e `dbversion` |
| `vm/borda-b1.sh` | B1: sobe o server 8.0 e dá `kill -9` em N% da conversão |
| `vm/borda-b2.sh` | B2: conta o que se perde e volta ao 7.0 pelo dump (`dropdb` e `pg_restore`) |
| `ps/zbx-api.ps1` | API: `inicial`, `configurar` (o 7.0 do Dia 0), `descobrir`, `retrato` de um template e `importar` com as regras da tela ou do pacote |
| `ps/api-legado-70.ps1` | Um "script de cliente" no estilo do 7.0; com `-Corrigido`, o mesmo do jeito que o 8.0 aceita (roda nas duas versões) |
| `ps/snap.ps1` | Snapshots das três VMs (recusa qualquer VM que não seja `upg-*`) |

## Passos

```powershell
cd infra\local
vagrant up upg-db upg-app upg-proxy
New-Item -ItemType Directory -Force ..\..\saidas\lab08 | Out-Null
vagrant ssh-config upg-db upg-app upg-proxy | Out-File -Encoding ascii ..\..\saidas\lab08\ssh.cfg
# copie os scripts de vm\ para ~/lab08/ nas três VMs (o /tmp some no boot):
foreach ($vm in 'upg-db', 'upg-app', 'upg-proxy') {
  ssh -F ..\..\saidas\lab08\ssh.cfg $vm 'mkdir -p ~/lab08'
  foreach ($f in Get-ChildItem ..\..\labs\08-zabbix-atualizacao-7-para-8\vm -File) {
    scp -F ..\..\saidas\lab08\ssh.cfg $f.FullName "${vm}:lab08/"
  }
}
```

Se o `vagrant up` travar no boot do `upg-db` (a tela do VirtualBox mostra `rcu: INFO: rcu_preempt
detected stalls` e o comando termina em *timeout*), é um travamento do convidado, não do lab: rode
`vagrant halt -f upg-db` e depois `vagrant up upg-db` de novo. Aconteceu uma vez no teste, e a segunda
tentativa subiu.

Depois que a `upg-db` subir, rode `vagrant up upg-db upg-app upg-proxy` de novo: o primeiro comando para no primeiro erro, e a `upg-app` e a `upg-proxy` ainda não subiram. Se, nesse comando, uma VM (aqui, a `upg-proxy`) falhar com
`timeout during server version negotiating`, ou o comando termina bem, mas a VM fica sem responder no SSH
e sem o marcador `/etc/esteiralab-lab`. Também é do convidado. Rode, na pasta `infra\local`:

```powershell
vagrant halt -f upg-proxy
vagrant up upg-proxy
vagrant provision upg-proxy --provision-with base
vagrant ssh-config upg-db upg-app upg-proxy | Out-File -Encoding ascii ..\..\saidas\lab08\ssh.cfg
```

Troque `upg-proxy` pelo nome da VM que falhou. O último comando é o mesmo que gerou o `ssh.cfg`:
refaça-o porque a chave SSH da VM muda. Depois siga com a cópia dos scripts.

Daqui em diante, **todos os comandos `ssh` e `scp` rodam a partir da raiz do repositório**, com
`-F saidas\lab08\ssh.cfg` e o nome da VM (`upg-db`, `upg-app` ou `upg-proxy`). Para entrar numa VM
e rodar comandos à mão: `ssh -F saidas\lab08\ssh.cfg upg-db`. Cada passo abaixo diz **em qual VM** roda.

Os scripts `db-70.sh`, `app-70.sh` e `proxy-70.sh` leem os segredos **pela entrada padrão**, uma linha cada.
No PowerShell, a partir da raiz do repositório (exemplo com o `upg-db`, que lê duas linhas: a senha do papel
`zabbix` e a do `zbx_monitor`):

```powershell
. .\scripts\lib\lab-env.ps1
$s = Get-LabValor -Nome LAB_SENHA
"$s`n$s`n" | ssh -F saidas\lab08\ssh.cfg upg-db 'sudo bash ~/lab08/db-70.sh 7.0.32'
"$s`n"     | ssh -F saidas\lab08\ssh.cfg upg-app 'sudo bash ~/lab08/app-70.sh 7.0.32'
Get-Content saidas\lab08\proxy.psk | ssh -F saidas\lab08\ssh.cfg upg-proxy 'sudo bash ~/lab08/proxy-70.sh 7.0.32'
```

A PSK do proxy vem antes: `.\labs\08-zabbix-atualizacao-7-para-8\ps\zbx-api.ps1 psk`.

1. **Dia 0, o 7.0:** `zbx-api.ps1 psk`; `db-70.sh`, `app-70.sh` e `proxy-70.sh` com `7.0.32` (comandos acima);
   `zbx-api.ps1 inicial` e `configurar`; `zbx-api.ps1 descobrir` (cria os itens das regras de descoberta; sem ele o banco fica com menos itens e menos espaço; os números variam, veja a nota no [`TESTADO-EM.md`](TESTADO-EM.md)). Depois o `popular.sh`, **que roda no `upg-db`** (é ele que escreve
   no banco), com o server parado:
   ```powershell
   ssh -F saidas\lab08\ssh.cfg upg-app 'sudo systemctl stop zabbix-server'
   ssh -F saidas\lab08\ssh.cfg upg-db 'sudo bash ~/lab08/popular.sh 7'
   ssh -F saidas\lab08\ssh.cfg upg-app 'sudo systemctl start zabbix-server'
   ```
   `medir.sh M0` (em cada VM: `sudo bash ~/lab08/medir.sh M0`). Desligue (`vagrant halt upg-db upg-app upg-proxy`,
   na pasta `infra\local`) e `.\labs\08-zabbix-atualizacao-7-para-8\ps\snap.ps1 tirar 70-pronto`.
2. **Antes de atualizar:**
   - A leitura do banco, **no `upg-db`**. O usuário `postgres` não lê o seu `~`, por isso o arquivo entra pela
     entrada padrão (o `<` é feito pelo seu shell, não pelo `sudo`):
     ```bash
     sudo -u postgres psql -d zabbix < ~/lab08/pre-checagem.sql
     ```
   - O dump, **no `upg-db`**, no caminho que o `borda-b2.sh` espera (`/var/tmp/zabbix-70.dump`):
     ```bash
     sudo -u postgres pg_dump -Fc -f /var/tmp/zabbix-70.dump zabbix
     ls -l /var/tmp/zabbix-70.dump
     ```
   - A cópia das configurações, **no `upg-app`**: `sudo bash ~/lab08/atualizar-app.sh backup`.
   - Pare server, proxy e agentes, desligue e `snap.ps1 tirar antes-80`.
3. **Atualizar o server** (passos 3 a 5, **no `upg-app`**: `ssh -F saidas\lab08\ssh.cfg upg-app`, e `sudo bash ~/lab08/atualizar-app.sh <etapa>`): `atualizar-app.sh parar`, `repo`, `com-hold` (falha de propósito: o
   `hold` do lab 01), `pacotes`, e então o conserto do agent2 se o `apt` parar nele:
   ```bash
   sudo dpkg --configure --force-depends zabbix-agent2-plugin-postgresql
   sudo dpkg --configure zabbix-agent2
   ```
4. **O nginx (a pasta do frontend mudou no 7.2):** edite o arquivo real, não o link simbólico,
   e aumente o limite de envio para importar os templates do 8.0:
   ```bash
   sudo sed -i 's:/usr/share/zabbix:/usr/share/zabbix/ui:g' /etc/zabbix/nginx.conf
   # no bloco server do mesmo arquivo: client_max_body_size 8m;
   sudo nginx -t && sudo systemctl reload nginx
   ```
5. `atualizar-app.sh subir` (a conversão do banco) e `hold`.
6. **O que quebrou:** `api-legado-70.ps1` e `-Corrigido`; a ação com as macros antigas; o proxy
   7.0 desatualizado; `sudo bash ~/lab08/atualizar-proxy.sh` no `upg-proxy`. O `api-legado-70.ps1` roda no Windows.
7. **Templates** (os comandos de `zbx-api.ps1` rodam no Windows, a partir da raiz do repositório). Baixe e
   extraia o pacote de templates do 8.0 (a URL e o tamanho esperado, 4.951.656 bytes, estão no
   [`versoes.env`](versoes.env)):
   ```powershell
   $url = (Select-String -Path labs\08-zabbix-atualizacao-7-para-8\versoes.env -Pattern '^TEMPLATES80_URL=').Line.Split('=', 2)[1]
   curl.exe -L -o saidas\lab08\templates.zip $url
   (Get-Item saidas\lab08\templates.zip).Length
   Expand-Archive saidas\lab08\templates.zip -DestinationPath saidas\lab08\templates -Force
   $yaml = (Get-ChildItem saidas\lab08\templates -Recurse -Filter 'templates_bundle-8.0-012.yaml').FullName
   $api = '.\labs\08-zabbix-atualizacao-7-para-8\ps\zbx-api.ps1'
   & $api retrato -Template 'Linux by Zabbix agent' -Arquivo saidas\lab08\antes.json
   & $api importar -Arquivo $yaml -Regras tela
   & $api retrato -Template 'Linux by Zabbix agent' -Arquivo saidas\lab08\depois-tela.json
   ```
   Compare os dois `.json`; depois `& $api importar -Arquivo $yaml -Regras pacote` (apaga o que não está
   no arquivo) e um terceiro `retrato`. Desligue e `snap.ps1 tirar depois-80`.
8. **Volta atrás (Dia 2):** B3 (`snap.ps1 restaurar antes-80 upg-app` com o banco no 8.0),
   B2 (`borda-b2.sh contar` e `restaurar` no `upg-db`, server parado), B1 (`restaurar antes-80`
   no app e no banco, uma chamada por VM; `borda-b1.sh preparar` e `matar 20`).
9. **No fim:** `vagrant halt upg-db upg-app upg-proxy` e confira que nenhuma `esteiralab-upg-*`
   ficou ligada.

## Avisos

- **Faça o ensaio numa cópia.** Snapshot ou clone da VM e do banco antes; o Zabbix não desce de
  versão, e o B3 mostra que o 7.0 recusa o banco convertido.
- **Atualize os agentes antes de importar os templates de SO do 8.0:** a descoberta nova
  `vfs.fs.get[short]` fica sem suporte em agente 7.0 ("Invalid number of parameters.").
- **"Apagar ausentes" na importação** (as regras do `import_templates.sh` oficial) apaga o item e o
  trigger que você criou dentro do template padrão, com o histórico. Guarde mudanças locais num
  template próprio.
- **Snapshot de VM ligada com banco não é backup:** o `snap.ps1` só tira com a VM desligada.
- O dump do banco contém a PSK do proxy e os hashes das senhas. Guarde-o fora do repositório.
