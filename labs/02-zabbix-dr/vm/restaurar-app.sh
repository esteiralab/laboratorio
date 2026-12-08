#!/usr/bin/env bash
# zabbix-app (recém-reconstruída): aplica a configuração do backup e sobe os serviços.
#   restaurar-app.sh /home/vagrant/restauracao
#
# Confere o sha256 e se os pacotes instalados têm a MESMA versão dos que gravaram o
# banco (pacotes.txt do backup). Versão diferente para tudo: o server poderia tentar
# atualizar o banco sozinho.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
pasta="${1:?uso: restaurar-app.sh <pasta com app/>}"
cd "$pasta/app"

sha256sum -c SHA256SUMS
log "configuração gerada em $(cat gerado-em.txt) na $(cat origem.txt)"

# Só pacotes instalados (com versão): o dpkg também lista conhecidos e não instalados
# (ex.: "zabbix-apache-conf " sem versão), que podem variar sem importar.
instalados() { awk 'NF == 2 && $1 != "zabbix-release"' | sort; }
atual="$(dpkg-query -W -f='${Package} ${Version}\n' 'zabbix*' | instalados)"
if ! diff <(instalados < pacotes.txt) <(echo "$atual") >/dev/null; then
  diff <(instalados < pacotes.txt) <(echo "$atual") | sed 's/^/  [pacotes] /' || true
  falhar "versões dos pacotes diferentes das do backup (veja acima)"
fi
log "versões dos pacotes iguais às do backup"

tar -xzpf config-app.tar.gz --same-owner -C /
nginx -t
systemctl restart php8.3-fpm nginx zabbix-agent2
systemctl start zabbix-server
log "configuração aplicada; zabbix-server iniciado"
