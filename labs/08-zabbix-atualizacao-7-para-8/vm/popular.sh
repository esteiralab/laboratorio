#!/usr/bin/env bash
# upg-db: gera N dias de histórico para trás (um valor por minuto) e as tendências por hora,
# para os itens numéricos ativos dos hosts de carga (carga-*). Rode com o zabbix-server PARADO
# (o cache do server não sabe dos valores inseridos por fora).
#   sudo bash popular.sh 7
# A curva é um seno diário com ruído: serve para o volume e o tamanho do banco, não para análise.
set -euo pipefail
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
DIAS="${1:-7}"
fim=$(( $(date +%s) / 60 * 60 - 60 ))
ini=$(( fim - DIAS * 86400 ))
psql_z() { runuser -u postgres -- psql -d zabbix -v ON_ERROR_STOP=1 -Atq "$@"; }

psql_z -c "DROP TABLE IF EXISTS lab08_itens;
  CREATE UNLOGGED TABLE lab08_itens AS
  SELECT i.itemid, i.value_type, (i.itemid % 7) AS fase, 20 + (i.itemid % 50) AS base
  FROM items i JOIN hosts h ON h.hostid = i.hostid
  WHERE h.host LIKE 'carga-%' AND i.value_type IN (0, 3) AND i.flags IN (0, 4) AND i.status = 0;"
log "itens: $(psql_z -c "SELECT value_type || ':' || count(*) FROM lab08_itens GROUP BY value_type ORDER BY value_type" | tr '\n' ' ')"

for (( d = 0; d < DIAS; d++ )); do
  a=$(( ini + d * 86400 )); b=$(( a + 86400 - 60 ))
  psql_z -c "
    INSERT INTO history (itemid, clock, value, ns)
    SELECT it.itemid, t, it.base + 15 * sin(2 * pi() * t / 86400.0 + it.fase) + random() * 5, 0
    FROM lab08_itens it, generate_series($a, $b, 60) t WHERE it.value_type = 0
    ON CONFLICT DO NOTHING;
    INSERT INTO history_uint (itemid, clock, value, ns)
    SELECT it.itemid, t, round(it.base + 15 * sin(2 * pi() * t / 86400.0 + it.fase) + random() * 5)::bigint, 0
    FROM lab08_itens it, generate_series($a, $b, 60) t WHERE it.value_type = 3
    ON CONFLICT DO NOTHING;"
  log "dia $((d + 1)) de $DIAS: history e history_uint"
done

psql_z -c "
  INSERT INTO trends (itemid, clock, num, value_min, value_avg, value_max)
  SELECT it.itemid, h, 60, v, v + 2.5, v + 5
  FROM lab08_itens it, generate_series($ini / 3600 * 3600, $fim / 3600 * 3600 - 3600, 3600) h,
       LATERAL (SELECT it.base + 15 * sin(2 * pi() * h / 86400.0 + it.fase) AS v) x
  WHERE it.value_type = 0 ON CONFLICT DO NOTHING;
  INSERT INTO trends_uint (itemid, clock, num, value_min, value_avg, value_max)
  SELECT it.itemid, h, 60, round(v)::bigint, round(v + 2.5)::bigint, round(v + 5)::bigint
  FROM lab08_itens it, generate_series($ini / 3600 * 3600, $fim / 3600 * 3600 - 3600, 3600) h,
       LATERAL (SELECT it.base + 15 * sin(2 * pi() * h / 86400.0 + it.fase) AS v) x
  WHERE it.value_type = 3 ON CONFLICT DO NOTHING;
  DROP TABLE lab08_itens;"
log "trends e trends_uint"
runuser -u postgres -- vacuumdb -q -z -d zabbix -t history -t history_uint -t trends -t trends_uint
log "VACUUM ANALYZE feito; banco: $(psql_z -c "SELECT pg_size_pretty(pg_database_size('zabbix'))")"
