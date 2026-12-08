# Lab 04: autorregistro do agente no Zabbix 8 (Windows e Linux, local)

Laboratório do **artigo 4**. Um **Windows Server 2025** e um **Ubuntu 24.04** entram sozinhos no
Zabbix 8.0 dos artigos 1 e 2: o agente 2 é instalado sem perguntas (MSI com parâmetros no Windows,
apt no Ubuntu), se apresenta com um **metadado** e vira um host com grupo, template, tags e
inventário. A conexão do autorregistro usa **PSK**.

> **Estado:** testado em 2026-11-26 (veja o
> [`TESTADO-EM.md`](TESTADO-EM.md): tempos, testes de borda, consumo e os problemas que apareceram).

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

O passo a passo com as explicações está no artigo
[Hosts novos sem clicar: autorregistro do agente no Zabbix 8 com Windows Server e Linux](https://esteiralab.com.br/artigos/zabbix-8-autorregistro-windows-linux/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend e API do Zabbix (VMs do [lab 01](../01-zabbix-8-pacotes/README.md)) | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2b. Chave que o laboratório gera | Usuário `esteiralab-automacao` do Zabbix | `esteiralab-automacao` | token da API gerado pelo `criar-acesso-api.ps1` (a senha do usuário é aleatória e descartada na hora) | [Zabbix, API tokens](https://www.zabbix.com/documentation/8.0/en/manual/web_interface/frontend_sections/users/api_tokens) |
| 2b. Chave que o laboratório gera | PSK do autorregistro (identidade `PSK-autorregistro-esteiralab`) | | 256 bits aleatórios, gerados pelo `criar-acesso-api.ps1` | [Zabbix, PSK](https://www.zabbix.com/documentation/8.0/en/manual/encryption/using_pre_shared_keys) |
| Padrão do Vagrant | SSH e WinRM nas VMs | `vagrant` | `vagrant ssh <vm>` (a box do Windows usa `vagrant` / `vagrant`) | [Vagrant, usuário `vagrant`](https://developer.hashicorp.com/vagrant/docs/boxes/base#vagrant-user) |

Este lab não usa a senha de laboratório (`LAB_SENHA`). O token e as PSKs **nunca** vão para o Git: ficam
em variáveis de ambiente de usuário do Windows (veja "Segredos").

## Desenho

```
srv-win-01 .51  Windows Server 2025 Core (avaliação)  ─┐ agente 2 ATIVO, PSK
srv-lnx-01 .52  Ubuntu 24.04                           ├─► zabbix-app .21:10051 (server 8.0.0)
host-01    .41  (só no teste do clone, B2)            ─┘        └─ zabbix-db .22 (PostgreSQL 16)
```

- **Direto no server, sem proxy.** O agente é **só ativo**: ele sai da VM para a 10051. Nenhuma porta
  de entrada no Windows nem no Ubuntu.
- **Metadado é convenção, não texto livre:** `os=windows;amb=local`, `os=linux;amb=local`. As
  condições das ações diferenciam maiúsculas, e o metadado vai em texto claro mesmo com PSK.
- **Ações que se somam**, uma por dimensão:

| Ação | Condição (metadado) | O que faz |
|---|---|---|
| Autorregistro: Windows | contém `os=windows` | host, grupo `Servidores/Windows`, template **Windows by Zabbix agent active**, tag `os=windows`, inventário automático |
| Autorregistro: Linux | contém `os=linux` | host, grupo `Servidores/Linux`, template **Linux by Zabbix agent active**, tag `os=linux`, inventário automático |
| Autorregistro: ambiente local | contém `amb=local` | grupo `Ambiente/Local`, tag `ambiente=local` |
| Autorregistro: quarentena | não casa com `os=(linux\|windows)` | host **desabilitado** em `Quarentena/Autorregistro`, tag `revisar=sim` |

- **PSK do autorregistro:** global (Administração > Geral > Autorregistro), uma identidade
  (`PSK-autorregistro-esteiralab`) e uma chave de 256 bits. O host criado herda o PSK.

## A Windows de avaliação

A VM usa a box `gusztavvargadr/windows-server-2025-standard-core` (versão e SHA256 no
[`versoes.env`](../../infra/local/versoes.env)): o **Windows Server de avaliação da Microsoft**
(180 dias, **só para teste**, proibido em produção), empacotado por terceiro, com 8,3 GiB de download.
A box vem com o Windows Update, o Defender e o UAC **desligados**: serve para um laboratório isolado
numa rede host-only, nunca para um servidor de verdade. Quem preferir a fonte direta baixa a ISO no
[Evaluation Center](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-server-2025) (pede
cadastro). Este repositório não redistribui nenhuma imagem.

`slmgr /dlv` (no provisionamento base) mostra quantos dias de avaliação restam.

## O que tem aqui

| Caminho | Onde roda | O que faz |
|---|---|---|
| [`ps/criar-acesso-api.ps1`](ps/criar-acesso-api.ps1) | Windows, **uma vez**, por quem tem a senha do Admin | Usuário de automação (papel Super admin com a API em lista de permitidos, sem frontend), token com validade e a PSK do autorregistro, os dois no registro do Windows |
| [`ps/zbx-lab.ps1`](ps/zbx-lab.ps1) | Windows | Usa o token e a PSK só dentro do processo: `checar`, `api`, `vagrant` |
| [`ps/configurar-autorregistro.ps1`](ps/configurar-autorregistro.ps1) | Windows | Grupos, as quatro ações e a PSK global, pela API (idempotente) |
| [`vm/agente-linux.sh`](vm/agente-linux.sh) | Ubuntu | agent2 na versão exata, com autorregistro e PSK, sem perguntas |
| [`win/agente-windows.ps1`](win/agente-windows.ps1) | Windows Server | MSI do agent2 com parâmetros, PSK por arquivo, sem regra de firewall |
| [`ps/medir-registro.ps1`](ps/medir-registro.ps1) + [`vm/registro-vigiar.sh`](vm/registro-vigiar.sh) | Windows + zabbix-db | Tempo do gatilho ao evento, ao host criado e ao primeiro dado |
| [`ps/borda.ps1`](ps/borda.ps1) + [`vm/foto-autorregistro.sql`](vm/foto-autorregistro.sql) | Windows + VMs | Testes de borda B1 a B5 |
| [`win/agente-ajustar.ps1`](win/agente-ajustar.ps1) | Windows Server | Troca o metadado (teste B3) |
| [`ps/aplicar-segredos.ps1`](ps/aplicar-segredos.ps1) | Windows | Plano B: todos os passos com segredo num comando só |
| [`config/`](config/) | — | Exemplos de configuração, sem segredo |

## Segredos: nenhum em arquivo

O token da API e a PSK ficam em **variáveis de ambiente de usuário do Windows**, com nome próprio
(`ESTEIRALAB_ZBX_TOKEN` e `ESTEIRALAB_ZBX_AUTOREG_PSK`), criadas pelo `criar-acesso-api.ps1`. Os
scripts os leem na hora, na ordem dos outros scripts do laboratório (variável de ambiente do
processo, `lab.env` e, por último, a variável de usuário), e os entregam só ao processo que
precisa. As variáveis novas só aparecem em terminais abertos depois de criadas.
- a API é chamada **do Windows** (`http://zabbix.esteiralab.test/api_jsonrpc.php`), com
  `Authorization: Bearer`. Numa empresa, a API fica atrás de HTTPS;
- a PSK chega às VMs pelo ambiente do processo do `vagrant`, e o script de cada VM a grava num
  arquivo restrito (600 no Ubuntu; ACL de SYSTEM e Administradores no Windows). O MSI recebe
  `TLSPSKFILE`, e não `TLSPSKVALUE`, e roda sem log detalhado.

O usuário de automação é **Super admin** porque o `autoregistration.update` só aceita esse tipo. O
que limita o estrago é a **lista de métodos permitidos** do papel (o script testa que um método fora
dela é negado), o grupo **sem acesso ao frontend** e o **prazo** do token.

## Passo a passo

Pré-requisito: `zabbix-db` e `zabbix-app` do [artigo 1](../01-zabbix-8-pacotes/README.md) e o nome
`zabbix.esteiralab.test` apontando para 192.168.56.21 no `hosts` do Windows.

```powershell
cd infra\local
vagrant box add gusztavvargadr/windows-server-2025-standard-core --box-version 2607.0.0 --provider virtualbox
vagrant up zabbix-db zabbix-app
vagrant up srv-lnx-01 srv-win-01          # só o básico; o agente vem depois
cd ..\..
$l = '.\labs\04-zabbix-autorregistro\ps'
& "$l\criar-acesso-api.ps1"               # uma vez: pede a senha do Admin, sem eco
& "$l\zbx-lab.ps1" checar                 # os dois segredos presentes (sem mostrar)
& "$l\configurar-autorregistro.ps1"       # grupos, ações e PSK global
& "$l\medir-registro.ps1" -Alvo srv-lnx-01 -Gatilho instalar
& "$l\medir-registro.ps1" -Alvo srv-win-01 -Gatilho instalar
```

Sem medição, o agente entra com `& "$l\zbx-lab.ps1" vagrant provision srv-lnx-01 --provision-with agente`.

Pela interface, o mesmo caminho: **Alertas > Ações > Ações de autorregistro** e **Administração >
Geral > Autorregistro**.

**Testes de borda:** `& "$l\borda.ps1" -Teste B1` (e B1-desabilitar, B4, B5, B3, B2).

**Fim:** `vagrant halt` em todas as VMs de `infra\local`.
