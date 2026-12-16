#!/usr/bin/env bash
# Vigia da medição do artigo 6, no zabbix-db: marca, para um IP, a hora em que cada etapa da
# descoberta aparece no banco. Consulta a cada 1 s, como postgres (sem senha), até todas as etapas
# aparecerem ou o tempo acabar.
#
# Uso: descoberta-vigiar.sh <ip> <segundos> [desde_unix]
# Saída: uma linha "etapa;visto_em_unix;clock_do_banco;detalhe" por etapa, na ordem em que aparecem.
#   evento     primeiro evento de descoberta (fonte 1) do IP depois de "desde"
#   host       host com interface nesse IP
#   dado       primeiro valor de qualquer item do host
#   lld        primeiro item criado pelo LLD (flags 4) no host
#   trafego    primeiro valor de um item de tráfego de interface (net.if.in) descoberto
set -euo pipefail
ip=$1; limite=$2; desde=${3:-$(date +%s)}
q() { sudo -u postgres psql -d zabbix -At -F'|' -c "$1" 2>/dev/null || true; }
agora() { date +%s.%N; }
declare -A visto=()
marca() { visto[$1]=1; echo "$1;$(agora);$2;$3"; }

fim=$(( $(date +%s) + limite ))
while [ "$(date +%s)" -lt "$fim" ]; do
  if [ -z "${visto[evento]:-}" ]; then
    r=$(q "select e.clock, e.value from events e join dservices s on s.dserviceid=e.objectid
           where e.source=1 and e.object=2 and s.ip='$ip' and e.clock>=$desde order by e.clock limit 1")
    [ -n "$r" ] && marca evento "${r%%|*}" "status=${r##*|}"
  fi
  if [ -z "${visto[host]:-}" ]; then
    hostid=$(q "select h.hostid from hosts h join interface i on i.hostid=h.hostid where i.ip='$ip' and h.flags=0 and h.status in (0,1) order by h.hostid desc limit 1")
    [ -n "$hostid" ] && marca host "" "hostid=$hostid;nome=$(q "select host from hosts where hostid=$hostid")"
  fi
  if [ -n "${hostid:-}" ]; then
    if [ -z "${visto[dado]:-}" ]; then
      r=$(q "select min(c) from (
             select min(clock) c from history_uint where itemid in (select itemid from items where hostid=$hostid) and clock>=$desde
             union all select min(clock) from history where itemid in (select itemid from items where hostid=$hostid) and clock>=$desde
             union all select min(clock) from history_str where itemid in (select itemid from items where hostid=$hostid) and clock>=$desde
             union all select min(clock) from history_text where itemid in (select itemid from items where hostid=$hostid) and clock>=$desde) t")
      [ -n "$r" ] && marca dado "$r" ""
    fi
    if [ -z "${visto[lld]:-}" ]; then
      n=$(q "select count(*) from items where hostid=$hostid and flags=4")
      [ "${n:-0}" -gt 0 ] && marca lld "" "itens=$n"
    fi
    if [ -z "${visto[trafego]:-}" ]; then
      r=$(q "select min(h.clock) from history_uint h join items i on i.itemid=h.itemid
             where i.hostid=$hostid and i.flags=4 and i.key_ like 'net.if.in%' and h.clock>=$desde")
      [ -n "$r" ] && marca trafego "$r" ""
    fi
  fi
  [ -n "${visto[evento]:-}" ] && [ -n "${visto[host]:-}" ] && [ -n "${visto[dado]:-}" ] && [ -n "${visto[lld]:-}" ] && [ -n "${visto[trafego]:-}" ] && exit 0
  sleep 1
done
echo "fim;$(agora);;tempo esgotado (vistas: ${!visto[*]})"
