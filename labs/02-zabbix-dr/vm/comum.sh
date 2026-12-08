# Funções comuns aos scripts de DR dentro das VMs. Use com "source".
# Fica em /opt/esteiralab-dr/comum.sh depois de instalado.

DR_DIR=/opt/esteiralab-dr
ARTEFATOS=/var/backups/esteiralab     # nas VMs de origem (banco e app)
BKP_USUARIO=esteiralab-bkp            # usuário do pull (nas origens e no bkp)

log() { echo "[esteiralab:$(basename "${0:-sh}" .sh)] $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }

# Aviso de estudo, camada 4: os scripts que criam credencial, voltam senha ou apagam dado
# só rodam em VM do laboratório, que tem o marcador /etc/esteiralab-lab (gravado pelo
# provisionador base). Para forçar de propósito numa VM descartável: LAB_IGNORAR_MARCADOR=sim
# (com sudo: sudo LAB_IGNORAR_MARCADOR=sim <script>).
exigir_marcador_lab() {
  [[ -f /etc/esteiralab-lab ]] && return 0
  if [[ "${LAB_IGNORAR_MARCADOR:-}" == "sim" ]]; then
    log "AVISO: sem o marcador /etc/esteiralab-lab; seguindo porque LAB_IGNORAR_MARCADOR=sim." >&2
    return 0
  fi
  log "PAROU: esta máquina não tem o marcador /etc/esteiralab-lab, então não é uma VM do laboratório de estudo." >&2
  log "Este script cria credencial, volta senha ou apaga dado. Para rodar numa VM descartável, use LAB_IGNORAR_MARCADOR=sim." >&2
  exit 3
}

esperar_apt() {
  local fim=$((SECONDS + 600))
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock >/dev/null 2>&1; do
    (( SECONDS < fim )) || falhar "apt continua travado após 10 min"
    sleep 10
  done
}

# Copia os scripts que o provisionador "file" deixou em /tmp/esteiralab-dr para /opt.
# O Vagrant pode criar /tmp/esteiralab-dr/<arquivos> ou /tmp/esteiralab-dr/vm/<arquivos>.
instalar_scripts_dr() {
  local origem=""
  for d in /tmp/esteiralab-dr /tmp/esteiralab-dr/vm; do
    [[ -f "$d/comum.sh" ]] && origem="$d"
  done
  [[ -n "$origem" ]] || falhar "scripts de DR não encontrados em /tmp/esteiralab-dr"
  install -d -m 0755 "$DR_DIR"
  cp -r "$origem"/. "$DR_DIR"/
  find "$DR_DIR" -name '*.sh' -exec chmod 0755 {} +
  rm -rf /tmp/esteiralab-dr
  log "scripts de DR em $DR_DIR"
}

# Repositório oficial do Zabbix (mesma linha do artigo 1).
instalar_repo_zabbix() {
  : "${ZABBIX_LINHA:?}"
  local ver deb
  ver="$(. /etc/os-release; echo "$VERSION_ID")"
  deb="zabbix-release_latest_${ZABBIX_LINHA}+ubuntu${ver}_all.deb"
  if ! dpkg -s zabbix-release >/dev/null 2>&1; then
    curl -fsSL --retry 3 -o "/tmp/$deb" \
      "https://repo.zabbix.com/zabbix/${ZABBIX_LINHA}/release/ubuntu/pool/main/z/zabbix-release/$deb"
    dpkg -i "/tmp/$deb"
    rm -f "/tmp/$deb"
  fi
  esperar_apt
  apt-get update -qq
}

# Versão exata de um pacote do Zabbix no repositório (ex.: 1:8.0.0-1+ubuntu24.04).
versao_pacote_zabbix() {
  : "${ZABBIX_VERSAO:?}"
  apt-cache madison "$1" | awk -v v="$ZABBIX_VERSAO" '!achou && $3 ~ ("^([0-9]+:)?" v "-") {print $3; achou = 1}'
}

# rrsync (rsync restrito a uma pasta, só leitura). No Ubuntu 24.04 vem no pacote rsync.
caminho_rrsync() {
  for c in /usr/bin/rrsync /usr/share/doc/rsync/scripts/rrsync; do
    [[ -x "$c" ]] && { echo "$c"; return; }
  done
  falhar "rrsync não encontrado (pacote rsync)"
}

sha256_da_pasta() {
  (cd "$1" && find . -type f ! -name SHA256SUMS -printf '%P\0' | sort -z | xargs -0 -r sha256sum > SHA256SUMS)
}
