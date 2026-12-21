# Lab 12: grupos de proxy no Zabbix 8 (dois proxies, um cai, os hosts mudam sozinhos)

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).
> Este lab **derruba proxies de propósito** e, em uma das bordas, libera o autorregistro sem
> criptografia durante o teste; o `B3Fechar` desfaz.

Laboratório do **artigo 12**. Põe dois proxies **8.0.0** ativos (SQLite3) num grupo de proxy, com 24 hosts
de teste, derruba um deles de três jeitos e mede, pela API a cada 2 s:

| Medida | Como sai |
|---|---|
| Detecção e troca | quando o proxy vira Offline e quando os hosts dele aparecem no outro (`proxy.get`, `host.get` com `assigned_proxyid`) |
| Perda e atraso, passivo contra ativo | buraco nos valores de 10 s de cada host (`history.get`) e a hora em que cada valor chegou ao banco menos o `clock` dele |
| A volta | quando o proxy volta a Online e quando os hosts voltam a se dividir (rebalanceamento) |
| Bordas | "Minimum number of proxies" igual ao total, poucos hosts no grupo, `ServerActive` com um proxy só ou com vírgula, trap SNMP, item interno em host do grupo, host com proxy fixo e autorregistro |

> Os 24 hosts são **cadastros, não máquinas**: `l12-pas-01..12` (agente passivo) e `l12-at-01..12`
> (agente ativo), todos respondidos pelo mesmo agent2 da VM `gp-agente`, com `agent.ping` e
> `system.localtime` a cada 10 s.

> Resultados, tempos e mensagens em [`TESTADO-EM.md`](TESTADO-EM.md).

O passo a passo com as explicações está no artigo
[Grupos de proxy no Zabbix 8: um proxy cai, os hosts mudam sozinhos, e o que se perde no caminho](https://esteiralab.com.br/artigos/zabbix-8-grupos-de-proxy-failover/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend e API do Zabbix (VMs do [lab 01](../01-zabbix-8-pacotes/README.md)); o `papel.ps1` pede a senha do `Admin` (ou lê `LAB12_ADMIN_SENHA`, só no processo) | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2b. Chave que o laboratório gera | Token da API (usuário `esteiralab-automacao`) | | gerado pelo `criar-acesso-api.ps1` do [lab 04](../04-zabbix-autorregistro/README.md), nunca mostrado | [Zabbix, tokens da API](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/api_tokens) |
| Padrão do Vagrant | SSH nas VMs | `vagrant` | `vagrant ssh <vm>` (chave do Vagrant) | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

Este lab não usa a senha de laboratório (`LAB_SENHA`) e não cria PSK: proxies e agente falam sem
criptografia na rede host-only. **Troque a senha padrão do `Admin` assim que sair do laboratório.**

## O que você precisa

- As VMs **`zabbix-db`** e **`zabbix-app`** do **lab 01**, com o Zabbix 8.0.0. Este lab só cadastra objetos
  nelas pela API (prefixo `l12-` e `gp-`) e os apaga no fim; nenhum arquivo de configuração delas muda.
  O banco pode ser o do lab 01 (PostgreSQL puro) ou o do [lab 11](../11-zabbix-timescaledb/README.md)
  (com TimescaleDB, como no teste): o grupo de proxy não depende dele.
- **Três VMs novas**, definidas no [`vagrant.rb`](vagrant.rb) deste lab (o
  [`Vagrantfile`](../../infra/local/Vagrantfile) carrega o `vagrant.rb` de cada lab):

  | VM | Papel | IP | vCPU | RAM |
  |---|---|---|---|---|
  | `gp-proxy-01` | proxy 8.0.0 ativo, SQLite3 (o que cai) | 192.168.56.61 | 1 | 768 MB |
  | `gp-proxy-02` | proxy 8.0.0 ativo, SQLite3 | 192.168.56.62 | 1 | 768 MB |
  | `gp-agente` | agent2 8.0.0 dos 24 hosts de teste | 192.168.56.63 | 1 | 512 MB |

  Com as cinco ligadas: ~6 GB nominais; no laboratório, o hospedeiro foi de 8,4 para 7,5 GB livres.
  Uns 5 GB de disco por VM nova.
- Acesso à internet nas VMs novas para o repositório do Zabbix 8.0.
- Windows PowerShell 5.1 e o `ssh` do Windows.
- Um token da API do Zabbix na variável de usuário `ESTEIRALAB_ZBX_TOKEN` (lab 04, `criar-acesso-api.ps1`).
  Além do que o papel já tinha, o lab 12 usa `proxygroup.get/create/update/delete` e `hostgroup.delete`
  (o `papel.ps1` acrescenta, com o Admin) e, só no autorregistro, `action.*` e `autoregistration.*`. O token
  é lido a cada chamada (variável de ambiente, `lab.env` ou variável de usuário do Windows) e nunca é mostrado.
- O nome `zabbix.esteiralab.test` apontando para `192.168.56.21` no `hosts` do Windows.

## Versões fixadas (e por quê)

| Pacote | Versão | Motivo |
|---|---|---|
| `zabbix-proxy-sqlite3` | `2:8.0.0-1+ubuntu24.04` | o proxy precisa da **mesma versão do server** para o grupo redistribuir os hosts |
| `zabbix-agent2`, `zabbix-get`, `zabbix-sender` | `2:8.0.0-1+ubuntu24.04` | com agente **passivo**, o manual exige a mesma versão do proxy; o ativo só precisa do 7.0 ou mais novo |

`ZABBIX_PROXY_PACOTE` está em [`versoes.env`](versoes.env), nesta pasta; a versão é a `ZABBIX_VERSAO` do
`infra/local/versoes.env`. Os
scripts instalam com `--no-install-recommends` (nenhum plugin do agent2 entra), simulam antes
(`apt-get install -s`) e deixam tudo em `apt-mark hold`.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `ps/lab12-comum.ps1` | Funções comuns: comando remoto em base64, `Invoke-ScriptVm` (roda um `vm/*.sh` na VM, com argumentos), API com o token do registro, `tempos.csv`. Saídas em `LAB12_SAIDAS` ou em `saidas/` (fora do Git) |
| `ps/snap.ps1` | Snapshots só das três VMs novas, desligadas (`tirar`, `restaurar`, `apagar`, `listar`); recusa outra VM |
| `ps/estado.ps1` | Estado antes de mexer: versão do server, banco, objetos `l12-`/`gp-` sobrados, linhas do log do server sobre grupo de proxy, métodos do token, relógio, memória e disco das VMs (`-SoVms` só a última parte) |
| `ps/papel.ps1` | Acrescenta ao papel `esteiralab-automacao` os métodos do lab 12, com o Admin; só soma, grava a lista antes e depois |
| `ps/carga.ps1` | `Criar` (grupo `gp-local` com 1m e mínimo 1, os dois proxies com "Address for active agents", 24 hosts no grupo, o `l12-fixo-01` com proxy fixo e o `l12-observador` com os itens internos), `Estado`, `Failover -Valor 10s`, `Minimo -Valor 2`, `Desligar -Valor 16` / `Religar` e `Apagar` |
| `ps/coletar.ps1` | A cada 2 s: grupo, proxies, proxy de cada host e os valores novos dos itens `l12-`; grava `coletar.csv`, `atribuicoes.csv`, `chegadas.csv` e `itens.csv`. Para com o arquivo `coletar.parar` nas saídas |
| `ps/queda.ps1` | Derruba ou volta só o `gp-proxy-01`: `-Modo servico` (`systemctl stop/start`), `vm` (`VBoxManage controlvm ... poweroff` e `vagrant up`), `rede` ou `rede-ct` (`vm/rede.sh`); hora no `tempos.csv` |
| `ps/rodada.ps1` | Uma sequência de quedas sem ninguém olhando: espera o grupo Online e a divisão, derruba, espera os hosts saírem, volta, observa o rebalanceamento e roda o `medir.ps1` |
| `ps/medir.ps1` | T1 a T6, perda, maior buraco, atraso e valores em dobro por host de uma queda, a partir do `tempos.csv`, dos CSVs da coleta e do `history.get` |
| `ps/bordas.ps1` | Bordas que são só cadastro: `B1` (trap SNMP em host do grupo), `B7` (item interno em host do grupo), `Ver`, `Desfazer`, `B3Abrir`/`B3Ver`/`B3Fechar` (autorregistro) e `Contar` (valores por host numa janela) |
| `vm/proxy-instalar.sh` | Proxy 8.0 ativo com SQLite3: repositório, versão exata, simulação, `hold`, o bloco `# --- esteiralab ---` no `zabbix_proxy.conf` e a permissão do arquivo (`640 root:zabbix`) |
| `vm/agente-instalar.sh` | agent2 e ferramentas, com o bloco do lab no `zabbix_agent2.conf`: modo `normal` (`ServerActive` com `;`), `soum` (um proxy só), `virgula` (com `,`) e `auto` (mais o host `l12-auto-01` e `HostMetadata=l12-auto`) |
| `vm/rede.sh` | `cair`, `cair-ct`, `voltar` e `estado`: `iptables` bloqueando só a saída do proxy para o server na 10051 |

## Passos

```powershell
cd infra\local
vagrant up gp-proxy-01 gp-proxy-02 gp-agente zabbix-db zabbix-app
cd ..\..\labs\12-zabbix-grupos-de-proxy\ps
. .\lab12-comum.ps1
Invoke-ScriptVm gp-proxy-01 proxy-instalar.sh gp-proxy-01
Invoke-ScriptVm gp-proxy-02 proxy-instalar.sh gp-proxy-02
Invoke-ScriptVm gp-agente agente-instalar.sh normal
```

1. **Estado e papel.** `.\estado.ps1`: pare se o server não for o 8.0.0 ou se sobrar objeto `l12-`/`gp-`.
   `.\papel.ps1 -SoLer` mostra os métodos do token; `.\papel.ps1` acrescenta os que faltam (pede a senha do
   Admin sem eco, ou lê `LAB12_ADMIN_SENHA` só no processo).
2. **Cadastro.** `.\carga.ps1 -Acao Criar` e `.\carga.ps1 -Acao Estado` até o grupo ficar Online com 12 hosts
   em cada proxy. Os passivos são criados antes dos ativos de propósito: o server alterna os proxies pela
   ordem do cadastro, e intercalar os tipos deixa cada proxy com um tipo só.
3. **Coleta.** Num PowerShell à parte, `.\coletar.ps1`, ligado do começo ao fim. Espere a API responder antes
   (logo depois do `vagrant up`, a primeira chamada falha).
4. **Quedas.** `.\rodada.ps1 -Quedas 'A1:servico','A2:servico','A3:servico' -Failover 1m`, depois
   `-Quedas 'B1:vm','B2:rede' -Failover 1m` e `-Quedas 'C1:servico','C2:servico','C3:servico' -Failover 10s`.
   Com 1m, cada queda leva ~13 min (o rebalanceamento vem 10 × o período depois de o proxy voltar). Volte o
   grupo a 1m no fim (`.\carga.ps1 -Acao Failover -Valor 1m`).
5. **Bordas.**
   - Mínimo de proxies: `.\carga.ps1 -Acao Minimo -Valor 2`, uma queda, e `-Valor 1`.
   - Poucos hosts: `.\carga.ps1 -Acao Desligar -Valor 16` (os 16 saem do grupo e ficam desativados), uma
     queda com 10s, `.\carga.ps1 -Acao Religar`.
   - `.\bordas.ps1 -Borda B7`, `-Borda B1`, `-Borda Ver` depois de 1 min, `-Borda Desfazer`.
   - `ServerActive`: `Invoke-ScriptVm gp-agente agente-instalar.sh soum` e uma queda; `virgula` e
     `.\bordas.ps1 -Borda Contar -Desde <hora> -Ate <hora>`; volte com `normal`.
   - Autorregistro: `.\bordas.ps1 -Borda B3Abrir`, `agente-instalar.sh auto`, `-Borda B3Ver`, uma queda,
     `-Borda B3Ver` de novo e **`-Borda B3Fechar`**, que devolve a configuração global de criptografia do
     autorregistro ao valor gravado no `B3Abrir` (veja os avisos).
6. **No fim.** Crie o arquivo `coletar.parar` nas saídas, rode `.\carga.ps1 -Acao Apagar` (confira
   "objetos l12-/gp- que sobraram: 0"), pare os serviços (`systemctl stop` no `zabbix-server`, nos dois
   proxies e no agent2) e `vagrant halt` das cinco.

## Avisos

- **Mínimo de proxies igual ao total desliga a alta disponibilidade.** Com o mínimo 2 num grupo de 2, uma
  queda deixa o grupo Offline e nenhum host muda de proxy.
- **`ServerActive` com `;`**, nunca com `,`. Com vírgula, o agent2 trata os proxies como servidores
  independentes e todo valor é gravado duas vezes; com um proxy só, os hosts ativos que mudam de proxy
  ficam sem dado durante a queda.
- **Host desativado continua no grupo** e conta na divisão. Para testar o grupo com menos hosts, tire-os do
  grupo (o `carga.ps1 -Acao Desligar` faz isso).
- **Autorregistro:** os labs 04 e 05 deixam o autorregistro aceitando só PSK. O `B3Abrir` libera também
  conexão sem criptografia, **só durante o teste**, e o `B3Fechar` volta ao valor de antes. As ações de
  autorregistro do lab 04 continuam ligadas: o metadado `l12-auto` também cai na quarentena delas.
- **Sem criptografia** entre proxy, agente e server: a rede é host-only. Fora do laboratório, PSK ou
  certificado (o lab 03 mostra o proxy com PSK).
- **Vários clones do repositório no mesmo computador:** o vínculo do Vagrant pode ficar fora do
  repositório (variável `ESTEIRALAB_VAGRANT_DOTFILE`); use então `infra\local\vagrant-lab.ps1` no
  lugar de `vagrant` (veja o [README da raiz](../../README.md)). Com um clone só, use o `vagrant`
  comum: os scripts deste lab acham o vínculo em `infra\local\.vagrant`.
