#!/usr/bin/env bash
# zabbix-app (sudo): derruba ou religa o caminho do server até o proxy, no ufw.
# Imita a internet de casa caindo: o server deixa de alcançar a 10051 da EC2,
# e o proxy continua coletando e guardando no buffer.
#   link.sh cair   <IP da EC2>
#   link.sh voltar <IP da EC2>
#   link.sh estado <IP da EC2>
set -euo pipefail
acao="${1:?cair|voltar|estado}"
ip="${2:?IP da EC2}"
[[ "$ip" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "IP inválido: $ip" >&2; exit 1; }

case "$acao" in
  cair)
    ufw insert 1 deny out to "$ip" port 10051 proto tcp >/dev/null
    # O ufw aceita antes as conexões já estabelecidas: derruba as que existirem.
    if command -v conntrack >/dev/null; then conntrack -D -d "$ip" >/dev/null 2>&1 || true; fi
    echo "link caiu: $(date -Is)"
    ;;
  voltar)
    ufw delete deny out to "$ip" port 10051 proto tcp >/dev/null
    echo "link voltou: $(date -Is)"
    ;;
  estado)
    ufw status | grep -E "$ip.*10051" || echo "sem bloqueio para $ip:10051"
    ;;
  *) echo "ação desconhecida: $acao" >&2; exit 1 ;;
esac
