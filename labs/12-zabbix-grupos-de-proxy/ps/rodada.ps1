<#
Roda uma sequência de quedas do gp-proxy-01 sem ninguém olhando, com o coletar.ps1 ligado à parte.
  .\rodada.ps1 -Quedas 'A1:servico','A2:servico','A3:servico' -Failover 1m
  .\rodada.ps1 -Quedas 'B1:vm','B2:rede' -Failover 1m
  .\rodada.ps1 -Quedas 'C1:servico','C2:servico','C3:servico' -Failover 10s
Para cada queda: espera o grupo Online e a divisão 12/12 (até -EsperaDivisaoMin); derruba (queda.ps1); espera
os hosts saírem do gp-proxy-01 e mais -FolgaS; volta; observa até -ObservaMin (padrão 12 min com 1m e
3 min com 10s; para antes se a divisão voltar a 12/12 e ficar assim 30 s); roda o medir.ps1.
No modo rede: 20 s depois do corte, se o server ainda recebe do proxy (lastaccess andando), corta também
as conexões abertas (rede-ct) e registra (R6). Um print da tela de proxies é tirado com os hosts já movidos
quando -Print aponta o prints.ps1.
#>
param(
  [Parameter(Mandatory)][string[]]$Quedas,
  [ValidateSet('1m', '10s')][string]$Failover = '1m',
  [int]$FolgaS = 30,
  [double]$ObservaMin = 0,
  [int]$EsperaDivisaoMin = 15,
  [string]$Print
)
. "$PSScriptRoot\lab12-comum.ps1"
if (-not $ObservaMin) { $ObservaMin = if ($Failover -eq '1m') { 12 } else { 3 } }
$log = Join-Path $script:Saidas 'rodada.log'
function Write-Log([string]$t) { $l = '{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $t; [IO.File]::AppendAllText($log, $l + "`n", $script:Utf8); $l }

function Get-Situacao {
  $g = (@(Invoke-ZbxApi 'proxygroup.get' @{ output = @('state', 'failover_delay'); filter = @{ name = @($script:GrupoProxy) } }))[0]
  $ps = @(Invoke-ZbxApi 'proxy.get' @{ output = @('proxyid', 'name', 'state', 'lastaccess'); filter = @{ name = @($script:Proxies.Keys) } })
  $p1 = (@($ps | Where-Object { $_.name -eq 'gp-proxy-01' }))[0]
  $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('assigned_proxyid', 'monitored_by', 'status'); search = @{ host = 'l12-' }; startSearch = $true } | Where-Object { $_.monitored_by -eq '2' -and $_.status -eq '0' })
  [pscustomobject]@{ grupo = $g.state; failover = $g.failover_delay; p1 = $p1.state; p1ultimo = [long]$p1.lastaccess
    nP1 = @($hs | Where-Object { $_.assigned_proxyid -eq $p1.proxyid }).Count; total = $hs.Count }
}
function Wait-Ate([scriptblock]$Cond, [double]$MaxS) {
  $fim = (Get-Date).AddSeconds($MaxS)
  while ((Get-Date) -lt $fim) { try { $s = Get-Situacao; if (& $Cond $s) { return $s } } catch { }; Start-Sleep 2 }
  return $null
}

$s = Get-Situacao
if ($s.failover -ne $Failover) { & "$PSScriptRoot\carga.ps1" -Acao Failover -Valor $Failover | Out-Null; Write-Log "failover de $($s.failover) para $Failover" }
foreach ($q in $Quedas) {
  $rotulo, $modo = $q.Split(':')
  $metade = [Math]::Floor($s.total / 2)
  $ok = Wait-Ate { param($x) $x.grupo -eq '3' -and $x.p1 -eq '2' -and $x.nP1 -eq $metade } ($EsperaDivisaoMin * 60)
  $s = Get-Situacao
  Write-Log "$rotulo ($modo, $Failover): antes grupo $($s.grupo), gp-proxy-01 estado $($s.p1) com $($s.nP1) de $($s.total)$(if (-not $ok) { ' (NÃO voltou a dividir em ' + $EsperaDivisaoMin + ' min; segue assim)' })"
  & "$PSScriptRoot\queda.ps1" -Modo $modo -Acao cair -Rotulo $rotulo | ForEach-Object { Write-Log "  $_" } | Out-Null
  $t0 = Get-Date
  if ($modo -eq 'rede') {
    Start-Sleep 20
    $u = (Get-Situacao).p1ultimo
    $proxyLog = Invoke-Remoto 'gp-proxy-01' 'tail -n 6 /var/log/zabbix/zabbix_proxy.log' 2>&1 | Out-String
    Write-Log "  rede: lastaccess do gp-proxy-01 $(if ($u -gt [DateTimeOffset]::new($t0).ToUnixTimeSeconds() + 3) { 'AINDA ANDA' } else { 'parado' }) ($u); log do proxy:`n$proxyLog"
    if ($u -gt [DateTimeOffset]::new($t0).ToUnixTimeSeconds() + 3) {
      & "$PSScriptRoot\queda.ps1" -Modo rede-ct -Acao cair -Rotulo "$rotulo-ct" | ForEach-Object { Write-Log "  $_" } | Out-Null
    }
  }
  $movido = Wait-Ate { param($x) $x.nP1 -eq 0 } 600
  Write-Log "  hosts fora do gp-proxy-01: $(if ($movido) { '{0:n0} s após T0' -f ((Get-Date) - $t0).TotalSeconds } else { 'NÃO em 10 min' })"
  if ($Print -and $movido) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Print "http://zabbix.esteiralab.test/zabbix.php?action=proxy.list|10-$rotulo-queda-proxies.png" "http://zabbix.esteiralab.test/zabbix.php?action=proxygroup.list|11-$rotulo-queda-grupo.png" | ForEach-Object { Write-Log "  print $_" } | Out-Null
  }
  Start-Sleep $FolgaS
  if ($modo -eq 'rede') {
    Write-Log "  rede, antes da volta: $((Invoke-Remoto 'gp-proxy-01' 'echo "fila no SQLite do proxy: $(sqlite3 /var/lib/zabbix/zabbix_proxy.db "select count(*) from proxy_history")"; tail -n 4 /var/log/zabbix/zabbix_proxy.log' 2>&1 | Out-String))"
  }
  & "$PSScriptRoot\queda.ps1" -Modo $modo -Acao voltar -Rotulo $rotulo | ForEach-Object { Write-Log "  $_" } | Out-Null
  $t4 = Get-Date
  $fimObs = $t4.AddMinutes($ObservaMin); $desde = $null
  while ((Get-Date) -lt $fimObs) {
    try { $x = Get-Situacao } catch { Start-Sleep 2; continue }
    if ($x.grupo -eq '3' -and $x.p1 -eq '2' -and $x.nP1 -eq $metade) { if (-not $desde) { $desde = Get-Date } elseif (((Get-Date) - $desde).TotalSeconds -ge 30) { break } } else { $desde = $null }
    Start-Sleep 2
  }
  $x = Get-Situacao
  Write-Log "  fim da observação $('{0:n0}' -f ((Get-Date) - $t4).TotalSeconds) s após T4: grupo $($x.grupo), gp-proxy-01 estado $($x.p1) com $($x.nP1) de $($x.total)"
  Start-Sleep 5
  try { & "$PSScriptRoot\medir.ps1" -Rotulo $rotulo | ForEach-Object { Write-Log "  $_" } | Out-Null } catch { Write-Log "  medir falhou: $($_.Exception.Message)" }
  $s = Get-Situacao
}
Write-Log "rodada encerrada: $($Quedas -join ', ')"
$global:LASTEXITCODE = 0
