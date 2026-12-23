#!/usr/bin/env bash
# Estado do zabbix-db (só leitura). Roda como root. Não mostra senha.
set -u
P="sudo -u postgres psql -X -q -A -F ; zabbix"
echo "== hora: $(date -Is)"
echo "== marcador"; ls -la /etc/esteiralab-lab 2>&1
echo "== pacotes postgresql"; dpkg-query -W -f='${Package} ${Version}\n' 'postgresql-16' 'postgresql-client-16' 2>/dev/null
echo "== versão do servidor"; $P -t -c "select version();"
echo "== banco"; $P -t -c "select pg_size_pretty(pg_database_size('zabbix')), pg_database_size('zabbix');"
echo "== tabelas history* e trends* (linhas exatas e tamanho total)"
for t in history history_uint history_str history_log history_text trends trends_uint; do
  $P -t -c "select '$t', (select count(*) from $t), pg_total_relation_size('$t');"
done
echo "== linhas de outros labs/hosts (por prefixo do host)"
$P -t -c "select split_part(h.host,'-',1) as prefixo, count(distinct i.itemid) itens from items i join hosts h on h.hostid=i.hostid where h.status in (0,1) group by 1 order by 2 desc;"
echo "== hosts l11-/l12-/l13- sobrados"; $P -t -c "select host from hosts where host ~ '^l1[123]-' order by 1;"
echo "== linhas que NÃO são l13 em history e history_uint (decide a regra de 1% do disco)"
$P -t -c "with nl as (select 'history' t, count(*) n from history h where h.itemid not in (select i.itemid from items i join hosts o on o.hostid=i.hostid where o.host like 'l13-%') union all select 'history_uint', count(*) from history_uint h where h.itemid not in (select i.itemid from items i join hosts o on o.hostid=i.hostid where o.host like 'l13-%')), tot as (select (select count(*) from history)+(select count(*) from history_uint) total) select nl.t, nl.n, tot.total, round(100.0*(select sum(n) from nl)/greatest(tot.total,1),4) as pct_nao_l13_das_duas from nl, tot;"
echo "== disco"; df -h / /var/lib/postgresql 2>/dev/null; echo "== memória"; free -m
