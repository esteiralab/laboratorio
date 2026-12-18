<#
Cadastros de carga do lab 11, sempre no grupo "Carga lab 11" e com o prefixo l11-.
  .\carga.ps1 Criar                              3 hosts l11-serie-01..03, 100 itens trapper cada (l11.valor[NNN])
  .\carga.ps1 Contar                             hosts e itens do grupo
  .\carga.ps1 Historico -Chave 'l11.valor[001]' -NomeHost l11-serie-01 -Dias 3d
                                                 muda o período de histórico de um item (borda B1)
  .\carga.ps1 ApagarItem -Chave 'l11.valor[100]' -NomeHost l11-serie-03
                                                 apaga um item (borda B2)
  .\carga.ps1 Apagar                             apaga os hosts l11- (o grupo sai pelo frontend: o token
                                                 de automação não tem hostgroup.delete)
Os hosts são cadastros, não máquinas: o histórico deles nasce por SQL (vm/gerar-historico.sql).
#>
param(
  [Parameter(Mandatory)][ValidateSet('Criar', 'Contar', 'Historico', 'ApagarItem', 'Apagar')][string]$Acao,
  [int]$Hosts = 3,
  [int]$Itens = 100,
  [string]$Chave,
  [string]$NomeHost,
  [string]$Dias
)
. "$PSScriptRoot\lab11-comum.ps1"

$g = Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid'
if (-not $g -and $Acao -eq 'Criar') { $g = (Invoke-ZbxApi 'hostgroup.create' @{ name = $script:Grupo }).groupids[0] }

function Get-ItemL11([string]$H, [string]$K) {
  if ($H -notlike 'l11-*') { throw "host fora do prefixo: $H" }
  $hid = Get-ZbxId 'host.get' @{ host = $H } 'hostid'
  if (-not $hid) { throw "host não existe: $H" }
  $it = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'key_', 'history'); hostids = @($hid); filter = @{ key_ = $K } })
  if ($it.Count -ne 1) { throw "item não encontrado: $H $K" }
  return $it[0]
}

switch ($Acao) {
  'Criar' {
    $criados = 0
    foreach ($n in 1..$Hosts) {
      $nome = 'l11-serie-{0:d2}' -f $n
      $h = Get-ZbxId 'host.get' @{ host = $nome } 'hostid'
      if (-not $h) { $h = (Invoke-ZbxApi 'host.create' @{ host = $nome; groups = @(@{ groupid = $g }) }).hostids[0] }
      $existentes = @(Invoke-ZbxApi 'item.get' @{ output = @('key_'); hostids = @($h) } | ForEach-Object { $_.key_ })
      $novos = @(1..$Itens | ForEach-Object { 'l11.valor[{0:d3}]' -f $_ } | Where-Object { $_ -notin $existentes } | ForEach-Object {
          @{ hostid = $h; name = "Série $_"; key_ = $_; type = 2; value_type = 3; history = '90d'; trends = '365d' } })
      if ($novos.Count) { Invoke-ZbxApi 'item.create' $novos | Out-Null; $criados += $novos.Count }
    }
    Add-Tempo 'carga-criar' "$Hosts hosts l11-serie, $criados itens trapper criados"
  }
  'Contar' {
    if (-not $g) { 'grupo não existe'; return }
    $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid'); groupids = @($g) })
    $it = Invoke-ZbxApi 'item.get' @{ countOutput = $true; groupids = @($g) }
    "grupo '$($script:Grupo)': $($hs.Count) hosts, $it itens"
  }
  'Historico' {
    if (-not $Dias) { throw 'Falta -Dias (ex.: 3d)' }
    $it = Get-ItemL11 $NomeHost $Chave
    Invoke-ZbxApi 'item.update' @{ itemid = $it.itemid; history = $Dias } | Out-Null
    Add-Tempo 'carga-historico' "$NomeHost $Chave (itemid $($it.itemid)): histórico $($it.history) -> $Dias"
  }
  'ApagarItem' {
    $it = Get-ItemL11 $NomeHost $Chave
    Invoke-ZbxApi 'item.delete' @($it.itemid) | Out-Null
    Add-Tempo 'carga-apagar-item' "$NomeHost $Chave (itemid $($it.itemid)) apagado"
  }
  'Apagar' {
    if (-not $g) { 'grupo não existe; nada a apagar'; return }
    $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host'); groupids = @($g) } | Where-Object { $_.host -like 'l11-*' })
    if ($hs.Count) { Invoke-ZbxApi 'host.delete' @($hs.hostid) | Out-Null }
    Add-Tempo 'carga-apagar' "$($hs.Count) hosts l11- apagados; o grupo sai pelo frontend"
  }
}
