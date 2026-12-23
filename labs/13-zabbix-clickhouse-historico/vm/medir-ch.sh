#!/usr/bin/env bash
# ch-historico: disco, partes, contagens e soma de controle do ClickHouse.
#   $1 = rótulo; $2 = "final" para rodar OPTIMIZE TABLE ... FINAL antes de medir;
#   $3 = arquivo com os itemid l13-serie (um por linha) para medir também a cópia só l13 (obrigatório com sobra > 1%).
#   Saída: linhas "chave;valor" no stdout.
set -uo pipefail
LAB13_ETAPA=medir-ch
ROT="${1:-M}"; FINAL="${2:-}"; IDS="${3:-}"
Q() { clickhouse-client -q "$1"; }
echo "rotulo;$ROT"; echo "hora;$(date -Is)"; echo "clickhouse;$(Q 'select version()')"
if [[ "$FINAL" == "final" ]]; then
  for t in history history_uint; do t0=$SECONDS; Q "OPTIMIZE TABLE zabbix.$t FINAL" ; echo "optimize_final.$t.segundos;$((SECONDS - t0))"; done
fi
medir_tabela() {  # $1 = tabela
  local t="$1"
  echo "$t.linhas;$(Q "select count() from zabbix.$t")"
  echo "$t.partes_ativas;$(Q "select count() from system.parts where database='zabbix' and table='$t' and active")"
  echo "$t.bytes_em_disco;$(Q "select sum(bytes_on_disk) from system.parts where database='zabbix' and table='$t' and active")"
  echo "$t.bytes_comprimidos;$(Q "select sum(data_compressed_bytes) from system.parts where database='zabbix' and table='$t' and active")"
  echo "$t.bytes_sem_compressao;$(Q "select sum(data_uncompressed_bytes) from system.parts where database='zabbix' and table='$t' and active")"
}
for t in history history_uint history_str history_log history_text history_json; do medir_tabela "$t"; done
if [[ -n "$IDS" && -f "$IDS" ]]; then
  LISTA="$(paste -sd, "$IDS")"
  echo "copia_l13;sim"
  for t in history history_uint; do
    Q "DROP TABLE IF EXISTS zabbix.l13_$t"
    Q "CREATE TABLE zabbix.l13_$t AS zabbix.$t"
    Q "INSERT INTO zabbix.l13_$t SELECT * FROM zabbix.$t WHERE itemid IN ($LISTA)"
    Q "OPTIMIZE TABLE zabbix.l13_$t FINAL"
    medir_tabela "l13_$t"
    echo "l13_$t.soma;$(Q "select sum(value) from zabbix.l13_$t")"
    Q "DROP TABLE zabbix.l13_$t"
  done
  echo "copia_apagada;sim"
else
  echo "copia_l13;nao"
  for t in history history_uint; do echo "$t.soma_total;$(Q "select sum(value) from zabbix.$t")"; done
fi
echo "du_var_lib_clickhouse;$(du -sb /var/lib/clickhouse | cut -f1)"
echo "disco_livre;$(df -B1 --output=avail / | tail -1 | tr -d ' ')"
