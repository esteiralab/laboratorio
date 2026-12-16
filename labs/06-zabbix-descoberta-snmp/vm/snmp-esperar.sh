#!/usr/bin/env bash
# Marca o T0 da medição: a primeira resposta SNMP de um equipamento, vista do zabbix-app.
# Segredos pela entrada padrão (três linhas, como no snmp-teste.sh), num snmp.conf temporário.
# Uso: snmp-esperar.sh <v2c|v3> <ip> <limite_seg>
# Saída: "t0;<unix com fração>" ou "t0;;tempo esgotado"
set -uo pipefail
modo=$1; ip=$2; limite=$3
ler() { local l; IFS= read -r l || true; l=${l#$'\xef\xbb\xbf'}; printf '%s' "${l%$'\r'}"; }
community=$(ler); auth=$(ler); priv=$(ler)
dir=$(mktemp -d /tmp/esteiralab-snmp.XXXXXX); chmod 700 "$dir"; trap 'rm -rf "$dir"' EXIT; umask 077
if [ "$modo" = v3 ]; then
  printf 'defVersion 3\ndefSecurityName %s\ndefSecurityLevel authPriv\ndefAuthType SHA\ndefPrivType AES\ndefAuthPassphrase %s\ndefPrivPassphrase %s\n' \
    "${SNMPV3_USUARIO:-zbx-monitor}" "$auth" "$priv" > "$dir/snmp.conf"
else
  printf 'defVersion 2c\ndefCommunity %s\n' "$community" > "$dir/snmp.conf"
fi
unset community auth priv
export SNMPCONFPATH="$dir" MIBS=
fim=$(( $(date +%s) + limite ))
while [ "$(date +%s)" -lt "$fim" ]; do
  if snmpget -On -t 1 -r 0 "$ip" 1.3.6.1.2.1.1.5.0 >/dev/null 2>&1; then echo "t0;$(date +%s.%N)"; exit 0; fi
  sleep 1
done
echo "t0;;tempo esgotado"
