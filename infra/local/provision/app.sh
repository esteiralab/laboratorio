#!/usr/bin/env bash
# Reconstrução automatizada da zabbix-app (artigo 2, variante B). Só roda quando pedido:
#   vagrant up zabbix-app --provision-with base,dr-arquivos,app
#
# Repete, em script, os passos do artigo 1 que não dependem de segredo: repositório,
# pacotes na versão EXATA de versoes.env, locale, site padrão do nginx e firewall.
# A configuração (zabbix_server.conf com o DBPassword, zabbix.conf.php do frontend,
# nginx.conf) vem do backup, aplicada pelo dr-reconstruir.ps1. Por isso o
# zabbix-server fica PARADO no fim deste script.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
for c in /tmp/esteiralab-dr/comum.sh /tmp/esteiralab-dr/vm/comum.sh /opt/esteiralab-dr/comum.sh; do
  [[ -f "$c" ]] && { source "$c"; break; }
done
declare -F instalar_scripts_dr >/dev/null || { echo "Rode antes o provisionador dr-arquivos." >&2; exit 1; }
: "${ZABBIX_LINHA:?}" "${ZABBIX_VERSAO:?}" "${POSTGRES_MAJOR:?}"

[[ -d /tmp/esteiralab-dr ]] && instalar_scripts_dr
instalar_repo_zabbix

pacotes=(zabbix-server-pgsql zabbix-frontend-php zabbix-nginx-conf zabbix-sql-scripts zabbix-agent2 zabbix-get)
args=()
for p in "${pacotes[@]}"; do
  v="$(versao_pacote_zabbix "$p")"
  [[ -n "$v" ]] || falhar "$p $ZABBIX_VERSAO não está no repositório"
  args+=("$p=$v")
done
esperar_apt
apt-get -y -qq install "${args[@]}" php8.3-pgsql "postgresql-client-${POSTGRES_MAJOR}" >/dev/null
apt-mark hold "${pacotes[@]}" >/dev/null

# Sem o locale, o português aparece desabilitado no frontend.
locale-gen pt_BR.UTF-8 >/dev/null

# O site padrão do nginx disputa a porta 80 com o do Zabbix.
rm -f /etc/nginx/sites-enabled/default

ufw allow OpenSSH >/dev/null
ufw allow from 192.168.56.0/24 to any port 80 proto tcp >/dev/null
ufw allow from 192.168.56.0/24 to any port 10051 proto tcp >/dev/null
ufw --force enable >/dev/null

systemctl stop zabbix-server || true
systemctl enable zabbix-server zabbix-agent2 nginx php8.3-fpm >/dev/null

log "pacotes: $(dpkg-query -W -f='${Package} ${Version}\n' "${pacotes[@]}" | tr '\n' ';')"
log "zabbix-server parado: falta aplicar a configuração do backup (restaurar-app.sh)"
