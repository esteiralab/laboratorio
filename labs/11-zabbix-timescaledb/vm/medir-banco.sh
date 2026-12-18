#!/usr/bin/env bash
# Medidas do banco do lab 11 (só leitura). Roda como root no zabbix-db.
#   medir-banco.sh <rótulo> [rapido]
# Saída em linhas "chave;valor" (bytes e epoch), fácil de comparar entre as fases.
# "rapido" pula os count(*) e o min(clock) por item (usado entre ciclos do housekeeper, quando só
# o tamanho e as tuplas mortas interessam).
set -u
R=${1:?rótulo}; MODO=${2:-completo}
P="sudo -u postgres psql -X -q -t -A -F ; zabbix"
ITENS="select i.itemid from items i join hosts h on h.hostid=i.hostid where h.host like 'l11-serie-%' and i.key_ like 'l11.valor[%'"
echo "rotulo;$R"; echo "hora;$(date -Is)"; echo "epoch;$(date +%s)"
$P -c "select 'db_bytes', pg_database_size('zabbix');"
for t in history_uint trends_uint history auditlog; do
  $P -c "select '${t}_total', pg_total_relation_size('$t'), '${t}_tabela', pg_relation_size('$t'),
          '${t}_indices', pg_indexes_size('$t');" | tr ';' '\n' | paste -d';' - -
done
# Com o TimescaleDB, a hypertable pai fica vazia: o tamanho real é o das fatias.
if $P -c "select 1 from pg_extension where extname='timescaledb'" | grep -q 1; then
  echo "timescaledb;$($P -c "select extversion from pg_extension where extname='timescaledb'")"
  echo "licenca;$($P -c "show timescaledb.license")"
  for t in history_uint trends_uint history auditlog; do
    $P -c "select '${t}_ht_total', total_bytes, '${t}_ht_tabela', table_bytes, '${t}_ht_indices', index_bytes,
            '${t}_ht_toast', toast_bytes from hypertable_detailed_size('$t');" | tr ';' '\n' | paste -d';' - -
    $P -c "select '${t}_fatias', count(*), '${t}_fatias_comprimidas', count(*) filter (where is_compressed),
            '${t}_fatia_mais_velha', coalesce(min(range_start_integer),0), '${t}_fatia_mais_nova', coalesce(max(range_end_integer),0)
            from timescaledb_information.chunks where hypertable_name='$t';" | tr ';' '\n' | paste -d';' - -
    $P -c "select '${t}_comp_antes', coalesce(before_compression_total_bytes,0), '${t}_comp_depois', coalesce(after_compression_total_bytes,0)
            from hypertable_compression_stats('$t');" 2>/dev/null | tr ';' '\n' | paste -d';' - -
  done
  $P -c "select 'job', job_id, proc_name, hypertable_name, schedule_interval, coalesce(config::text,'') from timescaledb_information.jobs order by job_id;"
fi
$P -c "select 'stat_' || relname, n_live_tup, n_dead_tup, coalesce(to_char(last_autovacuum,'YYYY-MM-DD\"T\"HH24:MI:SS'),'-'),
        coalesce(to_char(last_vacuum,'YYYY-MM-DD\"T\"HH24:MI:SS'),'-') from pg_stat_user_tables where relname in ('history_uint','trends_uint');"
if [ "$MODO" != rapido ]; then
  $P -c "select 'l11_linhas_history_uint', count(*), 'l11_min_clock', coalesce(min(clock),0), 'l11_max_clock', coalesce(max(clock),0)
          from history_uint where itemid in ($ITENS);" | tr ';' '\n' | paste -d';' - -
  # O mais velho de cada item: o housekeeper anda item a item.
  $P -c "with m as (select itemid, min(clock) c from history_uint where itemid in ($ITENS) group by itemid)
          select 'l11_min_clock_por_item', min(c), max(c), count(*) from m;"
  $P -c "select 'l11_linhas_trends_uint', count(*) from trends_uint where itemid in ($ITENS);"
  $P -c "select 'linhas_history_uint_total', count(*) from history_uint;"
fi
echo "df_raiz_usado;$(df -B1 --output=used / | tail -1 | tr -d ' ')"
echo "df_raiz_livre;$(df -B1 --output=avail / | tail -1 | tr -d ' ')"
