#!/usr/bin/env bash
# Passos da migração no zabbix-db (lab 11). Roda como root. Cada passo imprime a hora de início e fim.
#   migrar-db.sh dump       pg_dump -Fc do banco (a volta atrás), com tempo e tamanho
#   migrar-db.sh conf       shared_preload_libraries e telemetria desligada, num arquivo do conf.d;
#                           timescaledb-tune só em --dry-run (registrado, não aplicado); restart
#   migrar-db.sh extensao   CREATE EXTENSION timescaledb, versão e licença
set -eu
PASSO=${1:?dump, conf ou extensao}
CONF=/etc/postgresql/16/main
P="sudo -u postgres psql -X -q -t -A"
echo "inicio;$PASSO;$(date -Is);$(date +%s)"
case "$PASSO" in
  dump)
    mkdir -p /var/backups/l11 && chown postgres: /var/backups/l11
    T0=$(date +%s.%N)
    sudo -u postgres pg_dump -Fc -f /var/backups/l11/zabbix-antes-timescaledb.dump zabbix
    echo "pg_dump_s;$(awk -v a="$(date +%s.%N)" -v b="$T0" 'BEGIN{printf "%.1f", a-b}')"
    echo "pg_dump_bytes;$(stat -c %s /var/backups/l11/zabbix-antes-timescaledb.dump)"
    echo "df_raiz_livre;$(df -B1 --output=avail / | tail -1 | tr -d ' ')"
    ;;
  conf)
    [ -f $CONF/postgresql.conf.antes-l11 ] || cp -p $CONF/postgresql.conf $CONF/postgresql.conf.antes-l11
    cat > $CONF/conf.d/timescaledb.conf <<'EOF'
# Lab 11: TimescaleDB carregado no início do PostgreSQL e sem telemetria para a Timescale.
shared_preload_libraries = 'timescaledb'
timescaledb.telemetry_level = off
EOF
    chown postgres: $CONF/conf.d/timescaledb.conf
    echo "== conf.d/timescaledb.conf"; cat $CONF/conf.d/timescaledb.conf
    echo "== timescaledb-tune --dry-run (só registrado)"
    timescaledb-tune --dry-run --yes --pg-config=/usr/lib/postgresql/16/bin/pg_config --conf-path=$CONF/postgresql.conf </dev/null 2>&1 | tail -40 || true
    T0=$(date +%s.%N); systemctl restart postgresql@16-main
    echo "restart_s;$(awk -v a="$(date +%s.%N)" -v b="$T0" 'BEGIN{printf "%.1f", a-b}')"
    $P -c "select 'shared_preload_libraries', current_setting('shared_preload_libraries');"
    $P -c "select 'telemetry_level', current_setting('timescaledb.telemetry_level');"
    ;;
  extensao)
    T0=$(date +%s.%N)
    $P -c "CREATE EXTENSION IF NOT EXISTS timescaledb CASCADE;" zabbix
    echo "create_extension_s;$(awk -v a="$(date +%s.%N)" -v b="$T0" 'BEGIN{printf "%.1f", a-b}')"
    $P -c "select 'extversion', extversion from pg_extension where extname='timescaledb';" zabbix
    $P -c "select 'licenca', current_setting('timescaledb.license');" zabbix
    ;;
esac
echo "fim;$PASSO;$(date -Is);$(date +%s)"
