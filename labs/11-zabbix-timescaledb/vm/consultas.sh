#!/usr/bin/env bash
# As quatro consultas de histórico do lab 11, com janelas fixas a partir do fim do histórico gerado.
#   consultas.sh <fase> <fim_epoch> [rodadas]
# Saída: "fase;consulta;rodada;ms" por rodada, e o EXPLAIN (ANALYZE, BUFFERS) da última rodada de cada
# consulta em /tmp/l11/explain-<fase>-<consulta>.txt. Roda como root no zabbix-db.
#   q1: 1 item, as últimas 24 h               q2: 1 item, os últimos 7 dias
#   q3: média dos 300 itens num dia inteiro, de 10 a 9 dias antes do fim (cai na faixa comprimida)
#   q4: os 300 itens, as últimas 2 h (como a tela de dados recentes)
set -u
FASE=${1:?fase}; FIM=${2:?fim}; N=${3:-5}
P="sudo -u postgres psql -X -q -t -A zabbix"
ITENS="select i.itemid from items i join hosts h on h.hostid=i.hostid where h.host like 'l11-serie-%' and i.key_ like 'l11.valor[%'"
ITEM=$($P -c "select i.itemid from items i join hosts h on h.hostid=i.hostid where h.host='l11-serie-01' and i.key_='l11.valor[001]'")
declare -A Q
Q[q1]="select clock, value from history_uint where itemid=$ITEM and clock >= $FIM-86400 and clock < $FIM order by clock"
Q[q2]="select clock, value from history_uint where itemid=$ITEM and clock >= $FIM-7*86400 and clock < $FIM order by clock"
Q[q3]="select itemid, avg(value) from history_uint where itemid in ($ITENS) and clock >= $FIM-10*86400 and clock < $FIM-9*86400 group by itemid"
Q[q4]="select itemid, count(*), max(clock) from history_uint where itemid in ($ITENS) and clock >= $FIM-7200 and clock < $FIM group by itemid"
mkdir -p /tmp/l11
for q in q1 q2 q3 q4; do
  for r in $(seq 1 "$N"); do
    ms=$($P -c "\\timing on" -c "${Q[$q]}" 2>&1 | sed -n 's/^Time: \([0-9.]*\) ms.*/\1/p' | tail -1)
    echo "$FASE;$q;$r;$ms"
  done
  $P -c "explain (analyze, buffers) ${Q[$q]}" > "/tmp/l11/explain-$FASE-$q.txt" 2>&1
done
