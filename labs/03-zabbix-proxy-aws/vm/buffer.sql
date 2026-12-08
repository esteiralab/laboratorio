-- zabbix-db: curva do buffer do proxy durante a queda.
-- psql -X -d zabbix -v ini=<epoch> -v fim=<epoch> -f buffer.sql
-- Os itens vêm do template "Zabbix proxy health": o próprio proxy coleta a cada minuto
-- e entrega depois, com a hora original, então a curva aparece inteira depois da volta.
select to_timestamp(h.clock) as hora, i.key_, h.value
  from history_uint h join items i using (itemid) join hosts ho using (hostid)
 where ho.host = 'proxy-aws'
   and i.key_ in ('zabbix[proxy_history]', 'zabbix[proxy_buffer,state,current]')
   and h.clock between :ini - 120 and :fim + 600
 order by i.key_, h.clock;
