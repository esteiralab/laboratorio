#!/usr/bin/env bash
# Corte de rede do proxy (Dia 1, modo "rede"): bloqueia só a saída do proxy para o server na 10051.
# O proxy continua vivo e coletando; o SSH (22) e o resto da rede não mudam.
#   sudo bash rede.sh cair|voltar|estado [IP do server, padrão 192.168.56.21]
# A regra entra no topo da cadeia OUTPUT e vale para todo pacote, também os de uma conexão já aberta
# (não há regra de ESTABLISHED antes dela). Com "cair-ct", o corte também apaga as conexões abertas da
# tabela do conntrack (R6 da revisão), se a primeira forma não bastar.
set -euo pipefail
ACAO="${1:?cair, cair-ct, voltar ou estado}"
SERVER="${2:-192.168.56.21}"
REGRA=(OUTPUT -p tcp -d "$SERVER" --dport 10051 -m comment --comment l12-corte -j DROP)

log() { echo "[lab12:rede] $(date +%H:%M:%S.%N | cut -c1-12) $*"; }
command -v iptables >/dev/null || { DEBIAN_FRONTEND=noninteractive apt-get -y -qq install iptables >/dev/null; }

conexoes() { ss -tn "dst $SERVER" | awk 'NR > 1 && $5 ~ /:10051$/' | wc -l; }

case "$ACAO" in
  cair|cair-ct)
    log "conexões abertas para $SERVER:10051 antes: $(conexoes)"
    iptables -C "${REGRA[@]}" 2>/dev/null || iptables -I "${REGRA[@]:0:1}" 1 "${REGRA[@]:1}"
    log "regra no ar: $(iptables -S OUTPUT | grep l12-corte)"
    if [[ "$ACAO" == cair-ct ]]; then
      command -v conntrack >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get -y -qq install conntrack >/dev/null
      conntrack -D -p tcp --orig-dst "$SERVER" --orig-port-dst 10051 2>&1 | tail -1 || true
    fi
    ;;
  voltar)
    while iptables -C "${REGRA[@]}" 2>/dev/null; do iptables -D "${REGRA[@]}"; done
    log "regra retirada; conexões para $SERVER:10051: $(conexoes)"
    ;;
  estado)
    log "regras l12: $(iptables -S OUTPUT | grep -c l12-corte || true); conexões para $SERVER:10051: $(conexoes)"
    iptables -L OUTPUT -v -n | grep -E 'Chain|l12-corte' || true
    ;;
  *) echo "ação desconhecida: $ACAO" >&2; exit 1 ;;
esac
