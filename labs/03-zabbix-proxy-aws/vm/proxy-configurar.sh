#!/usr/bin/env bash
# EC2 do artigo 3 (sudo): gera a PSK, configura o proxy passivo e sobe o serviço.
# Pode rodar de novo: a PSK existente é mantida; os parâmetros são reescritos.
# Com --psk-stdin (artigo 5), a PSK vem da entrada padrão em vez de ser gerada aqui.
# O cloud-init deixa uma cópia em /opt/esteiralab/proxy-configurar.sh.
# IP de casa: /etc/esteiralab-proxy.env (IP_CASA), gravado pelo cloud-init ou pelo
# atualizar-ip-casa.ps1.
set -euo pipefail
source /etc/esteiralab-proxy.env
: "${IP_CASA:?}"

log() { echo "[esteiralab:proxy-configurar $(date -Is)] $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }

[[ -f /var/lib/esteiralab/instalado ]] || falhar "o cloud-init ainda não terminou a instalação"

psk=/etc/zabbix/zabbix_proxy.psk
if [[ "${1:-}" == --psk-stdin ]]; then
  # Artigo 5: a PSK vem do registro do Windows, pela entrada padrão do SSH (nunca pela linha
  # de comando). O pipe do PowerShell acrescenta \r\n e, com $OutputEncoding UTF-8, um BOM na
  # frente: os dois saem antes da conferência.
  IFS= read -r nova || true
  nova="${nova%$'\r'}"
  nova="${nova#$'\xef\xbb\xbf'}"
  [[ "$nova" =~ ^[0-9a-f]{64}$ ]] || falhar "PSK da entrada padrão fora do formato (64 dígitos hexadecimais)"
  ( umask 077; printf '%s\n' "$nova" > "$psk" )
  unset nova
  log "PSK recebida pela entrada padrão e gravada em $psk"
elif [[ ! -s "$psk" ]]; then
  # 256 bits em hexadecimal (64 dígitos), como a documentação sugere.
  ( umask 077; openssl rand -hex 32 > "$psk" )
  log "PSK nova gerada em $psk"
fi
chown zabbix:zabbix "$psk"
chmod 0600 "$psk"

install -d -o zabbix -g zabbix -m 0750 /var/lib/zabbix

conf=/etc/zabbix/zabbix_proxy.conf
declare -A p=(
  [ProxyMode]=1
  [Server]="$IP_CASA"
  [Hostname]=proxy-aws
  [DBName]=/var/lib/zabbix/zabbix_proxy.db
  [ProxyBufferMode]=hybrid
  [ProxyMemoryBufferSize]=16M
  [ProxyOfflineBuffer]=1
  [TLSAccept]=psk
  [TLSPSKIdentity]=PSK-proxy-aws
  [TLSPSKFile]="$psk"
)
# Comenta a linha ativa de cada parâmetro (o Zabbix recusa parâmetro repetido)
# e grava o bloco do laboratório no fim do arquivo.
sed -i '/^# --- esteiralab ---$/,$d' "$conf"
for k in "${!p[@]}"; do
  sed -i -E "s/^${k}=/# ${k}=/" "$conf"
done
{
  echo "# --- esteiralab ---"
  for k in ProxyMode Server Hostname DBName ProxyBufferMode ProxyMemoryBufferSize \
           ProxyOfflineBuffer TLSAccept TLSPSKIdentity TLSPSKFile; do
    echo "$k=${p[$k]}"
  done
} >> "$conf"

systemctl enable zabbix-proxy >/dev/null 2>&1
systemctl restart zabbix-proxy
for _ in $(seq 1 30); do
  systemctl is-active --quiet zabbix-proxy && break
  sleep 1
done
systemctl is-active --quiet zabbix-proxy || falhar "zabbix-proxy não subiu: veja /var/log/zabbix/zabbix_proxy.log"
log "proxy no ar: passivo, Server=$IP_CASA, PSK-proxy-aws"
