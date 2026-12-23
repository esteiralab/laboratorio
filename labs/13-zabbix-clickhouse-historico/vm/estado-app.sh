#!/usr/bin/env bash
# Estado do zabbix-app (só leitura). Roda como root. Não mostra senha nem token.
set -u
echo "== hora: $(date -Is)"
echo "== marcador"; ls -la /etc/esteiralab-lab 2>&1
echo "== versão do server"; zabbix_server -V | head -1
echo "== pacotes zabbix"; dpkg-query -W -f='${Package} ${Version}\n' 'zabbix-*' 2>/dev/null
echo "== cliente psql / curl"; psql --version 2>/dev/null || echo "sem psql"; curl --version | head -1
echo "== zabbix_server.conf (sem senha)"
grep -E "^\s*(DBHost|DBName|DBUser|HistoryProvider|HousekeepingFrequency|LogFile|LogSlowQueries|StartDBSyncers)\s*=" /etc/zabbix/zabbix_server.conf | sed -E 's/(password=)[^,;]*/\1***/'
echo "== scripts do ClickHouse no pacote"; dpkg -L zabbix-sql-scripts 2>/dev/null | grep -i clickhouse | head -30 || echo "sem diretório clickhouse"
echo "== frontend"; ls -la /etc/zabbix/web/zabbix.conf.php 2>&1; grep -c HISTORY_PROVIDERS /etc/zabbix/web/zabbix.conf.php 2>/dev/null
echo "== serviços"; systemctl is-active zabbix-server nginx php8.3-fpm zabbix-agent2
echo "== porta do agent2"; ss -ltn | grep -E ':10050\b' || echo "nada em 10050"
echo "== disco"; df -h / /tmp; echo "== memória"; free -m
