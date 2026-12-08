#!/usr/bin/env bash
# zabbix-db: testa o backup ANTES do desastre. Restaura o dump num banco à parte
# (zabbix_teste), compara com o banco em produção e apaga o banco de teste.
#   teste-restauracao.sh /home/vagrant/restauracao
# Backup que nunca foi restaurado não conta como backup.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
pasta="${1:?uso: teste-restauracao.sh <pasta com zabbix-*.dump>}"
dump="$(ls -1 "$pasta"/zabbix-*.dump 2>/dev/null | head -1 || true)"
[[ -n "$dump" ]] || falhar "nenhum dump em $pasta"
(cd "$pasta" && sha256sum -c "$(basename "$dump").sha256")
# O postgres não lê a pasta do vagrant (700): copia o dump para uma pasta dele.
copia="$(runuser -u postgres -- mktemp -d /var/lib/postgresql/teste.XXXXXX)"
trap 'rm -rf "$copia"' EXIT
install -m 0600 -o postgres -g postgres "$dump" "$copia/"
dump="$copia/$(basename "$dump")"

psql_() { runuser -u postgres -- psql -Atq "$@"; }
psql_ -c "DROP DATABASE IF EXISTS zabbix_teste"
runuser -u postgres -- createdb -O zabbix -E UTF8 -T template0 zabbix_teste

t0=$SECONDS
runuser -u postgres -- pg_restore -d zabbix_teste -j 2 "$dump"
duracao=$((SECONDS - t0))

contar="SELECT (SELECT count(*) FROM pg_tables WHERE schemaname = 'public') || ';' ||
               (SELECT count(*) FROM hosts) || ';' || (SELECT count(*) FROM items) || ';' ||
               (SELECT count(*) FROM users)"
prod="$(psql_ -d zabbix -c "$contar")"
teste="$(psql_ -d zabbix_teste -c "$contar")"
psql_ -c "DROP DATABASE zabbix_teste"

log "restauração de teste em ${duracao} s; tabelas;hosts;itens;usuários = produção $prod | teste $teste"
log "o dump é anterior à produção: itens e linhas podem diferir pelo que entrou depois dele"
[[ "${prod%%;*}" == "${teste%%;*}" ]] || falhar "número de tabelas diferente"
log "teste de restauração OK"
