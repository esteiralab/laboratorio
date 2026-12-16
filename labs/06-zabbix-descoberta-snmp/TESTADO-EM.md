# Testado em

Execução de 2026-11-27 (Dia 0) e 2026-11-29 (Dia 1, 10:03 a 12:32). Números do dia, sem segredo.

## Versões

| Item | Versão |
|---|---|
| Zabbix server e frontend | 8.0.0 (`2:8.0.0-1+ubuntu24.04`), template "Mikrotik by SNMP" 8.0-4 |
| MikroTik CHR | RouterOS 7.24.7 (long-term), `chr-7.24.7.vdi.zip` (45.207.440 bytes, SHA256 oficial conferido), licença gratuita |
| VMs das CHRs | 1 vCPU, 320 MB (o mínimo do v7 é 256 + 8 × CPUs × (interfaces − 1) = 272), placas Intel 82540EM, disco SATA |
| Cliente SNMP no zabbix-app | `snmp` 5.9.4+dfsg-1.1ubuntu3.3; `tcpdump` 4.99.4 |
| VirtualBox / Windows | 7.2.22 / Windows PowerShell 5.1 |

## Dia 0: o CHR de fábrica

- Primeiro login (console serial): `admin` sem senha, pergunta da licença e **troca de senha obrigatória** ("Ctrl-C to skip").
- Ligados de fábrica: cliente DHCP na ether1; ftp, ssh, telnet, www, winbox, api, api-ssl e **reverse-proxy**; SNMP desligado, com a community `public` em `::/0`.
- **`engineID` de fábrica: `80 00 3A 8C 04`** (só o prefixo da MikroTik, sufixo vazio), **igual em toda CHR**. O `system-id` das duas, clonadas da mesma imagem, saiu diferente.
- SNMPv3 no RouterOS 7.24.7: só MD5/SHA1 e DES/AES (SHA256, SHA512, AES192 e AES256 dão "syntax error").
- Ao `snmpget` do zabbix-app: v3 em 9 ms, v2c em 6 ms; `public` e v2c contra o equipamento só-v3: tempo esgotado.
- O eco da console do RouterOS repete a linha digitada (quebrada pela largura do terminal): o `chr-console.ps1` não registra o eco nem a resposta de linhas com segredo.

## Dia 1: os equipamentos entram sozinhos

Regras com intervalo de 1 min (só no laboratório). Segundos depois do T0 (R1: primeira resposta SNMP do equipamento ligando; R2/R3: `host.delete` com o equipamento no ar).

| Rodada | Equipamento | Evento | Host | 1º dado | Itens do LLD | 1º tráfego |
|---|---|---|---|---|---|---|
| R1 | sw-core-01 (v3) | 26,6 | 38,0 | 41,6 | 45,8 | 165,6 |
| R1 | sw-acesso-01 (v2c) | 3,9 | 16,1 | 18,9 | 20,6 | 163,9 |
| R2 | sw-core-01 | 6,0 | 17,8 | 33,0 | 52,8 | 196,0 |
| R2 | sw-acesso-01 | 46,9 | 58,9 | 73,9 | 77,9 | 197,9 |
| R3 | sw-core-01 | 26,1 | 37,4 | 44,1 | 63,5 | 207,1 |
| R3 | sw-acesso-01 | −3,8 | 8,5 | 14,2 | 18,4 | 138,2 |

- Do evento ao host: ~12 s em todas as rodadas. Do T0 ao evento: a espera pelo ciclo da regra.
- No R3 do `sw-acesso-01`, o host foi recriado por um evento "Up" de 3,8 s **antes** do `host.delete`.
- As macros (inclusive secretas) funcionam nos campos SNMP das verificações; o host nasce com a interface SNMP da verificação (versão e macros) **e com uma interface de agente (10050) a mais**, criada pelo ICMP. Entra também no grupo "Discovered hosts".
- **Varredura da faixa grande** (regra temporária, ICMP e v3, `192.168.56.2-99,192.168.56.101-254`): 249 IPs em **65,8 s** num ciclo.

### LLD de interfaces

- 9 itens por interface; `lo` filtrada pelo template. Interface nova (`vlan10`): itens em 35,5 s, 1º dado em 91 s, 1º tráfego em 151 s. Removida: itens desabilitados em 61 s, apagados em 7 dias. `comment` na porta: nome dos itens atualizado em 20 s.

### v2c × v3 no fio (3 min por equipamento)

| | v2c | v3 authPriv |
|---|---|---|
| Pacotes | 366 | 378 |
| Com a community em claro | 360 | (só as sondas da regra v2c) |
| `sysName` / `ether1` legíveis | 3 / 15 vezes | 0 / 0 |
| Bytes | 54.237 | 78.456 (+45%) |
| Tempo de resposta (média, 60 pares) | 0,78 ms | 0,68 ms |

## Dia 1: testes de borda

| # | Teste | Resultado |
|---|---|---|
| B3a | Porta desligada pelo administrador | **"Link down" abriu** (~36 s) e o LLD **desabilitou** os itens da porta (filtro de admin status do template); voltaram 56 s depois de religada |
| B3b | Cabo puxado (`setlinkstate3 off`) | "Link down" em 49 s; fica aberto com o cabo fora; fecha 28 s depois da volta |
| B1a | Community errada no Zabbix (macro do host) | Interface vermelha em 81 s (`timed out`); "No SNMP data collection" em 413 s; volta em 25 s |
| B1c | Community desligada no equipamento | Descoberta: SNMP "Down", ICMP "Up"; nenhum host novo |
| B2 | v3 com senha errada (macro do host) | **Sem efeito em 10 min** (cache do server). Depois do `snmp_cache_reload`: itens "não suportados" (`Bad parse of ASN.1 type ...` ou `Probe successful, cannot retrieve OID ... timed out`), **interface verde, nenhum alerta** |
| B4 | Equipamento some (energia cortada) | SNMP vermelho em 76 s; "Unavailable by ICMP ping" em 157 s ("No SNMP data collection" depende dele e não abre); host **desabilitado** pela ação em 650 s |
| B4 (volta) e B4c | "Habilitar host" da ação de descoberta (evento "Descoberto") | **Registrado na auditoria, mas o host continuou desabilitado** (3 repetições, uma com a outra ação desligada). Com o equipamento no ar, o host desabilitado à mão não é religado pelo "Up" |
| B7 | Migração v2c → v3 | A regra v3 acha o IP, mas não cria host novo nem troca a interface; desligado o v2c, interface vermelha em 66 s; `host.update` para v3: verde em 71 s. **A regra v2c do legado, ainda ativa, desabilitou o host migrado 10 min depois** ("Down ≥ 600 s") |
| B6 | `engineID` repetido (os dois em v3) | O `sw-core-01` falhou em silêncio (7 itens "não suportados", interface verde). `engine-id-suffix` próprio em cada um: tudo de volta em 70 s |
| B5 | Troca de IP (.62 → .63) | Um segundo host, `sw-acesso-01_2`, no .63; o antigo parado no .62 |

## Consumo

- CHR: ~112 MiB livres de 320 MiB, CPU de 0 a 4%, disco 89,2 MiB (69,1 livres). As duas com snapshots: 143,3 MB.
- Server: `discovery worker` 4,1% ocupado; `snmp poller` (assíncrono) 0%.
- 45 e 54 itens ativos e 25 gatilhos por equipamento; ~122 pacotes SNMP por minuto por equipamento.
