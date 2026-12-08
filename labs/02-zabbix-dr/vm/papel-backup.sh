#!/usr/bin/env bash
# zabbix-db: cria (ou troca a senha de) o papel só de leitura zbx_bckp, libera o
# acesso da zabbix-bkp no pg_hba e no firewall e deixa a senha em
# /home/vagrant/.zbx_bckp.senha (600) para o dr-preparar.ps1 levar até o bkp.
# A senha é a de laboratório (LAB_SENHA, do lab.env.example), entregue pelo dr-preparar.ps1.
#
# pg_read_all_data (PostgreSQL 14 ou mais novo) dá leitura de todas as tabelas, sem
# escrita. A ideia vem dos papéis de privilégio mínimo da documentação do Zabbix.
set -euo pipefail
source /opt/esteiralab-dr/comum.sh
exigir_marcador_lab
: "${BKP_IP:?}" "${LAB_SENHA:?defina LAB_SENHA (o dr-preparar.ps1 entrega a do lab.env)}"

major="$(ls /etc/postgresql | sort -V | tail -1)"
conf="/etc/postgresql/$major/main"
senha="$LAB_SENHA"

# A senha vai pela entrada padrão do psql, nunca pela linha de comando.
{
  printf '\\set senha %s\n' "$senha"
  cat <<'SQL'
SELECT format('CREATE ROLE zbx_bckp LOGIN PASSWORD %L', :'senha')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zbx_bckp') \gexec
SELECT format('ALTER ROLE zbx_bckp LOGIN PASSWORD %L', :'senha') \gexec
GRANT pg_read_all_data TO zbx_bckp;
SQL
} | runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 >/dev/null

linha="host    zabbix    zbx_bckp    ${BKP_IP}/32    scram-sha-256"
grep -qF "$linha" "$conf/pg_hba.conf" || printf '\n# esteiralab: backup (pull) da zabbix-bkp\n%s\n' "$linha" >> "$conf/pg_hba.conf"
systemctl reload postgresql
ufw allow from "$BKP_IP" to any port 5432 proto tcp >/dev/null

umask 077
printf '%s\n' "$senha" > /home/vagrant/.zbx_bckp.senha
chown vagrant:vagrant /home/vagrant/.zbx_bckp.senha
log "papel zbx_bckp pronto; pg_hba e ufw liberados para $BKP_IP; senha em /home/vagrant/.zbx_bckp.senha"
