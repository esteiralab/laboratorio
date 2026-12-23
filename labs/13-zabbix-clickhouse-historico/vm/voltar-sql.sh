#!/usr/bin/env bash
# zabbix-app: tira o HistoryProvider do server e o $HISTORY_PROVIDERS do frontend (volta ao PostgreSQL) e reinicia.
set -euo pipefail
LAB13_ETAPA=voltar-sql
exigir_marcador_lab
SRV=/etc/zabbix/zabbix_server.conf; WEB=/etc/zabbix/web/zabbix.conf.php
python3 - "$SRV" "$WEB" <<'PY'
import re, sys
for caminho, ini, fim in ((sys.argv[1], "# --- lab13 ---", "# --- /lab13 ---"), (sys.argv[2], "// --- lab13 ---", "// --- /lab13 ---")):
    t = open(caminho, encoding="utf-8").read()
    t = re.sub(r"\n?" + re.escape(ini) + r".*?" + re.escape(fim) + r"\n?", "\n", t, flags=re.S)
    open(caminho, "w", encoding="utf-8").write(t)
PY
log "HistoryProvider no server: $(grep -c '^HistoryProvider' "$SRV" || true); HISTORY_PROVIDERS no frontend: $(grep -c 'HISTORY_PROVIDERS' "$WEB" || true)"
php -l "$WEB" >/dev/null && log "sintaxe do zabbix.conf.php ok"
systemctl restart zabbix-server php8.3-fpm; sleep 8; systemctl is-active zabbix-server php8.3-fpm
