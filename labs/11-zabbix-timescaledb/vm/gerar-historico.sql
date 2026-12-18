-- Histórico sintético do lab 11: um valor por minuto, em [ini, fim), para os itens l11.valor[NNN]
-- dos hosts l11-serie-*. Uso (no zabbix-db, como postgres):
--   psql -X -v ini=<epoch> -v fim=<epoch> -f gerar-historico.sql zabbix
-- Valor: 50 + 30*sen(hora do dia, com fase própria por item) + ruído de 0 a 5, inteiro sem sinal.
-- É dado gerado, não coletado: o artigo diz isso. A taxa de compressão depende da forma do dado.
\timing on
insert into history_uint (itemid, clock, value, ns)
select i.itemid,
       t.clock,
       (50 + 30 * sin(2 * pi() * ((t.clock % 86400) / 86400.0) + (i.itemid % 100) * 0.0628)
           + floor(random() * 6))::bigint,
       0
  from (select i.itemid from items i join hosts h on h.hostid = i.hostid
         where h.host like 'l11-serie-%' and i.key_ like 'l11.valor[%') i
 cross join generate_series(:ini::int, :fim::int - 60, 60) as t(clock);
