#!/usr/bin/env bash
# Zabbix agent 2 com autorregistro e PSK, sem nenhuma pergunta (Ubuntu 24.04).
#
# Pelo Vagrant (provisionador "agente" do infra/local/Vagrantfile), chamado pelo zbx-lab.ps1, que
# põe a PSK no ambiente só daquele processo. Funciona também sozinho (cloud-init, Ansible):
#   sudo ZABBIX_LINHA=8.0 ZABBIX_VERSAO=8.0.0 ZBX_SERVER_ACTIVE=192.168.56.21 \
#        ZBX_HOSTNAME=srv-lnx-01 ZBX_METADATA='os=linux;amb=local' \
#        ZBX_PSK_IDENTITY=PSK-autorregistro-esteiralab ZBX_PSK=<psk> ./agente-linux.sh
#
# ACAO=instalar (padrão): instala o agent2 na versão exata (se faltar), comenta no
#   zabbix_agent2.conf os parâmetros que este script controla (cópia em .antes-esteiralab), grava
#   o arquivo da PSK (600, dono zabbix) e o zabbix_agent2.d/esteiralab-autorregistro.conf, e
#   reinicia o agente. Imprime T0 (hora em que o agente subiu), a base da medição do artigo.
# ACAO=desfazer: volta o zabbix_agent2.conf da cópia e apaga a PSK e o arquivo extra (teste B2).
# ACAO=pacote (artigo 5, cloud-init da EC2): só instala o agent2 na versão exata, com apt-mark
#   hold, e o deixa PARADO e desabilitado. Sem PSK e sem configuração: elas chegam depois, por SSH.
#
# PSK pela entrada padrão (artigo 5, EC2 por SSH): com ZBX_PSK_STDIN=1, a PSK é lida da primeira
#   linha da entrada, sem passar pela linha de comando nem pelo ambiente do SSH. O \r que o pipe
#   do PowerShell 5.1 acrescenta é removido.
#
# A PSK nunca é impressa.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

ACAO="${ACAO:-instalar}"
CONF=/etc/zabbix/zabbix_agent2.conf
COPIA="$CONF.antes-esteiralab"
EXTRA=/etc/zabbix/zabbix_agent2.d/esteiralab-autorregistro.conf
PSKF=/etc/zabbix/esteiralab-autorregistro.psk

log() { echo "[esteiralab:agente] $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }

# As duas funções abaixo são as mesmas do labs/02-zabbix-dr/vm/comum.sh, copiadas para o script
# rodar sozinho (o artigo 5 usa este arquivo no cloud-init da EC2).
esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || falhar "apt continua travado após 10 min"
    sleep 10
  done
}
instalar_repo_zabbix() {
  local ver deb
  ver="$(. /etc/os-release; echo "$VERSION_ID")"
  deb="zabbix-release_latest_${ZABBIX_LINHA}+ubuntu${ver}_all.deb"
  if ! dpkg -s zabbix-release >/dev/null 2>&1; then
    curl -fsSL --retry 3 -o "/tmp/$deb" \
      "https://repo.zabbix.com/zabbix/${ZABBIX_LINHA}/release/ubuntu/pool/main/z/zabbix-release/$deb"
    dpkg -i "/tmp/$deb" >/dev/null
    rm -f "/tmp/$deb"
  fi
  esperar_apt
  apt-get update -qq
}
# Sem "exit" no awk: com pipefail, o SIGPIPE do apt-cache mataria o script calado (artigo 3).
versao_pacote_zabbix() {
  apt-cache madison "$1" | awk -v v="$ZABBIX_VERSAO" '!achou && $3 ~ ("^([0-9]+:)?" v "-") {print $3; achou = 1}'
}

desfazer() {
  [[ -f "$COPIA" ]] || falhar "não há $COPIA: nada a desfazer"
  mv -f "$COPIA" "$CONF"
  rm -f "$EXTRA" "$PSKF"
  systemctl restart zabbix-agent2
  log "configuração original de volta: $(grep -E '^(Hostname|ServerActive)=' "$CONF" | tr '\n' ' ')"
}

pacote() {
  : "${ZABBIX_LINHA:?}" "${ZABBIX_VERSAO:?}"
  if ! dpkg -s zabbix-agent2 >/dev/null 2>&1; then
    instalar_repo_zabbix
    local v
    v="$(versao_pacote_zabbix zabbix-agent2)"
    [[ -n "$v" ]] || falhar "zabbix-agent2 $ZABBIX_VERSAO não está no repositório"
    esperar_apt
    apt-get -y -qq install "zabbix-agent2=$v" >/dev/null
    apt-mark hold zabbix-agent2 >/dev/null
  fi
  # Parado até a configuração e a PSK chegarem (ACAO=instalar, por SSH).
  systemctl disable --now zabbix-agent2 >/dev/null 2>&1 || true
  log "pacote: $(dpkg-query -W -f='${Package} ${Version}' zabbix-agent2); agente parado até a PSK"
}

instalar() {
  if [[ "${ZBX_PSK_STDIN:-0}" == 1 && -z "${ZBX_PSK:-}" ]]; then
    IFS= read -r ZBX_PSK || true
    ZBX_PSK="${ZBX_PSK%$'\r'}"
    ZBX_PSK="${ZBX_PSK#$'\xef\xbb\xbf'}"   # BOM que um PowerShell com $OutputEncoding UTF-8 põe na frente
  fi
  : "${ZABBIX_LINHA:?}" "${ZABBIX_VERSAO:?}" "${ZBX_SERVER_ACTIVE:?}" "${ZBX_HOSTNAME:?}"
  : "${ZBX_METADATA:?}" "${ZBX_PSK_IDENTITY:?}"
  # Confere o formato sem mostrar o valor: 64 dígitos hexadecimais (256 bits).
  [[ "${ZBX_PSK:-}" =~ ^[0-9a-f]{64}$ ]] || falhar "PSK ausente ou fora do formato (rode pelo zbx-lab.ps1)"

  if ! dpkg -s zabbix-agent2 >/dev/null 2>&1; then
    instalar_repo_zabbix
    local v
    v="$(versao_pacote_zabbix zabbix-agent2)"
    [[ -n "$v" ]] || falhar "zabbix-agent2 $ZABBIX_VERSAO não está no repositório"
    esperar_apt
    apt-get -y -qq install "zabbix-agent2=$v" >/dev/null
    apt-mark hold zabbix-agent2 >/dev/null
  fi
  log "pacote: $(dpkg-query -W -f='${Package} ${Version}' zabbix-agent2)"

  grep -qE '^Include=/etc/zabbix/zabbix_agent2\.d/\*\.conf' "$CONF" \
    || falhar "$CONF sem o Include de zabbix_agent2.d"
  [[ -f "$COPIA" ]] || cp -p "$CONF" "$COPIA"
  # O pacote já traz Server, ServerActive e Hostname no arquivo principal. Parâmetro repetido
  # entre ele e o zabbix_agent2.d confunde: os que este script controla saem do principal.
  sed -i -E 's/^((Server|ServerActive|Hostname|HostnameItem|HostMetadata|HostMetadataItem|TLS[A-Za-z]+)=.*)$/# esteiralab (ver zabbix_agent2.d): \1/' "$CONF"

  install -d -m 0755 /etc/zabbix/zabbix_agent2.d
  ( umask 077; printf '%s\n' "$ZBX_PSK" > "$PSKF" )
  unset ZBX_PSK
  chown zabbix:zabbix "$PSKF"
  chmod 600 "$PSKF"

  cat > "$EXTRA" <<EOF
# Esteira Lab, artigos 4 e 5: autorregistro com PSK (gerado por agente-linux.sh).
Server=${ZBX_SERVER_PASSIVE:-127.0.0.1}
ServerActive=$ZBX_SERVER_ACTIVE
Hostname=$ZBX_HOSTNAME
HostMetadata=$ZBX_METADATA
TLSConnect=psk
TLSAccept=psk
TLSPSKIdentity=$ZBX_PSK_IDENTITY
TLSPSKFile=$PSKF
EOF
  chmod 644 "$EXTRA"

  systemctl enable zabbix-agent2 >/dev/null 2>&1
  systemctl restart zabbix-agent2
  local t0
  t0="$(date +%s.%N)"
  sleep 2
  systemctl is-active --quiet zabbix-agent2 || falhar "zabbix-agent2 não subiu: $(journalctl -u zabbix-agent2 -n 5 --no-pager | tail -n 5)"
  log "T0=$t0 ($(date -d "@${t0%.*}" -Is)) host=$ZBX_HOSTNAME metadado=$ZBX_METADATA servidor=$ZBX_SERVER_ACTIVE"
  log "memória do agente: $(ps -o rss= -C zabbix_agent2 | awk '{s+=$1} END {printf "%.1f MB", s/1024}')"
}

case "$ACAO" in
  instalar) instalar ;;
  desfazer) desfazer ;;
  pacote) pacote ;;
  *) falhar "ACAO desconhecida: $ACAO" ;;
esac
