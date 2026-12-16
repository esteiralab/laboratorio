# Lab 06: descoberta de rede com SNMP no Zabbix 8.0

> **Laboratório de estudo, não é produção.** Senhas padrão e geradas aqui, rede interna do VirtualBox,
> sem TLS e sem endurecimento. Não use estes arquivos em produção. O que muda do laboratório para a
> produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

Laboratório do **artigo 6**. Dois equipamentos de rede (MikroTik CHR, o RouterOS em VM, licença
gratuita) entram no Zabbix 8.0 **sozinhos**: uma regra de descoberta de rede varre a faixa dos
equipamentos e pergunta por SNMP o nome (`sysName`) e o fabricante (`sysObjectID`); uma ação de
descoberta cria o host com o nome certo, o grupo e o template "Mikrotik by SNMP", que descobre as
interfaces (LLD). Um equipamento fala SNMP v3 (authPriv) e o outro SNMP v2c (o legado), que depois é
migrado para v3.

```
rede host-only 192.168.56.0/24 (gerência)
zabbix-app   .21  server 8.0.0: descoberta (ICMP + SNMP) e coleta SNMP
zabbix-db    .22  PostgreSQL 16
sw-core-01   .61  CHR, SNMP v3 authPriv (SHA1/AES)   ─┐ ether2: rede interna esteiralab-tronco
sw-acesso-01 .62  CHR, SNMP v2c (depois v3)          ─┘ ether3: rede interna esteiralab-acesso
faixa da descoberta: 192.168.56.60-69
```

> O CHR é o sistema dos roteadores MikroTik. Aqui ele faz o papel de um equipamento de rede com SNMP:
> a descoberta, o SNMP e o LLD de interfaces são os mesmos de um switch gerenciável.

## Requisitos

- **Windows** com Windows PowerShell 5.1, **VirtualBox 7.2** e **Vagrant 2.4** (os scripts são em
  PowerShell e a console serial das CHRs usa pipe nomeado do Windows). Dê **8 GB de RAM livres ou mais**:
  o servidor e o banco usam 2 GB cada e cada CHR, 320 MB.
- O **servidor do [lab 01](../01-zabbix-8-pacotes/README.md)** funcionando: as VMs `zabbix-db` e
  `zabbix-app`, com o Zabbix 8.0.0 e o frontend em `http://192.168.56.21/` (usuário `Admin`, senha padrão).
  O lab 06 não precisa do host-01, do lab 02 nem do lab 04.
- O pacote `snmp` no `zabbix-app` (o `snmpget` e o `snmpwalk`):
  `.\infra\local\vagrant-lab.ps1 ssh zabbix-app -c 'sudo apt-get install -y snmp'`.
- Um laboratório ligado por vez: se houver outras VMs do Esteira Lab ligadas, desligue-as antes
  (`VBoxManage list runningvms` tem de vir vazio, exceto as VMs deste lab).

Todos os comandos abaixo rodam **na raiz do repositório**, no PowerShell. As pastas geradas ficam em
`saidas\lab06\` (fora do Git); nada depende de uma pasta fixa do seu computador.

## Senhas e segredos

| Nível | Onde | Usuário | Senha ou como obter | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend do Zabbix | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 1. Padrão do programa | RouterOS (CHR) | `admin` | senha vazia; o sistema obriga a trocar no primeiro login (o script usa uma senha aleatória descartável e desliga o `admin` no fim) | [MikroTik, primeiro acesso](https://help.mikrotik.com/docs/spaces/ROS/pages/18350234/Cloud+Hosted+Router+CHR) |
| Gerado pelo laboratório | SNMP v2c e v3 | `zbx-monitor` (v3) | `.\labs\06-zabbix-descoberta-snmp\ps\segredos.ps1 gerar` grava a community e as duas senhas do v3 em `saidas\lab06\segredos.env` | [Zabbix, itens SNMP](https://www.zabbix.com/documentation/8.0/en/manual/config/items/itemtypes/snmp) |
| Gerado pelo laboratório | Token da API | `Admin` | `.\labs\06-zabbix-descoberta-snmp\ps\segredos.ps1 token` | [Zabbix, tokens da API](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/api_tokens) |

Os valores gerados só existem no seu computador. Os scripts não os imprimem. No Zabbix, eles viram
macros globais do tipo **texto secreto** (`{$SNMP_COMMUNITY}`, que vem de fábrica com `public`,
`{$SNMPV3_AUTHPASS}`, `{$SNMPV3_PRIVPASS}`) e `{$SNMPV3_USER}` = `zbx-monitor`. Nas CHRs, eles entram só
pela console serial, no primeiro acesso. Para usar valores seus, defina as variáveis de ambiente
`ESTEIRALAB_SNMP_COMMUNITY`, `ESTEIRALAB_SNMP_V3_AUTH`, `ESTEIRALAB_SNMP_V3_PRIV` e `ESTEIRALAB_ZBX_TOKEN`
antes de rodar os scripts: elas valem antes do arquivo.

Nomes das VMs no VirtualBox: `<prefixo><vm>`, com o mesmo prefixo do Vagrantfile (padrão `esteiralab-`;
veja `ESTEIRALAB_PREFIXO_VM` no [`lab.env.example`](../../lab.env.example)).

## O que tem aqui

| Caminho | Onde roda | O que faz |
|---|---|---|
| [`ps/segredos.ps1`](ps/segredos.ps1) | Windows | Gera a community e as senhas do v3; cria o token da API |
| [`ps/baixar-chr.ps1`](ps/baixar-chr.ps1) | Windows | Baixa a imagem oficial do CHR, confere o SHA256 e extrai o `.vdi` |
| [`../../infra/local/chr/chr-vm.ps1`](../../infra/local/chr/chr-vm.ps1) | Windows | Cria as CHRs pelo `VBoxManage` a partir da imagem; liga, desliga, snapshot, "cabo puxado" |
| [`../../infra/local/chr/chr-console.ps1`](../../infra/local/chr/chr-console.ps1) | Windows | Primeiro acesso pela console serial (pipe nomeado), com os segredos só no processo e o log mascarado |
| [`../../infra/local/chr/chr-ssh.ps1`](../../infra/local/chr/chr-ssh.ps1) | Windows | SSH com chave nas CHRs (a chave fica em `saidas\lab06\ssh`) |
| [`../../infra/local/chr/routeros/`](../../infra/local/chr/routeros/) | CHR | Os `.rsc` do primeiro acesso, com marcadores no lugar dos segredos |
| [`ps/configurar-descoberta.ps1`](ps/configurar-descoberta.ps1) | Windows | Macros secretas, grupos, as duas regras (v3 e v2c legado) e as três ações; idempotente |
| [`ps/snmp-teste.ps1`](ps/snmp-teste.ps1) + [`vm/snmp-teste.sh`](vm/snmp-teste.sh) | Windows → zabbix-app | `snmpget`/`snmpwalk` com os segredos pela entrada padrão e um `snmp.conf` temporário |
| [`ps/medir-descoberta.ps1`](ps/medir-descoberta.ps1) + [`vm/descoberta-vigiar.sh`](vm/descoberta-vigiar.sh) | Windows → zabbix-db | Mede do equipamento no ar até o host, o dado, o LLD e o tráfego |
| [`ps/lld-interfaces.ps1`](ps/lld-interfaces.ps1) | Windows | L1 a L4: interfaces descobertas, interface nova, removida, descrição da porta |
| [`ps/borda-snmp.ps1`](ps/borda-snmp.ps1) | Windows | B1 a B7: community errada, v3 errado, porta que cai, equipamento que some, migração, troca de IP |
| [`vm/captura-snmp.sh`](vm/captura-snmp.sh) | zabbix-app | v2c × v3 no fio, com a community mascarada; o `.pcap` fica só no `/tmp` da VM |
| [`vm/varredura-medir.sh`](vm/varredura-medir.sh) | zabbix-app | Duração de um ciclo de descoberta numa faixa grande (conta também o ARP) |
| [`vm/segredos-conferir.sh`](vm/segredos-conferir.sh) | zabbix-app | Busca de segredos esquecidos em `/tmp` |

## Passo a passo

Os mesmos passos do artigo, com os mesmos comandos. Sem o artigo à mão, `L06` abaixo é
`.\labs\06-zabbix-descoberta-snmp\ps` e `CHR` é `.\infra\local\chr`.

1. **O servidor.** Suba o `zabbix-db` e o `zabbix-app` e instale o Zabbix como no lab 01 (passos 1 a 5).
   Instale o `snmp` no `zabbix-app` (veja Requisitos).
2. **Os segredos:** `L06\segredos.ps1 gerar` e, com o frontend no ar, `L06\segredos.ps1 token`.
3. **A imagem:** `L06\baixar-chr.ps1` (cerca de 43 MiB; confere o SHA256 de `versoes.env`).
4. **As CHRs:** `CHR\chr-ssh.ps1 chave`; depois, para cada uma (`sw-core-01` e `sw-acesso-01`),
   `CHR\chr-vm.ps1 criar <vm> -Vdi saidas\lab06\imagem\chr-7.24.7.vdi` e
   `CHR\chr-vm.ps1 snapshot <vm> fabrica`.
5. **O primeiro acesso, uma CHR de cada vez:** `CHR\chr-vm.ps1 ligar <vm>`, depois
   `CHR\chr-console.ps1 -Vm <vm> -Arquivo CHR\routeros\bootstrap-<vm>.rsc -Log saidas\lab06\console-<vm>.log`.
   Teste o SSH com a chave (`CHR\chr-ssh.ps1 <vm> '/system identity print'`) e **só então**
   `CHR\chr-ssh.ps1 <vm> '/user disable admin'`.
6. **O `engineID`** (veja o `TESTADO-EM.md`): `CHR\chr-ssh.ps1 sw-core-01 '/snmp set engine-id-suffix=lab-e1'`
   e `CHR\chr-ssh.ps1 sw-acesso-01 '/snmp set engine-id-suffix=lab-e2'`. O `engineID` passa em claro no
   pacote do SNMP v3: use um sufixo que não seja o nome do equipamento.
7. **O teste do SNMP, antes de culpar o Zabbix:** `L06\snmp-teste.ps1 v3 192.168.56.61 get 1.3.6.1.2.1.1.5.0`
   e `L06\snmp-teste.ps1 v2c 192.168.56.62 get 1.3.6.1.2.1.1.5.0`; tire um snapshot `limpa` de cada CHR.
8. **A descoberta:** `L06\configurar-descoberta.ps1`. Em menos de 1 minuto, os hosts `sw-core-01` e
   `sw-acesso-01` aparecem no Zabbix, com as portas.

**Se a chave SSH das CHRs se perder:** `CHR\chr-vm.ps1 restaurar <vm> fabrica` e repetir o passo 5 (o
`admin` de fábrica volta, com senha vazia e a troca obrigatória no primeiro login).

## No fim

`CHR\chr-vm.ps1 desligar sw-core-01 sw-acesso-01`, e as VMs do servidor com
`.\infra\local\vagrant-lab.ps1 halt`. Para apagar as CHRs: `CHR\chr-vm.ps1 apagar <vm> -Confirmar`.
