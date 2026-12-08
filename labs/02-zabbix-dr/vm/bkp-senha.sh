#!/usr/bin/env bash
# zabbix-bkp: recebe a senha do zbx_bckp (copiada da zabbix-db pelo dr-preparar.ps1
# para /home/vagrant/.zbx_bckp.senha), grava no .pgpass do usuário do pull, apaga a
# cópia e liga o timer de backup.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
source /etc/esteiralab-bkp.env

entrada=/home/vagrant/.zbx_bckp.senha
[[ -s "$entrada" ]] || falhar "$entrada não existe (rode o papel-backup.sh na zabbix-db e copie)"
casa="/var/lib/$BKP_USUARIO"

umask 077
printf '%s:5432:zabbix:zbx_bckp:%s\n' "$DB_IP" "$(tr -d '\r\n' < "$entrada")" > "$casa/.pgpass"
chown "$BKP_USUARIO:$BKP_USUARIO" "$casa/.pgpass"
chmod 0600 "$casa/.pgpass"
shred -u "$entrada"

systemctl enable --now esteiralab-bkp.timer >/dev/null
log ".pgpass gravado, cópia apagada, timer ligado: $(systemctl list-timers esteiralab-bkp.timer --no-legend | awk '{print $1, $2}')"
