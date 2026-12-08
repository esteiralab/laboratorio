#!/usr/bin/env bash
# B2 (teste de borda): volta ao 7.0 pelo dump do passo 4, no upg-db.
# Pré: banco no 8.0 e o server do upg-app parado (nenhuma conexão no banco zabbix).
#   sudo bash borda-b2.sh contar      # o que foi coletado depois do dump (e se perde na volta)
#   sudo bash borda-b2.sh restaurar   # dropdb, createdb e pg_restore, com o tempo
set -uo pipefail
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
DUMP="${DUMP:-/var/tmp/zabbix-70.dump}"
q() { runuser -u postgres -- psql -d zabbix -Atc "$1"; }
[[ -f "$DUMP" ]] || falhar "dump não encontrado: $DUMP"

case "${1:?etapa}" in
  contar)
    t="$(stat -c %Y "$DUMP")"
    echo "dump: $(date -d "@$t" '+%F %T') ($(stat -c %s "$DUMP") bytes); dbversion $(q 'SELECT mandatory FROM dbversion')"
    for tb in history history_uint history_str history_text history_log trends trends_uint events alerts; do
      echo "$tb: $(q "SELECT count(*) FROM $tb WHERE clock > $t") linhas depois do dump"
    done ;;
  restaurar)
    n="$(runuser -u postgres -- psql -Atc "SELECT count(*) FROM pg_stat_activity WHERE datname = 'zabbix'")"
    [[ "$n" -eq 0 ]] || falhar "$n conexões no banco zabbix: pare o zabbix-server no upg-app antes"
    log "INICIO restaurar"
    inicio=$(date +%s.%N)
    runuser -u postgres -- dropdb zabbix || falhar "dropdb"
    runuser -u postgres -- createdb -O zabbix -E Unicode -T template0 zabbix || falhar "createdb"
    runuser -u postgres -- pg_restore -d zabbix -j 2 "$DUMP" || falhar "pg_restore"
    fim=$(date +%s.%N)
    log "FIM restaurar: $(awk -v a="$inicio" -v b="$fim" 'BEGIN { printf "%.1f", b - a }') s"
    echo "dbversion: $(q "SELECT mandatory || ' / ' || optional FROM dbversion")"
    echo "tamanho: $(q "SELECT pg_size_pretty(pg_database_size('zabbix'))")" ;;
  *) falhar "etapa desconhecida: $1" ;;
esac
