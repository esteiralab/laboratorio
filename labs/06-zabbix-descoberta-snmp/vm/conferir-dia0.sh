#!/usr/bin/env bash
# Conferências do Dia 0 no zabbix-app (só leitura): faixa livre, pacotes, server e os métodos da
# API que o papel de automação vai ganhar (ACCESS_RULES do frontend instalado).
set -u
echo "== ping 192.168.56.60 a .69 (ninguém deve responder)"
for i in $(seq 60 69); do ping -c1 -W1 192.168.56.$i >/dev/null 2>&1 && echo "RESPONDE .$i"; done
echo "(fim do ping)"
echo "== pacotes"
apt-cache policy snmp tcpdump | grep -E '^[a-z]|Installed|Candidate|Instalado|Candidato'
echo "== server"
systemctl is-active zabbix-server
zabbix_server -V | head -1
echo "== ACCESS_RULES (métodos aceitos por classe da API; herdados quando a classe não define)"
d=$(dirname "$(find /usr/share/zabbix -name CDRule.php | head -1)")
regras() { sed -n '/ACCESS_RULES = \[/,/];/p' "$1" | grep -o "'[a-zA-Z]*' *=>" | tr -d "'=> " | tr '\n' ' '; }
for c in CDRule CDCheck CDHost CDService CUserMacro CDiscoveryRule CHostInterface CTrigger CProblem CTask; do
  f="$d/$c.php"; r=$(regras "$f")
  if [ -z "$r" ]; then pai=$(grep -o 'extends [A-Za-z]*' "$f" | awk '{print $2}'); r="(de $pai) $(regras "$d/$pai.php")"; fi
  echo "$c: $r"
done
