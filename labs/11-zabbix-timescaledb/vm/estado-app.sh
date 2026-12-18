#!/usr/bin/env bash
# Estado do zabbix-app antes do lab 11 (só leitura). Roda como root. Não mostra senha.
set -u
echo "== hora: $(date -Is)"
echo "== versão do server"; zabbix_server -V | head -1
echo "== pacotes zabbix"; dpkg-query -W -f='${Package} ${Version}\n' 'zabbix-*' 2>/dev/null
echo "== cliente psql"; psql --version 2>/dev/null || echo "sem psql"
echo "== zabbix_server.conf (sem senha)"
grep -E "^\s*(DBHost|DBName|DBUser|HousekeepingFrequency|MaxHousekeeperDelete|AllowUnsupportedDBVersions|LogFile|StartDBSyncers)\s*=" /etc/zabbix/zabbix_server.conf
echo "(linhas não listadas usam o padrão)"
echo "== schema.sql do TimescaleDB"
ls -la /usr/share/zabbix/sql-scripts/postgresql/timescaledb/ 2>&1
echo "== serviços"; systemctl is-active zabbix-server nginx php8.3-fpm zabbix-agent2
echo "== memória"; free -m
