#!/usr/bin/env bash
# zabbix-db (recém-reconstruída): restaura papéis e banco a partir da cópia em <pasta>.
#   restaurar-banco.sh /home/vagrant/restauracao
#
# Ordem: confere os sha256 -> papéis (pg-globals.sql) -> cria o banco vazio ->
# pg_restore -> ANALYZE. O zabbix-server precisa estar PARADO no app antes disto
# (o cache dele tem IDs mais novos que o backup).
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
pasta="${1:?uso: restaurar-banco.sh <pasta com zabbix-*.dump e banco/>}"
cd "$pasta"

dump="$(ls -1 zabbix-*.dump 2>/dev/null | head -1 || true)"
[[ -n "$dump" ]] || falhar "nenhum dump em $pasta"
sha256sum -c "$dump.sha256"
(cd banco && sha256sum -c SHA256SUMS)
log "dump: $dump ($(du -h "$dump" | cut -f1)); globals gerado em $(cat banco/gerado-em.txt)"

runuser -u postgres -- psql -Atc "SELECT 1 FROM pg_database WHERE datname = 'zabbix'" | grep -q 1 \
  && falhar "o banco zabbix já existe nesta VM; isto é para uma VM reconstruída"

# 1. Papéis. "role \"postgres\" already exists" é esperado e inofensivo.
t0=$SECONDS
# Pela entrada padrão: o postgres não lê a pasta do vagrant (700).
runuser -u postgres -- psql -q < banco/pg-globals.sql > globals.log 2>&1 || true
grep -E 'ERROR' globals.log | sed 's/^/  [globals] /' || true
runuser -u postgres -- psql -Atc "SELECT 1 FROM pg_roles WHERE rolname = 'zabbix'" | grep -q 1 \
  || falhar "o papel zabbix não voltou do pg-globals.sql"
log "papéis restaurados em $((SECONDS - t0)) s"

# 2. Banco vazio com o mesmo dono e encoding do artigo 1
runuser -u postgres -- createdb -O zabbix -E UTF8 -T template0 zabbix

# 3. Dados. O pg_restore paralelo (-j) precisa de arquivo, não de entrada padrão:
# copia o dump para uma pasta que o postgres lê e apaga no fim.
copia="$(runuser -u postgres -- mktemp -d /var/lib/postgresql/restauracao.XXXXXX)"
install -m 0600 -o postgres -g postgres "$dump" "$copia/$dump"
t0=$SECONDS
set +e
runuser -u postgres -- pg_restore -d zabbix -j 2 "$copia/$dump" > restore.log 2>&1
rc=$?
set -e
rm -rf "$copia"
log "pg_restore terminou em $((SECONDS - t0)) s com código $rc"
[[ $rc -eq 0 ]] || { sed 's/^/  [pg_restore] /' restore.log | tail -20; falhar "pg_restore com erro (veja restore.log)"; }

# 4. Estatísticas (o pg_restore não traz)
t0=$SECONDS
runuser -u postgres -- vacuumdb -q --analyze-only -d zabbix
log "ANALYZE em $((SECONDS - t0)) s"

log "banco: $(runuser -u postgres -- psql -Atd zabbix -c "SELECT pg_size_pretty(pg_database_size('zabbix')) || ', ' || count(*) || ' tabelas' FROM pg_tables WHERE schemaname = 'public'")"
