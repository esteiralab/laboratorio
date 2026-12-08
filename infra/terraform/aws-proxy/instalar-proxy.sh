#!/usr/bin/env bash
# EC2 do artigo 3, no primeiro boot (cloud-init): instala o Zabbix proxy com SQLite,
# o agent2, o zabbix_get e o zabbix_sender na versão exata do server.
# O proxy fica PARADO: só sobe com a PSK no lugar (labs/03-zabbix-proxy-aws/vm/proxy-configurar.sh).
# Log: /var/log/esteiralab-instalar.log. Marca de fim: /var/lib/esteiralab/instalado.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
source /etc/esteiralab-proxy.env
: "${ZABBIX_LINHA:?}" "${ZABBIX_VERSAO:?}"

log() { echo "[esteiralab:instalar-proxy $(date -Is)] $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }

esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || falhar "apt continua travado após 10 min"
    sleep 5
  done
}

ver="$(. /etc/os-release; echo "$VERSION_ID")"
deb="zabbix-release_latest_${ZABBIX_LINHA}+ubuntu${ver}_all.deb"
curl -fsSL --retry 3 -o "/tmp/$deb" \
  "https://repo.zabbix.com/zabbix/${ZABBIX_LINHA}/release/ubuntu/pool/main/z/zabbix-release/$deb"
esperar_apt
dpkg -i "/tmp/$deb"
rm -f "/tmp/$deb"
apt-get update -qq

# A versão no repositório tem época (2:8.0.0-1+ubuntu24.04): pegar o texto exato.
versao() {
  apt-cache madison "$1" | awk -v v="$ZABBIX_VERSAO" '!achou && $3 ~ ("^([0-9]+:)?" v "-") {print $3; achou = 1}'
}
pacotes=(zabbix-proxy-sqlite3 zabbix-agent2 zabbix-get zabbix-sender)
args=()
for p in "${pacotes[@]}"; do
  v="$(versao "$p")"
  [[ -n "$v" ]] || falhar "$p $ZABBIX_VERSAO não está no repositório"
  args+=("$p=$v")
done
esperar_apt
apt-get -y -qq install "${args[@]}" sqlite3 >/dev/null
apt-mark hold "${pacotes[@]}" >/dev/null
log "instalado: ${args[*]}"

# O proxy não sobe antes da PSK.
systemctl disable --now zabbix-proxy >/dev/null 2>&1 || true

# agent2 local, consultado pelo próprio proxy (127.0.0.1).
conf_agente=/etc/zabbix/zabbix_agent2.conf
sed -i -E 's/^Hostname=.*/Hostname=proxy-aws/' "$conf_agente"
grep -q '^Server=127.0.0.1$' "$conf_agente" || falhar "Server= do agent2 não é 127.0.0.1"
systemctl enable --now zabbix-agent2 >/dev/null
systemctl restart zabbix-agent2

install -d -m 0755 /var/lib/esteiralab
date -Is > /var/lib/esteiralab/instalado
log "pronto; proxy parado até a PSK"
