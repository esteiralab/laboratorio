# Lab 05: autorregistro do agente Zabbix na AWS, pelo proxy

Uma instância Linux nova numa VPC da AWS entra no Zabbix de casa **sozinha, pelo proxy**: o agente 2
ativo fala só com o IP privado do proxy, dentro da VPC, com o metadado `os=linux;amb=aws` e a PSK
global do autorregistro. O server, atrás do NAT de casa, busca tudo no proxy passivo do
[lab 03](../03-zabbix-proxy-aws/README.md). Nenhuma porta de casa é aberta, e a instância do agente
não tem porta aberta para a internet.

Parte dos labs [03](../03-zabbix-proxy-aws/README.md) (proxy, OpenTofu, `aws-lab.ps1`) e
[04](../04-zabbix-autorregistro/README.md) (ações, PSK do autorregistro, token da API).

> **Laboratório de estudo, não é produção.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).
> Este lab cria **instâncias EC2 com IP público na sua conta da AWS**, que cobra por hora: faça o
> `tofu destroy` no fim e use a trava de custo (`trava_horas`).

O passo a passo com as explicações está no artigo
[Zabbix 8 na AWS: instâncias que se cadastram sozinhas pelo proxy](https://esteiralab.com.br/artigos/zabbix-8-autorregistro-aws-proxy/).

## Senhas e usuários

| Nível | Onde | Usuário | Senha ou comando | Documentação |
|---|---|---|---|---|
| 1. Padrão do programa | Frontend e API do Zabbix (VMs do [lab 01](../01-zabbix-8-pacotes/README.md)) | `Admin` | `zabbix` | [Zabbix, primeiro login](https://www.zabbix.com/documentation/8.0/en/manual/installation/guides/basic_config/login) |
| 2b. Chave que o laboratório gera | Token da API (usuário `esteiralab-automacao`) e PSKs do autorregistro e do proxy | | gerados pelo `criar-acesso-api.ps1` do [lab 04](../04-zabbix-autorregistro/README.md), nunca mostrados | [Zabbix, PSK](https://www.zabbix.com/documentation/8.0/en/manual/encryption/using_pre_shared_keys) |
| 2b. Chave que o laboratório gera | SSH nas EC2 (sem senha; os agentes só pela ponte do proxy) | `ubuntu` | `ssh-keygen -t ed25519 -f $HOME\.ssh\esteiralab-proxy` (a mesma do lab 03) | [OpenSSH, ssh-keygen](https://man.openbsd.org/ssh-keygen) |
| 3. Serviço externo | Conta da AWS (usuário IAM só do lab) | chave de acesso | variáveis `ESTEIRALAB_AWS_ACCESS_KEY_ID` e `ESTEIRALAB_AWS_SECRET_ACCESS_KEY` (veja o [lab 03](../03-zabbix-proxy-aws/README.md)) | [AWS, chaves de acesso](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html) |

Este lab não usa a senha de laboratório (`LAB_SENHA`).

```
casa (NAT)                                      AWS sa-east-1, VPC padrão
zabbix-app (server 8.0) ──saída──► internet ──► proxy-aws (t3.micro, passivo, PSK)
zabbix-db (PostgreSQL)                              ▲ :10051 pelo IP privado
                                                    │ agente ATIVO, PSK do autorregistro
                                                 srv-aws-01 (t3.micro, sem porta aberta;
                                                   SSH só pela ponte do proxy)
```

## O que tem aqui

| Caminho | Onde roda | O que faz |
|---|---|---|
| [`../../infra/terraform/aws-proxy/`](../../infra/terraform/aws-proxy/) | Windows (OpenTofu) | Proxy e, com `agentes_linux`, as instâncias com agente; trava de custo com `trava_horas` |
| [`ps/aws-comum.ps1`](ps/aws-comum.ps1) | Windows | Funções comuns: `tofu output` sem mostrar IP, `ssh_config` próprio com ponte, relógio |
| [`ps/ssh-aws.ps1`](ps/ssh-aws.ps1) | Windows | Gera o `ssh_config`, espera o cloud-init, manda a PSK do proxy, roda comandos |
| [`ps/configurar-acao-aws.ps1`](ps/configurar-acao-aws.ps1) | Windows | Grupo `Ambiente/AWS` e a ação "metadado contém `amb=aws` **e** proxy = `proxy-aws`" |
| [`ps/medir-aws.ps1`](ps/medir-aws.ps1) | Windows | Mede uma rodada: do gatilho ao host criado e ao primeiro dado |
| [`ps/borda-aws.ps1`](ps/borda-aws.ps1) | Windows | B6 (metadado que mente), B2-AWS (mesmo nome em casa e na AWS), B7 (link fora) |
| [`ps/conferir-iam.ps1`](ps/conferir-iam.ps1) | Windows | Testa a política IAM ação por ação no simulador, sem criar nada |
| [`ps/conferir-aws-vazia.ps1`](ps/conferir-aws-vazia.ps1) | Windows | Confere pela CLI que não sobrou nada depois do `destroy` |
| [`ps/remover-proxy.ps1`](ps/remover-proxy.ps1) | Windows | Tira do server a ação AWS, os hosts, os itens internos e o proxy |
| [`vm/frequencia-proxy.sh`](vm/frequencia-proxy.sh) | zabbix-app | Troca `ProxyConfigFrequency` e `ProxyDataFrequency` (e volta ao padrão) |
| [`vm/foto-aws.sql`](vm/foto-aws.sql) | zabbix-db | Estado dos hosts da AWS: monitorado por, proxy, grupos, tags, pedidos de autorregistro |

## Segredos

Todos em variáveis de ambiente de usuário do Windows, lidos só pelo processo que precisa, na ordem
dos outros scripts do laboratório (variável de ambiente do processo, `lab.env` e, por último, a
variável de usuário). Nunca em arquivo do repositório:

| Variável | O quê | Quem cria |
|---|---|---|
| `ESTEIRALAB_AWS_ACCESS_KEY_ID`, `ESTEIRALAB_AWS_SECRET_ACCESS_KEY` | Chave do usuário IAM do laboratório | Você (lab 03) |
| `ESTEIRALAB_ZBX_TOKEN` | Token da API (papel em lista de permitidos) | `criar-acesso-api.ps1` (lab 04) |
| `ESTEIRALAB_ZBX_AUTOREG_PSK` | PSK do autorregistro | `criar-acesso-api.ps1` (lab 04) |
| `ESTEIRALAB_ZBX_PROXY_PSK` | PSK entre o server e o proxy | `criar-acesso-api.ps1 -PskProxy` |

A PSK **nunca** vai no `user_data`: ele fica legível na AWS e no estado do OpenTofu. Ela chega à EC2
por SSH, pela entrada padrão do comando.

## Passo a passo (resumo)

1. **Papel da API e PSK do proxy** (uma vez, com a senha do Admin):
   `..\04-zabbix-autorregistro\ps\criar-acesso-api.ps1 -SoPapel -PskProxy`.
2. **OpenTofu** com `agentes_linux = ["srv-aws-01"]`, `artigo = "05"` e `trava_horas = 5` num
   `.tfvars` fora do repositório, mais `meu_ip_cidr` e `chave_publica_ssh` na linha de comando.
3. `ps\ssh-aws.ps1 gerar`, `ps\ssh-aws.ps1 esperar` e `ps\ssh-aws.ps1 proxy-psk`.
4. **Cadastre o proxy pela interface**, como no passo 3 do [lab 03](../03-zabbix-proxy-aws/README.md)
   (nome `proxy-aws`, **Passivo**, PSK, identidade `PSK-proxy-aws`). A PSK é a que você já criou no
   passo 1 e mandou para a EC2 no passo 3.
5. `ps\configurar-acao-aws.ps1`.
6. `ps\medir-aws.ps1 -Gatilho instalar -Rotulo R1`: o agente entra sozinho.
7. No fim: `ps\remover-proxy.ps1`, `tofu destroy` e `ps\conferir-aws-vazia.ps1`.

O que foi testado, com os números do dia: [`TESTADO-EM.md`](TESTADO-EM.md).
