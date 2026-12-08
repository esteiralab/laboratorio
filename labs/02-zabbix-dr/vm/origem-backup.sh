#!/usr/bin/env bash
# zabbix-db ou zabbix-app: prepara a VM como ORIGEM do backup por pull.
#   origem-backup.sh banco|app      (com BKP_PUBKEY = chave pública da zabbix-bkp)
#
# - usuário esteiralab-bkp que só consegue LER /var/backups/esteiralab, via rrsync
#   (forced command + restrict no authorized_keys: sem shell, sem túnel);
# - timer *:00/15 que gera os artefatos (gerar-artefatos.sh), 2 min antes do pull.
# A origem não tem acesso nenhum ao bkp: se ela for comprometida, não apaga backup.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
papel="${1:?uso: origem-backup.sh banco|app}"
[[ "$papel" == banco || "$papel" == app ]] || falhar "papel deve ser banco ou app"
: "${BKP_PUBKEY:?exporte BKP_PUBKEY com a chave pública da zabbix-bkp}"
[[ "$BKP_PUBKEY" == ssh-ed25519\ * ]] || falhar "BKP_PUBKEY não parece uma chave ssh-ed25519"

casa="/var/lib/$BKP_USUARIO"
id "$BKP_USUARIO" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$casa" --shell /bin/sh "$BKP_USUARIO"
install -d -m 0750 -o root -g "$BKP_USUARIO" "$ARTEFATOS"
install -d -m 0700 -o "$BKP_USUARIO" -g "$BKP_USUARIO" "$casa/.ssh"

rr="$(caminho_rrsync)"
printf 'command="%s -ro %s/",restrict %s\n' "$rr" "$ARTEFATOS" "$BKP_PUBKEY" > "$casa/.ssh/authorized_keys"
chown "$BKP_USUARIO:$BKP_USUARIO" "$casa/.ssh/authorized_keys"
chmod 0600 "$casa/.ssh/authorized_keys"

cat > /etc/systemd/system/esteiralab-artefatos.service <<EOF
[Unit]
Description=Esteira Lab: gera os artefatos de backup ($papel)

[Service]
Type=oneshot
ExecStart=$DR_DIR/gerar-artefatos.sh $papel
EOF

cat > /etc/systemd/system/esteiralab-artefatos.timer <<'EOF'
[Unit]
Description=Esteira Lab: artefatos de backup a cada 15 minutos

[Timer]
OnCalendar=*:00/15
AccuracySec=10s

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now esteiralab-artefatos.timer >/dev/null
systemctl start esteiralab-artefatos.service

log "origem '$papel' pronta: $(ls "$ARTEFATOS" | tr '\n' ' ')"
