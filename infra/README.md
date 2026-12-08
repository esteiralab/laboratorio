# Infraestrutura (VMs locais)

> **LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO.** Senhas padrão, rede interna, sem TLS, sem alta
> disponibilidade e sem endurecimento. Não use estes arquivos em produção. O que muda do
> laboratório para a produção: [Do laboratório para a produção](https://esteiralab.com.br/do-laboratorio-para-a-producao/).

Tudo o que os laboratórios publicados precisam para subir as VMs fica em [`local/`](local/):

| Arquivo | Para quê |
|---|---|
| [`local/Vagrantfile`](local/Vagrantfile) | As VMs dos labs 01, 02 e 08 (Ubuntu 24.04, rede `192.168.56.0/24` do VirtualBox) e a função que cada lab usa para as VMs dele (`labs/NN-*/vagrant.rb`) |
| [`local/versoes.env`](local/versoes.env) | Versões fixadas das VMs (nenhuma `latest`). Cada lab com versões próprias tem um `versoes.env` na pasta dele, lido junto |
| [`local/provision/`](local/provision/) | Provisionamento das VMs: `base.sh` (aviso de estudo, marcador, fuso, relógio), `banco.sh`, `app.sh` e `bkp.sh` |
| [`local/vagrant-lab.ps1`](local/vagrant-lab.ps1) | Opcional: chama o `vagrant` com o vínculo das VMs numa pasta fora do repositório (variável `ESTEIRALAB_VAGRANT_DOTFILE`). Para quem mantém várias cópias do repositório no mesmo computador |

## Regras

- **Rede interna:** as VMs ficam na rede host-only do VirtualBox (`192.168.56.0/24`). Nenhuma porta é
  aberta para a internet.
- **Aviso em toda VM:** o provisionador `base` grava o aviso de estudo em `/etc/motd` e o marcador
  `/etc/esteiralab-lab`. Os scripts dos labs que criam credencial, voltam senha ou apagam dado só
  rodam onde o marcador existe.
- **Senhas:** pela regra de 3 níveis descrita no [README da raiz](../README.md) (senha padrão do
  programa, senha de laboratório do `lab.env.example` e chaves geradas na hora). Nenhuma VM tem IP
  público e nenhuma credencial de serviço externo entra aqui.
- **Já tem VMs chamadas `esteiralab-zabbix-db`, `esteiralab-zabbix-app` e assim por diante?** As VMs do laboratório se chamam `esteiralab-<vm>` no VirtualBox. Para o laboratório não colidir com elas, defina `ESTEIRALAB_PREFIXO_VM` (variável de ambiente ou linha no `lab.env`, por exemplo `ESTEIRALAB_PREFIXO_VM=estudo-`) **antes** do `vagrant up`: o Vagrantfile e os scripts passam a usar o prefixo novo. Sem a variável, nada muda.
- **Desligar no fim:** `vagrant halt` (ou `vagrant destroy -f` para apagar as VMs).

## Uso

```powershell
cd infra\local
vagrant validate                              # confere o Vagrantfile sem subir nada
vagrant status                                # as VMs e o estado de cada uma
vagrant up zabbix-db zabbix-app host-01       # lab 01
vagrant halt
```

Cada lab diz no README dele quais VMs sobem, em que ordem e quanta RAM pede.

## Nuvem

Por enquanto, só o módulo da AWS do [lab 03](../labs/03-zabbix-proxy-aws/README.md) está aqui
(`infra/terraform/aws-proxy/`, OpenTofu): uma EC2 com o Zabbix proxy, na **sua** conta. Os outros
esqueletos de nuvem **não estão neste repositório ainda**: entram quando o artigo que os usa for
publicado e o passo a passo tiver sido executado numa conta real.
