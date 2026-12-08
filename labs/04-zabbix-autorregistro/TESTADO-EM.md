# Testado em

**Situação:** executado em **2026-11-26**, das 07:03 às 09:09 (horário de Brasília). A preparação
(Dia 0) foi das 07:03 às 07:55, e a execução (Dia 1) das 08:00 às 09:09, com o server e o banco dos
artigos 1 a 3.

| Campo | Valor |
|---|---|
| VMs locais | zabbix-db e zabbix-app (2 vCPU, 2 GB), srv-win-01 (2 vCPU, 2 GB), srv-lnx-01 (1 vCPU, 1 GB); host-01 (1 vCPU, 1 GB) só no teste B2 |
| Recomendação para o leitor | pelo menos 8 GB de RAM livres no computador para as 4 VMs (5 no teste do clone) |
| Windows | Windows Server 2025 Standard **Evaluation** Core, build 26100.33158 (box `gusztavvargadr/windows-server-2025-standard-core` 2607.0.0, 8,3 GiB de download, 10,9 GB em disco depois do primeiro boot) |
| Ubuntu | 24.04.5 LTS, kernel 6.8.0-86 |
| Zabbix | server 8.0.0; agent2 8.0.0 (`2:8.0.0-1+ubuntu24.04` no Ubuntu; `zabbix_agent2-8.0.0-windows-amd64-openssl.msi` no Windows, 18.423.808 bytes, assinatura da Zabbix SIA válida, SHA256 no `versoes.env`) |
| VirtualBox / Vagrant | 7.2.22 / 2.4.9 |

## Preparação

| Etapa | Resultado |
|---|---|
| Download da box | 8 min (07:03:59 às 07:12:00), checksum conferido pelo Vagrant |
| Primeiro boot da srv-win-01 | 2 min 41 s, com a troca de nome e o reinício |
| Licença de avaliação | chegou em **"Initial grace period", 10 dias, 0 rearm**: a ativação online não acontece sozinha. Com `slmgr /ato`, passou a **180 dias** |
| Memória da srv-win-01 parada (Server Core) | cerca de 1 GB usado de 2 GB |

## Tempo até o host aparecer

Medido pelo `medir-registro.ps1` (relógio do banco; resolução de 1 s; as VMs ficam a menos de 0,05 s
do hospedeiro pelas Guest Additions do VirtualBox).

| Rodada | Evento de autorregistro | Host criado | Primeiro dado |
|---|---|---|---|
| Ubuntu, agente instalado (apt) | 1 s | 3 s | 28 s |
| Windows, agente instalado (MSI) | no mesmo segundo | 1 s | 12 s |
| Ubuntu, metadado mudado e agente reiniciado (B4 e B5, 3 rodadas) | 2 s | 2 a 3 s | 12 a 18 s |
| Host **apagado**, agente sem reiniciar (B1 e B3, 5 rodadas) | 6 s a 2 min 13 s | igual ao evento | 7 a 53 s depois do host |

- Do agente no ar ao host com dados: **menos de 30 s** nas instalações.
- O host apagado **volta sozinho**, mas não na hora: enquanto isso, o log do server mostra
  `cannot send list of active checks ...: host [srv-win-01] not found`. Reiniciar o agente faz ele
  voltar em segundos.
- MSI: instalado em 4,1 s, sem nenhuma pergunta. O serviço se chama **Zabbix Agent 2**, com início
  automático, e a configuração fica em `C:\Program Files\Zabbix Agent 2\zabbix_agent2.conf`.

## O que o autorregistro criou

| | srv-lnx-01 | srv-win-01 |
|---|---|---|
| Grupos | `Servidores/Linux`, `Ambiente/Local` e o padrão `Discovered hosts` | `Servidores/Windows`, `Ambiente/Local` e `Discovered hosts` |
| Template | Linux by Zabbix agent active | Windows by Zabbix agent active |
| Tags | `os: linux`, `ambiente: local` | `os: windows`, `ambiente: local` |
| Criptografia | PSK nos dois sentidos | PSK nos dois sentidos |
| Inventário | automático (sistema preenchido) | automático; o nome veio `SRV-WIN-01`, em maiúsculas (`system.hostname`) |

- **As ações se somam:** o grupo e a tag do ambiente vêm de uma ação, e os do sistema, de outra.
- Todo host autorregistrado também cai em `Discovered hosts` (Administração > Geral > Outros).
- As operações não aparecem em Relatórios > Log de ações (que é de alertas): ficam no **Log de
  auditoria**, com o usuário **System**.

## Consumo

| | Memória da VM | Agente | CPU do agente |
|---|---|---|---|
| srv-lnx-01 | 323 a 325 MB de 961 MB | 27 MB | 0,1% |
| srv-win-01 | 873 a 884 MB de 2.029 MB | 37 MB | 6 s de CPU em 23 min |

## Testes de borda

| # | Teste | Resultado |
|---|---|---|
| B1 | Host apagado com o agente vivo | Volta sozinho, em 6 s a 2 min 13 s (tabela acima) |
| B1 | Host **desabilitado** com o agente vivo | Nenhum evento em 3 min: continua desabilitado. É o jeito de tirar um host do ar sem ele voltar |
| B2 | **Clone**: o host-01 (.41) com o mesmo nome, metadado e PSK do srv-lnx-01 (.52), por 13 min | **Nenhum** evento, nenhuma mudança de interface (.52 o tempo todo) e nada no log. Os valores das duas máquinas entraram **misturados** no mesmo host: o `system.uptime` recebeu duas séries nos mesmos segundos (2782, 2812... e 32, 62...). Mistura silenciosa |
| B3 | Windows com o metadado do Linux (`os=linux`) | Entra com o template do Linux; 21 de 79 itens "não suportados" em 4 min |
| B3 | Metadado corrigido **sem** apagar o host | As ações rodam de novo (o grupo do Windows entra), mas o template não liga: `cannot link template(s) "Windows by Zabbix agent active" to host "srv-win-01": conflicting item key "agent.ping" found`. O do Linux continua. Conserto: apagar o host (voltou certo em 2 min 10 s) |
| B4 | Metadado com erro de digitação (`os=lnux`) | Cai na **quarentena** em 2 s: host desabilitado, sem template, no grupo de revisão |
| B5 | Agente sem PSK, server só com PSK | Recusado: `autoregistration from "192.168.56.52" denied (...): connection type "unencrypted" is not allowed for autoregistration` |
| B5 | PSK errada (identidade certa) | Recusado já no TLS: no server, `tls_psk_do_binder`; no agente, `SSL alert number 47` |
| B5 | Migração (server aceitando os dois modos) | O agente sem PSK entra, e o host nasce **sem** criptografia: o modo misto é só para a troca |

**Cuidado observado:** com o autorregistro só em PSK, o próprio agente do server (host "Zabbix server",
criado à mão, sem metadado) também pediu autorregistro e foi recusado. Se o modo sem criptografia
estiver aceito, uma ação de quarentena por "metadado não casa" pegaria esse host e o desabilitaria.

## Problemas que apareceram (resumo)

- **Servidores principais do Ubuntu fora do ar no dia** (`archive` e `security.ubuntu.com`): o
  `apt-get` ficou parado sem erro. Saída: o espelho do país (`br.archive.ubuntu.com`). O mesmo
  problema deixou as VMs sem NTP (`ntp.ubuntu.com`); quem segurou a hora foram as Guest Additions.
- **Avaliação do Windows sem ativação:** 10 dias até o `slmgr /ato`.
- **Lista de métodos do papel de API:** o `apiinfo.version` é público e não pode entrar na lista; a
  API recusa o papel inteiro.
- **Cópia do `.vagrant\`** para outra pasta com permissões abertas: o `ssh.exe` do Windows ignora a
  chave, e o `vagrant ssh` parece travado (está pedindo uma senha que não aparece).
- **Box com o Windows Update e o Defender desligados:** o template do Windows abre alertas de TPM,
  Secure Boot e "sem atualização há 120 dias". Laboratório isolado, nunca servidor de verdade.

## Histórico

| Data | O que mudou |
|---|---|
| 2026-11-26 | Lab preparado a partir do roteiro aprovado |
| 2026-11-26 | Primeira execução completa, com os testes de borda B1 a B5 |
