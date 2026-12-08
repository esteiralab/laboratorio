# Lab 03: Zabbix proxy na AWS ligado ao servidor de casa

Laboratório do **artigo 3**. Um Zabbix proxy numa EC2 da AWS, consultado pelo servidor
dos artigos 1 e 2, que fica em casa, atrás do NAT, **sem nenhuma porta aberta para a
internet**. O teste que dá valor ao artigo é a **queda do link**: o proxy guarda os dados
enquanto o servidor não o alcança e entrega tudo quando o link volta.

> **Estado:** testado em 2026-11-26 (veja [`TESTADO-EM.md`](TESTADO-EM.md): números da queda,
> consumo, custo e os problemas que apareceram).

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).
> Este lab cria uma **EC2 com IP público na sua conta da AWS**, que cobra por hora: faça o
> `tofu destroy` no fim (passo 7).

O passo a passo com as explicações está no artigo
[Zabbix 8.0 com proxy na AWS](https://esteiralab.com.br/artigos/zabbix-8-proxy-aws/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend do Zabbix (VMs do [lab 01](../01-zabbix-8-pacotes/README.md)) | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2b. Chave que o laboratório gera | PSK entre o proxy e o server | (identidade `PSK-proxy-aws`) | `openssl rand -hex 32`, feito pelo `proxy-configurar.sh` na EC2, em `/etc/zabbix/zabbix_proxy.psk` (modo 600) | [Zabbix, PSK](https://www.zabbix.com/documentation/8.0/en/manual/encryption/using_pre_shared_keys) |
| 2b. Chave que o laboratório gera | SSH na EC2 (a EC2 não tem senha) | `ubuntu` | `ssh-keygen -t ed25519 -f $HOME\.ssh\esteiralab-proxy` | [OpenSSH, ssh-keygen](https://man.openbsd.org/ssh-keygen) |
| 3. Serviço externo | Conta da AWS (usuário IAM só do lab) | chave de acesso | variáveis `ESTEIRALAB_AWS_ACCESS_KEY_ID` e `ESTEIRALAB_AWS_SECRET_ACCESS_KEY`, **nunca** em arquivo do repositório | [AWS, chaves de acesso](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html) |
| Padrão do Vagrant | SSH nas VMs do lab 01 | `vagrant` | `vagrant ssh <vm>` | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

Este lab não cria usuário nem papel de banco, então não usa a senha de laboratório (`LAB_SENHA`).
A PSK e a chave de acesso da AWS **não** são mostradas por nenhum script e **nunca** vão para o Git.

## Caminho de rede

```
casa (NAT, IP público dinâmico)                       AWS (sa-east-1)
  zabbix-app .21 (server) ──saída──► internet ──► EC2 (IP público) :10051
     (NAT do VirtualBox + roteador)                 zabbix_proxy (passivo, SQLite)
                                                    zabbix-agent2 local (127.0.0.1)
```

- **Proxy passivo:** quem abre a conexão é o server, de casa para a AWS. Em casa nada é aberto.
- **Security group:** 10051 e 22 **só do IP público de casa** (`/32`).
- **`Server=` no proxy:** em modo passivo, diz de qual endereço o proxy aceita o server. Recebe o
  mesmo IP de casa.
- **PSK de 256 bits** (`openssl rand -hex 32`) entre o server e o proxy, com `TLSAccept=psk`.

### Passivo, ativo ou VPN

| | **Proxy passivo** (usado aqui) | Proxy ativo | VPN (WireGuard) |
|---|---|---|---|
| Quem abre a conexão | O server, de casa para a AWS | O proxy, da AWS para casa | Túnel entre os dois |
| Porta aberta em casa | **Nenhuma** | 10051 no roteador e um redirecionamento até a VM | Uma porta UDP, ou um terceiro ponto com IP fixo |
| IP dinâmico de casa | Afeta o security group e o `Server=` (script abaixo) | O proxy precisa achar a casa (DNS dinâmico) | O túnel precisa achar a casa |
| Segurança | PSK + security group só com o IP de casa | Expõe o trapper do server para a internet | Nada do Zabbix fica exposto |
| Quando usar | Laboratório e empresa pequena, server sem IP público | Server com IP público e firewall próprio; muitos proxies | Muitos sites, ou rede que já tem VPN |

## O que tem aqui

| Caminho | Onde roda | O que faz |
|---|---|---|
| [`../../infra/terraform/aws-proxy/`](../../infra/terraform/aws-proxy/) | Windows (OpenTofu) | EC2 t3.micro, security group, par de chaves e o cloud-init que instala o proxy |
| [`ps/aws-lab.ps1`](ps/aws-lab.ps1) | Windows | Roda o `tofu` ou o `aws` com a chave do laboratório só naquele processo |
| [`ps/atualizar-ip-casa.ps1`](ps/atualizar-ip-casa.ps1) | Windows | Quando o IP de casa muda: security group e `Server=` do proxy |
| [`vm/proxy-configurar.sh`](vm/proxy-configurar.sh) | EC2 | Grava a PSK (da entrada padrão, com `--psk-stdin`, ou gerada ali), configura o proxy passivo e sobe o serviço |
| [`vm/link.sh`](vm/link.sh) | zabbix-app | Derruba e religa o caminho até o proxy, no `ufw` |
| [`vm/amostra.sql`](vm/amostra.sql), [`vm/perda.sql`](vm/perda.sql), [`vm/buffer.sql`](vm/buffer.sql) | zabbix-db | Amostra do lado do server, conta da perda e curva do buffer |
| [`vm/medir-proxy.sh`](vm/medir-proxy.sh) | EC2 | Memória, CPU, disco, SQLite e bytes de rede |
| [`iam/politica-minima.json`](iam/politica-minima.json) | Console da AWS | Política do usuário IAM do laboratório |

## Antes de começar (uma vez)

1. **Conta AWS pessoal**, com MFA no root e um **orçamento com alerta** (por exemplo, US$ 5 por
   mês, avisos em US$ 1 real e US$ 5 previsto).
2. **Usuário IAM** só para o laboratório, com a [política mínima](iam/politica-minima.json):
   - região travada em `sa-east-1`;
   - só `t3.micro` e `t3.small`;
   - só cria com a tag `Projeto=esteiralab`, e só apaga o que tem essa tag.
   Troque `<id da VPC padrão>` pelo ID da VPC padrão da região.
3. **Chave de acesso em variável de ambiente, com nome próprio.** Não use `AWS_ACCESS_KEY_ID`:
   com o nome padrão, a chave vai para todo terminal novo e ganha de qualquer perfil do AWS CLI.
   O `aws-lab.ps1` lê `ESTEIRALAB_AWS_ACCESS_KEY_ID` e `ESTEIRALAB_AWS_SECRET_ACCESS_KEY` na ordem
   dos outros scripts do laboratório: variável de ambiente do processo, `lab.env` e, por último,
   a variável de usuário do Windows. **Não ponha a chave no `lab.env`** (ele é para a senha de
   laboratório). O jeito mais simples é gravar na variável de usuário do Windows:
   ```powershell
   $t = Read-Host "Access key ID" -AsSecureString
   $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($t)
   [Environment]::SetEnvironmentVariable("ESTEIRALAB_AWS_ACCESS_KEY_ID", [Runtime.InteropServices.Marshal]::PtrToStringAuto($p), "User")
   [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p)
   ```
   Repita para `ESTEIRALAB_AWS_SECRET_ACCESS_KEY`. O processo do PowerShell que já estava aberto
   não enxerga a variável nova: abra outro terminal.
4. **OpenTofu:** `winget install --id OpenTofu.Tofu -e`.

## Passo a passo

Pré-requisito: as VMs `zabbix-db` e `zabbix-app` do [artigo 1](../01-zabbix-8-pacotes/README.md).

```powershell
cd infra\local
vagrant up zabbix-db zabbix-app
cd ..\..
$w = '.\labs\03-zabbix-proxy-aws\ps\aws-lab.ps1'
& $w aws sts get-caller-identity          # tem de ser o usuário do laboratório
$ip = (curl.exe -s https://checkip.amazonaws.com).Trim()
ssh-keygen -t ed25519 -f $HOME\.ssh\esteiralab-proxy
& $w tofu '-chdir=infra/terraform/aws-proxy' init "-backend-config=path=$((Get-Location).Path -replace '\\','/')/saidas/artigo-03/estado/terraform.tfstate"
& $w tofu '-chdir=infra/terraform/aws-proxy' apply "-var=meu_ip_cidr=$ip/32" "-var=chave_publica_ssh=$HOME/.ssh/esteiralab-proxy.pub"
```

1. **Espere o cloud-init** (cerca de 4 minutos): `ssh ubuntu@<IP da EC2> cat /var/lib/esteiralab/instalado`.
2. **Proxy:** copie o [`proxy-configurar.sh`](vm/proxy-configurar.sh) para a EC2 e rode com `sudo`.
   Ele gera a PSK em `/etc/zabbix/zabbix_proxy.psk` (600), grava este bloco no fim do
   `zabbix_proxy.conf` e sobe o proxy:
   ```ini
   ProxyMode=1
   Server=<IP de casa>
   Hostname=proxy-aws
   DBName=/var/lib/zabbix/zabbix_proxy.db
   ProxyBufferMode=hybrid
   ProxyMemoryBufferSize=16M
   ProxyOfflineBuffer=1
   TLSAccept=psk
   TLSPSKIdentity=PSK-proxy-aws
   TLSPSKFile=/etc/zabbix/zabbix_proxy.psk
   ```
   O cloud-init já deixa o script em `/opt/esteiralab/`, então basta rodar na EC2
   `sudo /opt/esteiralab/proxy-configurar.sh` (ele gera a PSK se ela ainda não existir).
3. **Cadastro no server, pela interface do Zabbix** (as explicações, com as telas, estão no
   [artigo](https://esteiralab.com.br/artigos/zabbix-8-proxy-aws/)):
   - leia a PSK na EC2, para colar no passo seguinte: `sudo cat /etc/zabbix/zabbix_proxy.psk`
     (é uma PSK de laboratório, descartável: ela some com o `tofu destroy`);
   - **Administração > Proxies > Criar proxy**: nome `proxy-aws`, modo **Passivo**, endereço
     `<IP da EC2>` e porta `10051`; em "Criptografia", **PSK**, identidade `PSK-proxy-aws` e a PSK
     do passo anterior;
   - **Coleta de dados > Hosts > Criar host**: nome `proxy-aws`, monitorado pelo proxy `proxy-aws`,
     interface de agente `127.0.0.1:10050` e os templates "Linux by Zabbix agent" e
     "Zabbix proxy health".
4. **Contador:** o mesmo do artigo 2, agora na EC2, mandando para o próprio proxy.
   - No host `proxy-aws`, crie o item do tipo **Zabbix trapper**, chave `dr.contador`, tipo de
     informação **Numeric (unsigned)**. O trapper do 8.0 aceita `127.0.0.1` por padrão.
   - Copie a pasta [`../02-zabbix-dr/vm/`](../02-zabbix-dr/vm/) para a EC2 e instale o contador:
     ```powershell
     scp.exe -r -i <chave> labs\02-zabbix-dr\vm ubuntu@<IP da EC2>:/tmp/esteiralab-dr
     ssh.exe -i <chave> ubuntu@<IP da EC2> 'sudo mkdir -p /opt/esteiralab-dr && sudo cp -r /tmp/esteiralab-dr/. /opt/esteiralab-dr/ && sudo chmod 0755 /opt/esteiralab-dr/*.sh'
     ssh.exe -i <chave> ubuntu@<IP da EC2> 'sudo APP_IP=127.0.0.1 ZBX_HOST=proxy-aws ZABBIX_LINHA=8.0 ZABBIX_VERSAO=8.0.0 /opt/esteiralab-dr/contador-instalar.sh'
     ```
     (`ZABBIX_LINHA` e `ZABBIX_VERSAO` são os de [`infra/local/versoes.env`](../../infra/local/versoes.env).)
5. **Confira:** o proxy aparece "Online" e visto há poucos segundos; o host `proxy-aws` fica com o
   ZBX verde; o contador chega ao banco.
6. **Queda do link:** copie o [`link.sh`](vm/link.sh) para a zabbix-app e rode:
   ```bash
   sudo ./link.sh cair <IP da EC2>     # 10 minutos
   sudo ./link.sh voltar <IP da EC2>
   ```
   O gatilho "Zabbix proxy last seen" só abre acima de `{$ZABBIX.PROXY.LAST_SEEN.MAX}` (600 s):
   numa queda de 10 minutos, ele pode não chegar a abrir. Na lista de proxies, o proxy fica
   **Offline**.
   Durante a queda, `sudo zabbix_proxy -R diaginfo=proxybuffer` na EC2 mostra o buffer em memória.
7. **Fim:** `tofu destroy` com as mesmas variáveis, conferir que não sobrou nada com a tag e
   `vagrant halt`.
   ```powershell
   & $w aws ec2 describe-instances --filters 'Name=tag:Projeto,Values=esteiralab' 'Name=instance-state-name,Values=pending,running,stopping,stopped'
   ```
   No PowerShell, o filtro vai **entre aspas**: sem elas, a vírgula parte o argumento em dois e
   o filtro volta vazio.

## Custo

Uma sessão de 4 horas em São Paulo fica em cerca de **US$ 0,10** (t3.micro, IPv4 público e
10 GB de gp3), pagos pelos créditos do Free plan. Com `destroy` no fim, o custo parado é zero.
O valor medido está no [`TESTADO-EM.md`](TESTADO-EM.md).
