#!/usr/bin/env bash
# zabbix-bkp: cria o usuário do pull, a chave SSH dele, as pastas e o timer.
# O timer só é ligado pelo bkp-senha.sh, quando a senha do zbx_bckp chegar.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
: "${DB_IP:?}" "${APP_IP:?}"

casa="/var/lib/$BKP_USUARIO"
id "$BKP_USUARIO" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$casa" --shell /bin/bash "$BKP_USUARIO"
install -d -m 0700 -o "$BKP_USUARIO" -g "$BKP_USUARIO" "$casa/.ssh"
[[ -f "$casa/.ssh/id_ed25519" ]] || runuser -u "$BKP_USUARIO" -- \
  ssh-keygen -q -t ed25519 -N '' -C "esteiralab-bkp@zabbix-bkp" -f "$casa/.ssh/id_ed25519"

for d in /srv/backup /srv/backup/db /srv/backup/banco /srv/backup/app; do
  install -d -m 0700 -o "$BKP_USUARIO" -g "$BKP_USUARIO" "$d"
done

cat > /etc/esteiralab-bkp.env <<EOF
DB_IP=$DB_IP
APP_IP=$APP_IP
RETENCAO=8
EOF

cat > /etc/systemd/system/esteiralab-bkp.service <<'EOF'
[Unit]
Description=Esteira Lab: backup do Zabbix por pull (pg_dump + configuração)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=esteiralab-bkp
Group=esteiralab-bkp
EnvironmentFile=/etc/esteiralab-bkp.env
ExecStart=/opt/esteiralab-dr/bkp-puxar.sh
EOF

# Dois minutos depois das origens gerarem os artefatos (timer *:00/15 nelas).
cat > /etc/systemd/system/esteiralab-bkp.timer <<'EOF'
[Unit]
Description=Esteira Lab: backup a cada 15 minutos

[Timer]
OnCalendar=*:02/15
AccuracySec=10s

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
log "usuário $BKP_USUARIO e timer instalados (timer desligado até o bkp-senha.sh)"
log "chave pública: $(cat "$casa/.ssh/id_ed25519.pub")"
