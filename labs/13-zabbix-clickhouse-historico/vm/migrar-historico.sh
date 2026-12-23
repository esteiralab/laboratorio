#!/usr/bin/env bash
# zabbix-app: migra o histórico do PostgreSQL para o ClickHouse com os scripts OFICIAIS do Zabbix 8.0
# (database/clickhouse: *_export_pgsql.sql e *_import.sh), inteiros e sem WHERE.
#   $1 = passo: export | import | conferir | limpar | tudo;  $2 = URL do ClickHouse.  Variável: LAB_SENHA.
#   conferir usa /tmp/l13/itemids-l13.txt (os 600 itemid l13-serie): contagem e soma dos dois lados.
# Lê DBHost, DBName, DBUser e DBPassword do zabbix_server.conf (a senha vai só para PGPASSWORD, nunca é impressa).
set -uo pipefail
LAB13_ETAPA=migrar
PASSO="${1:?export|import|conferir|limpar|tudo}"; URL="${2:?URL do ClickHouse}"
exigir_marcador_lab; : "${LAB_SENHA:?falta LAB_SENHA}"
conf() { awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' /etc/zabbix/zabbix_server.conf; }
DBHOST="$(conf DBHost)"; DBNAME="$(conf DBName)"; DBUSER="$(conf DBUser)"; export PGPASSWORD="$(conf DBPassword)"
PSQL=(psql -X -q -h "${DBHOST:-192.168.56.22}" -U "$DBUSER" -d "$DBNAME")
DIR=/usr/share/zabbix/sql-scripts/clickhouse
if [[ ! -f "$DIR/history_uint_import.sh" ]]; then
  DIR=/tmp/l13/ch-scripts; mkdir -p "$DIR"
  for f in clickhouse.sh history_import.sh history_uint_import.sh history_export_pgsql.sql history_uint_export_pgsql.sql; do
    [[ -s "$DIR/$f" ]] || curl -fsSL "https://git.zabbix.com/projects/ZBX/repos/zabbix/raw/database/clickhouse/$f?at=refs%2Fheads%2Frelease%2F8.0" -o "$DIR/$f" || falhar "não baixou $f"
  done
  chmod +x "$DIR"/*.sh
fi
log "scripts oficiais em $DIR"
cronometrar() { local t0=$SECONDS; "$@"; local rc=$?; echo "tempo;$1;$((SECONDS - t0)) s;código $rc"; return $rc; }
do_export() {
  echo "df_tmp_antes;$(df -B1 --output=avail /tmp | tail -1 | tr -d ' ')"
  for t in history_uint history; do
    cronometrar "${PSQL[@]}" -f "$DIR/${t}_export_pgsql.sql" || falhar "export de $t falhou"
    echo "csv;$t;$(stat -c %s /tmp/${t}_clockns.csv) bytes;$(wc -l < /tmp/${t}_clockns.csv) linhas"
  done
}
do_import() {
  for t in history_uint history; do
    cronometrar "$DIR/${t}_import.sh" --server "$URL" --user zabbix --password "$LAB_SENHA" --db zabbix || falhar "import de $t falhou"
  done
}
ch() { curl -fsS -u "zabbix:$LAB_SENHA" "$URL" --data-binary "$1"; }
do_conferir() {
  local lista; lista="$(paste -sd, /tmp/l13/itemids-l13.txt)"; local ok=1
  for t in history_uint history; do
    pg="$("${PSQL[@]}" -t -A -F ';' -c "select count(*), coalesce(sum(value),0) from $t where itemid in ($lista)")"
    cl="$(ch "select count(), sum(value) from zabbix.$t where itemid in ($lista) FORMAT TSV" | tr '\t' ';')"
    echo "conferir;$t;pg=$pg;ch=$cl"
    awk -v a="$pg" -v b="$cl" 'BEGIN { split(a, x, ";"); split(b, y, ";"); d = x[2] - y[2]; if (d < 0) d = -d; m = (x[2] < 0 ? -x[2] : x[2]) * 1e-9 + 1e-6;
        exit !(x[1] == y[1] && d <= m) }' && echo "conferir;$t;IGUAL" || { echo "conferir;$t;DIFERENTE"; ok=0; }
  done
  (( ok )) || return 1
}
do_limpar() { rm -f /tmp/history_uint_clockns.csv /tmp/history_clockns.csv; echo "csv apagados; df_tmp;$(df -B1 --output=avail /tmp | tail -1 | tr -d ' ')"; }
case "$PASSO" in
  export) do_export;; import) do_import;; conferir) do_conferir;; limpar) do_limpar;;
  tudo) do_export && do_import && do_conferir && do_limpar;;
  *) falhar "passo desconhecido: $PASSO";;
esac
