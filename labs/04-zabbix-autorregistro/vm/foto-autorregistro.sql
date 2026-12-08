-- zabbix-db: estado dos hosts do autorregistro (testes de borda do artigo 4).
-- status 0 = monitorado, 1 = desabilitado; tls 1 = sem criptografia, 2 = PSK;
-- nao_suportados = itens em estado "não suportado" (no 8.0 o estado fica em item_rtdata).
select h.host,
       h.status,
       h.tls_connect,
       h.tls_accept,
       (select string_agg(g.name, ';' order by g.name)
          from hosts_groups hg join hstgrp g on g.groupid = hg.groupid where hg.hostid = h.hostid) as grupos,
       (select string_agg(t.host, ';' order by t.host)
          from hosts_templates ht join hosts t on t.hostid = ht.templateid where ht.hostid = h.hostid) as templates,
       (select string_agg(i.ip || ':' || i.port, ';')
          from interface i where i.hostid = h.hostid) as interfaces,
       (select count(*) from items it join item_rtdata r on r.itemid = it.itemid
         where it.hostid = h.hostid and r.state = 1) as nao_suportados,
       (select count(*) from items it where it.hostid = h.hostid) as itens
  from hosts h
 where h.flags = 0 and h.status in (0, 1)
   and (h.host like 'srv-%' or h.hostid in (select hg.hostid from hosts_groups hg join hstgrp g on g.groupid = hg.groupid
                                           where g.name = 'Quarentena/Autorregistro'))
 order by h.host;
