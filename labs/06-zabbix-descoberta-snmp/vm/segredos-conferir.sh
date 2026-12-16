#!/usr/bin/env bash
# Busca de segredos no zabbix-app, no fim do Dia 1: os três segredos do SNMP chegam pela entrada
# padrão (três linhas) e são procurados em /tmp e /var/tmp (pcap, snmp.conf temporário). Só conta.
set -uo pipefail
ler() { local l; IFS= read -r l || true; l=${l#$'\xef\xbb\xbf'}; printf '%s' "${l%$'\r'}"; }
s1=$(ler); s2=$(ler); s3=$(ler)
echo "[segredos] sobras do laboratório em /tmp: $(sudo find /tmp /var/tmp -maxdepth 1 -name 'esteiralab-*' 2>/dev/null | wc -l)"
n=0
for s in "$s1" "$s2" "$s3"; do
  [ -z "$s" ] && continue
  c=$(sudo grep -rlaF -- "$s" /tmp /var/tmp 2>/dev/null | wc -l); n=$((n + c))
done
unset s1 s2 s3 s
echo "[segredos] arquivos em /tmp e /var/tmp com algum segredo: $n"
