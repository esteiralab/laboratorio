#!/usr/bin/env bash
# Estado da ch-historico (só leitura). Roda como root.
set -u
echo "== hora: $(date -Is)"; echo "== marcador"; ls -la /etc/esteiralab-lab 2>&1
echo "== pacotes clickhouse"; dpkg-query -W -f='${Package} ${Version}\n' 'clickhouse-*' 2>/dev/null || echo "nenhum"
echo "== serviço"; systemctl is-active clickhouse-server 2>&1
echo "== portas"; ss -ltn | grep -E ':(8123|9000)\b' || echo "nada em 8123/9000"
echo "== versão"; clickhouse-client -q "select version()" 2>&1
echo "== tabelas zabbix"; clickhouse-client -q "select name, total_rows, formatReadableSize(total_bytes) from system.tables where database='zabbix' order by 1" 2>&1
echo "== disco"; df -h / /var/lib/clickhouse 2>/dev/null; echo "== memória"; free -m
