#!/usr/bin/env bash
# Mede uma VM do lab 08: o medir.sh do lab 01 (memória, CPU, disco) mais, no upg-db,
# o tamanho das tabelas grandes e a dbversion do Zabbix.
#   sudo bash medir.sh M0
set -uo pipefail
rotulo="${1:-medicao}"

echo "## $(hostname) - $rotulo - $(date -Is)"
echo; echo "### Memória (MB)"; free -m
echo; echo "### Memória por processo (RSS somado, MB)"
for p in zabbix_server zabbix_proxy postgres php-fpm8.3 nginx zabbix_agent2; do
  kb="$(ps -C "$p" -o rss= 2>/dev/null | awk '{s += $1} END {print s + 0}')"
  [[ "$kb" -gt 0 ]] && printf '%-15s %6d MB (%d processos)\n' "$p" "$((kb / 1024))" "$(ps -C "$p" --no-headers 2>/dev/null | wc -l)"
done
echo; echo "### CPU (vmstat 5 12: 1 minuto; média de us+sy e de wa)"
vmstat 5 12 | awk 'NR > 3 {us += $13; sy += $14; wa += $16; n++} END {printf "us+sy: %.1f%%  wa: %.1f%%  (%d amostras)\n", (us + sy) / n, wa / n, n}'
echo; echo "### Disco"; df -h /
echo; echo "### Pacotes do Zabbix"; dpkg-query -W -f='${Package} ${Version}\n' 'zabbix-*' 2>/dev/null | grep -v '^zabbix-release ' || true
if [[ -d /var/lib/postgresql/16 ]]; then
  q() { runuser -u postgres -- psql -d zabbix -Atc "$1" 2>&1; }
  echo; echo "### Banco"
  echo "zabbix: $(q "SELECT pg_size_pretty(pg_database_size('zabbix'))") ($(q "SELECT pg_database_size('zabbix')") bytes)"
  echo "dbversion: $(q "SELECT mandatory || ' / ' || optional FROM dbversion")"
  echo; echo "### Tabelas maiores (total com índices; linhas estimadas)"
  q "SELECT relname || ' ' || pg_size_pretty(pg_total_relation_size(c.oid)) || ' ' || reltuples::bigint
     FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relkind = 'r' ORDER BY pg_total_relation_size(c.oid) DESC LIMIT 10"
fi
if [[ -f /var/lib/zabbix/zabbix_proxy.db ]]; then
  echo; echo "### Banco do proxy (SQLite)"; ls -l /var/lib/zabbix/zabbix_proxy.db
fi
