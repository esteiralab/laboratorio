#!/usr/bin/env bash
# gp-proxy-01 e gp-proxy-02: Zabbix proxy 8.0 ativo, com SQLite3, para um grupo de proxy.
#   sudo bash proxy-instalar.sh <nome do proxy> [versão, padrão 8.0.0] [IP do server, padrão 192.168.56.21]
# Repositório oficial do 8.0, simulação antes de instalar, versão exata, hold, permissão do .conf e os
# parâmetros num bloco "# --- esteiralab ---" no fim do zabbix_proxy.conf (como o lab 03).
# Pode rodar de novo: o pacote não é reinstalado e o bloco é reescrito.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
NOME="${1:?nome do proxy, igual ao do frontend (ex.: gp-proxy-01)}"
VERSAO="${2:-8.0.0}"
SERVER="${3:-192.168.56.21}"
PACOTE=zabbix-proxy-sqlite3

log() { echo "[lab12:proxy-instalar] $(date +%H:%M:%S) $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }
esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || falhar "apt continua travado após 10 min"
    sleep 10
  done
}

# 1. Repositório do 8.0 (a partir do 7.2, o pacote do repositório fica em .../release/).
if ! dpkg -s zabbix-release >/dev/null 2>&1; then
  ver="$(. /etc/os-release; echo "$VERSION_ID")"
  deb="zabbix-release_latest+ubuntu${ver}_all.deb"
  curl -fsSL --retry 3 -o "/tmp/$deb" "https://repo.zabbix.com/zabbix/${VERSAO%.*}/release/ubuntu/pool/main/z/zabbix-release/$deb" \
    || falhar "não baixou o $deb"
  dpkg -i "/tmp/$deb" >/dev/null
  rm -f "/tmp/$deb"
fi
esperar_apt
apt-get update -qq

# 2. Versão exata e simulação: para se o repositório não tiver a versão ou se a simulação trouxer outra.
exata="$(apt-cache madison "$PACOTE" | awk -v v="$VERSAO" '!achou && $3 ~ ("^([0-9]+:)?" v "-") {print $3; achou = 1}')"
[[ -n "$exata" ]] || falhar "$PACOTE $VERSAO não está no repositório: $(apt-cache madison "$PACOTE" | awk '{print $3}' | tr '\n' ' ')"
log "simulação: apt-get install -s $PACOTE=$exata sqlite3"
sim="$(apt-get install -s --no-install-recommends "$PACOTE=$exata" sqlite3)"
echo "$sim" | grep '^Inst ' || true
if echo "$sim" | grep '^Inst zabbix' | grep -v "($exata " | grep -c . >/dev/null; then
  falhar "a simulação quer outra versão de pacote do Zabbix (acima)"
fi

# 3. Instala e trava.
esperar_apt
apt-get -y -qq install --no-install-recommends "$PACOTE=$exata" sqlite3 >/dev/null
apt-mark hold "$PACOTE" >/dev/null

# 4. Configuração.
install -d -o zabbix -g zabbix -m 0750 /var/lib/zabbix
c=/etc/zabbix/zabbix_proxy.conf
declare -A p=(
  [ProxyMode]=0
  [Server]="$SERVER"
  [Hostname]="$NOME"
  [DBName]=/var/lib/zabbix/zabbix_proxy.db
  [ProxyBufferMode]=hybrid
  [ProxyMemoryBufferSize]=16M
  [ProxyOfflineBuffer]=1
)
ordem=(ProxyMode Server Hostname DBName ProxyBufferMode ProxyMemoryBufferSize ProxyOfflineBuffer)
# Comenta a linha ativa de cada parâmetro (o Zabbix recusa parâmetro repetido) e grava o bloco no fim.
sed -i '/^# --- esteiralab ---$/,$d' "$c"
for k in "${ordem[@]}"; do sed -i -E "s/^${k}=/# ${k}=/" "$c"; done
{ echo "# --- esteiralab ---"; for k in "${ordem[@]}"; do echo "$k=${p[$k]}"; done; } >> "$c"

# O pacote do 7.0 e do 8.0 traz o zabbix_proxy.conf com 0600 root:root, e a unidade do systemd roda o
# proxy como zabbix: sem isto ele não sobe ("Permission denied", lab 08).
log "permissão do .conf antes: $(stat -c '%a %U:%G' "$c")"
chown root:zabbix "$c"; chmod 640 "$c"

systemctl enable zabbix-proxy >/dev/null 2>&1
systemctl restart zabbix-proxy
for _ in $(seq 1 30); do systemctl is-active --quiet zabbix-proxy && break; sleep 1; done
systemctl is-active --quiet zabbix-proxy || falhar "zabbix-proxy não subiu: $(tail -5 /var/log/zabbix/zabbix_proxy.log)"
log "pacotes: $(dpkg-query -W -f='${Package} ${Version}; ' "$PACOTE" sqlite3)"
log "hold: $(apt-mark showhold | tr '\n' ' ')"
log "bloco do lab:"; sed -n '/^# --- esteiralab ---$/,$p' "$c"
log "proxy no ar: ativo, Hostname=$NOME, Server=$SERVER"
tail -4 /var/log/zabbix/zabbix_proxy.log
