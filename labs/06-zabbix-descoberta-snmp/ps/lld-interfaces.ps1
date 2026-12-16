<#
.SYNOPSIS
  LLD de interfaces do artigo 6 (L1 a L4), medido e registrado em bordas-L.txt.

.DESCRIPTION
  L1  interfaces descobertas e filtradas, itens e gatilhos por interface
  L2  interface nova (vlan10 sobre a ether2 do sw-core-01): tempo até os itens e o primeiro dado
  L3  a vlan10 sai: o que acontece com os itens (recursos perdidos)
  L4  descrição da porta (comment da ether3 do sw-acesso-01, que vira o ifAlias) e o nome dos itens
#>
param([ValidateSet('L1', 'L2', 'L3', 'L4')][string[]]$Passos = @('L1', 'L2', 'L3', 'L4'))
. "$PSScriptRoot\lab06-comum.ps1"
function L([string]$t) { Write-Borda 'L' $t }
function Get-ItensIf([string]$h, [string]$filtro) {
    return @(Invoke-ZbxApi 'item.get' @{ hostids = @((Get-HostId $h)); output = @('itemid', 'key_', 'name', 'status', 'flags', 'lastclock', 'lastvalue'); selectItemDiscovery = @('status', 'ts_disable', 'ts_delete'); search = @{ name = $filtro } })
}

if ('L1' -in $Passos) {
    foreach ($h in 'sw-core-01', 'sw-acesso-01') {
        $it = @(Invoke-ZbxApi 'item.get' @{ hostids = @((Get-HostId $h)); output = @('name', 'flags'); search = @{ key_ = 'net.if' } } | Where-Object flags -eq '4')
        $ifs = @($it | ForEach-Object { if ($_.name -match '^Interface ([^(]+)\(') { $Matches[1] } } | Sort-Object -Unique)
        $tr = @(Invoke-ZbxApi 'trigger.get' @{ hostids = @((Get-HostId $h)); output = @('description', 'flags'); filter = @{ flags = 4 } })
        L "L1 $h`: interfaces descobertas: $($ifs -join ', '); itens de interface: $($it.Count) ($([math]::Round($it.Count / [math]::Max(1, $ifs.Count), 1)) por interface); gatilhos descobertos: $($tr.Count)"
    }
    L 'L1 lo: fora pelo filtro {$NET.IF.IFNAME.NOT_MATCHES} do template'
}
if ('L2' -in $Passos) {
    $h = 'sw-core-01'
    Invoke-Chr $h '/interface vlan add name=vlan10 vlan-id=10 interface=ether2' | Out-Null; $t = Get-Date; L 'L2 vlan10 criada na ether2 do sw-core-01'
    $s = Wait-Ate { @(Get-ItensIf $h 'vlan10').Count -gt 0 } 600 5 $t; L "L2 itens da vlan10 criados em: $s s ($(@(Get-ItensIf $h 'vlan10').Count) itens)"
    $s = Wait-Ate { @(Get-ItensIf $h 'vlan10' | Where-Object { $_.lastclock -ne '0' }).Count -gt 0 } 600 5 $t; L "L2 primeiro dado da vlan10 em: $s s"
    $s = Wait-Ate { @(Get-ItensIf $h 'vlan10(): Bits' | Where-Object { $_.lastclock -ne '0' }).Count -gt 0 } 600 5 $t; L "L2 primeiro dado de trafego da vlan10 em: $s s"
}
if ('L3' -in $Passos) {
    $h = 'sw-core-01'
    Invoke-Chr $h '/interface vlan remove [find name=vlan10]' | Out-Null; $t = Get-Date; L 'L3 vlan10 apagada no sw-core-01'
    $s = Wait-Ate { @(Get-ItensIf $h 'vlan10' | Where-Object { $_.itemDiscovery.status -ne '0' -or $_.status -eq '1' }).Count -gt 0 } 600 5 $t
    $i = @(Get-ItensIf $h 'vlan10')
    L "L3 itens marcados como perdidos em: $s s; status dos itens: $(($i | Group-Object status | ForEach-Object { "status $($_.Name) x$($_.Count)" }) -join ', ')"
    $i | Select-Object -First 1 | ForEach-Object { L ("L3 exemplo: {0}; descoberta {1}" -f $_.name, ($_.itemDiscovery | ConvertTo-Json -Compress)) }
}
if ('L4' -in $Passos) {
    $h = 'sw-acesso-01'
    Invoke-Chr $h '/interface set ether3 comment=porta-impressora' | Out-Null; $t = Get-Date; L 'L4 comment=porta-impressora na ether3 do sw-acesso-01'
    $s = Wait-Ate { @(Get-ItensIf $h 'porta-impressora').Count -gt 0 } 600 5 $t
    L "L4 nome dos itens mudou em: $s s; exemplo: $(@(Get-ItensIf $h 'porta-impressora')[0].name)"
}
