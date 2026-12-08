#!/usr/bin/env bash
# Mede o consumo de uma VM do laboratório (memória, CPU, disco e, se houver, o banco).
# Copie para a VM e rode com sudo; a saída é texto pronto para o registro de medições.
#   vagrant upload ../../labs/01-zabbix-8-pacotes/medir.sh /tmp/medir.sh zabbix-app
#   vagrant ssh zabbix-app -c 'sudo bash /tmp/medir.sh M0'
set -uo pipefail
rotulo="${1:-medicao}"

echo "## $(hostname) - $rotulo - $(date -Is)"
echo
echo "### Memória (MB)"
free -m
echo
echo "### Memória por processo (RSS somado, MB)"
for p in zabbix_server postgres php-fpm8.3 nginx zabbix_agent2; do
  kb="$(ps -C "$p" -o rss= 2>/dev/null | awk '{s += $1} END {print s + 0}')"
  [[ "$kb" -gt 0 ]] && printf '%-15s %6d MB (%d processos)\n' "$p" "$((kb / 1024))" "$(ps -C "$p" --no-headers 2>/dev/null | wc -l)"
done
echo
echo "### CPU (vmstat 5 12: 1 minuto; média de us+sy e de wa)"
vmstat 5 12 | awk 'NR > 3 {us += $13; sy += $14; wa += $16; n++} END {printf "us+sy: %.1f%%  wa: %.1f%%  (%d amostras)\n", (us + sy) / n, wa / n, n}'
echo
echo "### Disco"
df -h /
if command -v psql >/dev/null && id postgres >/dev/null 2>&1 && [[ -d /var/lib/postgresql ]]; then
  echo
  echo "### Banco"
  du -sh /var/lib/postgresql
  runuser -u postgres -- psql -Atc "SELECT 'zabbix: ' || pg_size_pretty(pg_database_size('zabbix'))" 2>/dev/null || true
fi
