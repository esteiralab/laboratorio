#!/usr/bin/env bash
# Captura o SNMP entre o zabbix-app e um equipamento e mostra o que um curioso na rede leria.
# O .pcap bruto (que, no v2c, tem a community em texto claro) fica SÓ em /tmp desta VM, é
# analisado aqui e apagado no fim. Ao Windows chega só este resumo, com a community mascarada.
#
# Uso: captura-snmp.sh <ip> <segundos> <nome-legivel> [nome-legivel...]
#   nome-legivel: textos que, se aparecerem no pacote, mostram que a resposta viaja aberta
#                 (ex.: o sysName "sw-acesso-01" e "ether1")
set -euo pipefail
ip=$1; seg=$2; shift 2
dir=$(mktemp -d /tmp/esteiralab-cap.XXXXXX)
chmod 700 "$dir"
trap 'rm -rf "$dir"' EXIT
pcap="$dir/cap.pcap"

sudo timeout "$seg" tcpdump -i any -nn -s 0 -U -w "$pcap" "udp port 161 and host $ip" 2>/dev/null || true
sudo chown "$(id -u)" "$pcap"

mascara() { sed -E 's/C="[^"]*"/C="<community>"/g; s/C=[^ ]+ /C=<community> /g'; }
txt=$(tcpdump -r "$pcap" -nn -tt -vv 2>/dev/null | mascara)

pacotes=$(tcpdump -r "$pcap" -nn 2>/dev/null | wc -l)
bytes=$(tcpdump -r "$pcap" -nn -tt -v 2>/dev/null | grep -o 'length [0-9]*)' | tr -dc '0-9\n' | awk '{s+=$1} END {print s+0}')
com_community=$(printf '%s\n' "$txt" | grep -c 'C="<community>"\|C=<community> ' || true)
v3_cifrado=$(printf '%s\n' "$txt" | grep -c 'encrypted\|\[!scoped PDU\]\|ScopedPDU' || true)

echo "[captura] ip=$ip segundos=$seg pacotes=$pacotes bytes_ip=$bytes pacotes_por_min=$(awk -v p="$pacotes" -v s="$seg" 'BEGIN{printf "%.1f", p*60/s}')"
echo "[captura] pacotes com o campo da community em texto claro: $com_community"
echo "[captura] pacotes v3 com o conteúdo cifrado: $v3_cifrado"
for nome in "$@"; do
  n=$(strings -n 4 "$pcap" | grep -c -- "$nome" || true)
  echo "[captura] '$nome' legível no pacote: $n vezes"
done
# Tempo de resposta: da pergunta (zabbix-app -> ip:161) à resposta (ip:161 -> zabbix-app) na
# mesma porta de origem, em milissegundos.
# (com -i any, a linha traz "eth1 Out IP" antes dos endereços: o par origem > destino é achado por regex)
tcpdump -r "$pcap" -nn -tt 2>/dev/null | awk -v ip="$ip" '
  { t=$1; if (!match($0, /[0-9.]+ > [0-9.]+:/)) next; par=substr($0, RSTART, RLENGTH-1); split(par, p, " > "); src=p[1]; dst=p[2] }
  dst == (ip ".161") { split(src,a,"."); porta=a[5]; pend[porta]=t; next }
  src == (ip ".161") { split(dst,a,"."); porta=a[5]; if (porta in pend) { d=(t-pend[porta])*1000; s+=d; n++; if (n==1||d<mn) mn=d; if (d>mx) mx=d; delete pend[porta] } }
  END { if (n) printf "[captura] resposta: %d pares, media %.2f ms, min %.2f ms, max %.2f ms\n", n, s/n, mn, mx; else print "[captura] resposta: nenhum par" }'
echo "[captura] amostra (mascarada):"
printf '%s\n' "$txt" | grep -v '^\s*$' | head -6 | cut -c1-220
