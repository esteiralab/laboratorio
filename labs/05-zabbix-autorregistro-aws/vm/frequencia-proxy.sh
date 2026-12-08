#!/usr/bin/env bash
# zabbix-app (sudo): troca a frequência com que o server conversa com o proxy passivo.
#   ProxyConfigFrequency  a cada quantos segundos o server manda a configuração ao proxy (padrão 10)
#   ProxyDataFrequency    a cada quantos segundos o server busca os dados no proxy (padrão 1)
#
# Uso:
#   sudo ./frequencia-proxy.sh trocar <ProxyConfigFrequency> <ProxyDataFrequency>
#   sudo ./frequencia-proxy.sh restaurar      # volta o arquivo da cópia e confere com diff
#   sudo ./frequencia-proxy.sh mostrar
#
# A primeira troca guarda o zabbix_server.conf em zabbix_server.conf.antes-frequencia. Cada troca
# reinicia o server e espera ele voltar.
set -euo pipefail
CONF=/etc/zabbix/zabbix_server.conf
COPIA="$CONF.antes-frequencia"

log() { echo "[esteiralab:frequencia-proxy $(date -Is)] $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }

reiniciar() {
  systemctl restart zabbix-server
  for _ in $(seq 1 60); do
    systemctl is-active --quiet zabbix-server && break
    sleep 1
  done
  systemctl is-active --quiet zabbix-server || falhar "zabbix-server não voltou"
  log "server no ar"
}

mostrar() {
  log "em uso: $(grep -E '^(ProxyConfigFrequency|ProxyDataFrequency)=' "$CONF" | tr '\n' ' ')(sem linha = padrão 10 e 1)"
}

case "${1:-}" in
  trocar)
    cfg="${2:?ProxyConfigFrequency}"; dados="${3:?ProxyDataFrequency}"
    [[ "$cfg" =~ ^[0-9]+$ && "$dados" =~ ^[0-9]+$ ]] || falhar "valores devem ser inteiros (segundos)"
    (( cfg >= 1 && cfg <= 604800 && dados >= 1 && dados <= 3600 )) || falhar "fora da faixa da documentação"
    [[ -f "$COPIA" ]] || cp -p "$CONF" "$COPIA"
    sed -i -E '/^# --- esteiralab frequencia ---$/,/^# --- fim esteiralab frequencia ---$/d' "$CONF"
    sed -i -E 's/^(ProxyConfigFrequency|ProxyDataFrequency)=/# &/' "$CONF"
    printf '%s\n' '# --- esteiralab frequencia ---' "ProxyConfigFrequency=$cfg" "ProxyDataFrequency=$dados" \
      '# --- fim esteiralab frequencia ---' >> "$CONF"
    mostrar
    reiniciar
    ;;
  restaurar)
    [[ -f "$COPIA" ]] || falhar "não há $COPIA: nada a restaurar"
    mv -f "$COPIA" "$CONF"
    reiniciar
    mostrar
    ;;
  mostrar) mostrar ;;
  *) falhar "uso: $0 trocar <config> <dados> | restaurar | mostrar" ;;
esac
