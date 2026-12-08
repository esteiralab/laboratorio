#!/usr/bin/env bash
# Provisionamento mínimo de toda VM do laboratório: fuso, atualização e relógio.
# A instalação do Zabbix e do PostgreSQL NÃO fica aqui (no artigo 1 ela é manual).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

log() { echo "[esteiralab:base] $*"; }

# Na primeira subida o unattended-upgrades costuma segurar o apt por alguns minutos
# ("Could not get lock /var/lib/dpkg/lock-frontend"). Espera até 10 minutos.
esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || { log "apt continua travado após 10 min"; exit 1; }
    log "apt ocupado (provavelmente unattended-upgrades); esperando..."
    sleep 10
  done
}

# Aviso de estudo e marcador (camadas 3 e 4 do aviso "não é produção"):
# - /etc/motd aparece a cada login;
# - /etc/esteiralab-lab é o marcador que os scripts do laboratório que criam credencial,
#   voltam senha ou apagam dado exigem. Sem ele, eles param (ver scripts/lib/lab-env.sh).
cat > /etc/esteiralab-lab <<EOF
Esteira Lab: VM de laboratório de estudo, criada pelo Vagrant. Não é produção.
Criada em $(date -u +%Y-%m-%dT%H:%M:%SZ).
EOF
cat > /etc/motd <<'EOF'

  ####################################################################
  #  LABORATÓRIO DE ESTUDO: NÃO É PRODUÇÃO                           #
  #  Senhas padrão, rede interna, sem TLS, sem alta disponibilidade. #
  #  Não use esta máquina nem estes arquivos em ambiente real.       #
  ####################################################################

EOF

timedatectl set-timezone "${TZ_LAB:-America/Sao_Paulo}"
systemctl enable --now systemd-timesyncd >/dev/null 2>&1 || true

esperar_apt
apt-get update -qq
esperar_apt
apt-get -y -qq -o Dpkg::Options::=--force-confold upgrade
apt-get -y -qq install curl ca-certificates rsync jq >/dev/null

log "$(hostname): $(lsb_release -ds), kernel $(uname -r)"
log "fuso: $(timedatectl show -p Timezone --value); relógio sincronizado: $(timedatectl show -p NTPSynchronized --value)"
