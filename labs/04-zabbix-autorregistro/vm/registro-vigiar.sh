#!/usr/bin/env bash
# zabbix-db: vigia o autorregistro de um host e mede o tempo de cada etapa, pelo relógio do banco.
# Uso: sudo ./registro-vigiar.sh <host> <desde, em segundos Unix> [limite em segundos, padrão 300]
#
# Consulta a cada 1 s (como postgres, sem senha) e imprime uma linha CSV quando termina:
#   host,desde,evento,host_visto,primeiro_dado,ip,metadado
#   evento        menor clock de evento de autorregistro (events: source 2, object 3) desde "desde"
#   host_visto    hora (deste relógio) em que a linha do host apareceu na tabela hosts
#   primeiro_dado menor clock de valor de qualquer item do host, desde "desde"
#   ip, metadado  o que o server gravou em autoreg_host para esse nome
# Campo vazio = não aconteceu dentro do limite. Resolução de 1 s.
set -euo pipefail
host="${1:?host}"
desde="${2:?desde (epoch)}"
limite="${3:-300}"
[[ "$host" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "nome de host inválido" >&2; exit 1; }
[[ "$desde" =~ ^[0-9]+$ ]] || { echo "desde inválido" >&2; exit 1; }

q() { sudo -u postgres psql -d zabbix -At -v ON_ERROR_STOP=1 -c "$1"; }

evento=""; host_visto=""; dado=""; hostid=""
fim=$(( $(date +%s) + limite ))
while (( $(date +%s) < fim )); do
  [[ -n "$evento" ]] || evento="$(q "select min(e.clock) from events e join autoreg_host a on a.autoreg_hostid = e.objectid
      where e.source = 2 and e.object = 3 and a.host = '$host' and e.clock >= $desde")"
  if [[ -z "$hostid" ]]; then
    hostid="$(q "select hostid from hosts where host = '$host' and status in (0, 1) and flags = 0 limit 1")"
    [[ -n "$hostid" ]] && host_visto="$(date +%s)"
  fi
  if [[ -n "$hostid" && -z "$dado" ]]; then
    dado="$(q "select min(c) from (
        select min(h.clock) c from history h join items i using (itemid) where i.hostid = $hostid and h.clock >= $desde
        union all select min(h.clock) from history_uint h join items i using (itemid) where i.hostid = $hostid and h.clock >= $desde
        union all select min(h.clock) from history_str h join items i using (itemid) where i.hostid = $hostid and h.clock >= $desde
        union all select min(h.clock) from history_text h join items i using (itemid) where i.hostid = $hostid and h.clock >= $desde
        union all select min(h.clock) from history_log h join items i using (itemid) where i.hostid = $hostid and h.clock >= $desde) x")"
  fi
  [[ -n "$evento" && -n "$host_visto" && -n "$dado" ]] && break
  sleep 1
done
reg="$(q "select coalesce(listen_ip, '') || ',' || replace(coalesce(host_metadata, ''), ',', ' ')
    from autoreg_host where host = '$host' order by autoreg_hostid desc limit 1")"
echo "host,desde,evento,host_visto,primeiro_dado,ip,metadado"
echo "$host,$desde,$evento,$host_visto,$dado,${reg:-,}"
