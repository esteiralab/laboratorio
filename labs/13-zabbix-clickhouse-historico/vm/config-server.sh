#!/usr/bin/env bash
# zabbix-app: aponta o histórico do server e do frontend para o ClickHouse.
#   $1 = URL do ClickHouse. Variáveis: LAB_SENHA; LAB13_TIPOS (padrão "uint,dbl,str,log,text,json", B7);
#   LAB13_LOGLENTO=1 acrescenta LogSlowQueries=1 dentro do bloco (B7). Faz cópia de segurança (uma vez), escreve um bloco marcado no
#   zabbix_server.conf e no zabbix.conf.php, reinicia o server e o php-fpm e mostra as linhas (sem a senha).
# voltar-sql.sh tira os dois blocos. Pode rodar de novo (o bloco é reescrito).
set -euo pipefail
LAB13_ETAPA=config-server
URL="${1:?URL do ClickHouse}"; exigir_marcador_lab; : "${LAB_SENHA:?falta LAB_SENHA}"
SRV=/etc/zabbix/zabbix_server.conf; WEB=/etc/zabbix/web/zabbix.conf.php
[[ -f "$SRV" && -f "$WEB" ]] || falhar "não achei $SRV ou $WEB"
for f in "$SRV" "$WEB"; do [[ -f "$f.lab13.bak" ]] || { cp -p "$f" "$f.lab13.bak"; log "cópia de segurança: $f.lab13.bak"; }; done
python3 - "$SRV" "$WEB" "$URL" <<'PY'
import os, re, sys
srv, web, url = sys.argv[1:4]; senha = os.environ["LAB_SENHA"]
tipos = os.environ.get("LAB13_TIPOS") or "uint,dbl,str,log,text,json"
extra = "LogSlowQueries=1\n" if os.environ.get("LAB13_LOGLENTO") == "1" else ""
php_tipos = ", ".join("'%s'" % x for x in tipos.split(","))
def trocar(caminho, ini, fim, bloco):
    t = open(caminho, encoding="utf-8").read()
    t = re.sub(r"\n?" + re.escape(ini) + r".*?" + re.escape(fim) + r"\n?", "\n", t, flags=re.S)
    if caminho.endswith(".php") and re.search(r"\?>\s*$", t):
        t = re.sub(r"\?>\s*$", bloco + "\n?>\n", t)
    else:
        t = t.rstrip("\n") + "\n" + bloco + "\n"
    open(caminho, "w", encoding="utf-8").write(t)
trocar(srv, "# --- lab13 ---", "# --- /lab13 ---",
  "# --- lab13 ---\n%sHistoryProvider=clickhouse;value_types=\"%s\",url=%s,db=zabbix,username=zabbix,password=%s\n# --- /lab13 ---" % (extra, tipos, url, senha))
sp = senha.replace("\\", "\\\\").replace("'", "\\'")
trocar(web, "// --- lab13 ---", "// --- /lab13 ---",
  "// --- lab13 ---\n$HISTORY_PROVIDERS[] = ['types' => [%s], 'provider' => 'clickhouse', 'url' => '%s', 'db' => 'zabbix', 'username' => 'zabbix', 'password' => '%s'];\n// --- /lab13 ---" % (php_tipos, url, sp))
PY
sed -E 's/(password=)[^,;]*/\1***/' <(grep -n 'HistoryProvider' "$SRV"); sed -E "s/('password' => ')[^']*/\1***/" <(grep -n 'HISTORY_PROVIDERS' "$WEB")
php -l "$WEB" >/dev/null && log "sintaxe do zabbix.conf.php ok"
log "reiniciando o server e o php-fpm"; systemctl restart zabbix-server php8.3-fpm
sleep 8; systemctl is-active zabbix-server php8.3-fpm
log "log do server (ClickHouse/HistoryProvider):"; grep -iE 'clickhouse|HistoryProvider|history provider' /var/log/zabbix/zabbix_server.log | tail -8 || true
