#!/usr/bin/env bash
# Mede quanto dura um ciclo de uma regra de descoberta que varre muitos IPs: captura, no zabbix-app,
# o que sai do server para cada IP da faixa (ping, SNMP e, para IP que não existe, a pergunta ARP,
# porque o pacote nem sai sem o ARP), menos os IPs já monitorados (.61 e .62, com coleta de rotina).
# Duração do ciclo = da primeira sonda até a primeira sonda do último IP tocado.
# O pcap fica em /tmp desta VM e é apagado no fim (sem community: a regra é só ICMP e v3).
# Uso: varredura-medir.sh <segundos>
set -euo pipefail
seg=$1
dir=$(mktemp -d /tmp/esteiralab-varr.XXXXXX); chmod 700 "$dir"; trap 'rm -rf "$dir"' EXIT
filtro='((src host 192.168.56.21 and (icmp[icmptype]=icmp-echo or udp dst port 161)) or (arp and arp[7]=1 and arp src host 192.168.56.21)) and not host 192.168.56.61 and not host 192.168.56.62'
sudo timeout "$seg" tcpdump -i eth1 -nn -U -w "$dir/v.pcap" "$filtro" 2>/dev/null || true
sudo chown "$(id -u)" "$dir/v.pcap"
tcpdump -r "$dir/v.pcap" -nn -tt 2>/dev/null | awk '
  { t=$1; ip=""
    if (match($0, /who-has [0-9.]+/)) { ip=substr($0, RSTART+8, RLENGTH-8); arp++ }
    else if (match($0, /> [0-9.]+[:.]/)) { d=substr($0, RSTART+2, RLENGTH-3); split(d, p, "."); ip=p[1]"."p[2]"."p[3]"."p[4]
      if (index($0, "ICMP echo request")) icmp++; else snmp++ }
    if (ip == "" || ip == "192.168.56.1" || ip == "192.168.56.100") next
    if (!(ip in prim)) { prim[ip]=t; n++; if (!ini) ini=t; fim=t } }
  END { printf "[varredura] IPs tocados: %d; duracao do ciclo: %.1f s\n", n, fim-ini
        printf "[varredura] pacotes: ARP %d, ICMP %d, SNMP %d\n", arp, icmp, snmp }'
