#!/usr/bin/env bash
# gp-agente: Zabbix agent2 8.0 que responde pelos hosts de teste do grupo de proxy.
#   sudo bash agente-instalar.sh [modo] [versão, padrão 8.0.0]
# Modos (só mudam o bloco "# --- esteiralab ---" do zabbix_agent2.conf):
#   normal   ServerActive com os dois proxies separados por ponto e vírgula (cluster, o certo para grupo)
#   soum     ServerActive só com o gp-proxy-01 (borda B2)
#   virgula  ServerActive com os dois proxies separados por vírgula ("servidores" independentes, borda B8)
#   auto     normal, mais o host l12-auto-01 e o HostMetadata l12-auto (autorregistro, borda B3)
# Passivo: Server lista os dois proxies (o manual: "list all proxy group proxies"). Ativo: um agente
# responde por 12 hosts (Hostname é uma lista separada por vírgula).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
MODO="${1:-normal}"
VERSAO="${2:-8.0.0}"
P1=192.168.56.61
P2=192.168.56.62
PACOTES=(zabbix-agent2 zabbix-get zabbix-sender)

log() { echo "[lab12:agente-instalar] $(date +%H:%M:%S) $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }
esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || falhar "apt continua travado após 10 min"
    sleep 10
  done
}

case "$MODO" in
  normal|auto) ativo="$P1;$P2" ;;
  soum)        ativo="$P1" ;;
  virgula)     ativo="$P1,$P2" ;;
  *) falhar "modo desconhecido: $MODO (normal, soum, virgula, auto)" ;;
esac
hosts="$(printf 'l12-at-%02d,' $(seq 1 12))"; hosts="${hosts%,}"
[[ "$MODO" == auto ]] && hosts="$hosts,l12-auto-01"

if ! dpkg -s zabbix-agent2 >/dev/null 2>&1; then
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
  args=()
  for p in "${PACOTES[@]}"; do
    v="$(apt-cache madison "$p" | awk -v v="$VERSAO" '!achou && $3 ~ ("^([0-9]+:)?" v "-") {print $3; achou = 1}')"
    [[ -n "$v" ]] || falhar "$p $VERSAO não está no repositório"
    args+=("$p=$v")
  done
  # Os plugins do agent2 têm outra época (1:8.0.0) e o lab 08 quebrou no do PostgreSQL: a simulação
  # mostra se algum entraria. Sem recomendados, nenhum entra.
  log "simulação: apt-get install -s --no-install-recommends ${args[*]}"
  sim="$(apt-get install -s --no-install-recommends "${args[@]}")"
  echo "$sim" | grep '^Inst ' || true
  if echo "$sim" | grep '^Inst zabbix' | grep -v "${VERSAO}-" | grep -c . >/dev/null; then
    falhar "a simulação quer outra versão de pacote do Zabbix (acima)"
  fi
  esperar_apt
  apt-get -y -qq install --no-install-recommends "${args[@]}" >/dev/null
  apt-mark hold "${PACOTES[@]}" >/dev/null
fi

c=/etc/zabbix/zabbix_agent2.conf
declare -A p=(
  [Server]="$P1,$P2"
  [ServerActive]="$ativo"
  [Hostname]="$hosts"
)
ordem=(Server ServerActive Hostname)
[[ "$MODO" == auto ]] && { p[HostMetadata]=l12-auto; ordem+=(HostMetadata); }
sed -i '/^# --- esteiralab ---$/,$d' "$c"
for k in Server ServerActive Hostname HostMetadata; do sed -i -E "s/^${k}=/# ${k}=/" "$c"; done
{ echo "# --- esteiralab --- modo $MODO"; for k in "${ordem[@]}"; do echo "$k=${p[$k]}"; done; } >> "$c"
# Mesmo cuidado do proxy: o agent2 roda como zabbix.
chown root:zabbix "$c"; chmod 640 "$c"

systemctl enable zabbix-agent2 >/dev/null 2>&1
systemctl restart zabbix-agent2
for _ in $(seq 1 30); do systemctl is-active --quiet zabbix-agent2 && break; sleep 1; done
systemctl is-active --quiet zabbix-agent2 || falhar "zabbix-agent2 não subiu: $(tail -5 /var/log/zabbix/zabbix_agent2.log)"
log "pacotes: $(dpkg-query -W -f='${Package} ${Version}; ' "${PACOTES[@]}")"
log "plugins instalados: $(dpkg -l 'zabbix-agent2-plugin-*' 2>/dev/null | awk '/^ii/ {print $2}' | tr '\n' ' ')"
log "bloco do lab:"; sed -n '/^# --- esteiralab ---/,$p' "$c"
log "agent2 no ar, modo $MODO"
