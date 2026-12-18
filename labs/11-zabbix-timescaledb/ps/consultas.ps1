<#
Consultas de histórico pela API (history.get), do Windows, com as mesmas janelas do vm/consultas.sh.
  .\consultas.ps1 -Fase pg -Fim <epoch> [-Rodadas 5]
  q1: 1 item, últimas 24 h; q2: 1 item, últimos 7 dias; q4: os 300 itens, últimas 2 h.
  (a q3, média de 300 itens num dia, não existe como chamada da API: fica só no SQL)
Grava "fase;consulta;rodada;ms;valores" em consultas-api.csv nas saídas.
#>
param([Parameter(Mandatory)][string]$Fase, [Parameter(Mandatory)][long]$Fim, [int]$Rodadas = 5)
. "$PSScriptRoot\lab11-comum.ps1"

$g = Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid'
$itens = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'key_'); groupids = @($g); search = @{ key_ = 'l11.valor[' }; sortfield = 'itemid' })
$h1 = Get-ZbxId 'host.get' @{ host = 'l11-serie-01' } 'hostid'
$um = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid'); hostids = @($h1); filter = @{ key_ = 'l11.valor[001]' } })[0].itemid
$consultas = [ordered]@{
  q1 = @{ history = 3; itemids = @($um); time_from = $Fim - 86400; time_till = $Fim - 1; sortfield = 'clock'; output = 'extend' }
  q2 = @{ history = 3; itemids = @($um); time_from = $Fim - 7 * 86400; time_till = $Fim - 1; sortfield = 'clock'; output = 'extend' }
  q4 = @{ history = 3; itemids = @($itens.itemid); time_from = $Fim - 7200; time_till = $Fim - 1; output = 'extend' }
}
$csv = Join-Path $script:Saidas 'consultas-api.csv'
foreach ($q in $consultas.Keys) {
  foreach ($r in 1..$Rodadas) {
    $t = [Diagnostics.Stopwatch]::StartNew()
    $res = @(Invoke-ZbxApi 'history.get' $consultas[$q])
    $ms = [Math]::Round($t.Elapsed.TotalMilliseconds, 1)
    $linha = '{0};{1};{2};{3};{4}' -f $Fase, $q, $r, $ms.ToString([Globalization.CultureInfo]::InvariantCulture), $res.Count
    [IO.File]::AppendAllText($csv, $linha + "`n", $script:Utf8)
    $linha
  }
}
