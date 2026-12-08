#!/usr/bin/env bash
# zabbix-bkp: um ciclo de backup por pull. Roda como esteiralab-bkp, pelo timer.
#   1. pg_dump -Fc do banco zabbix, com o papel só de leitura zbx_bckp;
#   2. rsync (só leitura, via rrsync) dos artefatos do banco (globals + conf) e do app (conf);
#   3. sha256 de tudo, retenção e uma linha por item em /srv/backup/backup.csv.
set -uo pipefail
source /opt/esteiralab-dr/comum.sh
: "${DB_IP:?}" "${APP_IP:?}" "${RETENCAO:=8}"

ts="$(date +%Y%m%dT%H%M%S)"
csv=/srv/backup/backup.csv
[[ -f "$csv" ]] || echo "inicio,fim,tipo,arquivo,bytes,segundos,status" > "$csv"
ssh_cmd="ssh -i $HOME/.ssh/id_ed25519 -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new"
falhas=0

registrar() { # tipo arquivo inicio t0 status
  local bytes=0
  [[ -e "$2" ]] && bytes="$(du -sb "$2" | cut -f1)"
  echo "$3,$(date -Is),$1,$(basename "$2"),$bytes,$((SECONDS - $4)),$5" >> "$csv"
  [[ "$5" == ok ]] || falhas=$((falhas + 1))
}

# 1. Dump do banco
ini="$(date -Is)"; t0=$SECONDS
destino="/srv/backup/db/zabbix-$ts.dump"
if pg_dump -w -h "$DB_IP" -U zbx_bckp -d zabbix -Fc -f "$destino.parcial"; then
  mv "$destino.parcial" "$destino"
  (cd /srv/backup/db && sha256sum "$(basename "$destino")" > "$(basename "$destino").sha256")
  registrar dump "$destino" "$ini" "$t0" ok
else
  rm -f "$destino.parcial"
  registrar dump "$destino" "$ini" "$t0" falha
fi

# 2. Artefatos das origens (o rrsync do outro lado só deixa ler /var/backups/esteiralab)
for origem in "banco:$DB_IP" "app:$APP_IP"; do
  nome="${origem%%:*}"; ip="${origem#*:}"
  ini="$(date -Is)"; t0=$SECONDS
  destino="/srv/backup/$nome/$ts"
  if rsync -a -e "$ssh_cmd" "$BKP_USUARIO@$ip:/" "$destino/" \
     && (cd "$destino" && sha256sum -c --quiet SHA256SUMS); then
    registrar "$nome" "$destino" "$ini" "$t0" ok
  else
    registrar "$nome" "$destino" "$ini" "$t0" falha
  fi
done

# 3. Retenção: as RETENCAO cópias mais novas de cada tipo
(cd /srv/backup/db && ls -1t zabbix-*.dump 2>/dev/null | tail -n +$((RETENCAO + 1)) | while read -r f; do rm -f "$f" "$f.sha256"; done)
for nome in banco app; do
  (cd "/srv/backup/$nome" && ls -1td -- */ 2>/dev/null | tail -n +$((RETENCAO + 1)) | xargs -r rm -rf --)
done

log "ciclo $ts: $falhas falha(s); uso de disco $(du -sh /srv/backup | cut -f1)"
exit $(( falhas > 0 ))
