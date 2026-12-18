#!/usr/bin/env bash
# TimescaleDB no zabbix-db, com a versão fixada (lab 11). Roda como root.
#   timescaledb-instalar.sh simular    repositório + apt-get update + simulação; não instala nada
#   timescaledb-instalar.sh instalar   simula de novo, instala, apt-mark hold e lista as bibliotecas
# Recusa seguir se a simulação quiser mexer no postgresql-16 ou se a versão fixada não existir.
# Nada de apt upgrade. Não reinicia o PostgreSQL nem carrega a extensão (isso é a migração).
set -eu   # sem pipefail: o "| head" das listagens daria SIGPIPE (141) e derrubaria o script
MODO=${1:?simular ou instalar}
PACOTE=${TIMESCALEDB_PACOTE:-2.29.3~ubuntu24.04-1615}
TOOLS=${TIMESCALEDB_TOOLS:-0.19.1~ubuntu24.04}
PKGS=("timescaledb-2-postgresql-16=$PACOTE" "timescaledb-2-loader-postgresql-16=$PACOTE" "timescaledb-tools=$TOOLS")
export DEBIAN_FRONTEND=noninteractive

echo "== $(date -Is) repositório da Timescale (instrução oficial, seção Ubuntu)"
if [ ! -f /etc/apt/sources.list.d/timescaledb.list ]; then
  echo "deb https://packagecloud.io/timescale/timescaledb/ubuntu/ $(lsb_release -c -s) main" > /etc/apt/sources.list.d/timescaledb.list
fi
if [ ! -f /etc/apt/trusted.gpg.d/timescaledb.gpg ]; then
  wget --quiet -O - https://packagecloud.io/timescale/timescaledb/gpgkey | gpg --dearmor -o /etc/apt/trusted.gpg.d/timescaledb.gpg
fi
cat /etc/apt/sources.list.d/timescaledb.list
gpg --show-keys /etc/apt/trusted.gpg.d/timescaledb.gpg 2>/dev/null | head -3

echo "== $(date -Is) apt-get update"
apt-get update -q 2>&1 | tail -3

echo "== versões disponíveis"
apt-cache madison timescaledb-2-postgresql-16 | grep -E " 2.(29|32)." || true
apt-cache madison timescaledb-2-postgresql-16 | grep -q " $PACOTE " || { echo "ERRO: $PACOTE não está no repositório"; exit 2; }
apt-cache policy postgresql-16 | head -3

echo "== $(date -Is) simulação: apt-get install -s --no-install-recommends ${PKGS[*]}"
SIM=$(apt-get install -s --no-install-recommends "${PKGS[@]}" 2>&1)
echo "$SIM" | grep -E "^(Inst|Conf|Remv)|newly installed|upgraded|^E:" || true
if echo "$SIM" | grep -qE "^(Inst|Remv) postgresql-(16|client-16|common)"; then
  echo "ERRO: a simulação mexe no PostgreSQL; pare e confira antes de instalar"; exit 3
fi
echo "$SIM" | grep -q "^E:" && { echo "ERRO na simulação"; exit 4; }
[ "$MODO" = simular ] && { echo "== simulação ok"; exit 0; }

echo "== $(date -Is) instalação"
T0=$(date +%s)
apt-get install -y -q --no-install-recommends "${PKGS[@]}" 2>&1 | grep -E "^(Setting up|Unpacking)|newly installed" || true
echo "instalação em $(( $(date +%s) - T0 )) s"
apt-mark hold timescaledb-2-postgresql-16 timescaledb-2-loader-postgresql-16 timescaledb-tools
echo "== pacotes"; dpkg-query -W -f='${Package} ${Version} ${Status}\n' 'timescaledb*'
echo "== em hold"; apt-mark showhold
echo "== bibliotecas que o pacote traz (B3)"; dpkg -L timescaledb-2-postgresql-16 | grep -E "\.so$" | sort
echo "== scripts de extensão (versões que o pacote sabe atualizar)"; dpkg -L timescaledb-2-postgresql-16 | grep -E "timescaledb--.*\.sql$" | wc -l
dpkg -L timescaledb-2-postgresql-16 | grep -E "timescaledb--[0-9.]+--2\.29\.3\.sql$" | sed 's#.*/##' | sort -V | tail -3
echo "== PostgreSQL continua"; dpkg-query -W -f='${Package} ${Version}\n' postgresql-16
