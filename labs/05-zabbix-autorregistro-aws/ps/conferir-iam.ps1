<#
.SYNOPSIS
  Testa a política IAM do laboratório ação por ação, sem criar nada (simulador de política).

.DESCRIPTION
  Usa iam:SimulatePrincipalPolicy sobre o próprio usuário do laboratório (instrução
  "AutoConferencia" da política). Cada linha da matriz diz a ação, o tipo de recurso, as chaves de
  contexto e a decisão esperada; o script grava só "ação, recurso, esperado, obtido".
  O ARN do usuário e o número da conta ficam só na memória deste processo: nunca são impressos
  nem gravados.

  Saída: <pasta>\iam-matriz.csv. Código de saída 1 se alguma linha divergir.

.EXAMPLE
  .\conferir-iam.ps1
#>
param([string]$Pasta)
. "$PSScriptRoot\aws-comum.ps1"
if (-not $Pasta) { $Pasta = $script:Pasta05 }   # padrão: saidas\artigo-05 na raiz do repositório
if (-not (Test-Path -LiteralPath $Pasta)) { New-Item -ItemType Directory -Path $Pasta | Out-Null }

function Invoke-AwsJson([string[]]$ArgsAws, [string]$Regiao = 'sa-east-1') {
    $ErrorActionPreference = 'Continue'
    $out = & $script:AwsLab aws @ArgsAws -Regiao $Regiao 2>&1
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    return @{ codigo = $codigo; texto = ((@($out) | ForEach-Object { "$_" }) -join "`n") }
}

$r = Invoke-AwsJson @('sts', 'get-caller-identity', '--query', 'Arn', '--output', 'text')
if ($r.codigo -ne 0 -or $r.texto -notmatch '^arn:aws:iam::(\d{12}):user/esteiralab-lab$') { throw 'sts: não é o usuário esteiralab-lab (ARN não exibido).' }
$arn = $r.texto.Trim(); $conta = $Matches[1]
$r = Invoke-AwsJson @('ec2', 'describe-vpcs', '--filters', 'Name=isDefault,Values=true', '--query', 'Vpcs[0].VpcId', '--output', 'text')
$vpc = $r.texto.Trim()
if ($vpc -notmatch '^vpc-[0-9a-f]+$') { throw 'VPC padrão não encontrada.' }

$reg = 'sa-east-1'
function Get-Arn([string]$Tipo, [string]$Id = 'esteiralab-teste') {
    if ($Tipo -eq 'image') { return "arn:aws:ec2:${reg}::image/ami-0123456789abcdef0" }
    return "arn:aws:ec2:${reg}:${conta}:${Tipo}/$Id"
}
$ctxRegiao = @{ ContextKeyName = 'aws:RequestedRegion'; ContextKeyValues = @($reg); ContextKeyType = 'string' }
$ctxTag = @{ ContextKeyName = 'aws:RequestTag/Projeto'; ContextKeyValues = @('esteiralab'); ContextKeyType = 'string' }
$ctxTagKeys = @{ ContextKeyName = 'aws:TagKeys'; ContextKeyValues = @('Projeto', 'Artigo', 'Name'); ContextKeyType = 'stringList' }
$ctxRes = @{ ContextKeyName = 'ec2:ResourceTag/Projeto'; ContextKeyValues = @('esteiralab'); ContextKeyType = 'string' }
function Get-CtxTipo([string]$T) { @{ ContextKeyName = 'ec2:InstanceType'; ContextKeyValues = @($T); ContextKeyType = 'string' } }
function Get-CtxCriacao([string]$A) { @{ ContextKeyName = 'ec2:CreateAction'; ContextKeyValues = @($A); ContextKeyType = 'string' } }

$m = New-Object System.Collections.Generic.List[object]
function Add-Linha([string]$Acao, [string]$Tipo, [object[]]$Ctx, [string]$Esperado, [string]$Nota = '') {
    $m.Add(@{ acao = $Acao; tipo = $Tipo; ctx = $Ctx; esperado = $Esperado; nota = $Nota })
}
# RunInstances: a instância e o volume levam tag; o resto não.
Add-Linha 'ec2:RunInstances' 'instance' @($ctxRegiao, $ctxTag, $ctxTagKeys, (Get-CtxTipo 't3.micro')) 'allowed' 't3.micro com tag'
Add-Linha 'ec2:RunInstances' 'instance' @($ctxRegiao, $ctxTag, $ctxTagKeys, (Get-CtxTipo 't3.large')) 'explicitDeny' 'SoTipoPequeno'
Add-Linha 'ec2:RunInstances' 'instance' @($ctxRegiao, (Get-CtxTipo 't3.micro')) 'implicitDeny' 'sem a tag Projeto'
Add-Linha 'ec2:RunInstances' 'volume' @($ctxRegiao, $ctxTag, $ctxTagKeys) 'allowed'
foreach ($t in 'image', 'subnet', 'security-group', 'key-pair', 'network-interface') {
    Add-Linha 'ec2:RunInstances' $t @($ctxRegiao) 'allowed' 'recurso sem tag na criação'
}
Add-Linha 'ec2:CreateSecurityGroup' 'security-group' @($ctxRegiao, $ctxTag, $ctxTagKeys) 'allowed'
Add-Linha 'ec2:CreateSecurityGroup' "vpc:$vpc" @($ctxRegiao) 'allowed' 'SecurityGroupNaVpcPadrao'
Add-Linha 'ec2:ImportKeyPair' 'key-pair' @($ctxRegiao, $ctxTag, $ctxTagKeys) 'allowed'
foreach ($a in 'RunInstances', 'CreateSecurityGroup', 'ImportKeyPair') {
    Add-Linha 'ec2:CreateTags' 'instance' @($ctxRegiao, (Get-CtxCriacao $a), $ctxTag, $ctxTagKeys) 'allowed' "CreateAction=$a"
}
Add-Linha 'ec2:CreateTags' 'instance' @($ctxRegiao, $ctxTag) 'implicitDeny' 'tag fora da criação'
foreach ($a in 'AuthorizeSecurityGroupIngress', 'AuthorizeSecurityGroupEgress', 'RevokeSecurityGroupIngress', 'RevokeSecurityGroupEgress') {
    Add-Linha "ec2:$a" 'security-group' @($ctxRegiao, $ctxRes) 'allowed'
    # No Revoke, a AWS não confere o recurso security-group-rule (provado com apply sem custo no
    # Dia 0 do artigo 5): a linha é só informativa.
    $esp = if ($a -like 'Revoke*') { 'qualquer' } else { 'allowed' }
    Add-Linha "ec2:$a" 'security-group-rule' @($ctxRegiao) $esp 'RegrasDoSecurityGroup'
}
Add-Linha 'ec2:DeleteSecurityGroup' 'security-group' @($ctxRegiao, $ctxRes) 'allowed'
Add-Linha 'ec2:DeleteKeyPair' 'key-pair' @($ctxRegiao, $ctxRes) 'allowed'
foreach ($a in 'TerminateInstances', 'StopInstances', 'StartInstances', 'ModifyInstanceAttribute', 'ModifyInstanceCreditSpecification') {
    Add-Linha "ec2:$a" 'instance' @($ctxRegiao, $ctxRes) 'allowed'
}
Add-Linha 'ec2:TerminateInstances' 'instance' @($ctxRegiao) 'implicitDeny' 'instância sem a tag'
Add-Linha 'ec2:DescribeInstances' '*' @($ctxRegiao) 'allowed'
Add-Linha 'ec2:DescribeInstances' '*' @(@{ ContextKeyName = 'aws:RequestedRegion'; ContextKeyValues = @('us-east-1'); ContextKeyType = 'string' }) 'implicitDeny' 'us-east-1'
Add-Linha 'ec2:RunInstances' 'instance' @(@{ ContextKeyName = 'aws:RequestedRegion'; ContextKeyValues = @('us-east-1'); ContextKeyType = 'string' }, $ctxTag, $ctxTagKeys, (Get-CtxTipo 't3.micro')) 'implicitDeny' 'us-east-1'
Add-Linha 'freetier:GetAccountPlanState' '*' @() 'allowed' 'PlanoGratuito'
Add-Linha 'iam:CreateUser' '*' @() 'implicitDeny' 'fora da política'

$csv = Join-Path $Pasta 'iam-matriz.csv'
$linhas = New-Object System.Collections.Generic.List[string]
$linhas.Add('acao,recurso,nota,esperado,obtido,ok')
$tmp = Join-Path $env:TEMP 'esteiralab-iam-sim.json'
$falhas = 0
try {
    foreach ($l in $m) {
        if ($l.tipo -eq '*') { $res = '*' }
        elseif ($l.tipo -like 'vpc:*') { $res = Get-Arn 'vpc' $l.tipo.Substring(4) }
        else { $res = Get-Arn $l.tipo }
        $entrada = @{ PolicySourceArn = $arn; ActionNames = @($l.acao); ResourceArns = @($res) }
        if ($l.ctx.Count -gt 0) { $entrada['ContextEntries'] = @($l.ctx) }
        [IO.File]::WriteAllText($tmp, ($entrada | ConvertTo-Json -Depth 6), $script:Utf8)
        $r = Invoke-AwsJson @('iam', 'simulate-principal-policy', '--cli-input-json', "file://$tmp",
            '--query', 'EvaluationResults[0].EvalDecision', '--output', 'text')
        $obtido = if ($r.codigo -eq 0) { $r.texto.Trim() } else { 'ERRO: ' + (($r.texto -replace '\d{12}', '<conta>') -split "`n")[-1] }
        $ok = ($obtido -eq $l.esperado) -or ($l.esperado -eq 'qualquer' -and $obtido -notlike 'ERRO*')
        if (-not $ok) { $falhas++ }
        $tipoTxt = if ($l.tipo -like 'vpc:*') { 'vpc' } else { $l.tipo }
        $linhas.Add(('{0},{1},{2},{3},{4},{5}' -f $l.acao, $tipoTxt, $l.nota, $l.esperado, $obtido, $(if ($ok) { 'sim' } else { 'NAO' })))
        Write-Host ('{0,-4} {1,-40} {2,-20} esperado {3,-13} obtido {4}' -f $(if ($ok) { 'ok' } else { 'NAO' }), $l.acao, $tipoTxt, $l.esperado, $obtido)
    }
} finally {
    Remove-Item $tmp -ErrorAction SilentlyContinue
    Remove-Variable arn, conta -ErrorAction SilentlyContinue
}
[IO.File]::WriteAllLines($csv, $linhas.ToArray(), $script:Utf8)
Write-Host "matriz: $($m.Count) linhas, $falhas divergências ($csv)"
if ($falhas -gt 0) { exit 1 }
