#!/usr/bin/env bash
# zabbix-app: cria as 6 tabelas de histórico no ClickHouse com o history_all.sh do pacote zabbix-sql-scripts.
#   $1 = URL do ClickHouse (http://192.168.56.71:8123); $2 = TTL em segundos (7776000 = 90 dias; o padrão
#   do Zabbix é 31 dias e apagaria o histórico de 30 dias do lab em poucos dias). "padrao" omite o --ttl (B4).
#   $3 = banco (padrão zabbix; a B4 usa ttl_teste). Variável: LAB_SENHA.
set -euo pipefail
LAB13_ETAPA=ch-esquema
URL="${1:?URL do ClickHouse}"; TTL="${2:?TTL em segundos ou padrao}"; DB="${3:-zabbix}"
TTLARG=(--ttl "$TTL"); [[ "$TTL" == "padrao" ]] && TTLARG=()
exigir_marcador_lab
: "${LAB_SENHA:?falta LAB_SENHA}"
DIR=/usr/share/zabbix/sql-scripts/clickhouse
log "pacote: $(dpkg -L zabbix-sql-scripts 2>/dev/null | grep -i clickhouse | head -3 | tr '\n' ' ')"
if [[ ! -x "$DIR/history_all.sh" ]]; then
  log "AVISO: $DIR/history_all.sh não existe no pacote; baixando os arquivos de git.zabbix.com (release/8.0)"
  DIR=/tmp/l13/ch-scripts; mkdir -p "$DIR"
  for f in clickhouse.sh history_all.sh history_schema.sh history_str_schema.sh history_log_schema.sh history_uint_schema.sh history_text_schema.sh history_json_schema.sh; do
    curl -fsSL "https://git.zabbix.com/projects/ZBX/repos/zabbix/raw/database/clickhouse/$f?at=refs%2Fheads%2Frelease%2F8.0" -o "$DIR/$f" || falhar "não baixou $f"
  done
  chmod +x "$DIR"/*.sh
fi
"$DIR/history_all.sh" --server "$URL" --user zabbix --password "$LAB_SENHA" --db "$DB" "${TTLARG[@]}"
log "tabelas:"; curl -fsS -u "zabbix:$LAB_SENHA" "$URL" --data-binary "SHOW TABLES FROM $DB"
curl -fsS -u "zabbix:$LAB_SENHA" "$URL" --data-binary "SHOW CREATE TABLE $DB.history_uint FORMAT TSVRaw"
