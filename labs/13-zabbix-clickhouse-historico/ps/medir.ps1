<#
Medidas do lab 13: disco e as cinco perguntas, com o banco como está agora.
  .\medir.ps1 -Fase pg                  PostgreSQL puro (antes de trocar o histórico)
  .\medir.ps1 -Fase ch                  ClickHouse com o histórico completo (depois da migração; faz OPTIMIZE ... FINAL)
  .\medir.ps1 -Fase pg -SoDisco         só a medida de disco
  .\medir.ps1 -Fase pg -SemGrafico      sem o Q5 (a imagem do gráfico); o padrão inclui, com -UrlGrafico para trocar a URL
As perguntas (todas num período de 30 dias que termina numa hora cheia, de carga-periodo.txt):
  Q1 history.get, 1 item, 24 h        Q2 history.get, 1 item, 30 dias       Q3 history.get, 100 itens, 24 h
  Q4 SQL direto, média e máximo por item, 7 dias, 600 itens              Q5 gráfico do frontend, 24 h e 72 h (imagem)
Frio: reinicia o banco e esvazia o cache do sistema antes de cada uma das 3 repetições. Quente: 1 execução descartada e 5
repetições. O php-fpm NÃO é reiniciado (o "frio" vale para o banco). Saída: medidas-<fase>.csv (pergunta;banco;temp;repetição;ms;linhas),
com ponto decimal, e disco-<fase>.txt.
#>
param([Parameter(Mandatory)][ValidateSet('pg', 'ch')][string]$Fase, [switch]$SoDisco, [switch]$SemGrafico, [switch]$SoGrafico,
      # URL do gráfico simples do frontend 8.0 (visto na rede do navegador, history.php?action=showgraph). Sem o
      # profileIdx/profileIdx2 o chart.php ignora o from/to e desenha só a última hora.
      [string]$UrlGrafico = 'chart.php?from={de}&to={ate}&itemids%5B0%5D={itemid}&type=0&resolve_macros=1&profileIdx=web.item.graph.filter&profileIdx2={itemid}&width=1200&height=300')
. "$PSScriptRoot\lab13-comum.ps1"
$inv = [Globalization.CultureInfo]::InvariantCulture
$vmBanco = if ($Fase -eq 'pg') { 'zabbix-db' } else { 'ch-historico' }
$per = Get-Content (Join-Path $script:Saidas 'carga-periodo.txt') -Raw
$ini = [int64]([regex]::Match($per, 'ini=(\d+)').Groups[1].Value); $fim = [int64]([regex]::Match($per, 'fim=(\d+)').Groups[1].Value)

# itemids dos 600 itens l13-serie (e o arquivo que o ClickHouse lê)
$hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host'); search = @{ host = 'l13-serie-' }; sortfield = 'host' })
$itens = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'key_', 'value_type'); hostids = @($hs.hostid); sortfield = 'itemid' })
$ids = @($itens | ForEach-Object { $_.itemid })
$contadores = @($itens | Where-Object { $_.key_.StartsWith('l13.contador[') } | ForEach-Object { $_.itemid })
if ($ids.Count -ne 600) { Write-Warning "esperava 600 itens l13-serie, achei $($ids.Count)" }
$arqIds = Join-Path $script:Saidas 'itemids-l13.txt'
[IO.File]::WriteAllText($arqIds, ($ids -join "`n") + "`n", $script:Utf8)
if ($Fase -eq 'ch') { Send-Arquivos 'ch-historico' @($arqIds) }

# 1. Disco
if (-not $SoGrafico) {
  $t = [Diagnostics.Stopwatch]::StartNew()
  if ($Fase -eq 'pg') { $disco = Invoke-Remoto -Vm 'zabbix-db' -Arquivo 'medir-pg.sh' -Argumentos @("M-$Fase") }
  else {
    # antes do OPTIMIZE ... FINAL (as partes ainda não se fundiram) e depois dele
    Invoke-Remoto -Vm 'ch-historico' -Arquivo 'medir-ch.sh' -Argumentos @("M-$Fase-antes-do-final", 'nao', '/tmp/l13/itemids-l13.txt') |
      Set-Content (Join-Path $script:Saidas "disco-$Fase-antes-do-final.txt") -Encoding UTF8
    $disco = Invoke-Remoto -Vm 'ch-historico' -Arquivo 'medir-ch.sh' -Argumentos @("M-$Fase", 'final', '/tmp/l13/itemids-l13.txt')
  }
  $disco | Set-Content (Join-Path $script:Saidas "disco-$Fase.txt") -Encoding UTF8
  Add-Tempo "medir-disco-$Fase" ('{0:n0} s' -f $t.Elapsed.TotalSeconds)
  if ($SoDisco) { $disco; return }
}

# 2. Perguntas pela API
$csv = Join-Path $script:Saidas "medidas-$Fase.csv"
if (-not (Test-Path $csv)) { 'pergunta;banco;temp;repeticao;ms;linhas' | Set-Content $csv -Encoding ASCII }
function Add-Linha($q, $temp, $rep, $ms, $linhas) {
  $l = '{0};{1};{2};{3};{4};{5}' -f $q, $Fase, $temp, $rep, ($ms.ToString('0.000', $inv)), $linhas
  [IO.File]::AppendAllText($csv, $l + "`n", $script:Utf8); $l
}
function Invoke-HistoryGet($itemids, [int64]$de, [int64]$ate) {
  $corpo = @{ jsonrpc = '2.0'; id = 1; method = 'history.get'; params = @{ output = 'extend'; history = 3; itemids = @($itemids);
      time_from = $de; time_till = $ate; sortfield = 'clock'; sortorder = 'ASC' } } | ConvertTo-Json -Depth 6 -Compress
  $tok = Get-LabValor -Nome 'ESTEIRALAB_LAB13_TOKEN'
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $r = Invoke-WebRequest -UseBasicParsing -Method Post -Uri ((Get-Zabbix1Url) + '/api_jsonrpc.php') -Headers @{ Authorization = "Bearer $tok" } `
        -ContentType 'application/json-rpc; charset=utf-8' -Body ($script:Utf8.GetBytes($corpo)) -TimeoutSec 300
  $sw.Stop()
  $txt = $script:Utf8.GetString($r.RawContentStream.ToArray())
  if ($txt.Contains('"error"')) { throw "history.get: $($txt.Substring(0, [Math]::Min(300, $txt.Length)))" }
  $n = 0; $p = 0; while (($p = $txt.IndexOf('"clock"', $p)) -ge 0) { $n++; $p += 7 }
  return @{ ms = $sw.Elapsed.TotalMilliseconds; linhas = $n }
}
$perguntas = @(
  @{ q = 'Q1'; ids = @($contadores[0]); de = ($fim - 86400); ate = $fim },
  @{ q = 'Q2'; ids = @($contadores[0]); de = ($fim - 30 * 86400); ate = $fim },
  @{ q = 'Q3'; ids = @($contadores[0..99]); de = ($fim - 86400); ate = $fim })
foreach ($p in $(if ($SoGrafico) { @() } else { $perguntas })) {
  foreach ($rep in 1..3) {
    Invoke-Remoto -Vm $vmBanco -Arquivo 'frio.sh' -Argumentos @($Fase) | Out-Null
    $m = Invoke-HistoryGet $p.ids $p.de $p.ate; Add-Linha $p.q 'frio' $rep $m.ms $m.linhas
  }
  Invoke-HistoryGet $p.ids $p.de $p.ate | Out-Null   # descartada
  foreach ($rep in 1..5) { $m = Invoke-HistoryGet $p.ids $p.de $p.ate; Add-Linha $p.q 'quente' $rep $m.ms $m.linhas }
}
# Q4: direto no banco
$q4 = if ($SoGrafico) { @() } elseif ($Fase -eq 'pg') { Invoke-Remoto -Vm 'zabbix-db' -Arquivo 'medir-q4.sh' -Argumentos @('pg', "$($fim - 7 * 86400)", "$fim") }
      else { Invoke-Remoto -Vm 'ch-historico' -Arquivo 'medir-q4.sh' -Argumentos @('ch', "$($fim - 7 * 86400)", "$fim", '/tmp/l13/itemids-l13.txt') }
foreach ($l in @($q4 | Where-Object { $_ -like 'q4;*' })) {
  $f = $l.Split(';'); Add-Linha 'Q4' $f[2] $f[3] ([double]::Parse($f[4], $inv)) $f[5]
}
# Q5: gráfico (imagem) com sessão de login do frontend
if ($UrlGrafico -and -not $SemGrafico) {
  $senha = Get-LabValor -Nome 'ZABBIX_ADMIN_SENHA' -Opcional; if (-not $senha) { $senha = 'zabbix' }
  $base = Get-Zabbix1Url
  # O login e as imagens vão pelo curl.exe com cookie (o Invoke-WebRequest do 5.1 não guardou a sessão do Zabbix 8.0).
  $jar = Join-Path $script:Saidas 'cookie-zabbix.txt'; Remove-Item $jar -ErrorAction SilentlyContinue
  $cod = (& curl.exe -s -o NUL -w '%{http_code}' -c $jar --data-urlencode 'name=Admin' --data-urlencode "password=$senha" --data-urlencode 'enter=Sign in' "$base/index.php")
  if ($cod -ne '302') { throw "login no frontend falhou (HTTP $cod)" }
  function Get-Imagem([string]$Url) {
    $o = & curl.exe -s -g -b $jar -o (Join-Path $script:Saidas 'ultimo-grafico.bin') -w '%{time_total};%{size_download};%{content_type}' --max-time 300 $Url
    $f = $o.Split(';')
    if ($f[2] -notmatch '^image/png') { throw "o gráfico não veio como imagem (tipo $($f[2]), $($f[1]) bytes): sessão ou URL" }
    return @{ ms = [double]::Parse($f[0], $inv) * 1000; bytes = [int]$f[1] }
  }
  foreach ($janela in @(@{ nome = 'Q5-24h'; h = 24 }, @{ nome = 'Q5-72h'; h = 72 })) {
    # Janela absoluta que termina no fim do histórico gerado (hora local do hospedeiro, que é a do frontend): assim a
    # medida não depende de quantas horas se passaram desde a carga.
    $fmt = 'yyyy-MM-dd HH:mm:ss'
    $de  = [uri]::EscapeDataString([DateTimeOffset]::FromUnixTimeSeconds($fim - $janela.h * 3600).ToLocalTime().ToString($fmt))
    $ate = [uri]::EscapeDataString([DateTimeOffset]::FromUnixTimeSeconds($fim).ToLocalTime().ToString($fmt))
    $u = $UrlGrafico.Replace('{itemid}', $contadores[0]).Replace('{de}', $de).Replace('{ate}', $ate)
    foreach ($rep in 1..3) {
      Invoke-Remoto -Vm $vmBanco -Arquivo 'frio.sh' -Argumentos @($Fase) | Out-Null
      $m = Get-Imagem "$base/$u"; Add-Linha $janela.nome 'frio' $rep $m.ms $m.bytes
    }
    Get-Imagem "$base/$u" | Out-Null   # descartada
    foreach ($rep in 1..5) { $m = Get-Imagem "$base/$u"; Add-Linha $janela.nome 'quente' $rep $m.ms $m.bytes }
    Copy-Item (Join-Path $script:Saidas 'ultimo-grafico.bin') (Join-Path $script:Saidas "grafico-$($janela.nome)-$Fase.png") -Force
  }
}
Add-Tempo "medir-$Fase" "medidas em $csv"
