#!/usr/bin/env bash
# upg-proxy: Zabbix proxy 7.0 com SQLite3 (ativo, PSK) e agent2 7.0.
# Entrada padrão: linha 1 = PSK (64 caracteres hexadecimais).
#   sudo bash proxy-70.sh 7.0.32 < segredo
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
VERSAO="${1:?versão do 7.0, ex. 7.0.32}"
PSK="$(ler_segredo)"

instalar_repo_zabbix 7.0
instalar_exato "$VERSAO" zabbix-proxy-sqlite3 zabbix-agent2

install -d -o zabbix -g zabbix -m 0750 /var/lib/zabbix
umask 077; printf '%s\n' "$PSK" > /etc/zabbix/zabbix_proxy.psk; umask 022
chown zabbix:zabbix /etc/zabbix/zabbix_proxy.psk; chmod 600 /etc/zabbix/zabbix_proxy.psk

c=/etc/zabbix/zabbix_proxy.conf
sed -i -E "s|^Server=.*|Server=${APP_IP}|; s|^Hostname=.*|Hostname=upg-proxy|; s|^DBName=.*|DBName=/var/lib/zabbix/zabbix_proxy.db|" "$c"
grep -q '^TLSConnect=psk' "$c" || cat >> "$c" <<'EOF'

# lab08: proxy ativo com PSK
TLSConnect=psk
TLSPSKIdentity=PSK-upg-proxy
TLSPSKFile=/etc/zabbix/zabbix_proxy.psk
EOF

# O pacote 7.0.32-2 traz o zabbix_proxy.conf com 0600 root:root, mas a unidade do systemd roda o
# proxy como User=zabbix: sem isto ele não sobe ("cannot open config file ... Permission denied").
chown root:zabbix "$c"; chmod 640 "$c"

ufw allow OpenSSH >/dev/null
ufw allow from "$PROXY_IP" to any port 10050 proto tcp >/dev/null
ufw --force enable >/dev/null

configurar_agente2 "127.0.0.1,${PROXY_IP}" upg-proxy
systemctl enable zabbix-proxy >/dev/null
systemctl restart zabbix-proxy
log "pacotes: $(dpkg-query -W -f='${Package} ${Version}\n' zabbix-proxy-sqlite3 zabbix-agent2 | tr '\n' ';')"
