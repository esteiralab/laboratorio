-- RPO pelo contador: maior número (e a hora) no banco com hora até o desastre.
--   sudo -u postgres psql -X -P pager=off -qAt -d zabbix -v t=<epoch do desastre> -f /opt/esteiralab-dr/rpo.sql
-- Depois da volta, valores novos continuam chegando: só valem os anteriores ao desastre.
SELECT coalesce(max(h.value), 0) || ',' || coalesce(max(h.clock), 0)
  FROM history_uint h JOIN items i ON i.itemid = h.itemid
 WHERE i.key_ = 'dr.contador' AND h.clock <= :t;
