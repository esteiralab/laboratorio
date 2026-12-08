#!/usr/bin/env bash
# host-01: instala o contador do RPO. A cada 10 s manda um número crescente para o
# item trapper "dr.contador" do host "host-01" no Zabbix, e registra o que mandou.
# Depois da restauração: valores perdidos = último número aceito antes do desastre
# menos o último número que voltou no banco.
#
# Antes, crie no frontend o item: host-01, tipo "Zabbix trapper", chave dr.contador,
# tipo de informação "Numeric (unsigned)". Veja labs/02-zabbix-dr/README.md.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
source /opt/esteiralab-dr/comum.sh
: "${APP_IP:?}" "${ZABBIX_LINHA:?}" "${ZABBIX_VERSAO:?}"
ZBX_HOST="${ZBX_HOST:-host-01}"

instalar_repo_zabbix
v="$(versao_pacote_zabbix zabbix-sender)"
[[ -n "$v" ]] || falhar "zabbix-sender $ZABBIX_VERSAO não está no repositório"
esperar_apt
apt-get -y -qq install "zabbix-sender=$v" >/dev/null
apt-mark hold zabbix-sender >/dev/null

install -d -m 0755 /var/lib/esteiralab
cat > /etc/esteiralab-contador.env <<EOF
APP_IP=$APP_IP
ZBX_HOST=$ZBX_HOST
EOF

cat > /etc/systemd/system/esteiralab-contador.service <<'EOF'
[Unit]
Description=Esteira Lab: contador do RPO (zabbix_sender)

[Service]
Type=oneshot
EnvironmentFile=/etc/esteiralab-contador.env
ExecStart=/opt/esteiralab-dr/contador-enviar.sh
EOF

cat > /etc/systemd/system/esteiralab-contador.timer <<'EOF'
[Unit]
Description=Esteira Lab: contador do RPO a cada 10 segundos

[Timer]
OnActiveSec=10s
OnUnitActiveSec=10s
AccuracySec=100ms

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now esteiralab-contador.timer >/dev/null
log "contador ligado: $ZBX_HOST -> $APP_IP:10051, chave dr.contador, a cada 10 s"
