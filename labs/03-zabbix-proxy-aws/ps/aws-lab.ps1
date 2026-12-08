<#
.SYNOPSIS
  Roda o tofu ou o aws CLI com a chave do laboratório, só neste processo.

.DESCRIPTION
  A chave da AWS vem de variáveis com nome próprio (ESTEIRALAB_AWS_ACCESS_KEY_ID e
  ESTEIRALAB_AWS_SECRET_ACCESS_KEY), e não com o nome padrão: AWS_ACCESS_KEY_ID de usuário
  passaria para todo terminal novo e ganharia de qualquer perfil ou SSO do AWS CLI, inclusive
  de outras contas. Ordem de leitura (a primeira que existir vale): variável de ambiente do
  processo, lab.env e, por último, a variável de ambiente de usuário do Windows (o README do lab
  mostra como criá-la). A chave nunca é mostrada e nunca entra em arquivo do repositório.

  Este script copia a chave para AWS_ACCESS_KEY_ID e AWS_SECRET_ACCESS_KEY só no
  processo atual, aponta o AWS CLI para arquivos de configuração vazios (nenhum perfil
  da máquina é lido), roda o programa e apaga as variáveis no fim, mesmo com erro.

.EXAMPLE
  .\aws-lab.ps1 aws sts get-caller-identity
  .\aws-lab.ps1 tofu -chdir=infra/terraform/aws-proxy plan
#>
param(
    [Parameter(Mandatory, Position = 0)][ValidateSet('tofu', 'aws')][string]$Programa,
    [Parameter(Position = 1, ValueFromRemainingArguments)][string[]]$Argumentos,
    [string]$Regiao = 'sa-east-1',
    # Pasta de trabalho do tofu (.terraform, provider baixado). Padrão: saidas\artigo-03\tofu-dados
    # na raiz do repositório (a pasta saidas\ o Git ignora).
    [string]$DadosTofu
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\scripts\lib\lab-env.ps1')   # Get-LabValor, Get-LabSaida

if (-not $DadosTofu) { $DadosTofu = Join-Path (Get-LabSaida 'artigo-03') 'tofu-dados' }

$id = Get-LabValor -Nome 'ESTEIRALAB_AWS_ACCESS_KEY_ID' -Opcional
$segredo = Get-LabValor -Nome 'ESTEIRALAB_AWS_SECRET_ACCESS_KEY' -Opcional
if (-not $id -or -not $segredo) {
    throw 'Chave do laboratório ausente: defina ESTEIRALAB_AWS_ACCESS_KEY_ID e ESTEIRALAB_AWS_SECRET_ACCESS_KEY (veja "Antes de começar" no README do lab).'
}

$exe = (Get-Command $Programa -ErrorAction SilentlyContinue).Source
if (-not $exe -and $Programa -eq 'tofu') {
    # Logo depois do winget, o PATH do processo ainda não tem o tofu.
    $exe = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\OpenTofu.Tofu*" -Recurse -Filter tofu.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $exe) { throw "$Programa não encontrado." }

$vazio = Join-Path $env:TEMP 'esteiralab-aws-sem-perfil'
$nomes = 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY', 'AWS_REGION', 'AWS_DEFAULT_REGION',
         'AWS_CONFIG_FILE', 'AWS_SHARED_CREDENTIALS_FILE', 'AWS_PAGER', 'TF_DATA_DIR'
try {
    foreach ($n in 'AWS_PROFILE', 'AWS_SESSION_TOKEN', 'AWS_DEFAULT_PROFILE') { Remove-Item "env:$n" -ErrorAction SilentlyContinue }
    $env:AWS_ACCESS_KEY_ID = $id
    $env:AWS_SECRET_ACCESS_KEY = $segredo
    $env:AWS_REGION = $Regiao
    $env:AWS_DEFAULT_REGION = $Regiao
    $env:AWS_CONFIG_FILE = "$vazio\config"
    $env:AWS_SHARED_CREDENTIALS_FILE = "$vazio\credentials"
    $env:AWS_PAGER = ''
    if ($Programa -eq 'tofu') { $env:TF_DATA_DIR = $DadosTofu }
    # No PowerShell 5.1, com "Stop", a primeira linha do programa no stderr vira erro
    # terminante e interrompe o script no meio (o tofu morria no apply). Aqui não.
    $ErrorActionPreference = 'Continue'
    & $exe @Argumentos
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
} finally {
    foreach ($n in $nomes) { Remove-Item "env:$n" -ErrorAction SilentlyContinue }
    Remove-Variable id, segredo -ErrorAction SilentlyContinue
}
exit $codigo
