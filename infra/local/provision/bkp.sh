#!/usr/bin/env bash
# Provisionamento da zabbix-bkp (artigo 2): servidor de backup que PUXA os dados.
# Roda na criação da VM. Instala o cliente do PostgreSQL, cria o usuário do pull com
# chave SSH própria, as pastas e o timer de 15 minutos. A senha do papel zbx_bckp
# e a chave pública nas origens são entregues depois, pelo dr-preparar.ps1.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
for c in /tmp/esteiralab-dr/comum.sh /tmp/esteiralab-dr/vm/comum.sh /opt/esteiralab-dr/comum.sh; do
  [[ -f "$c" ]] && { source "$c"; break; }
done
declare -F instalar_scripts_dr >/dev/null || { echo "Scripts de DR não chegaram (bkp-arquivos)." >&2; exit 1; }
: "${POSTGRES_MAJOR:?}"

[[ -d /tmp/esteiralab-dr ]] && instalar_scripts_dr
esperar_apt
apt-get -y -qq install "postgresql-client-${POSTGRES_MAJOR}" rsync >/dev/null

"$DR_DIR/bkp-instalar.sh"

ufw allow OpenSSH >/dev/null
ufw --force enable >/dev/null
log "zabbix-bkp pronta; o timer começa a puxar depois do dr-preparar.ps1"
