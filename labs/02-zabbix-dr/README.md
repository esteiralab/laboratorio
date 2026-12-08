# Lab 02: DR do Zabbix 8.0 (backup do PostgreSQL, perda total de VM e restauração medida)

Laboratório do **artigo 2**. Parte das VMs do [artigo 1](../01-zabbix-8-pacotes/README.md)
(com os dados dele), acrescenta um servidor de backup e mede quanto tempo leva para
voltar (**RTO**) e quanto dado se perde (**RPO**) quando uma VM some por inteiro.

> **Estado:** testado em 2026-11-24 (veja [`TESTADO-EM.md`](TESTADO-EM.md): RTO, RPO, backups e os
> problemas que apareceram). O `dr-reconstruir.ps1` atual (parada do server com prazo e backup
> pausado durante o DR) foi retestado no cenário A: RTO de 4 min 37 s, sem intervenção manual.
> Projeto que deu origem: um laboratório anterior do mesmo autor (Zabbix 7.0 numa VM só,
> reconstruída vazia). Aqui a reconstrução volta **com os dados**.

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend do Zabbix (VMs do lab 01) | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2. Senha de laboratório | PostgreSQL, papel `zbx_bckp` (só leitura), criado pelo `dr-preparar.ps1` | `zbx_bckp` | `LAB_SENHA` do [`lab.env.example`](../../lab.env.example) | [PostgreSQL, CREATE ROLE](https://www.postgresql.org/docs/16/sql-createrole.html) |
| 2b. Chave que o laboratório gera | SSH do backup por pull (`esteiralab-bkp`, na zabbix-bkp) | `esteiralab-bkp` | `ssh-keygen -t ed25519`, feito pelo `bkp-instalar.sh`; a chave fica só na zabbix-bkp | [OpenSSH, ssh-keygen](https://man.openbsd.org/ssh-keygen) |
| Padrão do Vagrant | SSH nas VMs | `vagrant` | `vagrant ssh <vm>` | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

O `dr-preparar.ps1` lê `LAB_SENHA` do `lab.env` (ou do `lab.env.example`, se você não criou o `lab.env`) e a
entrega ao papel `zbx_bckp`. Ela só vale neste laboratório local.

## Aviso nas VMs e o marcador

Toda VM criada pelo Vagrant (provisionador `base`) mostra o aviso "LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO" a
cada login e ganha o arquivo `/etc/esteiralab-lab`. Os scripts deste lab que criam credencial, voltam senha
ou apagam dado **param** se a máquina não tem esse marcador, para que um engano não atinja um servidor real:

- nas VMs (`vm/*.sh`): saem com a mensagem `PAROU` e código 3. Para forçar numa VM descartável, de propósito:
  `sudo LAB_IGNORAR_MARCADOR=sim /opt/esteiralab-dr/<script>`;
- no Windows: `dr-desastre.ps1` confere o marcador antes de destruir a VM. Para forçar: `-ForcarSemMarcador`.

VM criada **antes** deste marcador: rode `vagrant provision <vm> --provision-with base` para gravá-lo.

## O que tem aqui

| Caminho | Onde roda | O que faz |
|---|---|---|
| [`ps/dr-preparar.ps1`](ps/dr-preparar.ps1) | Windows | Liga o backup por pull, o contador do RPO e testa uma restauração |
| [`ps/dr-validar.ps1`](ps/dr-validar.ps1) | Windows | Foto do banco antes e depois; RTO por fase e RPO |
| [`ps/dr-desastre.ps1`](ps/dr-desastre.ps1) | Windows | `vagrant destroy -f` da VM pedida, com trava de nome |
| [`ps/dr-reconstruir.ps1`](ps/dr-reconstruir.ps1) | Windows | Recria a VM, restaura e marca cada fase |
| [`vm/`](vm/) | Nas VMs (`/opt/esteiralab-dr`) | Backup, restauração, contador e `foto.sql` |
| [`../../infra/local/provision/`](../../infra/local/provision/) | Nas VMs | `banco.sh` e `app.sh`: reinstalação automatizada usada na reconstrução |

Os `.ps1` rodam no **Windows PowerShell 5.1** (ou no 7), sem WSL. Usam o Vagrant, o
`VBoxManage` e o `scp` do OpenSSH do Windows.

## Como o backup funciona

```
zabbix-db (.22)                       zabbix-bkp (.23)                    zabbix-app (.21)
 timer *:00/15: pg-globals.sql   <──   timer *:02/15 (usuário             timer *:00/15:
 + config do PostgreSQL                esteiralab-bkp):                   config-app.tar.gz
 (só leitura, via rrsync)              1. pg_dump -Fc (papel zbx_bckp)    (só leitura, via rrsync)
                                       2. rsync dos artefatos       ──>
                                       3. sha256, retenção (8), backup.csv
```

- **Pull:** o bkp busca; banco e app não têm acesso nenhum ao bkp. Uma origem comprometida
  não apaga backup.
- **zbx_bckp:** papel só de leitura (`pg_read_all_data`), liberado no `pg_hba` só para o .23.
- **`pg_dumpall --globals-only`:** os papéis e as senhas, que o `pg_dump` não leva. Precisa
  de superusuário, por isso é gerado na própria zabbix-db e puxado como arquivo.
- A senha do papel é a senha de laboratório (não é segredo). Fora do laboratório, use senha forte e cofre de segredos.

## Passo a passo

Pré-requisito: o artigo 1 executado, com as VMs paradas. Pelo menos **10 GB de RAM livres**.

```powershell
cd infra\local
vagrant up zabbix-db zabbix-app host-01 zabbix-bkp
```

1. No frontend, crie no `host-01` o item **"Zabbix trapper"**, chave `dr.contador`, tipo de
   informação **Numeric (unsigned)**. É o contador do RPO. **Preencha "Allowed hosts" com
   `192.168.56.41`:** no Zabbix 8.0 o padrão é a macro `{$TRAPPER.ALLOWED_HOSTS}`, que vale
   `127.0.0.1,::1`, e o server recusa o envio do host-01 com `connection from "192.168.56.41"
   rejected, allowed hosts: "127.0.0.1,::1"`.

   **Pela API** (no Windows, na raiz do repositório; o `Admin` tem a senha padrão `zabbix`; o mesmo item,
   sem a tela):
   ```powershell
   $u = 'http://192.168.56.21/api_jsonrpc.php'
   function Zbx($m, $p, $tok) {
     $h = @{ 'Content-Type' = 'application/json-rpc' }; if ($tok) { $h.Authorization = "Bearer $tok" }
     (Invoke-RestMethod -Uri $u -Method Post -Headers $h -TimeoutSec 30 -Body (@{ jsonrpc = '2.0'; method = $m; params = $p; id = 1 } | ConvertTo-Json -Depth 6)).result
   }
   $tok = Zbx 'user.login' @{ username = 'Admin'; password = 'zabbix' } $null
   $h = Zbx 'host.get' @{ filter = @{ host = 'host-01' }; output = @('hostid') } $tok
   Zbx 'item.create' @{ hostid = $h[0].hostid; name = 'DR contador'; key_ = 'dr.contador'; type = 2
     value_type = 3; trapper_hosts = '192.168.56.41' } $tok
   ```
   (`type = 2` é "Zabbix trapper" e `value_type = 3` é "Numeric (unsigned)". Esta chamada não faz parte
   dos scripts do lab; foi a usada na reexecução do zero.)
2. Prepare o backup (cria papel, chaves, timers, contador e faz um teste de restauração):
   ```powershell
   .\labs\02-zabbix-dr\ps\dr-preparar.ps1
   ```
3. Deixe rodar **pelo menos 45 minutos** (3 ciclos). Acompanhe em `/srv/backup/backup.csv`
   na zabbix-bkp.
4. **Cenário A, perda total do banco:**
   ```powershell
   .\labs\02-zabbix-dr\ps\dr-validar.ps1 -Fase antes -Cenario A
   .\labs\02-zabbix-dr\ps\dr-desastre.ps1 -Vm zabbix-db -ConfirmarNome zabbix-db
   .\labs\02-zabbix-dr\ps\dr-reconstruir.ps1 -Vm zabbix-db
   .\labs\02-zabbix-dr\ps\dr-validar.ps1 -Fase depois -Cenario A
   ```
5. **Variante B, perda do app:** os mesmos comandos com `-Vm zabbix-app` e `-Cenario B`.
6. Fim: `vagrant halt` na pasta `infra\local`.

Tudo o que os scripts medem vai para `saidas\artigo-02\`, na raiz do repositório (`tempos.csv`,
`foto-*.json`, `comparacao-*.md`; a pasta `saidas\` o Git ignora). Troque com `-Saida`.

## Travas de segurança

- `dr-desastre.ps1` só aceita `zabbix-db` ou `zabbix-app`, exige `-ConfirmarNome` igual e
  confere no VirtualBox que a VM se chama `esteiralab-<vm>`. Nunca toca na zabbix-bkp,
  nem em VM de outro Vagrantfile.
- A restauração do banco se recusa a rodar se o banco `zabbix` já existir na VM.
- A restauração do app se recusa a rodar se a versão dos pacotes do Zabbix for diferente
  da que gravou o banco.
- Os arquivos de restauração passam entre as VMs por `scp -3` (pelo Windows, só em
  trânsito) e são apagados no fim.

## RTO e RPO, como são medidos

- **RTO:** do marco `desastre` até `servidor-no-ar` (cenário A: o log do server registra a
  subida com o banco restaurado) ou `frontend-ok` (variante B: a raiz do frontend responde
  sem o assistente). O `tempos.csv` tem cada fase.
- **RPO:** o `host-01` manda um número crescente a cada 10 s. Valores perdidos = último
  número aceito antes do desastre − último número que voltou no banco. Também sai pelo
  relógio (desastre − hora do último valor restaurado).
- O resultado vale para o tamanho do banco no dia do teste, que fica registrado.
