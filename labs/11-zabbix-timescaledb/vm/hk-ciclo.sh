#!/usr/bin/env bash
# Um ciclo do housekeeper no zabbix-app (lab 11). Roda como root.
#   hk-ciclo.sh executar   zabbix_server -R housekeeper_execute e espera a linha de fim do ciclo
#   hk-ciclo.sh esperar    só espera o próximo ciclo (o automático, 30 min depois do start)
#   hk-ciclo.sh log        as linhas do housekeeper no log, desde o último start do server
# Espera por um estado explícito: a linha "housekeeper [deleted ...]" nova no log (teto: 75 min).
set -u
MODO=${1:?executar, esperar ou log}
LOG=/var/log/zabbix/zabbix_server.log
if [ "$MODO" = log ]; then
  S=$(grep -n "Starting Zabbix Server" $LOG | tail -1 | cut -d: -f1)
  tail -n +"${S:-1}" $LOG | grep -E "Starting Zabbix Server|housekeep|runtime control"
  exit 0
fi
L0=$(wc -l < $LOG)
echo "inicio;$MODO;$(date -Is);$(date +%s)"
if [ "$MODO" = executar ]; then zabbix_server -R housekeeper_execute; echo "rc_runtime;$?"; fi
for i in $(seq 1 900); do
  LINHA=$(tail -n +$((L0 + 1)) $LOG | grep -E "housekeeper \[deleted" | tail -1)
  [ -n "$LINHA" ] && break
  sleep 5
done
tail -n +$((L0 + 1)) $LOG | grep -E "housekeep|runtime control|forced"
echo "fim;$MODO;$(date -Is);$(date +%s)"
[ -n "${LINHA:-}" ] || { echo "ERRO: nenhuma linha de fim de ciclo em 75 min"; exit 5; }
