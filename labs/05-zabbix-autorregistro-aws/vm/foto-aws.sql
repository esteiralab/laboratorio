-- validar: varios comandos
-- zabbix-db: estado dos hosts do artigo 5 (autorregistro pela AWS).
-- monitorado_por: 0 = server, 1 = proxy, 2 = grupo de proxies; tls 1 = sem criptografia, 2 = PSK.
select h.host,
       h.status,
       h.monitored_by,
       coalesce(p.name, '') as proxy,
       h.tls_connect,
       h.tls_accept,
       (select string_agg(g.name, ';' order by g.name)
          from hosts_groups hg join hstgrp g on g.groupid = hg.groupid where hg.hostid = h.hostid) as grupos,
       (select string_agg(t.tag || '=' || t.value, ';' order by t.tag)
          from host_tag t where t.hostid = h.hostid) as tags,
       (select string_agg(tp.host, ';' order by tp.host)
          from hosts_templates ht join hosts tp on tp.hostid = ht.templateid where ht.hostid = h.hostid) as templates,
       (select string_agg(i.ip || ':' || i.port, ';')
          from interface i where i.hostid = h.hostid) as interfaces,
       (select count(*) from items it where it.hostid = h.hostid) as itens
  from hosts h
  left join proxy p on p.proxyid = h.proxyid
 where h.flags = 0 and h.status in (0, 1)
   and (h.host like 'srv-aws-%' or h.host like 'falso-aws-%' or h.host = 'proxy-aws')
 order by h.host;

-- Pedidos de autorregistro guardados (um por nome e por caminho: server ou proxy).
select a.host, coalesce(p.name, '(server)') as caminho, a.listen_ip, a.host_metadata, a.tls_accepted
  from autoreg_host a left join proxy p on p.proxyid = a.proxyid
 where a.host like 'srv-aws-%' or a.host like 'falso-aws-%'
 order by a.host, caminho;
