#!/usr/bin/env bash
# host-01: um envio do contador do RPO (chamado pelo timer a cada 10 s).
# Registra em /var/lib/esteiralab/contador.csv: numero,epoch,aceito (1 ou 0).
# O número sobe mesmo quando o envio falha, para o buraco aparecer na sequência.
set -uo pipefail
: "${APP_IP:?}" "${ZBX_HOST:?}"
estado=/var/lib/esteiralab/contador
csv=/var/lib/esteiralab/contador.csv
[[ -f "$csv" ]] || echo "numero,epoch,aceito" > "$csv"

n=$(( $(cat "$estado" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$estado"
saida="$(zabbix_sender -z "$APP_IP" -s "$ZBX_HOST" -k dr.contador -o "$n" 2>&1)"
if grep -q 'processed: 1' <<<"$saida"; then aceito=1; else aceito=0; fi
echo "$n,$(date +%s),$aceito" >> "$csv"
