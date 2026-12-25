#!/usr/bin/env bash
# upg-app: Zabbix server, frontend (nginx + PHP-FPM) e agent2 6.0, como no artigo 1:
# pacotes na versão exata com apt-mark hold, /etc/zabbix/nginx.conf editado à mão,
# zabbix_server.conf só com DBHost e DBPassword, esquema importado pela rede.
# Entrada padrão: linha 1 = senha do papel zabbix no upg-db.
#   sudo bash app-60.sh 6.0.49 < segredo
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
source "$(dirname "$0")/comum.sh"
exigir_marcador_lab
VERSAO="${1:?versão do 6.0, ex. 6.0.49}"
SENHA="$(ler_segredo)"

instalar_repo_zabbix 6.0
PACOTES=(zabbix-server-pgsql zabbix-frontend-php zabbix-nginx-conf zabbix-sql-scripts zabbix-agent2 zabbix-agent2-plugin-postgresql zabbix-get)
instalar_exato "$VERSAO" "${PACOTES[@]}"
apt-get -y -qq install php8.3-pgsql postgresql-client-16 >/dev/null
locale-gen pt_BR.UTF-8 >/dev/null

# Esquema do 6.0 importado pela rede (o banco está vazio só na primeira vez).
export PGPASSWORD="$SENHA"
if [[ "$(psql -h "$DB_IP" -U zabbix -d zabbix -Atc "SELECT count(*) FROM pg_tables WHERE tablename='dbversion'")" == 0 ]]; then
  log "importando o esquema 6.0"
  sql=/usr/share/zabbix-sql-scripts/postgresql/server.sql.gz   # caminho do pacote zabbix-sql-scripts 6.0.49 no Ubuntu 24.04 (conferido no Dia 0)
  [[ -f "$sql" ]] || falhar "server.sql.gz não achado em $sql"
  log "esquema: $sql"
  zcat "$sql" | psql -q -h "$DB_IP" -U zabbix -d zabbix -v ON_ERROR_STOP=1 >/dev/null
  # Sem ANALYZE logo depois da importação, o primeiro host.create com template ficou mais de 2 min numa consulta
  # de dependências de gatilho (Dia 0 do lab 15). Com as estatísticas, o mesmo passo levou segundos.
  psql -q -h "$DB_IP" -U zabbix -d zabbix -c 'ANALYZE' >/dev/null
fi
unset PGPASSWORD

# zabbix_server.conf: só as duas linhas do artigo 1. O pacote traz "# DBHost=localhost" e "# DBPassword=".
c=/etc/zabbix/zabbix_server.conf
sed -i -E "s|^# DBHost=localhost$|DBHost=${DB_IP}|" "$c"
grep -q '^DBPassword=' "$c" || sed -i -E "s|^# DBPassword=$|DBPassword=${SENHA}|" "$c"
grep -q "^DBHost=${DB_IP}$" "$c" && grep -q '^DBPassword=.' "$c" || falhar "zabbix_server.conf sem DBHost/DBPassword"

# nginx.conf do Zabbix editado à mão, como manda o artigo 1 (é o arquivo que a nota do 7.2 diz que
# não será sobrescrito na atualização).
n=/etc/zabbix/nginx.conf
sed -i -E "s|^#\s*listen\s+8080;|        listen           80;|; s|^#\s*server_name\s+example.com;|        server_name      ${APP_IP};|" "$n"
grep -q 'listen           80;' "$n" || falhar "nginx.conf: listen não ajustado"
rm -f /etc/nginx/sites-enabled/default
grep -q 'date.timezone' /etc/zabbix/php-fpm.conf || echo 'php_value[date.timezone] = America/Sao_Paulo' >> /etc/zabbix/php-fpm.conf

# zabbix.conf.php escrito pelo script (no artigo 1 é o assistente do frontend).
f=/etc/zabbix/web/zabbix.conf.php
if [[ ! -f "$f" ]]; then
  sed -e "s|\$DB\['TYPE'\].*|\$DB['TYPE'] = 'POSTGRESQL';|" \
      -e "s|\$DB\['SERVER'\].*|\$DB['SERVER'] = '${DB_IP}';|" \
      -e "s|\$DB\['PASSWORD'\].*|\$DB['PASSWORD'] = '${SENHA}';|" \
      -e "s|^\$ZBX_SERVER_NAME.*|\$ZBX_SERVER_NAME = 'upg-app';|" \
      /usr/share/zabbix/conf/zabbix.conf.php.example > "$f"
  chown www-data:www-data "$f"; chmod 600 "$f"
fi

# Tipo de mídia "Script" do lab: grava a mensagem num arquivo, sem e-mail nem internet.
cat > /usr/lib/zabbix/alertscripts/registrar-alerta.sh <<'EOF'
#!/bin/sh
# $1 = destinatário, $2 = assunto, $3 = mensagem
printf '%s | %s | %s | %s\n' "$(date -Is)" "$1" "$2" "$3" >> /var/log/zabbix/alertas-lab.log
EOF
chmod 755 /usr/lib/zabbix/alertscripts/registrar-alerta.sh
touch /var/log/zabbix/alertas-lab.log; chown zabbix:zabbix /var/log/zabbix/alertas-lab.log

ufw allow OpenSSH >/dev/null
ufw allow from "$REDE" to any port 80 proto tcp >/dev/null
ufw allow from "$REDE" to any port 10051 proto tcp >/dev/null
ufw --force enable >/dev/null

configurar_agente2 "127.0.0.1,${APP_IP}" "Zabbix server"
systemctl enable zabbix-server nginx php8.3-fpm >/dev/null
systemctl restart zabbix-server nginx php8.3-fpm
log "pacotes: $(dpkg-query -W -f='${Package} ${Version}\n' "${PACOTES[@]}" | tr '\n' ';')"
log "hold: $(apt-mark showhold | tr '\n' ' ')"
