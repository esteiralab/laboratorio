<#
Bordas do lab 13 (o que acontece quando o histórico no ClickHouse sai do caminho feliz). Uma por vez:
  .\bordas.ps1 -Borda 1     B1  trends do item novo e o gráfico longo (para o server para forçar a gravação da trend da hora)
  .\bordas.ps1 -Borda 3..8  B3 ClickHouse fora do ar (3 min), B4 TTL, B5 housekeeper, B6 ClickHouse fora da faixa (stable;
                            com -Etapa preparar|refazer|testar|voltar), B7 value_types parcial e senha errada, B8 sortfield ns
  (B2, o histórico antigo que some na troca, é visto no caminho principal, não aqui)
Cada borda grava bordas-B<N>.txt na pasta de saídas (LAB13_SAIDAS). Todas exigem as VMs do lab ligadas (marcador
/etc/esteiralab-lab) e deixam tudo como estava no fim (histórico apontando para o ClickHouse, server ligado).
#>
param([Parameter(Mandatory)][ValidateRange(1, 8)][int]$Borda, [string]$ConfirmarVm = '',
      [ValidateSet('', 'preparar', 'refazer', 'testar', 'voltar')][string]$Etapa = '')
. "$PSScriptRoot\lab13-comum.ps1"
$inv = [Globalization.CultureInfo]::InvariantCulture
$sqlDb = "sudo -u postgres psql -X -q -t -A -F '|' zabbix"
function Esperar([int]$Segundos) { $fim = (Get-Date).AddSeconds($Segundos); while ((Get-Date) -lt $fim) { Start-Sleep -Milliseconds 500 } }
function Ssh([string]$Vm, [string]$Texto) { Invoke-Remoto -Vm $Vm -Arquivo 'x' -Texto $Texto }   # bash como root, com comum.sh
function Get-ItensVivo { $hv = Get-ZbxId 'host.get' @{ host = 'l13-vivo' } 'hostid'; @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'key_', 'value_type'); hostids = @($hv); sortfield = 'itemid' }) }
function Out-Borda([string]$Texto) { $Texto; Add-Content -Path (Join-Path $script:Saidas "bordas-B$Borda.txt") -Value $Texto -Encoding UTF8 }

function Confirmar([string]$Esperado) { if ($ConfirmarVm -ne $Esperado) { throw "B$Borda mexe na VM $Esperado. Confirme com -ConfirmarVm $Esperado" } }
function Epoca { [int64](@(Ssh 'zabbix-app' 'date +%s')[-1]) }
function Aspas([string]$s) { "'" + $s.Replace("'", "'\''") + "'" }
function Ch([string]$Sql, [string]$Formato = 'TSVWithNames') { (Ssh 'ch-historico' ("clickhouse-client --format $Formato -q " + (Aspas $Sql))) -join "`n" }
function Pg([string]$Sql) { (Ssh 'zabbix-db' ("sudo -u postgres psql -X -q -t -A -F '|' zabbix -c " + (Aspas $Sql))) -join "`n" }
function Tentar([scriptblock]$Bloco) { try { (& $Bloco) -join "`n" } catch { 'ERRO: ' + $_.Exception.Message } }
function Marca-Log { [int](@(Ssh 'zabbix-app' 'wc -l < /var/log/zabbix/zabbix_server.log')[-1]) }
# Linhas do log do server depois da marca, sem o prefixo pid:data, agrupadas e contadas.
function Log-Desde([int]$Marca, [string]$Filtro, [int]$Max = 12) {
  (Ssh 'zabbix-app' "tail -n +$($Marca + 1) /var/log/zabbix/zabbix_server.log | sed -E 's/^ *[0-9]+:[0-9]+:[0-9]+\.[0-9]+ //' | grep -iE '$Filtro' | sort | uniq -c | sort -rn | cut -c1-240 | head -$Max || true") -join "`n"
}
function Diag-Cache {
  (Ssh 'zabbix-app' 'n=$(wc -l < /var/log/zabbix/zabbix_server.log); zabbix_server -R diaginfo=historycache >/dev/null 2>&1 || true; sleep 2; tail -n +$((n+1)) /var/log/zabbix/zabbix_server.log | sed -E "s/^ *[0-9]+:[0-9]+:[0-9]+\.[0-9]+ //" | grep -E "items:|memory.data|size: free" | head -3') -join "`n"
}
function Get-Jar { $jar = Join-Path $script:Saidas 'cookie-zabbix.txt'; $base = Get-Zabbix1Url
  $senha = Get-LabValor -Nome 'ZABBIX_ADMIN_SENHA' -Opcional; if (-not $senha) { $senha = 'zabbix' }
  & curl.exe -s -o NUL -c $jar --data-urlencode 'name=Admin' --data-urlencode "password=$senha" --data-urlencode 'enter=Sign in' "$base/index.php"; $jar }
function Get-Chart([string]$ItemId, [string]$Jar, [string]$De = 'now-24h') {
  $base = Get-Zabbix1Url; $tmp = Join-Path $script:Saidas 'chart-tmp.bin'
  $o = & curl.exe -s -g -b $Jar -o $tmp -w '%{http_code};%{content_type};%{size_download} bytes;%{time_total} s' "$base/chart.php?from=$De&to=now&itemids%5B0%5D=$ItemId&type=0&resolve_macros=1&profileIdx=web.item.graph.filter&profileIdx2=$ItemId&width=1200&height=300"
  Remove-Item $tmp -ErrorAction SilentlyContinue; $o }
# A tela Administração > Limpeza de dados: tudo o que fala de ClickHouse (campos e texto visível).
function Get-HkTela([string]$Jar) {
  $base = Get-Zabbix1Url; $oem = [Console]::OutputEncoding; [Console]::OutputEncoding = [Text.Encoding]::UTF8   # a tela vem em UTF-8
  $html = (& curl.exe -s -b $Jar "$base/zabbix.php?action=housekeeping.edit") -join "`n"
  $campos = [regex]::Matches($html, '<(?:input|select)[^>]*(?:clickhouse|ttl)[^>]*>', 'IgnoreCase') | ForEach-Object { $_.Value -replace '\s+', ' ' }
  $txt = [regex]::Replace([regex]::Replace($html, '(?is)<script.*?</script>', ' '), '<[^>]+>', ' ') -replace '\s+', ' '
  $trechos = [regex]::Matches($txt, '.{0,60}ClickHouse.{0,160}', 'IgnoreCase') | ForEach-Object { $_.Value }
  [Console]::OutputEncoding = $oem
  "campos: " + (($campos | Select-Object -First 4) -join ' | ') + "`ntexto: " + (($trechos | Select-Object -First 3) -join ' | ')
}
function Get-TtlCh { (Ch "select extract(create_table_query, 'TTL [^\n]+') from system.tables where database='zabbix' and name='history_uint'" 'TSV') }
function Vagrant([string[]]$Args1) { & powershell -NoProfile -File "$PSScriptRoot\..\..\..\infra\local\vagrant-lab.ps1" @Args1 | Out-Host; if ($LASTEXITCODE -ne 0) { throw "vagrant $($Args1 -join ' ') falhou ($LASTEXITCODE)" } }
function Esperar-Ssh([string]$Vm) { for ($i = 0; $i -lt 30; $i++) { try { Ssh $Vm 'true' | Out-Null; return } catch { Esperar 5 } }; throw "$Vm não respondeu ao SSH em 150 s" }
function Config([switch]$Ligar, [hashtable]$Extra = @{}) {
  if ($Ligar) { & "$PSScriptRoot\config-server.ps1" -Ligar @Extra | Out-Null } else { & "$PSScriptRoot\config-server.ps1" -Desligar | Out-Null }
}

switch ($Borda) {
  1 {
    # B1: o histórico vai para o ClickHouse; e as trends? Quem as grava, e onde?
    Out-Borda "== B1 $(Get-Date -Format o)"
    $vivos = Get-ItensVivo; $ids = ($vivos | ForEach-Object { $_.itemid }) -join ','
    Config -Ligar
    Out-Borda 'histórico apontando para o ClickHouse; l13-vivo gravando (itens ligados)'
    & "$PSScriptRoot\carga.ps1" -Vivo ligar | Out-Null
    Esperar 180
    $conta = "$sqlDb -c ""select 'trends', count(*) from trends where itemid in ($ids)"" -c ""select 'trends_uint', count(*) from trends_uint where itemid in ($ids)"""
    Out-Borda "trends dos 6 itens vivos no PostgreSQL ANTES de parar o server:"
    Out-Borda ((Ssh 'zabbix-db' $conta) -join "`n")
    Out-Borda "parando o zabbix-server (grava as trends da hora corrente ao sair)"
    Out-Borda ((Ssh 'zabbix-app' 'systemctl stop zabbix-server; sleep 2; systemctl is-active zabbix-server || true; grep -iE "trend|exiting|stopped" /var/log/zabbix/zabbix_server.log | tail -6') -join "`n")
    Out-Borda "trends dos 6 itens vivos no PostgreSQL DEPOIS:"
    Out-Borda ((Ssh 'zabbix-db' "$conta -c ""select 'trends_uint', itemid, num, value_min, value_avg, value_max from trends_uint where itemid in ($ids) order by clock desc limit 3"" -c ""select 'trends', itemid, num, value_min, value_avg, value_max from trends where itemid in ($ids) order by clock desc limit 3""") -join "`n")
    Out-Borda ('tabelas do banco zabbix no ClickHouse (não há trends): ' + ((Ssh 'ch-historico' 'clickhouse-client -q "show tables from zabbix"') -join ','))
    Ssh 'zabbix-app' 'systemctl start zabbix-server; sleep 3; systemctl is-active zabbix-server' | Out-Null
    # gráficos de 30 dias: um item de série (trends sintéticas do PostgreSQL) e um do l13-vivo
    $serie = (Invoke-ZbxApi 'item.get' @{ output = @('itemid'); search = @{ key_ = 'l13.contador[001]' }; limit = 1 })[0].itemid
    $viv = ($vivos | Where-Object { $_.key_.StartsWith('system.cpu.load[all,avg1]') } | Select-Object -First 1).itemid
    $jar = Join-Path $script:Saidas 'cookie-zabbix.txt'; $base = Get-Zabbix1Url
    $senha = Get-LabValor -Nome 'ZABBIX_ADMIN_SENHA' -Opcional; if (-not $senha) { $senha = 'zabbix' }
    & curl.exe -s -o NUL -c $jar --data-urlencode 'name=Admin' --data-urlencode "password=$senha" --data-urlencode 'enter=Sign in' "$base/index.php"
    foreach ($g in @(@{ n = 'serie'; id = $serie }, @{ n = 'vivo'; id = $viv })) {
      $dest = Join-Path $script:Saidas "grafico-B1-30d-$($g.n).png"
      $o = & curl.exe -s -g -b $jar -o $dest -w '%{content_type};%{size_download}' "$base/chart.php?from=now-30d&to=now&itemids%5B0%5D=$($g.id)&type=0&resolve_macros=1&profileIdx=web.item.graph.filter&profileIdx2=$($g.id)&width=1200&height=300"
      Out-Borda "gráfico de 30 dias ($($g.n), item $($g.id)): $o -> $dest"
    }
    Remove-Item $jar -ErrorAction SilentlyContinue
    Config; Out-Borda 'B1 terminada: server ligado e histórico de volta ao PostgreSQL'
  }
  3 {
    # B3: ClickHouse fora do ar por 3 minutos com o l13-vivo gravando a cada 10 s.
    Confirmar 'ch-historico'
    Out-Borda "== B3 $(Get-Date -Format o)"
    $vivos = Get-ItensVivo; $ids = ($vivos | ForEach-Object { $_.itemid }) -join ','
    $ping = ($vivos | Where-Object { $_.key_ -eq 'agent.ping' }).itemid
    Config -Ligar; & "$PSScriptRoot\carga.ps1" -Vivo ligar | Out-Null
    Esperar 60
    $jar = Get-Jar
    $marca = Marca-Log
    Out-Borda "antes da parada: cache do histórico: $(Diag-Cache)"
    Out-Borda "antes da parada: history.get do agent.ping (3 valores): $(Tentar { (Invoke-ZbxApi 'history.get' @{ history = 3; itemids = @($ping); limit = 3; sortfield = 'clock'; sortorder = 'DESC' }).Count })"
    try {
      $tParou = Epoca
      Out-Borda "parando o clickhouse-server às $(Get-Date -Format HH:mm:ss) (epoch $tParou): $((Ssh 'ch-historico' 'systemctl stop clickhouse-server; systemctl is-active clickhouse-server || true') -join ' ')"
      foreach ($s in 45, 90, 150) {
        while (((Epoca) - $tParou) -lt $s) { Esperar 3 }
        Out-Borda "-- +$s s: lastclock dos 6 itens vivos: $((Invoke-ZbxApi 'item.get' @{ output = @('key_', 'lastclock'); itemids = @($ids -split ',') } | ForEach-Object { '{0}={1}' -f $_.key_.Substring(0, [Math]::Min(18, $_.key_.Length)), $_.lastclock }) -join ' ')  (agora: $(Epoca))"
        Out-Borda "-- +$s s: cache do histórico: $(Diag-Cache)"
        Out-Borda "-- +$s s: history.get: $(Tentar { (Invoke-ZbxApi 'history.get' @{ history = 3; itemids = @($ping); limit = 3; sortfield = 'clock'; sortorder = 'DESC' }).Count })"
        Out-Borda "-- +$s s: chart.php 24 h do agent.ping: $(Tentar { Get-Chart $ping $jar })"
      }
      while (((Epoca) - $tParou) -lt 180) { Esperar 3 }
    } finally {
      $tVoltou = Epoca
      Out-Borda "religando o clickhouse-server às $(Get-Date -Format HH:mm:ss) (epoch $tVoltou, $($tVoltou - $tParou) s depois): $((Ssh 'ch-historico' 'systemctl start clickhouse-server; for i in $(seq 1 30); do curl -fsS http://127.0.0.1:8123/ping >/dev/null 2>&1 && break; sleep 2; done; systemctl is-active clickhouse-server') -join ' ')"
    }
    Out-Borda "log do server durante a parada (linhas únicas, com a contagem):`n$(Log-Desde $marca 'clickhouse|history|cannot|failed|unavailable|timeout|connect' 14)"
    Esperar 15
    $janela = "clock_ns >= toDateTime64($tParou, 9) and clock_ns < toDateTime64($tVoltou, 9)"
    Out-Borda "15 s depois: linhas gravadas dentro da janela da parada (esperado ~$([int](($tVoltou - $tParou) / 10)) por item), history_uint:`n$(Ch "select itemid, count() n, min(toUnixTimestamp(clock_ns)) primeiro, max(toUnixTimestamp(clock_ns)) ultimo from zabbix.history_uint where itemid in ($ids) and $janela group by itemid order by itemid")"
    Esperar 90
    Out-Borda "105 s depois, history_uint:`n$(Ch "select itemid, count() n, min(toUnixTimestamp(clock_ns)) primeiro, max(toUnixTimestamp(clock_ns)) ultimo from zabbix.history_uint where itemid in ($ids) and $janela group by itemid order by itemid")"
    Out-Borda "105 s depois, history (dbl):`n$(Ch "select itemid, count() n from zabbix.history where itemid in ($ids) and $janela group by itemid order by itemid")"
    Out-Borda "linha do tempo do agent.ping em baldes de 30 s (de 60 s antes a 60 s depois da janela):`n$(Ch "select toStartOfInterval(clock_ns, INTERVAL 30 SECOND) balde, count() n from zabbix.history_uint where itemid = $ping and clock_ns >= toDateTime64($($tParou - 60), 9) and clock_ns < toDateTime64($($tVoltou + 60), 9) group by balde order by balde")"
    Out-Borda "cache do histórico depois: $(Diag-Cache)"
    Out-Borda "log do server depois da religação:`n$(Log-Desde $marca 'clickhouse|history' 6)"
    Remove-Item $jar -ErrorAction SilentlyContinue
    Config; Out-Borda 'B3 terminada: ClickHouse ligado, server ligado e histórico de volta ao PostgreSQL'
  }
  4 {
    # B4: TTL padrão (31 dias) num banco de teste; depois o ALTER TTL na tabela real (volta aos 90 dias).
    Confirmar 'ch-historico'
    Out-Borda "== B4 $(Get-Date -Format o)"
    Out-Borda 'banco de teste ttl_teste (history_all.sh SEM --ttl):'
    Ssh 'ch-historico' 'exigir_marcador_lab; clickhouse-client -q "DROP DATABASE IF EXISTS ttl_teste"; clickhouse-client -q "CREATE DATABASE ttl_teste"; clickhouse-client -q "GRANT CREATE, ALTER, DROP, INSERT, SELECT, UPDATE, OPTIMIZE ON ttl_teste.* TO zabbix"' | Out-Null
    Out-Borda ((& "$PSScriptRoot\ch-instalar.ps1" -Esquema -TtlPadrao -Banco ttl_teste | Select-Object -Last 6) -join "`n")
    Out-Borda "TTL do esquema padrão: $(Ch "select extract(create_table_query, 'TTL [^\n]+') from system.tables where database='ttl_teste' and name='history_uint'" 'TSV')"
    Ch "insert into ttl_teste.history_uint (itemid, clock_ns, value) values (1, now64(9) - INTERVAL 40 DAY, 40), (1, now64(9), 0)" | Out-Null
    Out-Borda "duas linhas inseridas (40 dias atrás e agora):`n$(Ch 'select itemid, clock_ns, value from ttl_teste.history_uint order by clock_ns')"
    Ch 'optimize table ttl_teste.history_uint final' | Out-Null
    Out-Borda "depois de OPTIMIZE TABLE ... FINAL:`n$(Ch 'select itemid, clock_ns, value from ttl_teste.history_uint order by clock_ns')"
    Ssh 'ch-historico' 'exigir_marcador_lab; clickhouse-client -q "DROP DATABASE ttl_teste"' | Out-Null
    Out-Borda 'banco ttl_teste apagado'
    # tabela real
    Config -Ligar; $jar = Get-Jar
    $pingB4 = ((Get-ItensVivo) | Where-Object { $_.key_ -eq 'agent.ping' }).itemid
    Esperar 30
    Out-Borda "controle da B3 (ClickHouse no ar, histórico nele): item.get do agent.ping lastclock=$((Invoke-ZbxApi 'item.get' @{ output = @('lastclock', 'lastvalue'); itemids = @($pingB4) })[0].lastclock) (agora $(Epoca))"
    Out-Borda "tabela real, TTL de partida: $(Get-TtlCh)"
    Out-Borda "tela Limpeza de dados antes do ALTER:`n$(Get-HkTela $jar)"
    $marca = Marca-Log
    Out-Borda "ALTER TABLE zabbix.history_uint MODIFY TTL clock_ns + toIntervalSecond(15552000)  [180 dias]"
    Ch 'alter table zabbix.history_uint modify ttl clock_ns + toIntervalSecond(15552000)' | Out-Null
    Esperar 10
    Out-Borda "mutações pendentes: $(Ch 'select count() from system.mutations where database=''zabbix'' and not is_done' 'TSV')"
    Out-Borda "TTL no ClickHouse agora: $(Get-TtlCh)"
    Out-Borda "tela SEM reiniciar nada:`n$(Get-HkTela $jar)"
    Ssh 'zabbix-app' 'systemctl restart php8.3-fpm; sleep 3' | Out-Null
    Out-Borda "tela depois de reiniciar SÓ o php8.3-fpm:`n$(Get-HkTela (Get-Jar))"
    Ssh 'zabbix-app' 'systemctl restart zabbix-server; sleep 10; systemctl is-active zabbix-server' | Out-Null
    Out-Borda "tela depois de reiniciar o zabbix-server:`n$(Get-HkTela (Get-Jar))"
    Out-Borda "log do server na partida:`n$(Log-Desde $marca 'clickhouse|history provider|ttl' 6)"
    Out-Borda "voltando o TTL de 90 dias (7776000 s)"
    Ch 'alter table zabbix.history_uint modify ttl clock_ns + toIntervalSecond(7776000)' | Out-Null
    Esperar 10
    Ssh 'zabbix-app' 'systemctl restart zabbix-server; sleep 10; systemctl is-active zabbix-server' | Out-Null
    Out-Borda "TTL no ClickHouse na volta: $(Get-TtlCh)"
    Out-Borda "tela depois da volta:`n$(Get-HkTela (Get-Jar))"
    Out-Borda "linhas em history_uint (não pode ter caído): $(Ch 'select count() from zabbix.history_uint' 'TSV')"
    Remove-Item $jar -ErrorAction SilentlyContinue
    Config; Out-Borda 'B4 terminada: TTL de 90 dias, server ligado e histórico de volta ao PostgreSQL'
  }
  5 {
    # B5: o housekeeper do Zabbix com o histórico no ClickHouse. DESTRUTIVO no PostgreSQL (apaga linhas de history*).
    Confirmar 'zabbix-db'
    Out-Borda "== B5 $(Get-Date -Format o)"
    $original = Invoke-ZbxApi 'housekeeping.get' @{ output = @('hk_history_mode', 'hk_history_global', 'hk_history') }
    Out-Borda "housekeeping original: modo=$($original.hk_history_mode) global=$($original.hk_history_global) período=$($original.hk_history)"
    Config -Ligar
    function Contar-L13 { (& "$PSScriptRoot\carga.ps1" -Contar | Where-Object { $_ -match '^history' }) -join ' ' }
    Out-Borda "PostgreSQL ANTES (tabela;l13 ou total;linhas): $(Contar-L13)"
    Out-Borda "ClickHouse ANTES: history_uint=$(Ch 'select count() from zabbix.history_uint' 'TSV') history=$(Ch 'select count() from zabbix.history' 'TSV')"
    try {
      Invoke-ZbxApi 'housekeeping.update' @{ hk_history_mode = 1; hk_history_global = 1; hk_history = '7d' } | Out-Null
      Out-Borda 'housekeeping: "Substituir o período de histórico do item" ligado, 7 dias'
      $marca = Marca-Log; $t = [Diagnostics.Stopwatch]::StartNew()
      Out-Borda ('zabbix_server -R housekeeper_execute: ' + ((Ssh 'zabbix-app' 'zabbix_server -R housekeeper_execute 2>&1 | tail -2') -join ' '))
      $linha = ''
      for ($i = 0; $i -lt 120 -and -not $linha; $i++) { Esperar 5; $linha = Log-Desde $marca 'housekeeper \[' 3 }
      Out-Borda "o housekeeper terminou em ~$([int]$t.Elapsed.TotalSeconds) s; log:`n$linha"
    } finally {
      Invoke-ZbxApi 'housekeeping.update' @{ hk_history_mode = [int]$original.hk_history_mode; hk_history_global = [int]$original.hk_history_global; hk_history = $original.hk_history } | Out-Null
      Out-Borda 'housekeeping desfeito (modo, global e período originais)'
    }
    Out-Borda "PostgreSQL DEPOIS: $(Contar-L13)"
    Out-Borda "ClickHouse DEPOIS: history_uint=$(Ch 'select count() from zabbix.history_uint' 'TSV') history=$(Ch 'select count() from zabbix.history' 'TSV')"
    Config; Out-Borda 'B5 terminada: configuração do housekeeper original e histórico de volta ao PostgreSQL (o PostgreSQL perdeu as linhas apagadas acima)'
  }
  7 {
    # B7: value_types parcial e senha errada.
    Confirmar 'zabbix-app'
    Out-Borda "== B7 $(Get-Date -Format o)"
    $hv = Get-ZbxId 'host.get' @{ host = 'l13-vivo' } 'hostid'
    $vivos = Get-ItensVivo; $ping = ($vivos | Where-Object { $_.key_ -eq 'agent.ping' }).itemid
    $ifid = (@(Invoke-ZbxApi 'hostinterface.get' @{ output = @('interfaceid'); hostids = @($hv) }))[0].interfaceid
    # (a) só uint e dbl no ClickHouse; um item de texto novo
    Config -Ligar -Extra @{ Tipos = 'uint,dbl' }
    Out-Borda 'B7a: HistoryProvider com value_types="uint,dbl" (e $HISTORY_PROVIDERS com os mesmos dois tipos)'
    $str = (Invoke-ZbxApi 'item.create' @{ hostid = $hv; interfaceid = $ifid; name = 'B7 texto'; key_ = 'system.hostname'; type = 0; value_type = 1; delay = '10s'; history = '90d' }).itemids[0]
    try {
      Esperar 75
      Out-Borda "item de texto novo ($str): linhas em history_str no PostgreSQL: $(Pg "select count(*) from history_str where itemid = $str")"
      Out-Borda "o mesmo no ClickHouse: $(Tentar { Ch "select count() from zabbix.history_str where itemid = $str" 'TSV' })"
      Out-Borda "history.get do item de texto (history=1): $(Tentar { (Invoke-ZbxApi 'history.get' @{ history = 1; itemids = @($str); limit = 3 } | ForEach-Object { $_.value }) })"
      Out-Borda "agent.ping (uint) no ClickHouse nos últimos 75 s: $(Ch "select count() from zabbix.history_uint where itemid = $ping and clock_ns > now() - INTERVAL 75 SECOND" 'TSV'); no PostgreSQL: $(Pg "select count(*) from history_uint where itemid = $ping and clock > extract(epoch from now())::int - 75")"
    } finally { Invoke-ZbxApi 'item.delete' @($str) | Out-Null; Out-Borda "item de teste $str apagado" }
    # (b) senha errada nos dois lados, com LogSlowQueries=1
    # Na execução de 07/12 o restart do server FALHOU (o server confere o ClickHouse na partida e não sobe): o config-server.ps1 lança erro
    # e o systemd fica em "activating (auto-restart)". Por isso o Config vai dentro de try e o resto registra o que o server diz.
    $marca = Marca-Log
    $ruim = 'errada-b7'   # senha errada de propósito (B7b)
    $falhou = Tentar { Config -Ligar -Extra @{ SenhaClickhouse = $ruim; LogLento = [switch]$true }; 'restart do server ok' }
    $jar = Get-Jar
    Out-Borda 'B7b: senha errada no HistoryProvider e no $HISTORY_PROVIDERS, com LogSlowQueries=1'
    Out-Borda "config-server -Ligar: $falhou"
    Esperar 20
    Out-Borda ('systemctl status: ' + ((Ssh 'zabbix-app' 'systemctl status zabbix-server --no-pager 2>&1 | sed -n "2,5p" | cut -c1-200') -join ' | '))
    Out-Borda "server ativo: $((Ssh 'zabbix-app' 'systemctl is-active zabbix-server || true') -join ' ')"
    Out-Borda "log do server (linhas únicas):`n$(Log-Desde $marca 'clickhouse|history|authentication|password|slow|failed|cannot' 14)"
    $autN = (Ssh 'ch-historico' 'grep -ciE "AUTHENTICATION_FAILED|Authentication failed" /var/log/clickhouse-server/clickhouse-server.err.log || true') -join ' '
    $autU = (Ssh 'ch-historico' 'grep -iE "Authentication failed" /var/log/clickhouse-server/clickhouse-server.err.log | tail -1 | cut -c1-260 || true') -join ' '
    Out-Borda "ClickHouse, log de erros de autenticação: $autN ocorrências; última: $autU"
    Out-Borda "history.get (frontend com senha errada): $(Tentar { (Invoke-ZbxApi 'history.get' @{ history = 3; itemids = @($ping); limit = 3 }).Count })"
    Out-Borda "chart.php: $(Tentar { Get-Chart $ping $jar })"
    Out-Borda "lastclock do agent.ping (o server segue coletando?): $((Invoke-ZbxApi 'item.get' @{ output = @('lastclock'); itemids = @($ping) })[0].lastclock) (agora $(Epoca))"
    Remove-Item $jar -ErrorAction SilentlyContinue
    Config; Out-Borda 'B7 terminada: blocos tirados (incluindo LogSlowQueries), server ligado e histórico de volta ao PostgreSQL'
  }
  8 {
    # B8: history.get ordenado por ns (o manual diz que não é suportado), no ClickHouse e no PostgreSQL.
    Out-Borda "== B8 $(Get-Date -Format o)"
    $item = (Invoke-ZbxApi 'item.get' @{ output = @('itemid'); search = @{ key_ = 'l13.contador[001]' }; limit = 1 })[0].itemid
    $chamadas = @{ 'sortfield=clock (controle)' = @{ sortfield = 'clock'; sortorder = 'DESC' }; 'sortfield=ns' = @{ sortfield = 'ns'; sortorder = 'DESC' }; 'sortfield=[clock,ns]' = @{ sortfield = @('clock', 'ns'); sortorder = 'DESC' } }
    foreach ($onde in 'clickhouse', 'postgresql') {
      if ($onde -eq 'clickhouse') { Config -Ligar } else { Config }
      Out-Borda "-- histórico no $onde (item $item, l13.contador[001], limit 3)"
      foreach ($nome in $chamadas.Keys | Sort-Object) {
        $p = @{ history = 3; itemids = @($item); limit = 3 } + $chamadas[$nome]
        Out-Borda "  $nome : $(Tentar { (Invoke-ZbxApi 'history.get' $p | ForEach-Object { '{0}.{1}={2}' -f $_.clock, $_.ns, $_.value }) -join ' ; ' })"
      }
    }
    Config; Out-Borda 'B8 terminada: histórico de volta ao PostgreSQL'
  }
  6 {
    # B6: o ClickHouse fora da faixa (stable 26.11). Três etapas, porque a volta pelo snapshot não pode se perder no meio.
    Confirmar 'ch-historico'
    if (-not $Etapa) { throw 'B6 pede -Etapa preparar, testar ou voltar' }
    Out-Borda "== B6 etapa $Etapa $(Get-Date -Format o)"
    switch ($Etapa) {
      'preparar' {
        Config
        Out-Borda "ClickHouse 26.8 antes: $(Ch 'select version()' 'TSV'); linhas history_uint=$(Ch 'select count() from zabbix.history_uint' 'TSV'), history=$(Ch 'select count() from zabbix.history' 'TSV')"
        Vagrant @('halt', 'ch-historico')
        & "$PSScriptRoot\snap.ps1" tirar completo-13 -Vms ch-historico | Out-Null
        Out-Borda 'snapshot completo-13 tirado (26.8, esquema e histórico migrado); voltando ao limpo-13 (de antes do esquema)'
        & "$PSScriptRoot\snap.ps1" restaurar limpo-13 -Vms ch-historico | Out-Null
        Vagrant @('up', 'ch-historico'); Esperar-Ssh 'ch-historico'
        Out-Borda "ch-historico no limpo-13: versão $(Ch 'select version()' 'TSV'); bancos: $((Ch 'show databases' 'TSV') -replace "`n", ',')"
      }
      'refazer' {   # volta ao limpo-13 de novo (o completo-13 já existe), para repetir a etapa testar
        Config
        Vagrant @('halt', 'ch-historico')
        & "$PSScriptRoot\snap.ps1" restaurar limpo-13 -Vms ch-historico | Out-Null
        Vagrant @('up', 'ch-historico'); Esperar-Ssh 'ch-historico'
        Out-Borda "ch-historico de volta ao limpo-13: versão $(Ch 'select version()' 'TSV'); tabelas em zabbix: $(Ch 'select count() from system.tables where database=''zabbix''' 'TSV')"
      }
      'testar' {
        Out-Borda ((& "$PSScriptRoot\ch-instalar.ps1" -Canal stable -Versao ((Get-LabVersoes)['CLICKHOUSE_STABLE_SERIE'] + '.' + (Get-LabVersoes)['CLICKHOUSE_STABLE_BUILD']) -ForaDaFaixa | Select-Object -Last 10) -join "`n")
        Out-Borda "versão agora: $(Ch 'select version()' 'TSV')"
        Out-Borda "recriando banco, usuário e esquema vazio (90 dias):"
        Out-Borda ((& "$PSScriptRoot\ch-instalar.ps1" -Esquema | Select-Object -Last 8) -join "`n")
        Out-Borda "tabelas: $((Ch 'show tables from zabbix' 'TSV') -replace "`n", ','); linhas em history_uint: $(Ch 'select count() from zabbix.history_uint' 'TSV')"
        $marca = Marca-Log
        # (a) a partida do server contra a 26.11. Em 07/12 o server NÃO sobe ("Unsupported DB! ClickHouse version 26011013 is newer than 26009999"):
        # o restart falha e o config-server.ps1 lança erro. Por isso o try.
        $r = Tentar { Config -Ligar; 'restart do server ok' }
        Out-Borda "(a) PARTIDA do server contra a 26.11: $r"
        Out-Borda "    systemctl status: $((Ssh 'zabbix-app' 'systemctl status zabbix-server --no-pager 2>&1 | sed -n "2,5p" | cut -c1-200') -join ' | ')"
        Out-Borda "    log:`n$(Log-Desde $marca 'clickhouse|history provider|unsupported|override' 10)"
        # (b) a primeira gravação: só com AllowUnsupportedDBVersions=1 (linha sem comentário: o conf do Zabbix não aceita comentário no fim da linha)
        Ssh 'zabbix-app' 'echo "AllowUnsupportedDBVersions=1" >> /etc/zabbix/zabbix_server.conf; systemctl reset-failed zabbix-server 2>/dev/null; systemctl restart zabbix-server; sleep 12' | Out-Null
        & "$PSScriptRoot\carga.ps1" -Vivo ligar | Out-Null
        Esperar 80
        $ids = ((Get-ItensVivo) | ForEach-Object { $_.itemid }) -join ','
        Out-Borda "(b) PRIMEIRA GRAVAÇÃO com AllowUnsupportedDBVersions=1: linhas do l13-vivo em history_uint=$(Ch "select count() from zabbix.history_uint where itemid in ($ids)" 'TSV'), history=$(Ch "select count() from zabbix.history where itemid in ($ids)" 'TSV')"
        Out-Borda "    log do server (aviso):`n$(Log-Desde $marca 'clickhouse|unsupported' 6)"
        Out-Borda "    history.get do agent.ping (frontend): $(Tentar { @(Invoke-ZbxApi 'history.get' @{ history = 3; itemids = @(((Get-ItensVivo) | Where-Object { $_.key_ -eq 'agent.ping' }).itemid); limit = 3 }).Count })"
        Ssh 'zabbix-app' 'sed -i "/^AllowUnsupportedDBVersions=1/d" /etc/zabbix/zabbix_server.conf' | Out-Null
        Out-Borda 'AllowUnsupportedDBVersions removido do conf (use -Etapa voltar para desligar o histórico no ClickHouse e voltar ao completo-13)'
      }
      'voltar' {
        Config
        Vagrant @('halt', 'ch-historico')
        & "$PSScriptRoot\snap.ps1" restaurar completo-13 -Vms ch-historico | Out-Null
        Vagrant @('up', 'ch-historico'); Esperar-Ssh 'ch-historico'
        Out-Borda "ch-historico de volta ao completo-13: versão $(Ch 'select version()' 'TSV'); history_uint=$(Ch 'select count() from zabbix.history_uint' 'TSV'), history=$(Ch 'select count() from zabbix.history' 'TSV'); TTL: $(Get-TtlCh)"
        Out-Borda 'B6 terminada: ClickHouse 26.8 com o histórico migrado, server ligado e histórico apontando para o PostgreSQL'
      }
    }
  }
  default { throw "B$Borda não existe" }
}
