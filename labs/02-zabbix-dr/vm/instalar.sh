#!/usr/bin/env bash
# Instala os scripts de DR em /opt/esteiralab-dr (chamado pelo dr-preparar.ps1 depois
# de "vagrant provision <vm> --provision-with dr-arquivos").
set -euo pipefail
for c in /tmp/esteiralab-dr/comum.sh /tmp/esteiralab-dr/vm/comum.sh; do
  [[ -f "$c" ]] && { source "$c"; break; }
done
declare -F instalar_scripts_dr >/dev/null || { echo "Scripts não encontrados em /tmp/esteiralab-dr" >&2; exit 1; }
instalar_scripts_dr
