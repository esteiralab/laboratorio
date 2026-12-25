# Funções comuns aos scripts do lab 15 dentro das VMs. Use com "source".
# Cópia nova (não edita o labs/02-zabbix-dr/vm/comum.sh, de que os artigos 1 a 7 dependem).

APP_IP=192.168.56.31
DB_IP=192.168.56.32
PROXY_IP=192.168.56.33
REDE=192.168.56.0/24

log() { echo "[lab15:$(basename "${0:-sh}" .sh)] $(date +%H:%M:%S) $*"; }
falhar() { log "ERRO: $*" >&2; exit 1; }

# Aviso de estudo, camada 4: os scripts que criam credencial, voltam senha ou apagam dado só
# rodam em VM do laboratório, que tem o marcador /etc/esteiralab-lab (gravado pelo provisionador
# base). Para forçar de propósito numa VM descartável: sudo LAB_IGNORAR_MARCADOR=sim bash <script>.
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

# Lê uma linha da entrada padrão (a senha vem por ali, não por argumento nem por ambiente).
# Tira o \r de quem manda do Windows e o BOM UTF-8 (EF BB BF) que o PowerShell põe no começo do pipe quando
# $OutputEncoding é UTF-8: sem isto, a PSK do proxy ("invalid PSK in file") e a senha da primeira linha ficam com 3 bytes a mais.
ler_segredo() { local s; IFS= read -r s || true; s="${s%$'\r'}"; s="${s#$'\xEF\xBB\xBF'}"; [[ -n "$s" ]] || falhar "segredo vazio na entrada padrão"; printf '%s' "$s"; }

# Repositório oficial do Zabbix da linha pedida.
# O 6.0 ficou na estrutura antiga (.../zabbix/6.0/ubuntu/...). A partir do 7.2 os pacotes vão para
# .../stable/ e o pacote do repositório para .../release/ (nota de atualização do 7.2). Por isso o
# instalar_repo_zabbix do lab 02, que monta a URL com /release/, não serve para o 6.0.
instalar_repo_zabbix() {
  local linha="${1:?linha}" ver deb url
  ver="$(. /etc/os-release; echo "$VERSION_ID")"
  case "$linha" in
    6.0) deb="zabbix-release_latest_6.0+ubuntu${ver}_all.deb"
         url="https://repo.zabbix.com/zabbix/6.0/ubuntu/pool/main/z/zabbix-release/$deb" ;;
    *)   deb="zabbix-release_latest+ubuntu${ver}_all.deb"
         url="https://repo.zabbix.com/zabbix/${linha}/release/ubuntu/pool/main/z/zabbix-release/$deb" ;;
  esac
  curl -fsSL --retry 3 -o "/tmp/$deb" "$url" || falhar "não baixou $url"
  dpkg -i "/tmp/$deb"
  rm -f "/tmp/$deb"
  esperar_apt
  apt-get update -qq
}

# Versão exata de um pacote no repositório (ex.: 1:6.0.49-2+ubuntu24.04).
versao_pacote() {
  apt-cache madison "$1" | awk -v v="$2" '!achou && $3 ~ ("^([0-9]+:)?" v "-") {print $3; achou = 1}'
}

# Instala os pacotes na versão exata e trava com hold (como o artigo 1 recomenda).
instalar_exato() {
  local versao="$1"; shift
  local args=() p v
  for p in "$@"; do
    v="$(versao_pacote "$p" "$versao")"
    [[ -n "$v" ]] || falhar "$p $versao não está no repositório"
    args+=("$p=$v")
  done
  esperar_apt
  apt-get -y -qq install "${args[@]}" >/dev/null
  apt-mark hold "$@" >/dev/null
}

# Agente 2 com o UserParameter flexível do teste da N10 (o % entra no parâmetro da chave
# esteiralab.custom[%s]; no 8.0 o % passou a ser caractere proibido sem UnsafeUserParameters=1).
configurar_agente2() {
  local server="$1" hostname="$2" c=/etc/zabbix/zabbix_agent2.conf
  sed -i -E "s|^Server=.*|Server=${server}|; s|^ServerActive=.*|# ServerActive: só verificações passivas no lab 15|; s|^Hostname=.*|Hostname=${hostname}|" "$c"
  echo 'UserParameter=esteiralab.custom[*],date +"$1"' > /etc/zabbix/zabbix_agent2.d/esteiralab.conf
  systemctl enable zabbix-agent2 >/dev/null
  systemctl restart zabbix-agent2
}
