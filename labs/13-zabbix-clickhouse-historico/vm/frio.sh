#!/usr/bin/env bash
# Deixa o banco "frio": reinicia o serviço e esvazia o cache de páginas do sistema.  $1 = pg | ch
set -euo pipefail
case "${1:?pg ou ch}" in
  pg) sync; systemctl restart postgresql; echo 3 > /proc/sys/vm/drop_caches
      for _ in $(seq 1 30); do sudo -u postgres pg_isready -q && break; sleep 1; done;;
  ch) sync; systemctl restart clickhouse-server; echo 3 > /proc/sys/vm/drop_caches
      for _ in $(seq 1 30); do curl -fsS http://127.0.0.1:8123/ping >/dev/null 2>&1 && break; sleep 1; done;;
  *) echo "use pg ou ch" >&2; exit 1;;
esac
echo "frio $1 ok"
