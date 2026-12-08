#!/usr/bin/env bash
# zabbix-bkp: separa a cópia mais recente para uma restauração e deixa em
# /home/vagrant/restauracao (600, dono vagrant), de onde o dr-reconstruir.ps1 copia
# para a VM nova (scp -3, sem gravar nada no Windows).
#   bkp-preparar-restauracao.sh banco   -> dump mais novo + .sha256 + pasta banco/<ts>
#   bkp-preparar-restauracao.sh app     -> pasta app/<ts> mais nova
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
tipo="${1:?uso: bkp-preparar-restauracao.sh banco|app}"

saida=/home/vagrant/restauracao
rm -rf "$saida"
install -d -m 0700 -o vagrant -g vagrant "$saida"

ultima_pasta() { ls -1td "/srv/backup/$1"/*/ 2>/dev/null | head -1; }

case "$tipo" in
  banco)
    dump="$(ls -1t /srv/backup/db/zabbix-*.dump 2>/dev/null | head -1)"
    [[ -n "$dump" ]] || falhar "nenhum dump em /srv/backup/db"
    cp "$dump" "$dump.sha256" "$saida/"
    pasta="$(ultima_pasta banco)"; [[ -n "$pasta" ]] || falhar "nenhuma cópia em /srv/backup/banco"
    cp -r "$pasta" "$saida/banco"
    ;;
  app)
    pasta="$(ultima_pasta app)"; [[ -n "$pasta" ]] || falhar "nenhuma cópia em /srv/backup/app"
    cp -r "$pasta" "$saida/app"
    ;;
  *) falhar "tipo deve ser banco ou app" ;;
esac

chown -R vagrant:vagrant "$saida"
find "$saida" -type f -exec chmod 0600 {} +
find "$saida" -type d -exec chmod 0700 {} +
log "cópia separada em $saida:"
(cd "$saida" && find . -type f -printf '  %P (%s bytes, %TY-%Tm-%Td %TH:%TM)\n' | sort)
