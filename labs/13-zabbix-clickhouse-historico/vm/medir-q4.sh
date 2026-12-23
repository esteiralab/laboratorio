#!/usr/bin/env bash
# Q4: média e máximo por item, 7 dias, 600 itens l13-serie (~6 milhões de linhas), direto no banco.
#   $1 = pg | ch; $2 = início dos 7 dias (epoch); $3 = fim (epoch); $4 = arquivo com os itemid (só ch).
#   Roda 3 repetições frias (reinicia o banco e esvazia o cache) e 1 descartada + 5 quentes.
#   Saída: linhas "q4;banco;temp;repetição;milissegundos;linhas" (3 casas, ponto decimal).
set -uo pipefail
BANCO="${1:?pg ou ch}"; INI="${2:?início}"; FIM="${3:?fim}"; IDS="${4:-}"
frio() { sync; if [[ "$BANCO" == pg ]]; then systemctl restart postgresql; else systemctl restart clickhouse-server; fi
         echo 3 > /proc/sys/vm/drop_caches
         if [[ "$BANCO" == pg ]]; then for _ in $(seq 1 30); do sudo -u postgres pg_isready -q && break; sleep 1; done
         else for _ in $(seq 1 30); do curl -fsS http://127.0.0.1:8123/ping >/dev/null 2>&1 && break; sleep 1; done; fi; }
um() {  # imprime "ms;linhas"
  local a b n
  a=$(date +%s%N)
  if [[ "$BANCO" == pg ]]; then
    n=$(sudo -u postgres psql -X -q -t -A zabbix -c "select count(*) from (
      select itemid, avg(value), max(value) from history_uint where itemid in (select i.itemid from items i join hosts h on h.hostid=i.hostid where h.host like 'l13-serie-%') and clock >= $INI and clock < $FIM group by itemid
      union all select itemid, avg(value), max(value) from history where itemid in (select i.itemid from items i join hosts h on h.hostid=i.hostid where h.host like 'l13-serie-%') and clock >= $INI and clock < $FIM group by itemid) x")
  else
    LISTA="$(paste -sd, "$IDS")"
    n=$(clickhouse-client -q "select count() from (
      select itemid, avg(value), max(value) from zabbix.history_uint where itemid in ($LISTA) and clock_ns >= toDateTime64($INI,9) and clock_ns < toDateTime64($FIM,9) group by itemid
      union all select itemid, avg(value), max(value) from zabbix.history where itemid in ($LISTA) and clock_ns >= toDateTime64($INI,9) and clock_ns < toDateTime64($FIM,9) group by itemid)")
  fi
  b=$(date +%s%N); awk -v a="$a" -v b="$b" -v n="$n" 'BEGIN { printf "%.3f;%s\n", (b - a) / 1000000, n }'
}
for r in 1 2 3; do frio; echo "q4;$BANCO;frio;$r;$(um)"; done
um >/dev/null
for r in 1 2 3 4 5; do echo "q4;$BANCO;quente;$r;$(um)"; done
