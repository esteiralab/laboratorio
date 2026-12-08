#!/usr/bin/env bash
# Reconstrução automatizada da zabbix-db (artigo 2, cenário A). Só roda quando pedido:
#   vagrant up zabbix-db --provision-with base,dr-arquivos,banco
#
# Instala o PostgreSQL e deixa a configuração igual à do artigo 1, mais o acesso da
# zabbix-bkp. NÃO cria o banco nem os papéis: eles voltam na restauração (globals +
# dump), feita pelo dr-reconstruir.ps1.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
for c in /tmp/esteiralab-dr/comum.sh /tmp/esteiralab-dr/vm/comum.sh /opt/esteiralab-dr/comum.sh; do
  [[ -f "$c" ]] && { source "$c"; break; }
done
declare -F instalar_scripts_dr >/dev/null || { echo "Rode antes o provisionador dr-arquivos." >&2; exit 1; }
: "${POSTGRES_MAJOR:?}" "${APP_IP:?}" "${DB_IP:?}" "${BKP_IP:?}"

[[ -d /tmp/esteiralab-dr ]] && instalar_scripts_dr

esperar_apt
apt-get -y -qq install "postgresql-${POSTGRES_MAJOR}" >/dev/null
conf="/etc/postgresql/${POSTGRES_MAJOR}/main"

# Mesma configuração do artigo 1: escuta no IP da rede host-only.
sed -i -E "s|^#?listen_addresses\s*=.*|listen_addresses = 'localhost,${DB_IP}'|" "$conf/postgresql.conf"

# pg_hba: só o app (dono do banco) e o bkp (papel só de leitura). Idempotente.
marca="# esteiralab"
grep -q "$marca" "$conf/pg_hba.conf" || cat >> "$conf/pg_hba.conf" <<EOF

$marca: acesso da rede do laboratório (artigos 1 e 2)
host    zabbix    zabbix      ${APP_IP}/32    scram-sha-256
host    zabbix    zbx_bckp    ${BKP_IP}/32    scram-sha-256
EOF
systemctl restart postgresql

ufw allow OpenSSH >/dev/null
ufw allow from "$APP_IP" to any port 5432 proto tcp >/dev/null
ufw allow from "$BKP_IP" to any port 5432 proto tcp >/dev/null
ufw --force enable >/dev/null

log "PostgreSQL $(runuser -u postgres -- psql -Atc 'show server_version') escutando em: $(ss -ltn | awk '$4 ~ /:5432$/ {print $4}' | tr '\n' ' ')"
log "pronto para restaurar (globals + dump)"
