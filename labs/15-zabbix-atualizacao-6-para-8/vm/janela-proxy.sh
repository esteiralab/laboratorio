#!/usr/bin/env bash
# upg-db: a "janela do proxy" (M3). Conta, minuto a minuto, os valores gravados em history e history_uint
# pelos itens dos hosts monitorados pelo proxy (carga-21 em diante e upg-proxy), entre dois instantes.
#   sudo bash janela-proxy.sh <epoch de início> <epoch de fim>
# A coluna do proxy em hosts muda de nome (proxy_hostid no 6.0, proxyid no 7.0 em diante): o script descobre.
set -uo pipefail
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
ini="${1:?epoch de início}"; fim="${2:?epoch de fim}"
q() { runuser -u postgres -- psql -d zabbix -Atq -F ' ' "$@"; }
col="$(q -c "SELECT column_name FROM information_schema.columns WHERE table_name='hosts' AND column_name IN ('proxy_hostid','proxyid') ORDER BY column_name LIMIT 1")"
[[ -n "$col" ]] || falhar "coluna do proxy não achada em hosts"
log "coluna do proxy em hosts: $col; janela $ini a $fim"
q -c "WITH its AS (SELECT i.itemid FROM items i JOIN hosts h ON h.hostid = i.hostid WHERE h.$col IS NOT NULL AND i.status = 0),
  v AS (SELECT clock FROM history WHERE itemid IN (SELECT itemid FROM its) AND clock BETWEEN $ini AND $fim
        UNION ALL SELECT clock FROM history_uint WHERE itemid IN (SELECT itemid FROM its) AND clock BETWEEN $ini AND $fim)
  SELECT to_char(to_timestamp(clock - clock % 60) AT TIME ZONE 'America/Sao_Paulo', 'HH24:MI') AS minuto, count(*) FROM v GROUP BY 1 ORDER BY 1"
log "itens ativos dos hosts do proxy: $(q -c "SELECT count(*) FROM items i JOIN hosts h ON h.hostid = i.hostid WHERE h.$col IS NOT NULL AND i.status = 0")"
