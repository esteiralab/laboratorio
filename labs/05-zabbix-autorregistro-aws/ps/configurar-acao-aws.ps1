<#
.SYNOPSIS
  Cria (ou atualiza) o grupo Ambiente/AWS e a ação "Autorregistro: ambiente AWS".

.DESCRIPTION
  A ação soma grupo e tag ao host que a ação "Autorregistro: Linux" (artigo 4) cria. Ela só
  roda quando as DUAS condições valem (evaltype 1 = E):
    - metadado contém amb=aws (condição 24, operador 2);
    - o pedido chegou pelo proxy proxy-aws (condição 20, operador 0, valor = proxyid).
  O metadado vai em texto claro e é escrito por quem configura o agente: uma máquina de casa que
  diga amb=aws não ganha o grupo da AWS (teste B6).

  As quatro ações do artigo 4 e a PSK global não mudam. No fim, mostra o modo do autorregistro
  (deve continuar "só PSK").

  -Remover apaga a ação (o grupo fica, vazio): usado pelo remover-proxy.ps1.

.EXAMPLE
  .\configurar-acao-aws.ps1
#>
param([switch]$Remover)
. "$PSScriptRoot\aws-comum.ps1"

$nomeAcao = 'Autorregistro: ambiente AWS'
$existe = @(Invoke-ZbxApi 'action.get' @{ filter = @{ name = @($nomeAcao); eventsource = 2 }; output = @('actionid') })

if ($Remover) {
    if ($existe.Count -gt 0) {
        Invoke-ZbxApi 'action.delete' @($existe[0].actionid) | Out-Null
        Write-Host "ação apagada: $nomeAcao"
    } else { Write-Host "ação não existe: $nomeAcao" }
    return
}

$proxyid = Get-ProxyId
if (-not $proxyid) { throw 'O proxy proxy-aws não está cadastrado (rode o registrar-proxy.ps1 antes).' }

$g = @(Invoke-ZbxApi 'hostgroup.get' @{ filter = @{ name = @('Ambiente/AWS') }; output = @('groupid') })
$groupid = if ($g.Count -gt 0) { $g[0].groupid } else { (Invoke-ZbxApi 'hostgroup.create' @{ name = 'Ambiente/AWS' }).groupids[0] }
Write-Host "grupo: Ambiente/AWS (id $groupid)"

# Condição 24 = metadado (2 = contém); 20 = proxy (0 = igual). Operação 4 = grupo; 13 = tags.
$filtro = @{
    evaltype   = 1
    conditions = @(
        @{ conditiontype = 24; operator = 2; value = 'amb=aws' },
        @{ conditiontype = 20; operator = 0; value = "$proxyid" }
    )
}
$operacoes = @(
    @{ operationtype = 4; opgroup = @(@{ groupid = $groupid }) },
    @{ operationtype = 13; optag = @(@{ tag = 'ambiente'; value = 'aws' }) }
)
if ($existe.Count -gt 0) {
    Invoke-ZbxApi 'action.update' @{ actionid = $existe[0].actionid; status = 0; filter = $filtro; operations = $operacoes } | Out-Null
    Write-Host "ação atualizada: $nomeAcao"
} else {
    Invoke-ZbxApi 'action.create' @{ name = $nomeAcao; eventsource = 2; status = 0; filter = $filtro; operations = $operacoes } | Out-Null
    Write-Host "ação criada: $nomeAcao"
}

$todas = @(Invoke-ZbxApi 'action.get' @{ filter = @{ eventsource = 2 }; output = @('name', 'status'); selectFilter = 'extend' })
foreach ($a in $todas | Sort-Object name) {
    $conds = ($a.filter.conditions | ForEach-Object { "{0}/{1}/{2}" -f $_.conditiontype, $_.operator, $_.value }) -join ' E '
    Write-Host ("  {0} (status {1}): {2}" -f $a.name, $a.status, $conds)
}
$ar = Invoke-ZbxApi 'autoregistration.get' @{ output = @('tls_accept') }
$modos = @{ '1' = 'só sem criptografia'; '2' = 'só PSK'; '3' = 'sem criptografia e PSK' }
Write-Host "autorregistro: $($modos["$($ar.tls_accept)"])"
