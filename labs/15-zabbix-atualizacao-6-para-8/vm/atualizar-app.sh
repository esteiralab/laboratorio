#!/usr/bin/env bash
# upg-app: o procedimento oficial de atualização para o 8.0 (Debian/Ubuntu), em etapas, com a hora
# de cada uma. Os números são os passos da página "Upgrade from packages" do 8.0.
#   sudo bash atualizar-app.sh backup     # 3. cópia das configurações e do frontend
#   sudo bash atualizar-app.sh parar      # 1. para o server (o relógio do "fora do ar" começa)
#   sudo bash atualizar-app.sh repo       # 4. repositório do 8.0
#   sudo bash atualizar-app.sh com-hold   # 5. --only-upgrade com o apt-mark hold do artigo 1 ligado
#   sudo bash atualizar-app.sh pacotes    # 5. unhold, --only-upgrade e zabbix-nginx-conf
#   sudo bash atualizar-app.sh conserto-agent2  # agent2 8.0 e plugins (iF/iU no dpkg), plugin do MongoDB
#   sudo bash atualizar-app.sh subir      # 7. sobe o server (a conversão do banco começa)
#   sudo bash atualizar-app.sh hold       # trava de novo, agora no 8.0
# Perguntas do dpkg: no zabbix-release vale a versão nova (--force-confnew, a doc manda responder Y);
# no resto fica a versão local (--force-confold, o padrão N), e o dpkg escreve no log o que manteve.
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
LINHA="${LINHA:-8.0}"
PACOTES=(zabbix-server-pgsql zabbix-frontend-php zabbix-agent2 zabbix-agent2-plugin-postgresql)
TRAVADOS=(zabbix-server-pgsql zabbix-frontend-php zabbix-nginx-conf zabbix-sql-scripts zabbix-agent2 zabbix-agent2-plugin-postgresql zabbix-get)
marca() { log "INICIO $1"; }

case "${1:?etapa}" in
  backup)
    marca backup
    d=/opt/zabbix-backup; mkdir -p "$d"
    cp /etc/zabbix/zabbix_server.conf "$d"/
    cp /etc/nginx/conf.d/zabbix.conf "$d"/ 2>/dev/null || true
    cp /etc/zabbix/nginx.conf "$d"/
    cp -R /usr/share/zabbix/ "$d"/
    cp -R /usr/share/zabbix-* "$d"/
    du -sh "$d"; ls "$d" ;;
  parar)
    marca parar; systemctl stop zabbix-server; systemctl is-active zabbix-server ;;
  repo)
    marca repo
    echo "--- antes:"; ls -l /etc/apt/sources.list.d/; dpkg-query -W -f='${Package} ${Version}\n' zabbix-release
    rm -Rf /etc/apt/sources.list.d/zabbix.list
    deb="zabbix-release_latest+ubuntu24.04_all.deb"
    curl -fsSL --retry 3 -o "/tmp/$deb" "https://repo.zabbix.com/zabbix/${LINHA}/release/ubuntu/pool/main/z/zabbix-release/$deb"
    dpkg --force-confnew -i "/tmp/$deb"
    echo "--- depois:"; ls -l /etc/apt/sources.list.d/; dpkg-query -W -f='${Package} ${Version}\n' zabbix-release
    for f in /etc/apt/sources.list.d/zabbix*; do echo "== $f"; cat "$f"; done
    ls -l /etc/apt/trusted.gpg.d/ /usr/share/keyrings/ 2>/dev/null | grep -i zabbix
    apt-get update 2>&1 | grep -i zabbix ;;
  com-hold)
    marca com-hold
    apt-mark showhold
    apt-get install -y --only-upgrade "${PACOTES[@]}"; echo "saída do apt: $?"
    dpkg-query -W -f='${Package} ${Version}\n' "${PACOTES[@]}" ;;
  pacotes)
    marca pacotes
    apt-mark unhold "${TRAVADOS[@]}"
    apt-get install -y -o Dpkg::Options::=--force-confold --only-upgrade "${PACOTES[@]}"; echo "saída do apt: $?"
    apt-get install -y -o Dpkg::Options::=--force-confold zabbix-nginx-conf; echo "saída do apt: $?"
    dpkg-query -W -f='${Package} ${Version}\n' 'zabbix-*'
    ls -d /usr/share/zabbix /usr/share/zabbix/ui 2>&1
    systemctl restart nginx php8.3-fpm; systemctl is-active nginx php8.3-fpm ;;
  conserto-agent2)
    # agent2 8.0 "iF" e plugins "iU" se esperam no dpkg; o plugin do MongoDB do 6.0 também precisa subir de versão.
    marca conserto-agent2
    apt-get install -y -o Dpkg::Options::=--force-confold --only-upgrade zabbix-agent2-plugin-mongodb
    dpkg --configure --force-depends zabbix-agent2-plugin-postgresql zabbix-agent2-plugin-mongodb
    dpkg --configure -a
    systemctl is-active zabbix-agent2
    dpkg-query -W -f='${Package} ${Version}\n' 'zabbix-agent2*' ;;
  subir)
    marca subir; systemctl start zabbix-server; systemctl is-active zabbix-server ;;
  hold)
    marca hold; apt-mark hold "${TRAVADOS[@]}"; apt-mark showhold ;;
  *) falhar "etapa desconhecida: $1" ;;
esac
log "FIM $1"
