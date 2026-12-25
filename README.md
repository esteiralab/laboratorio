# Esteira Lab: laboratório

> **LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

Laboratório do [Esteira Lab](https://esteiralab.com.br), site em português de tutoriais de
ferramentas open source. **Cada artigo do site usa uma pasta deste repositório:** os arquivos que
você vê no tutorial são os daqui, com as versões fixadas e testadas.

**Como instalamos:** como as empresas instalam. Pacotes ou binários oficiais numa máquina
virtual, com o banco de dados em VM separada.

- VMs com **Vagrant + VirtualBox** em [`infra/local/`](infra/local/Vagrantfile), versões em [`infra/local/versoes.env`](infra/local/versoes.env).
- Uma pasta por artigo em [`labs/`](labs/), com o passo a passo e o arquivo "Testado em".
- Senhas e usuários do laboratório em [`lab.env.example`](lab.env.example) (veja "Senhas" abaixo).

**Correções e dúvidas:** abra uma *issue*. Este repositório é publicado a partir de um repositório
de trabalho e **não recebe pull request**: o que for aceito lá seria apagado na publicação seguinte.

## Mapa dos artigos

| Lab | Artigo no site | VMs |
|---|---|---|
| [`01-zabbix-8-pacotes`](labs/01-zabbix-8-pacotes/README.md) | [Zabbix 8.0 LTS com pacotes oficiais: servidor e frontend numa VM, PostgreSQL em outra, monitorando o primeiro host](https://esteiralab.com.br/artigos/zabbix-8-pacotes-postgresql-separado/) | zabbix-db, zabbix-app, host-01 | <!-- lab:01 -->
| [`02-zabbix-dr`](labs/02-zabbix-dr/README.md) | [Zabbix 8.0 com recuperação de desastre: backup do PostgreSQL por pull, perda total de VM e restauração com RTO e RPO medidos](https://esteiralab.com.br/artigos/zabbix-8-recuperacao-de-desastre/) | as do artigo 1 + zabbix-bkp | <!-- lab:02 -->
| [`03-zabbix-proxy-aws`](labs/03-zabbix-proxy-aws/README.md) | [Zabbix 8.0 com proxy na AWS: servidor em casa, nenhuma porta aberta e teste de queda do link com perda zero](https://esteiralab.com.br/artigos/zabbix-8-proxy-aws/) | as do artigo 1 + uma EC2 na sua conta da AWS | <!-- lab:03 -->
| [`04-zabbix-autorregistro`](labs/04-zabbix-autorregistro/README.md) | [Hosts novos sem clicar: autorregistro do agente no Zabbix 8 com Windows Server e Linux](https://esteiralab.com.br/artigos/zabbix-8-autorregistro-windows-linux/) | as do artigo 1 + srv-lnx-01 e srv-win-01 (Windows Server de avaliação) | <!-- lab:04 -->
| [`05-zabbix-autorregistro-aws`](labs/05-zabbix-autorregistro-aws/README.md) | [Zabbix 8 na AWS: instâncias que se cadastram sozinhas pelo proxy](https://esteiralab.com.br/artigos/zabbix-8-autorregistro-aws-proxy/) | as dos artigos 1, 3 e 4 + EC2 na sua conta da AWS | <!-- lab:05 -->
| [`06-zabbix-descoberta-snmp`](labs/06-zabbix-descoberta-snmp/README.md) | [Descoberta de rede com SNMP no Zabbix 8: o switch que se cadastra sozinho](https://esteiralab.com.br/artigos/zabbix-8-descoberta-rede-snmp/) | as do artigo 1 + sw-core-01 e sw-acesso-01 (MikroTik CHR, criadas pelo `VBoxManage`) | <!-- lab:06 -->
| [`08-zabbix-atualizacao-7-para-8`](labs/08-zabbix-atualizacao-7-para-8/README.md) | [Atualizar o Zabbix 7.0 LTS para o 8.0 LTS: banco, templates e o que quebrou](https://esteiralab.com.br/artigos/zabbix-8-atualizacao-7-para-8/) | upg-app, upg-db, upg-proxy (próprias) | <!-- lab:08 -->
| [`11-zabbix-timescaledb`](labs/11-zabbix-timescaledb/README.md) | [TimescaleDB no Zabbix 8: particionamento, compressão e o housekeeper que não acompanha](https://esteiralab.com.br/artigos/timescaledb-zabbix-8-compressao-housekeeper/) | as do artigo 1 (zabbix-app e zabbix-db) | <!-- lab:11 -->
| [`12-zabbix-grupos-de-proxy`](labs/12-zabbix-grupos-de-proxy/README.md) | [Grupos de proxy no Zabbix 8: um proxy cai, os hosts mudam sozinhos, e o que se perde no caminho](https://esteiralab.com.br/artigos/zabbix-8-grupos-de-proxy-failover/) | as do artigo 1 + gp-proxy-01, gp-proxy-02 e gp-agente | <!-- lab:12 -->
| [`13-zabbix-clickhouse-historico`](labs/13-zabbix-clickhouse-historico/README.md) | [ClickHouse como histórico no Zabbix 8: quanto disco poupa, quando a consulta ganha e o que fica de fora](https://esteiralab.com.br/artigos/zabbix-8-clickhouse-historico/) | as do artigo 1 + ch-historico (ClickHouse) | <!-- lab:13 -->
| [`15-zabbix-atualizacao-6-para-8`](labs/15-zabbix-atualizacao-6-para-8/README.md) | [Zabbix 6.0 perde o suporte em 28/02: atualizar direto para o 8.0, o que quebra e como voltar](https://esteiralab.com.br/artigos/zabbix-6-para-8-atualizacao-direta/) | upg-app, upg-db, upg-proxy (as mesmas do artigo 8; só um dos dois por vez) | <!-- lab:15 -->

Os demais laboratórios entram aqui quando o artigo deles for publicado e o laboratório for
reexecutado do zero.

## Requisitos

| Onde | Mínimo |
|---|---|
| Computador (artigo 1) | VirtualBox 7.2 e Vagrant 2.4; **9 GB de RAM livres**; uns 20 GB de disco para as VMs | <!-- lab:01 -->
| Computador (artigo 2) | o mesmo, com **10 GB de RAM livres** | <!-- lab:02 -->
| Computador (artigo 3) | o mesmo do artigo 1 (**9 GB de RAM livres**), mais OpenTofu e AWS CLI | <!-- lab:03 -->
| Conta da AWS (artigo 3) | conta pessoal, com orçamento e alerta; uma sessão de 4 horas custa cerca de US$ 0,10 (veja o `TESTADO-EM.md` do lab) | <!-- lab:03 -->
| Computador (artigo 4) | o mesmo do artigo 1, mais **4 GB** para as duas VMs novas e **uns 9 GB** de download da box do Windows Server de avaliação | <!-- lab:04 -->
| Computador e conta da AWS (artigo 5) | os dos artigos 3 e 4; as EC2 a mais ficam em `t3.micro` com trava de custo (`trava_horas`) | <!-- lab:05 -->
| Computador (artigo 6) | o mesmo do artigo 1, com **8 GB de RAM livres**; cada CHR (MikroTik, licença gratuita) usa 320 MB | <!-- lab:06 -->
| Computador (artigo 8) | o mesmo, com **5 GB de RAM livres** (VMs próprias) | <!-- lab:08 -->
| Computador (artigo 15) | o mesmo, com **5 GB de RAM livres** (as VMs `upg-*`, que não convivem com as do artigo 8) e uns 20 GB de disco | <!-- lab:15 -->
| Computador (artigo 11) | as duas VMs do artigo 1 (**4 GB de RAM**), uns **6 GB livres** na raiz do `zabbix-db` e espaço para os snapshots | <!-- lab:11 -->
| Computador (artigo 12) | as duas VMs do artigo 1 mais três VMs novas (**~6 GB de RAM nominais** com as cinco ligadas e uns 5 GB de disco por VM nova) | <!-- lab:12 -->

Os scripts dos artigos rodam no **Windows PowerShell 5.1** (Windows sem WSL) ou dentro das
VMs (bash). Cada lab diz em `TESTADO-EM.md` quando foi testado e com quais versões.

## Senhas e usuários (3 níveis)

Antes de subir qualquer VM, copie o arquivo de valores do laboratório:

```powershell
Copy-Item lab.env.example lab.env      # Windows PowerShell
```

```bash
cp lab.env.example lab.env             # Linux, macOS, Git Bash
```

| Nível | O que é | Onde está |
|---|---|---|
| 1. Senha padrão do programa | O login que o programa traz (Zabbix `Admin` / `zabbix`) | Na documentação oficial; o README de cada lab traz a tabela, com o link |
| 2. Senha de laboratório | A senha dos usuários e papéis que o laboratório cria (banco, backup, usuários de teste do Zabbix) | **Só** no [`lab.env.example`](lab.env.example) (`LAB_SENHA`), e vale só no laboratório local |
| 2b. Chave que o laboratório gera | PSK do Zabbix, chave SSH | Geradas na hora, como a documentação ensina, em `saidas/` ou em `*.psk`, que o Git ignora |
| 3. Serviço externo | AWS, Google Cloud, Telegram, API do Zabbix | **Nunca** neste repositório: cada pessoa usa a conta dela, em variável de ambiente citada pelo nome no `lab.env.example` |

Os scripts leem cada valor nesta ordem: parâmetro do script, variável de ambiente, `lab.env` (ou,
se ele não existir, o `lab.env.example`) e, por último, a variável de ambiente de usuário do Windows.
O arquivo `lab.env` não vai para o Git. **A senha de laboratório nunca serve fora do laboratório.**

## VMs dos tutoriais

```powershell
cd infra\local
vagrant up zabbix-db zabbix-app host-01      # artigo 1
vagrant up zabbix-bkp                        # artigo 2
vagrant up upg-db upg-app upg-proxy          # artigo 8
vagrant halt                                 # no fim, sempre
```

Quem mantém **várias cópias** deste repositório no mesmo computador pode guardar o vínculo das VMs
(a pasta `.vagrant`) fora delas: defina `ESTEIRALAB_VAGRANT_DOTFILE` com a pasta e use
[`infra/local/vagrant-lab.ps1`](infra/local/vagrant-lab.ps1) no lugar do `vagrant` (mesmos argumentos).
Com uma cópia só, o `vagrant` comum basta.

| VM | Papel | IP | vCPU | RAM | Lab |
|---|---|---|---|---|---|
| zabbix-db | PostgreSQL 16 | 192.168.56.22 | 2 | 2 GB | 01, 02 |
| zabbix-app | Zabbix server, frontend e agent2 | 192.168.56.21 | 2 | 2 GB | 01, 02 |
| host-01 | Primeiro host monitorado | 192.168.56.41 | 1 | 1 GB | 01, 02 |
| zabbix-bkp | Servidor de backup (pull) | 192.168.56.23 | 1 | 1 GB | 02 |
| upg-db | PostgreSQL 16 (Zabbix 7.0 para 8.0) | 192.168.56.32 | 2 | 2 GB | 08 |
| upg-app | Zabbix server e frontend 7.0 para 8.0 | 192.168.56.31 | 2 | 2 GB | 08 |
| upg-proxy | Proxy 7.0 para 8.0 | 192.168.56.33 | 1 | 1 GB | 08 |

Rede host-only `192.168.56.0/24` do VirtualBox. Os IPs ficam abaixo do `.100`, fora da faixa
do DHCP padrão do VirtualBox (`.101` a `.254`). As VMs se chamam `esteiralab-<nome>` no VirtualBox (para mudar o prefixo, veja `ESTEIRALAB_PREFIXO_VM` no [`infra/README.md`](infra/README.md)).

## Segurança

- **Cada VM mostra o aviso** "LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO" a cada login (`/etc/motd`) e
  ganha o marcador `/etc/esteiralab-lab`. Os scripts que criam credencial, voltam senha ou apagam
  dado **param** se a máquina não tiver o marcador, para um engano não atingir um servidor real.
  Forçar numa VM descartável é de propósito e está documentado no README de cada lab.
- **Firewall em toda VM** (ufw), liberando cada porta só para quem precisa dela.
- **Backup por pull** no artigo 2: as VMs de origem não têm acesso ao backup.
- **Travas no DR:** o script de desastre só destrói `esteiralab-zabbix-db` ou `esteiralab-zabbix-app`.
- **Tokens (Telegram, API do Zabbix) só em variável de ambiente** da sessão, nunca em arquivo.
- As senhas padrão dos programas devem ser trocadas no primeiro acesso fora do laboratório.

## Estrutura

```
lab.env.example       senha de laboratório e usuários (copie para lab.env)
infra/local/          Vagrantfile, versoes.env e provisionamento das VMs dos tutoriais
labs/NN-*/            um laboratório por artigo (passos, configurações, scripts, TESTADO-EM)
scripts/lib/          funções que os scripts leem (lab.env, pastas de saída)
tests/                validar.py (validação sem executar nada)
```

## Validar sem subir nada

```bash
python3 tests/validar.py         # YAML, SQL, lab.env.example, sintaxe dos scripts, versões e IPs das VMs
```

```powershell
cd infra\local; vagrant validate
```

## Licença

Os arquivos deste repositório (configurações, scripts e documentação) estão sob a
[licença MIT](LICENSE). O repositório não redistribui as ferramentas: só referencia os
pacotes oficiais, cada um com a própria licença (Zabbix é AGPLv3; PostgreSQL tem a licença
PostgreSQL).
