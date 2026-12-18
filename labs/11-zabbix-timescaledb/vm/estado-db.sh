#!/usr/bin/env bash
# Estado do zabbix-db antes do lab 11 (só leitura). Roda como root. Não mostra senha.
set -u
P="sudo -u postgres psql -X -q -A -F ; zabbix"
echo "== hora: $(date -Is)"
echo "== pacote postgresql-16"; dpkg-query -W -f='${Package} ${Version}\n' 'postgresql-16' 'postgresql-client-16' 2>/dev/null
echo "== timescaledb instalado?"; dpkg-query -W -f='${Package} ${Version} ${Status}\n' 'timescaledb*' 2>/dev/null || echo "nenhum"
echo "== versão do servidor"; $P -t -c "select version();"
echo "== parâmetros"
$P -t -c "select name, setting, coalesce(unit,'') from pg_settings where name in
 ('shared_preload_libraries','max_worker_processes','shared_buffers','work_mem','maintenance_work_mem',
  'effective_cache_size','max_wal_size','autovacuum','config_file','data_directory') order by name;"
echo "== include_dir do postgresql.conf"; grep -nE "^\s*include_dir" /etc/postgresql/16/main/postgresql.conf; ls -la /etc/postgresql/16/main/conf.d/ 2>/dev/null
echo "== banco"; $P -t -c "select pg_size_pretty(pg_database_size('zabbix')), pg_database_size('zabbix');"
echo "== tabelas history* e trends* (linhas estimadas, tamanho total)"
$P -t -c "select c.relname, c.reltuples::bigint, pg_total_relation_size(c.oid) from pg_class c
 where c.relkind in ('r','p') and c.relname ~ '^(history|trends)' order by 1;"
echo "== maiores tabelas"
$P -t -c "select relname, pg_total_relation_size(oid) from pg_class where relkind='r' order by 2 desc limit 8;"
echo "== chaves primárias das history*"
$P -t -c "select conrelid::regclass, pg_get_constraintdef(oid) from pg_constraint where contype='p' and conrelid::regclass::text ~ '^(history|trends)' order by 1;"
echo "== housekeeping (settings)"
$P -t -c "select name, case when value_str<>'' then value_str else value_int::text end from settings where name in
 ('hk_history_mode','hk_history_global','hk_history','hk_trends_mode','hk_trends_global','hk_trends',
  'compression_status','compress_older','db_extension','hk_events_mode','hk_audit_mode','hk_audit') order by 1;" 2>&1
echo "== hosts e itens"; $P -t -c "select (select count(*) from hosts where status in (0,1)), (select count(*) from items);"
echo "== history_uint: min e max do clock"; $P -t -c "select to_timestamp(min(clock)), to_timestamp(max(clock)), count(*) from history_uint;"
echo "== disco"; df -h / /var/lib/postgresql 2>/dev/null; df -B1 --output=avail / | tail -1
echo "== LVM"; vgs 2>/dev/null; lvs 2>/dev/null
echo "== memória"; free -m
