#!/usr/bin/env bash
# ch-historico: instala o ClickHouse (repositório oficial, canal e versão fixos) e cria banco e usuário
# do Zabbix. Modos: simular | instalar.   Roda como root; ps/ch-instalar.ps1 envia este arquivo.
#   $1 = modo; $2 = canal (lts); $3 = versão completa (série.build, de versoes.env). Variável: LAB_SENHA (usuário zabbix do ClickHouse).
# Cria credencial: só roda em VM do laboratório (marcador). Pode rodar de novo.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
LAB13_ETAPA=ch-instalar
MODO="${1:?modo: simular ou instalar}"; CANAL="${2:?canal (lts)}"; VERSAO="${3:?versão completa}"; FORA="${4:-}"   # FORA=fora-da-faixa: B6, sobe o stable (26.11) por cima, sem a trava da faixa
exigir_marcador_lab
PACOTES=(clickhouse-server clickhouse-client clickhouse-common-static)

# 1. Repositório oficial do ClickHouse e a chave (a documentação deles manda esta chave e este endereço).
if [[ ! -f /etc/apt/sources.list.d/clickhouse.list ]]; then
  esperar_apt; apt-get update -qq; esperar_apt
  apt-get install -y -qq apt-transport-https ca-certificates curl gnupg >/dev/null
  curl -fsSL --retry 3 'https://packages.clickhouse.com/rpm/lts/repodata/repomd.xml.key' | gpg --dearmor -o /usr/share/keyrings/clickhouse-keyring.gpg
  echo "deb [signed-by=/usr/share/keyrings/clickhouse-keyring.gpg] https://packages.clickhouse.com/deb $CANAL main" > /etc/apt/sources.list.d/clickhouse.list
fi
if [[ "$FORA" == "fora-da-faixa" ]]; then   # B6: troca o canal do repositório e solta o hold (a trava da faixa abaixo não vale)
  sed -i -E "s# (lts|stable) main# $CANAL main#" /etc/apt/sources.list.d/clickhouse.list; apt-mark unhold "${PACOTES[@]}" >/dev/null
  log "AVISO: instalando $VERSAO do canal $CANAL, FORA da faixa 26.3 a 26.9 do Zabbix 8.0 (B6)"
fi
grep -q " $CANAL main" /etc/apt/sources.list.d/clickhouse.list || falhar "o repositório está num canal diferente de $CANAL: $(cat /etc/apt/sources.list.d/clickhouse.list)"
esperar_apt; apt-get update -qq

# 2. A versão tem de existir e estar na faixa que o Zabbix 8.0 suporta (26.3 a 26.9).
exata="$(apt-cache madison clickhouse-server | awk -v v="$VERSAO" '$3 == v && !f {print $3; f=1}')"   # sem "exit": awk fecharia o pipe e o pipefail daria 141
[[ -n "$exata" ]] || falhar "clickhouse-server $VERSAO não está no canal $CANAL. Versões 26.*: $(apt-cache madison clickhouse-server | awk '{print $3}' | grep '^26\.' | head -8 | tr '\n' ' ')"
[[ "$FORA" == "fora-da-faixa" || "$VERSAO" =~ ^26\.([3-9])\. ]] || falhar "versão $VERSAO fora da faixa 26.3 a 26.9 do Zabbix 8.0"
args=(); for p in "${PACOTES[@]}"; do args+=("$p=$VERSAO"); done

# 3. Simulação: só os três pacotes do ClickHouse podem ser instalados (nada mais muda).
sim="$(apt-get install -s "${args[@]}")"
echo "$sim" | grep -E '^(Inst|Remv)' | sed -n '1,20p' || true   # sem "head": ele fecha o pipe e o pipefail derruba o script (código 141)
novos="$(echo "$sim" | grep -c '^Inst' || true)"; remov="$(echo "$sim" | grep -c '^Remv' || true)"
echo "$sim" | grep -E 'Need to get|After this operation' || true
log "simulação: $novos pacotes a instalar, $remov a remover"
(( remov == 0 )) || falhar "a simulação remove pacotes"
(( novos == 3 )) || falhar "a simulação instalaria $novos pacotes (esperado: 3, só os do ClickHouse)"
[[ "$MODO" == "simular" ]] && { log "modo simular: nada instalado"; exit 0; }

# 4. Instalação e hold da versão.
if ! dpkg -s clickhouse-server 2>/dev/null | grep -q "^Version: $VERSAO$"; then
  t0=$SECONDS; apt-get install -y -qq "${args[@]}" >/dev/null; log "instalado em $((SECONDS - t0)) s"
fi
apt-mark hold "${PACOTES[@]}" >/dev/null
# 5. Escuta na rede host-only (o pacote escuta só em localhost). O usuário default NÃO foi conferido (se aceita conexão pela rede); o ufw abaixo limita a porta 8123.
mkdir -p /etc/clickhouse-server/config.d
cat > /etc/clickhouse-server/config.d/lab-listen.xml <<'XML'
<clickhouse>
    <listen_host>0.0.0.0</listen_host>
</clickhouse>
XML
systemctl enable --now clickhouse-server >/dev/null 2>&1
systemctl restart clickhouse-server
for _ in $(seq 1 30); do curl -fsS http://127.0.0.1:8123/ping >/dev/null 2>&1 && break; sleep 2; done
curl -fsS http://127.0.0.1:8123/ping >/dev/null || falhar "o ClickHouse não respondeu em 60 s: $(journalctl -u clickhouse-server -n 5 --no-pager 2>&1 | tail -5)"
# 6. Firewall: SSH para todos (antes do enable), 8123 só do zabbix-app e do Windows.
if command -v ufw >/dev/null; then
  ufw allow 22/tcp >/dev/null
  ufw allow from 192.168.56.21 to any port 8123 proto tcp >/dev/null
  ufw allow from 192.168.56.1 to any port 8123 proto tcp >/dev/null
  ufw --force enable >/dev/null
fi
# 7. Banco e usuário do Zabbix (a senha vem de LAB_SENHA, nunca é impressa).
: "${LAB_SENHA:?falta LAB_SENHA}"
clickhouse-client -q "CREATE DATABASE IF NOT EXISTS zabbix"
clickhouse-client -q "CREATE USER IF NOT EXISTS zabbix IDENTIFIED WITH sha256_password BY '${LAB_SENHA//\'/\\\'}'"
clickhouse-client -q "ALTER USER zabbix IDENTIFIED WITH sha256_password BY '${LAB_SENHA//\'/\\\'}'"
clickhouse-client -q "GRANT CREATE, ALTER, DROP, INSERT, SELECT, UPDATE, OPTIMIZE ON zabbix.* TO zabbix"
log "versão: $(clickhouse-client -q 'select version()')"
log "escuta: $(ss -ltn | grep -E ':8123\b' | awk '{print $4}' | tr '\n' ' ')"
log "ping local: $(curl -fsS http://127.0.0.1:8123/ping)"
free -m | sed -n 2p; df -h / | tail -1
