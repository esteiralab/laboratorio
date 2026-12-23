-- validar: varios comandos
-- Histórico sintético do lab 13: um valor por minuto, em [ini, fim), para os itens dos hosts l13-serie-*.
-- Uso (no zabbix-db, como postgres):  psql -X -v ini=<epoch> -v fim=<epoch> -v t0=<epoch> -f gerar-historico.sql zabbix
--   ini..fim: o trecho a gerar; t0: o começo do período inteiro (os valores dependem de t0 e do instante,
--   então gerar em dois trechos dá o mesmo resultado de gerar de uma vez).
-- Três formas de dado (é dado GERADO, não coletado: o artigo diz isso; a taxa de compressão depende da forma):
--   contador (history_uint, 80 itens por host): soma que só cresce, com saltos aleatórios (bytes de rede);
--   medidor  (history, 80 itens por host):      soma de duas ondas mais ruído, 3 casas (CPU, carga);
--   estado   (history_uint, 40 itens por host): 0 ou 1, troca a cada várias horas.
\timing on
select setseed(0.13);

-- contador: início por item + passo por minuto + 0 a metade do passo de ruído (nunca decresce)
insert into history_uint (itemid, clock, value, ns)
select i.itemid, t.clock,
       (1000000 + (i.itemid % 97) * 10000
        + ((t.clock - :t0) / 60) * (100 + (i.itemid % 50) * 20)
        + floor(random() * (50 + (i.itemid % 50) * 10)))::bigint, 0
  from (select i.itemid from items i join hosts h on h.hostid = i.hostid
         where h.host like 'l13-serie-%' and i.key_ like 'l13.contador[%') i
 cross join generate_series(:ini::int, :fim::int - 60, 60) as t(clock);

-- estado: 0 ou 1; o período de troca vai de 6 a 14 horas, conforme o item
insert into history_uint (itemid, clock, value, ns)
select i.itemid, t.clock,
       (((t.clock - :t0) / (21600 + (i.itemid % 9) * 3600)) % 2)::bigint, 0
  from (select i.itemid from items i join hosts h on h.hostid = i.hostid
         where h.host like 'l13-serie-%' and i.key_ like 'l13.estado[%') i
 cross join generate_series(:ini::int, :fim::int - 60, 60) as t(clock);

-- medidor: 45 + 30 * onda de 1 dia (fase por item) + 10 * onda de 5,3 horas + ruído de -2 a +2, 3 casas
insert into history (itemid, clock, value, ns)
select i.itemid, t.clock,
       round((45 + 30 * sin(2 * pi() * ((t.clock % 86400) / 86400.0) + (i.itemid % 100) * 0.0628)
                 + 10 * sin(2 * pi() * ((t.clock % 19080) / 19080.0) + (i.itemid % 37) * 0.17)
                 + (random() - 0.5) * 4)::numeric, 3)::double precision, 0
  from (select i.itemid from items i join hosts h on h.hostid = i.hostid
         where h.host like 'l13-serie-%' and i.key_ like 'l13.medidor[%') i
 cross join generate_series(:ini::int, :fim::int - 60, 60) as t(clock);
