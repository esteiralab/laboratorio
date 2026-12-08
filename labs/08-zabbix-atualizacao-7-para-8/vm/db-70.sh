#!/usr/bin/env bash
# upg-db: PostgreSQL 16 do Ubuntu e agent2 7.0, como no artigo 1 (só os IPs mudam).
# Entrada padrão: linha 1 = senha do papel zabbix; linha 2 = senha do papel zbx_monitor
# (o usuário de leitura do template "PostgreSQL by Zabbix agent 2").
#   sudo bash db-70.sh 7.0.32 < segredos
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
VERSAO="${1:?versão do 7.0, ex. 7.0.32}"
SENHA_ZABBIX="$(ler_segredo)"
SENHA_MONITOR="$(ler_segredo)"

esperar_apt
apt-get -y -qq install postgresql-16 >/dev/null
conf=/etc/postgresql/16/main
sed -i -E "s|^#?listen_addresses\s*=.*|listen_addresses = 'localhost,${DB_IP}'|" "$conf/postgresql.conf"
grep -q '# lab08' "$conf/pg_hba.conf" || cat >> "$conf/pg_hba.conf" <<EOF

# lab08: só o upg-app, no banco zabbix, com o papel zabbix
host    zabbix    zabbix    ${APP_IP}/32    scram-sha-256
EOF
systemctl restart postgresql

# Papéis e banco. A senha vai pela entrada padrão do psql (\password não serve sem TTY).
runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q <<EOF
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'zabbix') THEN CREATE ROLE zabbix LOGIN; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'zbx_monitor') THEN CREATE ROLE zbx_monitor LOGIN; END IF;
END \$\$;
ALTER ROLE zabbix PASSWORD '${SENHA_ZABBIX}';
ALTER ROLE zbx_monitor PASSWORD '${SENHA_MONITOR}';
GRANT pg_monitor TO zbx_monitor;
EOF
runuser -u postgres -- psql -Atc "SELECT 1 FROM pg_database WHERE datname='zabbix'" | grep -q 1 \
  || runuser -u postgres -- createdb -O zabbix -E Unicode -T template0 zabbix

ufw allow OpenSSH >/dev/null
ufw allow from "$APP_IP" to any port 5432 proto tcp >/dev/null
ufw allow from "$APP_IP" to any port 10050 proto tcp >/dev/null
ufw --force enable >/dev/null

instalar_repo_zabbix 7.0
instalar_exato "$VERSAO" zabbix-agent2 zabbix-agent2-plugin-postgresql
configurar_agente2 "$APP_IP" upg-db

log "PostgreSQL $(runuser -u postgres -- psql -Atc 'show server_version'); agent2 $(dpkg-query -W -f='${Version}' zabbix-agent2)"
