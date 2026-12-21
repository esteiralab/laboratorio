<#
Medidas de uma queda do gp-proxy-01, a partir do tempos.csv, dos CSVs do coletar.ps1 e do history.get.
  .\medir.ps1 -Rotulo A1                    usa as linhas "queda-cair" e "queda-voltar" com nota "A1 ..."
  .\medir.ps1 -Rotulo A1 -Fim '2026-12-02 10:40'
Marcas (segundos desde T0): T1 proxy Offline; T2 nenhum host do grupo no gp-proxy-01; T3 primeiro valor novo
(clock > T0) de cada host que estava no gp-proxy-01; T4 volta; T5 proxy Online; T6 primeiro host de volta ao
gp-proxy-01 (rebalanceamento) e a divisão no fim da observação.
Perda (por host, history.get): na janela [T0 - 60 s, max(T3) + 120 s], valores esperados (1 a cada 10 s por
item) contra os que existem, e o maior buraco entre dois clocks seguidos. Atraso (chegadas.csv): "visto"
menos clock, nos valores com clock na mesma janela. Dobro: dois valores do mesmo item com clock a menos de
5 s, de T0 - 60 s até o fim.
Saída: o resumo na tela e em medir-<rótulo>.txt, e o detalhe por host em csv\medir-<rótulo>.csv.
#>
param([Parameter(Mandatory)][string]$Rotulo, [datetime]$Fim)
. "$PSScriptRoot\lab12-comum.ps1"
$dir = Join-Path $script:Saidas 'csv'

$tempos = @(Get-Content (Join-Path $script:Saidas 'tempos.csv') -Encoding UTF8 | ForEach-Object { $c = $_.Split(';', 3); [pscustomobject]@{ hora = [datetime]$c[0]; rotulo = $c[1]; nota = $c[2] } })
$cair = @($tempos | Where-Object { $_.rotulo -eq 'queda-cair' -and $_.nota -like "$Rotulo *" }) | Select-Object -Last 1
$voltar = @($tempos | Where-Object { $_.rotulo -eq 'queda-voltar' -and $_.nota -like "$Rotulo *" }) | Select-Object -Last 1
if (-not $cair) { throw "sem queda-cair para $Rotulo no tempos.csv" }
$T0 = ConvertTo-Epoch $cair.hora
$T4 = if ($voltar) { ConvertTo-Epoch $voltar.hora } else { $null }
if (-not $Fim) {
  $prox = @($tempos | Where-Object { $_.rotulo -eq 'queda-cair' -and $_.hora -gt $cair.hora }) | Select-Object -First 1
  $Fim = if ($prox) { $prox.hora.AddSeconds(-30) } else { Get-Date }
}
$TF = ConvertTo-Epoch $Fim

$linhas = @(Import-Csv (Join-Path $dir 'coletar.csv') -Delimiter ';' | Where-Object { $_.epoch -and [double]$_.epoch -ge ($T0 - 120) -and [double]$_.epoch -le $TF -and -not $_.erro })
function Find-Primeira([double]$Desde, [scriptblock]$Cond) { @($linhas | Where-Object { [double]$_.epoch -ge $Desde } | Where-Object $Cond) | Select-Object -First 1 }
$antes = @($linhas | Where-Object { [double]$_.epoch -lt $T0 }) | Select-Object -Last 1
$l1 = Find-Primeira $T0 { $_.p1 -eq '1' }
$l2 = Find-Primeira $T0 { [int]$_.g_p1 -eq 0 }
$l2a = Find-Primeira $T0 { $antes -and [int]$_.g_p1 -lt [int]$antes.g_p1 }
$l5 = if ($T4) { Find-Primeira $T4 { $_.p1 -eq '2' } } else { $null }
$l6 = if ($l5) { Find-Primeira ([double]$l5.epoch) { [int]$_.g_p1 -gt 0 } } else { $null }
$ultima = $linhas | Select-Object -Last 1
function Get-Seg($l, [double]$Base = $T0) { if ($l) { '{0:n1}' -f ([double]$l.epoch - $Base) } else { '-' } }

# Quem estava no gp-proxy-01 em T0 (atribuicoes.csv).
$estavaP1 = @{}
foreach ($a in @(Import-Csv (Join-Path $dir 'atribuicoes.csv') -Delimiter ';' | Where-Object { [double]$_.epoch -lt $T0 })) { $estavaP1[$a.host] = ($a.para -eq 'gp-proxy-01') }
$movidos = @($estavaP1.Keys | Where-Object { $estavaP1[$_] })

$itens = @(Import-Csv (Join-Path $dir 'itens.csv') -Delimiter ';')
$itemHost = @{}; $itemTipo = @{}; foreach ($i in $itens) { $itemHost[$i.itemid] = $i.host; $itemTipo[$i.itemid] = $i.tipo }

# Chegadas (visto) dos valores com clock a partir de T0 - 60.
$cheg = @(Import-Csv (Join-Path $dir 'chegadas.csv') -Delimiter ';' | Where-Object { [double]$_.clock -ge ($T0 - 60) -and [double]$_.clock -le $TF })
$T3 = @{}
$chegItem = @{}
foreach ($c in $cheg) {
  if (-not $chegItem.ContainsKey($c.itemid)) { $chegItem[$c.itemid] = New-Object 'System.Collections.Generic.List[object]' }
  $chegItem[$c.itemid].Add($c)
  if ([double]$c.clock -le $T0) { continue }
  $h = $itemHost[$c.itemid]; if (-not $h) { continue }
  if (-not $T3.ContainsKey($h) -or [double]$c.visto -lt $T3[$h]) { $T3[$h] = [double]$c.visto }
}
$t3Movidos = @($movidos | Where-Object { $T3.ContainsKey($_) } | ForEach-Object { $T3[$_] - $T0 })
$fimPerda = if ($t3Movidos.Count) { $T0 + ($t3Movidos | Measure-Object -Maximum).Maximum + 120 } else { [Math]::Min($TF, $T0 + 600) }
$iniPerda = $T0 - 60

# Histórico completo da janela (o que de fato ficou gravado).
$hist = @(Invoke-ZbxApi 'history.get' @{ output = @('itemid', 'clock', 'ns'); history = 3; itemids = @($itens.itemid); time_from = [long]$iniPerda; time_till = [long]$TF; sortfield = 'clock'; sortorder = 'ASC' })
$porItem = @{}; foreach ($v in $hist) { if (-not $porItem.ContainsKey($v.itemid)) { $porItem[$v.itemid] = New-Object 'System.Collections.Generic.List[double]' }; $porItem[$v.itemid].Add([double]$v.clock + [double]$v.ns / 1e9) }

$det = New-Object 'System.Collections.Generic.List[object]'
foreach ($i in $itens) {
  $cl = if ($porItem.ContainsKey($i.itemid)) { $porItem[$i.itemid].ToArray() } else { @() }
  $naJanela = @($cl | Where-Object { $_ -ge $iniPerda -and $_ -le $fimPerda })
  $buraco = 0.0
  $bordas = @($iniPerda) + $naJanela + @($fimPerda)
  for ($k = 1; $k -lt $bordas.Count; $k++) { $buraco = [Math]::Max($buraco, $bordas[$k] - $bordas[$k - 1]) }
  $esperados = [Math]::Floor(($fimPerda - $iniPerda) / 10)
  $dobros = 0; for ($k = 1; $k -lt $cl.Count; $k++) { if ($cl[$k] - $cl[$k - 1] -lt 5) { $dobros++ } }
  $doItem = if ($chegItem.ContainsKey($i.itemid)) { $chegItem[$i.itemid].ToArray() } else { @() }
  $atrasos = @($doItem | Where-Object { $_.itemid -eq $i.itemid -and [double]$_.clock -ge $T0 -and [double]$_.clock -le $fimPerda } | ForEach-Object { [double]$_.visto - [double]$_.clock })
  $det.Add([pscustomobject]@{
      host = $i.host; chave = $i.chave; tipo = $i.tipo; movido = [bool]($estavaP1[$i.host])
      esperados = $esperados; gravados = $naJanela.Count; perda = [Math]::Max(0, $esperados - $naJanela.Count)
      maior_buraco_s = [Math]::Round($buraco, 1); dobros = $dobros
      atraso_max_s = if ($atrasos.Count) { [Math]::Round(($atrasos | Measure-Object -Maximum).Maximum, 1) } else { $null }
      t3_s = if ($T3.ContainsKey($i.host)) { [Math]::Round($T3[$i.host] - $T0, 1) } else { $null }
    })
}
$det | Export-Csv (Join-Path $dir "medir-$Rotulo.csv") -Delimiter ';' -NoTypeInformation -Encoding UTF8

function Get-Mediana([double[]]$x) { if (-not $x.Count) { return $null }; $s = @($x | Sort-Object); if ($s.Count % 2) { $s[[int][Math]::Floor($s.Count / 2)] } else { ($s[$s.Count / 2 - 1] + $s[$s.Count / 2]) / 2 } }
$res = New-Object 'System.Collections.Generic.List[string]'
$res.Add("== $Rotulo ($($cair.nota)); T0 $($cair.hora.ToString('dd/MM HH:mm:ss')); fim da observação $($Fim.ToString('HH:mm:ss'))")
$res.Add("antes: $(if ($antes) { "gp-proxy-01 $($antes.g_p1) hosts, gp-proxy-02 $($antes.g_p2), grupo $($antes.grupo)" } else { 'sem linha do coletar antes de T0' }); no gp-proxy-01 em T0: $($movidos.Count) hosts")
$res.Add("T1 Offline: $(Get-Seg $l1) s | T2 início da troca: $(Get-Seg $l2a) s, troca completa: $(Get-Seg $l2) s | grupo em T2: $(if ($l2) { $l2.grupo } else { '-' })")
foreach ($tipo in 'pas', 'at') {
  $hostsT3 = @($movidos | Where-Object { $_ -like "l12-$tipo-*" -and $T3.ContainsKey($_) } | ForEach-Object { $T3[$_] - $T0 })
  if ($hostsT3.Count) { $res.Add(("T3 ({0}, {1} hosts movidos): mínimo {2:n1} s, mediana {3:n1} s, máximo {4:n1} s" -f $tipo, $hostsT3.Count, ($hostsT3 | Measure-Object -Minimum).Minimum, (Get-Mediana $hostsT3), ($hostsT3 | Measure-Object -Maximum).Maximum)) }
}
foreach ($tipo in 'pas', 'at', 'fixo') {
  foreach ($mov in $true, $false) {
    $g = @($det | Where-Object { $_.tipo -eq $tipo -and $_.movido -eq $mov })
    if (-not $g.Count) { continue }
    $atr = @($g | Where-Object { $null -ne $_.atraso_max_s } | ForEach-Object { $_.atraso_max_s })
    $res.Add(('{0} {1} ({2} itens): perda {3} de {4} valores; maior buraco: mediana {5:n0} s, máximo {6:n0} s; atraso máximo por item: mediana {7}, máximo {8}; dobros {9}' -f
        $tipo, $(if ($mov) { 'movidos' } else { 'não movidos' }), $g.Count, ($g | Measure-Object perda -Sum).Sum, ($g | Measure-Object esperados -Sum).Sum,
        (Get-Mediana @($g.maior_buraco_s)), ($g | Measure-Object maior_buraco_s -Maximum).Maximum,
        $(if ($atr.Count) { '{0:n1} s' -f (Get-Mediana $atr) } else { '-' }), $(if ($atr.Count) { '{0:n1} s' -f ($atr | Measure-Object -Maximum).Maximum } else { '-' }),
        ($g | Measure-Object dobros -Sum).Sum))
  }
}
if ($T4) {
  $res.Add("T4 volta: $('{0:n1}' -f ($T4 - $T0)) s após T0 | T5 Online: $(Get-Seg $l5 $T4) s após T4 | T6 primeiro host de volta: $(if ($l6) { '{0:n1} s após T5' -f ([double]$l6.epoch - [double]$l5.epoch) } else { 'não houve até o fim' })")
}
$res.Add("fim: gp-proxy-01 $($ultima.g_p1) hosts, gp-proxy-02 $($ultima.g_p2), grupo $($ultima.grupo), às $($ultima.hora)")
$res | ForEach-Object { $_ }
[IO.File]::WriteAllText((Join-Path $script:Saidas "medir-$Rotulo.txt"), (($res -join "`n") + "`n"), $script:Utf8)
