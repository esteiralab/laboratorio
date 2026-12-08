<#
.SYNOPSIS
  Confere pela CLI que a AWS do laboratório ficou vazia depois do "tofu destroy".

.DESCRIPTION
  Em sa-east-1, conta o que ainda existe e cobraria (ou que sobrou do laboratório):
    instâncias não terminadas, volumes, security groups além do "default", pares de chaves,
    IPs elásticos, interfaces de rede e snapshots da própria conta.
  Depois tenta listar instâncias em us-east-1, o que a política deve negar.
  Imprime só contagens e IDs de recurso (sem IP e sem número da conta). Código 1 se sobrar algo.

.EXAMPLE
  .\conferir-aws-vazia.ps1
#>
param([string]$Pasta)
. "$PSScriptRoot\aws-comum.ps1"
if (-not $Pasta) { $Pasta = $script:Pasta05 }   # padrão: saidas\artigo-05 na raiz do repositório
if (-not (Test-Path -LiteralPath $Pasta)) { New-Item -ItemType Directory -Path $Pasta | Out-Null }

function Get-Contagem([string]$Nome, [string[]]$ArgsAws) {
    $ErrorActionPreference = 'Continue'
    $out = & $script:AwsLab aws @ArgsAws '--output' 'text' 2>&1
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $ids = @((@($out) | ForEach-Object { "$_" }) -join "`n" -split '\s+' | Where-Object { $_ -ne '' -and $_ -ne 'None' })
    if ($codigo -ne 0) { return @{ nome = $Nome; n = -1; ids = 'ERRO na consulta' } }
    return @{ nome = $Nome; n = $ids.Count; ids = ($ids -join ' ') }
}

# Filtros entre aspas simples: no PowerShell 5.1, a crase e as aspas duplas quebram o JMESPath (erro 3 do artigo 3).
$consultas = @(
    @('instâncias não terminadas', @('ec2', 'describe-instances', '--filters',
        'Name=instance-state-name,Values=pending,running,shutting-down,stopping,stopped',
        '--query', 'Reservations[].Instances[].InstanceId')),
    @('volumes', @('ec2', 'describe-volumes', '--query', 'Volumes[].VolumeId')),
    @('security groups além do default', @('ec2', 'describe-security-groups', '--query', 'SecurityGroups[?GroupName!=''default''].GroupId')),
    @('pares de chaves', @('ec2', 'describe-key-pairs', '--query', 'KeyPairs[].KeyName')),
    @('IPs elásticos', @('ec2', 'describe-addresses', '--query', 'Addresses[].AllocationId')),
    @('interfaces de rede', @('ec2', 'describe-network-interfaces', '--query', 'NetworkInterfaces[].NetworkInterfaceId')),
    @('snapshots da conta', @('ec2', 'describe-snapshots', '--owner-ids', 'self', '--query', 'Snapshots[].SnapshotId'))
)
$sobra = 0
$linhas = New-Object System.Collections.Generic.List[string]
$linhas.Add("conferência de $((Get-Date).ToString('o')), sa-east-1")
foreach ($c in $consultas) {
    $r = Get-Contagem $c[0] $c[1]
    if ($r.n -ne 0) { $sobra++ }
    $l = '{0,-32} {1,3}  {2}' -f $r.nome, $r.n, $r.ids
    $linhas.Add($l); Write-Host $l
}

$ErrorActionPreference = 'Continue'
$out = & $script:AwsLab aws ec2 describe-instances --query 'length(Reservations)' -Regiao us-east-1 2>&1
$codigo = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$negado = ($codigo -ne 0) -and ((@($out) -join ' ') -match 'UnauthorizedOperation|not authorized')
$l = 'us-east-1 (deve ser negado)        {0}' -f $(if ($negado) { 'negado, ok' } else { "NÃO negado (código $codigo)" })
$linhas.Add($l); Write-Host $l
if (-not $negado) { $sobra++ }

[IO.File]::AppendAllLines((Join-Path $Pasta 'aws-vazia.txt'), $linhas.ToArray(), $script:Utf8)
if ($sobra -gt 0) { Write-Host "ATENÇÃO: $sobra item(ns) fora do esperado."; exit 1 }
Write-Host 'AWS vazia.'
exit 0   # sem isto, o código da consulta negada em us-east-1 (254) vazaria como código do script
