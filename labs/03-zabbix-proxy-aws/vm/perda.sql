-- zabbix-db: valores do contador no banco do server dentro de uma janela de tempo.
-- psql -X -d zabbix -v ini=<epoch> -v fim=<epoch> -f perda.sql
-- Compare com os envios aceitos pelo proxy na mesma janela
-- (/var/lib/esteiralab/contador.csv na EC2, coluna aceito = 1).
select count(*)          as valores_no_banco,
       min(value)        as primeiro,
       max(value)        as ultimo,
       max(value) - min(value) + 1 - count(*) as buracos
  from history_uint
 where itemid = (select i.itemid from items i join hosts h using (hostid)
                  where h.host = 'proxy-aws' and i.key_ = 'dr.contador')
   and clock between :ini and :fim;
