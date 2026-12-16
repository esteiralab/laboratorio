#!/usr/bin/env bash
# Testa o SNMP de um equipamento a partir do zabbix-app, como o leitor deve fazer antes de culpar
# o Zabbix: snmpget/snmpwalk com a community (v2c) ou com o usuário e as senhas (v3).
#
# Os segredos chegam pela ENTRADA PADRÃO, três linhas: community, senha de autenticação e senha de
# criptografia (o snmp-teste.ps1 lê de saidas\lab06\segredos.env). Eles vão para um snmp.conf temporário
# (pasta 700, arquivo 600), lido pelo net-snmp via SNMPCONFPATH, e a pasta é apagada no fim.
# Nada de segredo na linha de comando, que aparece no "ps".
#
# Uso: snmp-teste.sh <v2c|v3|public> <ip> <get|walk> <oid> [oid...]
#   public: v2c com a community "public" de fábrica (deve ser recusada: tempo esgotado)
set -euo pipefail
modo=$1; ip=$2; op=$3; shift 3
usuario_v3=${SNMPV3_USUARIO:-zbx-monitor}

ler() { local l; IFS= read -r l || true; l=${l#$'\xef\xbb\xbf'}; printf '%s' "${l%$'\r'}"; }
community=$(ler); auth=$(ler); priv=$(ler)

dir=$(mktemp -d /tmp/esteiralab-snmp.XXXXXX)
chmod 700 "$dir"
trap 'rm -rf "$dir"' EXIT
umask 077
case "$modo" in
  v2c)    printf 'defVersion 2c\ndefCommunity %s\n' "$community" > "$dir/snmp.conf" ;;
  public) printf 'defVersion 2c\ndefCommunity public\n' > "$dir/snmp.conf" ;;
  v3)     printf 'defVersion 3\ndefSecurityName %s\ndefSecurityLevel authPriv\ndefAuthType SHA\ndefPrivType AES\ndefAuthPassphrase %s\ndefPrivPassphrase %s\n' \
            "$usuario_v3" "$auth" "$priv" > "$dir/snmp.conf" ;;
  *) echo "modo inválido: $modo" >&2; exit 2 ;;
esac
unset community auth priv

export SNMPCONFPATH="$dir" MIBS=
cmd=snmpget; [ "$op" = walk ] && cmd=snmpwalk
inicio=$(date +%s.%N)
set +e
"$cmd" -On -t 2 -r 1 "$ip" "$@"
codigo=$?
set -e
fim=$(date +%s.%N)
echo "[snmp-teste] $modo $ip $op: código $codigo em $(awk -v a="$inicio" -v b="$fim" 'BEGIN{printf "%.3f", b-a}') s"
exit $codigo
