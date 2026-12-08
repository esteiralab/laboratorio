-- Foto do banco do Zabbix, antes e depois do DR. Uma linha de JSON.
--   sudo -u postgres psql -qAt -d zabbix -f /opt/esteiralab-dr/foto.sql
-- Tabelas e colunas do schema do Zabbix (iguais desde a 5.x; conferir no 8.0 na
-- primeira execução). Templates têm status 3; hosts monitorados, 0 ou 1.
SELECT json_build_object(
  'gerado_em',                 to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SSOF'),
  'banco_bytes',               pg_database_size(current_database()),
  'hosts',                     (SELECT count(*) FROM hosts WHERE status IN (0, 1) AND flags IN (0, 4)),
  'hosts_md5',                 (SELECT md5(coalesce(string_agg(host, ',' ORDER BY host), ''))
                                  FROM hosts WHERE status IN (0, 1) AND flags IN (0, 4)),
  'templates',                 (SELECT count(*) FROM hosts WHERE status = 3),
  'itens',                     (SELECT count(*) FROM items i JOIN hosts h ON h.hostid = i.hostid
                                  WHERE h.status IN (0, 1)),
  'triggers',                  (SELECT count(*) FROM triggers),
  'usuarios',                  (SELECT count(*) FROM users),
  'usuarios_md5',              (SELECT md5(coalesce(string_agg(username, ',' ORDER BY username), '')) FROM users),
  'tipos_midia',               (SELECT count(*) FROM media_type),
  'linhas_history',            (SELECT count(*) FROM history),
  'linhas_history_uint',       (SELECT count(*) FROM history_uint),
  'ultimo_clock_history',      (SELECT max(clock) FROM history),
  'ultimo_clock_history_uint', (SELECT max(clock) FROM history_uint),
  'contador_ultimo',           (SELECT h.value FROM history_uint h JOIN items i ON i.itemid = h.itemid
                                  WHERE i.key_ = 'dr.contador' ORDER BY h.clock DESC, h.ns DESC LIMIT 1),
  'contador_clock',            (SELECT h.clock FROM history_uint h JOIN items i ON i.itemid = h.itemid
                                  WHERE i.key_ = 'dr.contador' ORDER BY h.clock DESC, h.ns DESC LIMIT 1)
);
