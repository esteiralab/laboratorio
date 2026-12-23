<#
Consulta rápida do lab 13, só leitura: o que o Zabbix devolve agora para o item de série mais antigo (l13.contador[001]) e para os
6 itens do l13-vivo. Serve para ver, com o histórico apontando para o PostgreSQL ou para o ClickHouse, se a API enxerga o dado.
  .\consultar.ps1                  mostra as linhas na tela
  .\consultar.ps1 -Rotulo M2       põe o rótulo no cabeçalho (e no arquivo consultar-<rótulo>.txt, nas saídas)
Usa o token da variável ESTEIRALAB_LAB13_TOKEN (ps\acesso-api.ps1) e o período de carga-periodo.txt (gravado pelo carga.ps1 -Criar).
#>
param([string]$Rotulo = 'consulta')
. "$PSScriptRoot\lab13-comum.ps1"
$per = Get-Content (Join-Path $script:Saidas 'carga-periodo.txt') -Raw
$fim = [int64]([regex]::Match($per, 'fim=(\d+)').Groups[1].Value)
$saida = New-Object Collections.Generic.List[string]
function Reg([string]$t) { $saida.Add($t); $t }
Reg "== $Rotulo $(Get-Date -Format o)"
$ant = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid'); search = @{ key_ = 'l13.contador[001]' }; limit = 1 })
$antigo = $ant[0].itemid
Reg "item antigo (l13-serie-01 contador 001): $antigo"
$h = @(Invoke-ZbxApi 'history.get' @{ output = 'extend'; history = 3; itemids = @($antigo); time_from = ($fim - 86400); time_till = $fim; limit = 5 })
Reg "history.get do item antigo, 24 h ate o fim da carga: $($h.Count) linhas (limit 5)"
$hv = Get-ZbxId 'host.get' @{ host = 'l13-vivo' } 'hostid'
$vivos = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'key_', 'status', 'lastvalue', 'lastclock', 'value_type'); hostids = @($hv); sortfield = 'itemid' })
foreach ($v in $vivos) {
  $r = @(Invoke-ZbxApi 'history.get' @{ output = 'extend'; history = [int]$v.value_type; itemids = @($v.itemid); sortfield = 'clock'; sortorder = 'DESC'; limit = 3 })
  Reg "vivo $($v.key_) status=$($v.status) lastvalue=$($v.lastvalue) lastclock=$($v.lastclock) | history.get ultimos: $($r.Count) linhas, mais recente clock=$(if ($r.Count) { $r[0].clock } else { '-' })"
}
[IO.File]::WriteAllText((Join-Path $script:Saidas "consultar-$Rotulo.txt"), ($saida -join "`n") + "`n", $script:Utf8)
