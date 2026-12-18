#!/usr/bin/env bash
# Passos da migração no zabbix-app (lab 11). Roda como root.
#   migrar-app.sh parar    para server e frontend (o manual: "must be down for the period of migration")
#   migrar-app.sh schema   roda o schema.sql do TimescaleDB contra o banco na outra VM, cronometrado
#   migrar-app.sh subir    sobe server e frontend e mostra o log do server ao subir
# A senha do banco vai num ~/.pgpass temporário (600), lida do zabbix_server.conf e nunca impressa,
# como no lab 01; o arquivo é apagado no fim.
set -eu
PASSO=${1:?parar, schema ou subir}
LOG=/var/log/zabbix/zabbix_server.log
SCHEMA=/usr/share/zabbix/sql-scripts/postgresql/timescaledb/schema.sql
echo "inicio;$PASSO;$(date -Is);$(date +%s)"
case "$PASSO" in
  parar)
    systemctl stop zabbix-server nginx php8.3-fpm
    systemctl is-active zabbix-server nginx php8.3-fpm || true
    ;;
  schema)
    PGPASSFILE=$(mktemp); export PGPASSFILE
    trap 'rm -f "$PGPASSFILE"' EXIT
    printf '192.168.56.22:5432:zabbix:zabbix:%s\n' "$(sed -n 's/^DBPassword=//p' /etc/zabbix/zabbix_server.conf)" > "$PGPASSFILE"
    chmod 600 "$PGPASSFILE"
    T0=$(date +%s.%N)
    set +e
    cat "$SCHEMA" | psql -X -h 192.168.56.22 -U zabbix zabbix > /root/l11-schema-saida.txt 2>&1
    RC=$?
    set -e
    echo "schema_s;$(awk -v a="$(date +%s.%N)" -v b="$T0" 'BEGIN{printf "%.1f", a-b}')"
    echo "schema_rc;$RC"
    echo "== saída do schema.sql"; cat /root/l11-schema-saida.txt
    ;;
  subir)
    L0=$(wc -l < $LOG)
    systemctl start zabbix-server nginx php8.3-fpm
    for i in $(seq 1 60); do
      tail -n +$((L0 + 1)) $LOG | grep -q "server #0 started" && break
      sleep 2
    done
    systemctl is-active zabbix-server nginx php8.3-fpm || true
    echo "== log do server ao subir"
    tail -n +$((L0 + 1)) $LOG | grep -iE "Starting Zabbix|TimescaleDB|database|compression|version|cannot|error|server #0 started" | head -30
    ;;
esac
echo "fim;$PASSO;$(date -Is);$(date +%s)"
