-- validar: varios comandos
-- Leitura antes de atualizar do 6.0 para o 8.0 (rode no banco zabbix, só leitura):
--   sudo -u postgres psql -d zabbix < ~/lab15/pre-checagem.sql
--   (pela entrada padrão: o usuário postgres não lê o ~ de quem chamou, e -f daria Permission denied)
\echo '== PostgreSQL (o 8.0 pede 15.0 ou mais novo)'
SHOW server_version;
\echo '== dbversion atual'
SELECT mandatory, optional FROM dbversion;
\echo '== Tamanho do banco (o disco precisa de pelo menos isso livre, para o dump e a conversão)'
SELECT pg_size_pretty(pg_database_size(current_database()));
\echo '== Nota do 7.4: hosts descobertos que vão receber protótipos de host na atualização'
SELECT h.hostid, ht.templateid
FROM hosts_templates ht JOIN hosts h ON ht.hostid = h.hostid
WHERE h.flags = 4
  AND EXISTS (SELECT NULL FROM items i, host_discovery hd WHERE i.hostid = ht.templateid AND hd.parent_itemid = i.itemid)
ORDER BY hostid;
\echo '== Nota do 8.0: tipo de mídia com o nome do novo "Push notification"'
SELECT mediatypeid, name FROM media_type WHERE name = 'Push notification';
\echo '== Nota do 8.0: macros removidas ainda em uso em ações'
SELECT a.name AS acao, count(*) AS operacoes
FROM opmessage o JOIN operations op ON op.operationid = o.operationid JOIN actions a ON a.actionid = op.actionid
WHERE o.message ~ '\{(HOSTNAME|IPADDRESS|TRIGGER\.COMMENT|TRIGGER\.KEY|STATUS|USER\.ALIAS|ACK\.)'
   OR o.subject ~ '\{(HOSTNAME|IPADDRESS|TRIGGER\.COMMENT|TRIGGER\.KEY|STATUS|USER\.ALIAS|ACK\.)'
GROUP BY a.name;
\echo '== Nota do 8.0: papéis com lista de métodos da API marcada e vazia (vão ganhar *)'
SELECT r.name FROM role r
WHERE EXISTS (SELECT 1 FROM role_rule rr WHERE rr.roleid = r.roleid AND rr.name = 'api.mode' AND rr.value_int = 1)
  AND NOT EXISTS (SELECT 1 FROM role_rule rr WHERE rr.roleid = r.roleid AND rr.name LIKE 'api.method.%');
\echo '== 6.2: itens internos zabbix[history*] e zabbix[trends*] em uso (removidos no 6.2)'
SELECT itemid, key_ FROM items WHERE key_ ~ '^zabbix\[(history|trends)';
\echo '== 6.2: tipos de mídia webhook com CurlHttpRequest (removido no 6.2)'
SELECT mediatypeid, name FROM media_type WHERE type = 4 AND script LIKE '%CurlHttpRequest%';
\echo '== 7.0: funções de gatilho com barra invertida no parâmetro (o 7.0 dobra as barras; limite de 255 caracteres)'
SELECT functionid, name, length(parameter) AS tamanho FROM functions WHERE position(chr(92) in parameter) > 0 ORDER BY tamanho DESC LIMIT 10;
\echo '== 6.2: grupos com hosts e templates ao mesmo tempo (o upgrade divide em grupo de hosts e grupo de templates)'
SELECT g.name,
       count(*) FILTER (WHERE h.status = 3) AS templates,
       count(*) FILTER (WHERE h.status IN (0, 1)) AS hosts
FROM hstgrp g JOIN hosts_groups hg ON hg.groupid = g.groupid JOIN hosts h ON h.hostid = hg.hostid
GROUP BY g.name
HAVING count(*) FILTER (WHERE h.status = 3) > 0 AND count(*) FILTER (WHERE h.status IN (0, 1)) > 0;
\echo '== 6.0 novo: chaves primárias nas tabelas de histórico e tendências'
SELECT conrelid::regclass AS tabela, conname FROM pg_constraint
WHERE contype = 'p' AND conrelid::regclass::text IN ('history', 'history_uint', 'history_str', 'history_log', 'history_text', 'trends', 'trends_uint')
ORDER BY 1;
