#!/usr/bin/env bash
# EC2 do artigo 3: foto de consumo (memória, CPU de 1 minuto, disco, SQLite e rede).
# Uso: sudo medir-proxy.sh <rótulo>    (ex.: M0, M1)
set -uo pipefail
rotulo="${1:-medida}"
echo "== $rotulo $(date -Is)"
free -m | awk 'NR==2 {print "memoria_usada_mb=" $3 " total_mb=" $2 " disponivel_mb=" $7}'
vmstat 5 12 | awk 'NR>3 {us+=$13; sy+=$14; n++} END {printf "cpu_media_1min=%.1f%%\n", (us+sy)/n}'
df -m / | awk 'NR==2 {print "disco_usado_mb=" $3}'
echo "sqlite_kb=$(du -k /var/lib/zabbix/zabbix_proxy.db | cut -f1)"
ps -C zabbix_proxy -o rss= | awk '{s+=$1} END {print "rss_proxy_somado_mb=" int(s/1024)}'
dev="$(ip route show default | awk '{print $5; exit}')"
echo "rede_${dev}_rx_bytes=$(cat /sys/class/net/$dev/statistics/rx_bytes) tx_bytes=$(cat /sys/class/net/$dev/statistics/tx_bytes)"
