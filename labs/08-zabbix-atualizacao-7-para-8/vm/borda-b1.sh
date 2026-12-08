#!/usr/bin/env bash
# B1 (teste de borda): o server 8.0 morre (kill -9) no meio da conversão do banco.
# Pré: upg-app e upg-db restaurados do snapshot "antes-80" (7.0 com os dados, server parado).
# Refaz os passos 9 a 14 (repositório, pacotes, conserto do agent2) e sobe o server com um vigia que
# dá kill -9 quando o log mostra "completed <N>% of database upgrade". Depois deixa o systemd (ou a
# mão) subir de novo e mostra o que o log diz.
#   sudo bash borda-b1.sh preparar    # parar, repo, pacotes (sem subir o server)
#   sudo bash borda-b1.sh matar 20    # sobe o server e mata em 20%
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
L=/var/log/zabbix/zabbix_server.log
AQUI="$(dirname "$0")"

case "${1:?etapa}" in
  preparar)
    bash "$AQUI/atualizar-app.sh" parar
    bash "$AQUI/atualizar-app.sh" repo >/dev/null
    bash "$AQUI/atualizar-app.sh" pacotes 2>&1 | tail -n 15
    # o impasse do agent2 com o plugin do PostgreSQL (erros.md, passo 10); sem efeito se não houver
    dpkg --configure --force-depends zabbix-agent2-plugin-postgresql >/dev/null 2>&1 || true
    dpkg --configure zabbix-agent2 >/dev/null 2>&1 || true
    dpkg-query -W -f='${Package} ${Version}\n' zabbix-server-pgsql
    systemctl show zabbix-server -p Restart -p RestartUSec
    systemctl is-active zabbix-server ;;
  matar)
    alvo="${2:-20}"
    : > /tmp/b1-vigia.txt
    ( timeout 120 tail -n0 -F "$L" | grep --line-buffered -m1 "completed ${alvo}% of database upgrade" >/dev/null
      pkill -9 -x zabbix_server && echo "kill -9 em $(date +%H:%M:%S.%N | cut -c1-12)" >> /tmp/b1-vigia.txt ) &
    vigia=$!
    sleep 1
    log "start zabbix-server"; systemctl start zabbix-server
    wait "$vigia"; cat /tmp/b1-vigia.txt
    sleep 2
    echo "--- log depois do kill:"; grep -E "database upgrade|patches|Starting Zabbix Server" "$L" | tail -n 4
    systemctl is-active zabbix-server; systemctl show zabbix-server -p NRestarts ;;
  *) falhar "etapa desconhecida: $1" ;;
esac
