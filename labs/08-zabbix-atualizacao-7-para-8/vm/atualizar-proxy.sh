#!/usr/bin/env bash
# upg-proxy: proxy (SQLite3) e agent2 do 7.0 para o 8.0, passos 1, 4, 5 e 7 da doc.
# O proxy SQLite apaga e recria o banco dele ao ver a versão antiga (nota geral de atualização).
#   sudo bash atualizar-proxy.sh
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
log "INICIO proxy"
systemctl stop zabbix-proxy zabbix-agent2
ls -l /var/lib/zabbix/
curl -fsSL --retry 3 -o /tmp/zr.deb "https://repo.zabbix.com/zabbix/8.0/release/ubuntu/pool/main/z/zabbix-release/zabbix-release_latest+ubuntu24.04_all.deb"
dpkg --force-confnew -i /tmp/zr.deb; rm -f /tmp/zr.deb
esperar_apt; apt-get update -qq
apt-mark unhold zabbix-proxy-sqlite3 zabbix-agent2
apt-get install -y -o Dpkg::Options::=--force-confold --only-upgrade zabbix-proxy-sqlite3 zabbix-agent2; echo "saída do apt: $?"
# Mesma permissão do 7.0 (o pacote pode trazer 0600 root:root de novo no conffile novo).
chown root:zabbix /etc/zabbix/zabbix_proxy.conf; chmod 640 /etc/zabbix/zabbix_proxy.conf
systemctl start zabbix-proxy zabbix-agent2; sleep 15
systemctl is-active zabbix-proxy zabbix-agent2
apt-mark hold zabbix-proxy-sqlite3 zabbix-agent2 >/dev/null
dpkg-query -W -f='${Package} ${Version}\n' zabbix-proxy-sqlite3 zabbix-agent2
ls -l /var/lib/zabbix/
grep -nE "database|Starting Zabbix Proxy|SQLite" /var/log/zabbix/zabbix_proxy.log | tail -8
log "FIM proxy"
