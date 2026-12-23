-- validar: varios comandos
-- Tendências (trends_uint e trends) dos itens l13-serie a partir da própria history/history_uint, uma
-- linha por item e por hora, como o Zabbix grava: número de valores, mínimo, média e máximo.
-- Uso (no zabbix-db, como postgres):  psql -X -v ini=<epoch> -v fim=<epoch> -f gerar-tendencias.sql zabbix
\timing on
insert into trends_uint (itemid, clock, num, value_min, value_avg, value_max)
select h.itemid, h.clock - h.clock % 3600, count(*), min(h.value), round(avg(h.value))::bigint, max(h.value)
  from history_uint h
 where h.itemid in (select i.itemid from items i join hosts o on o.hostid = i.hostid
                     where o.host like 'l13-serie-%' and i.key_ ~ '^l13\.(contador|estado)\[')
   and h.clock >= :ini and h.clock < :fim
 group by h.itemid, h.clock - h.clock % 3600;
insert into trends (itemid, clock, num, value_min, value_avg, value_max)
select h.itemid, h.clock - h.clock % 3600, count(*), min(h.value), avg(h.value), max(h.value)
  from history h
 where h.itemid in (select i.itemid from items i join hosts o on o.hostid = i.hostid
                     where o.host like 'l13-serie-%' and i.key_ like 'l13.medidor[%')
   and h.clock >= :ini and h.clock < :fim
 group by h.itemid, h.clock - h.clock % 3600;
