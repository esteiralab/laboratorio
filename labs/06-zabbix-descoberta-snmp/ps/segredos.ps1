<#
.SYNOPSIS
  Gera os segredos do lab 06 e o token da API do Zabbix. Nada aparece na tela (só o tamanho).

.DESCRIPTION
  gerar   cria a community do SNMP v2c (24 caracteres) e as senhas de autenticação e de criptografia
          do SNMP v3 (32 caracteres), só letras e números (não quebram a linha de comando do RouterOS).
          Gravados em saidas\lab06\segredos.env (CHAVE=valor; a pasta saidas\ está no .gitignore).
          Se já existirem, não troca nada.
  token   entra no frontend do Zabbix com o Admin e a senha padrão do programa (nível 1 da regra de
          senhas, veja o README) e cria um token de API para o laboratório, gravado no mesmo arquivo.

  Quem preferir outros valores define as variáveis de ambiente ESTEIRALAB_SNMP_COMMUNITY,
  ESTEIRALAB_SNMP_V3_AUTH, ESTEIRALAB_SNMP_V3_PRIV e ESTEIRALAB_ZBX_TOKEN: elas valem antes do arquivo.

.EXAMPLE
  .\segredos.ps1 gerar
  .\segredos.ps1 token
#>
param(
    [Parameter(Mandatory, Position = 0)][ValidateSet('gerar', 'token')][string]$Acao,
    [string]$SenhaAdmin = 'zabbix'    # senha padrão do Admin do Zabbix (documentação oficial); troque se você a mudou
)
. "$PSScriptRoot\lab06-comum.ps1"

function Get-Valor([string]$Chave) {
    if (-not (Test-Path -LiteralPath $script:ArqSegredos)) { return $null }
    foreach ($l in [IO.File]::ReadAllLines($script:ArqSegredos)) {
        $p = $l.Split('=', 2)
        if ($p.Count -eq 2 -and $p[0] -eq $Chave -and $p[1]) { return $p[1] }
    }
    return $null
}
function Set-Valor([string]$Chave, [string]$Valor) {
    $outras = @()
    if (Test-Path -LiteralPath $script:ArqSegredos) { $outras = @([IO.File]::ReadAllLines($script:ArqSegredos) | Where-Object { $_ -and -not $_.StartsWith("$Chave=") }) }
    [IO.File]::WriteAllLines($script:ArqSegredos, [string[]]($outras + "$Chave=$Valor"), $script:Utf8)
}
# A variável de ambiente do processo vale ANTES do arquivo (Get-SegredoLab). Se sobrou uma de um teste
# antigo, com outro valor, o laboratório usa a velha e o Zabbix recusa o token ("Not authorized").
function Test-Divergencia([string]$Chave, [string]$ValorArquivo) {
    $amb = [Environment]::GetEnvironmentVariable($Chave, 'Process')
    if ($amb -and $ValorArquivo -and $amb -ne $ValorArquivo) {
        Write-Warning ("${Chave}: há uma variável de ambiente com valor DIFERENTE do arquivo, e ela vale antes. " +
            "Remova-a (Remove-Item Env:$Chave; se vier do perfil do usuário: [Environment]::SetEnvironmentVariable('$Chave', `$null, 'User')) e abra um PowerShell novo.")
    }
}
function New-Aleatorio([int]$N) {
    $letras = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
    $b = New-Object byte[] $N
    $r = [Security.Cryptography.RandomNumberGenerator]::Create(); $r.GetBytes($b); $r.Dispose()
    return -join ($b | ForEach-Object { $letras[$_ % $letras.Length] })
}

if ($Acao -eq 'gerar') {
    foreach ($par in @(@($script:NomeSnmpCommunity, 24), @($script:NomeSnmpV3Auth, 32), @($script:NomeSnmpV3Priv, 32))) {
        if (Get-Valor $par[0]) { "$($par[0]): já existe; nada a fazer"; Test-Divergencia $par[0] (Get-Valor $par[0]); continue }
        Set-Valor $par[0] (New-Aleatorio $par[1])
        "$($par[0]): gerado ($($par[1]) caracteres)"
        Test-Divergencia $par[0] (Get-Valor $par[0])
    }
    "arquivo: $script:ArqSegredos"
    return
}

# token
if (Get-Valor $script:NomeToken) { "$($script:NomeToken): já existe; nada a fazer"; Test-Divergencia $script:NomeToken (Get-Valor $script:NomeToken); return }
$sessao = Invoke-ZbxApi 'user.login' @{ username = 'Admin'; password = $SenhaAdmin } -SemToken
$tid = (Invoke-ZbxApi 'token.create' @{ name = 'lab06'; userid = '1' } -Token $sessao).tokenids[0]
$tok = (Invoke-ZbxApi 'token.generate' @($tid) -Token $sessao)[0].token
Set-Valor $script:NomeToken $tok
Test-Divergencia $script:NomeToken $tok
"$($script:NomeToken): criado ($($tok.Length) caracteres); versão da API: $(Invoke-ZbxApi 'apiinfo.version' @() -SemToken)"
Remove-Variable tok, sessao -ErrorAction SilentlyContinue
