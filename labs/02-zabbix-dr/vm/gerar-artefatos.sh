#!/usr/bin/env bash
# Gera, em /var/backups/esteiralab, o que o bkp vai puxar:
#   banco: pg-globals.sql (papéis e senhas: o pg_dump não leva) e config-banco.tar.gz
#   app:   config-app.tar.gz (/etc/zabbix, nginx, scripts de alerta), pacotes.txt, hold.txt
# Troca a pasta de uma vez só (o bkp nunca lê pela metade). Roda como root, pelo timer.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
papel="${1:?uso: gerar-artefatos.sh banco|app}"

tmp="$(mktemp -d "${ARTEFATOS}.novo.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

existentes() { for p in "$@"; do [[ -e "/$p" ]] && echo "$p"; done; }

case "$papel" in
  banco)
    major="$(ls /etc/postgresql | sort -V | tail -1)"
    runuser -u postgres -- pg_dumpall --globals-only > "$tmp/pg-globals.sql"
    tar -czf "$tmp/config-banco.tar.gz" -C / \
      "etc/postgresql/$major/main/postgresql.conf" "etc/postgresql/$major/main/pg_hba.conf"
    ;;
  app)
    # O 8.0 pode guardar o zabbix.conf.php em /etc/zabbix/web (link) ou direto na pasta da UI.
    mapfile -t itens < <(existentes etc/zabbix etc/nginx/conf.d \
      usr/share/zabbix/ui/conf/zabbix.conf.php \
      usr/lib/zabbix/alertscripts usr/lib/zabbix/externalscripts)
    tar -czf "$tmp/config-app.tar.gz" -C / "${itens[@]}"
    dpkg-query -W -f='${Package} ${Version}\n' 'zabbix*' > "$tmp/pacotes.txt"
    apt-mark showhold > "$tmp/hold.txt"
    ;;
  *) falhar "papel deve ser banco ou app" ;;
esac

date -Is > "$tmp/gerado-em.txt"
hostname > "$tmp/origem.txt"
sha256_da_pasta "$tmp"
chgrp -R "$BKP_USUARIO" "$tmp"
chmod 0750 "$tmp"
find "$tmp" -type f -exec chmod 0640 {} +

rm -rf "${ARTEFATOS}.antigo"
[[ -d "$ARTEFATOS" ]] && mv "$ARTEFATOS" "${ARTEFATOS}.antigo"
mv "$tmp" "$ARTEFATOS"
trap - EXIT
rm -rf "${ARTEFATOS}.antigo"
log "artefatos de '$papel' gerados: $(ls "$ARTEFATOS" | tr '\n' ' ')"
