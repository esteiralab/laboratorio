<#
Por que a Q1 (history.get de 1 item, 24 h) "fria" é mais lenta no ClickHouse que no PostgreSQL? Separa as duas partes do "frio":
  A) reiniciar o clickhouse-server E esvaziar o cache de páginas do sistema (o que o medir.ps1 faz)
  B) só reiniciar o clickhouse-server
  C) só esvaziar o cache de páginas (sem reiniciar)
Para cada caso: 3 chamadas seguidas de history.get (tempo total pela API) e o tempo que o próprio ClickHouse registrou
(system.query_log). Grava investigar-q1.txt na pasta de saídas (LAB13_SAIDAS). Deixa o histórico de volta no PostgreSQL.
#>
. "$PSScriptRoot\lab13-comum.ps1"
$inv = [Globalization.CultureInfo]::InvariantCulture
function Ssh([string]$Vm, [string]$Texto) { Invoke-Remoto -Vm $Vm -Arquivo 'x' -Texto $Texto }
$saida = Join-Path $script:Saidas 'investigar-q1.txt'
$o = New-Object Collections.Generic.List[string]
function Reg([string]$t) { $o.Add($t); $t }
$periodo = Get-Content (Join-Path $script:Saidas 'carga-periodo.txt') -Raw
$fim = [int64]([regex]::Match($periodo, 'fim=(\d+)').Groups[1].Value)
$item = (Invoke-ZbxApi 'item.get' @{ output = @('itemid'); search = @{ key_ = 'l13.contador[001]' }; limit = 1 })[0].itemid
function Q1 {
  $t = [Diagnostics.Stopwatch]::StartNew()
  $r = @(Invoke-ZbxApi 'history.get' @{ output = 'extend'; history = 3; itemids = @($item); time_from = ($fim - 86400); time_till = $fim; sortfield = 'clock'; sortorder = 'ASC' })
  '{0} ms ({1} linhas)' -f $t.Elapsed.TotalMilliseconds.ToString('0', $inv), $r.Count
}
& "$PSScriptRoot\config-server.ps1" -Ligar | Out-Null
Reg "== investigar Q1 $(Get-Date -Format o); item $item; janela de 24 h até $fim" | Out-Null
$casos = [ordered]@{
  'A reinicia + esvazia o cache de páginas' = 'sync; systemctl restart clickhouse-server; echo 3 > /proc/sys/vm/drop_caches'
  'B só reinicia' = 'sync; systemctl restart clickhouse-server'
  'C só esvazia o cache de páginas' = 'sync; echo 3 > /proc/sys/vm/drop_caches'
  'D reinicia + esvazia (de novo, para ver a repetição)' = 'sync; systemctl restart clickhouse-server; echo 3 > /proc/sys/vm/drop_caches'
}
$espera = 'for i in $(seq 1 30); do curl -fsS http://127.0.0.1:8123/ping >/dev/null 2>&1 && break; sleep 1; done; sleep 3'
foreach ($c in $casos.Keys) {
  Ssh 'ch-historico' ($casos[$c] + "`n" + $espera) | Out-Null
  Reg "-- $c" | Out-Null
  1..3 | ForEach-Object { Reg "   chamada ${_}: $(Q1)" | Out-Null }
  Ssh 'ch-historico' 'clickhouse-client -q "system flush logs"' | Out-Null
  $log = Ssh 'ch-historico' "clickhouse-client --format TSV -q ""select formatDateTime(event_time,'%T'), query_duration_ms, read_rows, formatReadableSize(read_bytes) from system.query_log where type='QueryFinish' and query like '%history_uint%' and query not like '%system.%' and event_time > now() - 40 order by event_time_microseconds limit 6"""
  Reg "   o ClickHouse registrou (hora, ms, linhas lidas, bytes):`n$($log -join "`n")" | Out-Null
}
& "$PSScriptRoot\config-server.ps1" -Desligar | Out-Null
Reg 'investigação terminada: histórico de volta ao PostgreSQL' | Out-Null
[IO.File]::WriteAllText($saida, ($o -join "`n") + "`n", $script:Utf8)
