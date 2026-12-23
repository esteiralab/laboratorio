# Funções comuns aos scripts do lab 13 dentro das VMs. O ps/lab13-comum.ps1 coloca este arquivo na
# frente de cada script enviado (não precisa ficar na VM).
log() { echo "[lab13:${LAB13_ETAPA:-vm}] $(date +%H:%M:%S) $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }
# Aviso de estudo: script que cria credencial, volta senha ou apaga dado só roda em VM do laboratório
# (marcador /etc/esteiralab-lab). Para forçar numa VM descartável: LAB_IGNORAR_MARCADOR=sim.
exigir_marcador_lab() {
  [[ -f /etc/esteiralab-lab ]] && return 0
  if [[ "${LAB_IGNORAR_MARCADOR:-}" == "sim" ]]; then log "AVISO: sem o marcador /etc/esteiralab-lab; seguindo porque LAB_IGNORAR_MARCADOR=sim." >&2; return 0; fi
  log "PAROU: esta máquina não tem o marcador /etc/esteiralab-lab, então não é uma VM do laboratório de estudo." >&2
  exit 3
}
esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || falhar "apt continua travado após 10 min"; sleep 10
  done
}
