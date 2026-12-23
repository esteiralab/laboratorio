#!/usr/bin/env bash
# zabbix-db: tamanhos, contagens e soma de controle do PostgreSQL, só das linhas dos itens l13-serie.
#   $1 = rótulo (ex.: M1); $2 = "copia" para medir também a cópia só l13 (obrigatório se a sobra de outros
#   labs passar de 1%; o script decide sozinho e avisa). Saída: linhas "chave;valor" no stdout.
set -uo pipefail
LAB13_ETAPA=medir-pg
ROT="${1:-M}"; FORCA="${2:-}"
P="sudo -u postgres psql -X -q -t -A -F ; zabbix"
L13="select i.itemid from items i join hosts h on h.hostid=i.hostid where h.host like 'l13-serie-%'"
echo "rotulo;$ROT"; echo "hora;$(date -Is)"; echo "postgres;$($P -c 'show server_version')"
echo "shared_buffers;$($P -c 'show shared_buffers')"
echo "banco_bytes;$($P -c "select pg_database_size('zabbix')")"
tot_total=0; tot_outras=0
for t in history history_uint; do
  total="$($P -c "select count(*) from $t")"
  l13="$($P -c "select count(*) from $t where itemid in ($L13)")"
  echo "$t.linhas_total;$total"; echo "$t.linhas_l13;$l13"; echo "$t.linhas_outras;$((total - l13))"
  echo "$t.bytes_total;$($P -c "select pg_total_relation_size('$t')")"
  echo "$t.bytes_tabela;$($P -c "select pg_relation_size('$t')")"
  echo "$t.bytes_indices;$($P -c "select pg_indexes_size('$t')")"
  echo "$t.soma_l13;$($P -c "select coalesce(sum(value),0) from $t where itemid in ($L13)")"
  tot_total=$((tot_total + total)); tot_outras=$((tot_outras + total - l13))
done
for t in trends trends_uint; do
  echo "$t.linhas_total;$($P -c "select count(*) from $t")"; echo "$t.bytes_total;$($P -c "select pg_total_relation_size('$t')")"
done
pct="$(awk -v o="$tot_outras" -v t="$tot_total" 'BEGIN { if (t == 0) print "0.000"; else printf "%.3f", 100 * o / t }')"
echo "sobra_outros_labs_pct;$pct"
if [[ "$FORCA" == "copia" ]] || awk -v p="$pct" 'BEGIN { exit !(p > 1.0) }'; then
  echo "copia_l13;sim (sobra $pct%)"
  sudo -u postgres psql -X -q -v ON_ERROR_STOP=1 zabbix >/dev/null <<SQL
drop table if exists l13_history; drop table if exists l13_history_uint;
create table l13_history (like history including all);
create table l13_history_uint (like history_uint including all);
insert into l13_history select * from history where itemid in ($L13);
insert into l13_history_uint select * from history_uint where itemid in ($L13);
analyze l13_history; analyze l13_history_uint;
SQL
  for t in l13_history l13_history_uint; do
    echo "$t.linhas;$($P -c "select count(*) from $t")"; echo "$t.bytes_total;$($P -c "select pg_total_relation_size('$t')")"
    echo "$t.bytes_tabela;$($P -c "select pg_relation_size('$t')")"; echo "$t.bytes_indices;$($P -c "select pg_indexes_size('$t')")"
  done
  sudo -u postgres psql -X -q zabbix -c "drop table l13_history; drop table l13_history_uint;" >/dev/null
  echo "copia_apagada;sim"
else
  echo "copia_l13;nao (sobra $pct% <= 1%)"
fi
echo "disco;$(df -B1 --output=avail / | tail -1 | tr -d ' ')"
