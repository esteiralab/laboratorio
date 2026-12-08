-- zabbix-db: uma amostra do lado do server (durante e depois da queda).
-- psql -X -At -F, -d zabbix -f amostra.sql
-- Saída: agora, último acesso do proxy, último valor do contador que chegou,
-- hora desse valor e quantos valores do contador há no banco.
select extract(epoch from now())::bigint,
       (select r.lastaccess from proxy p join proxy_rtdata r using (proxyid) where p.name = 'proxy-aws'),
       c.ultimo, c.hora, c.total
from (select max(value) as ultimo, max(clock) as hora, count(*) as total
        from history_uint
       where itemid = (select i.itemid from items i join hosts h using (hostid)
                        where h.host = 'proxy-aws' and i.key_ = 'dr.contador')) c;
