#!/usr/bin/env bash
# upg-proxy: proxy (SQLite3) e agent2 do 6.0 para o 8.0, passos 1, 4, 5 e 7 da doc.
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
# Os plugins do agent2 (zabbix-agent2-plugin-*) vão junto: o do MongoDB do 6.0 vem instalado com o agent2 e,
# se ficar para trás, o agent2 8.0 não sobe ("protocol version 6.4.0 does not match plugins 'MongoDB' protocol version 6.0.13").
PLUGINS=$(dpkg-query -W -f='${Package}\n' 'zabbix-agent2-plugin-*' 2>/dev/null | tr '\n' ' ')
apt-mark unhold zabbix-proxy-sqlite3 zabbix-agent2 $PLUGINS
apt-get install -y -o Dpkg::Options::=--force-confold --only-upgrade zabbix-proxy-sqlite3 zabbix-agent2 $PLUGINS; echo "saída do apt: $?"
# O agent2 e os plugins se esperam um ao outro no dpkg (agent2 8.0 "iF", plugins "iU"): o conserto é configurar
# os plugins à força e depois o agent2 (Q2 do lab 15; no lab 08 foi só o plugin do PostgreSQL).
dpkg --configure --force-depends $PLUGINS; dpkg --configure -a
# Mesma permissão do 6.0 (o pacote pode trazer 0600 root:root de novo no conffile novo).
chown root:zabbix /etc/zabbix/zabbix_proxy.conf; chmod 640 /etc/zabbix/zabbix_proxy.conf
systemctl start zabbix-proxy zabbix-agent2; sleep 15
systemctl is-active zabbix-proxy zabbix-agent2
apt-mark hold zabbix-proxy-sqlite3 zabbix-agent2 >/dev/null
dpkg-query -W -f='${Package} ${Version}\n' zabbix-proxy-sqlite3 zabbix-agent2
ls -l /var/lib/zabbix/
grep -nE "database|Starting Zabbix Proxy|SQLite" /var/log/zabbix/zabbix_proxy.log | tail -8
log "FIM proxy"
