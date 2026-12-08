# Funções comuns do lab 04 (Windows PowerShell 5.1 ou mais novo). Use com ". $PSScriptRoot\zbx-comum.ps1".
#
# Segredos: o token da API e a PSK do autorregistro ficam no registro do Windows, em variáveis de
# USUÁRIO com nome próprio. Elas não passam para processos já abertos (abra outro terminal depois
# de criá-las): por isso são lidas a cada uso, na ordem variável de ambiente, lab.env, usuário do
# Windows, e nunca são impressas nem gravadas em arquivo do repositório.
#   ESTEIRALAB_ZBX_TOKEN        token do usuário de automação (criar-acesso-api.ps1)
#   ESTEIRALAB_ZBX_AUTOREG_PSK  PSK do autorregistro, 64 dígitos hexadecimais
#   ESTEIRALAB_ZBX_PROXY_PSK    PSK do proxy da AWS (artigo 5), 64 dígitos hexadecimais
#
# Cuidados do PowerShell 5.1 seguidos aqui (os mesmos do lab 02):
# - comandos mandados às VMs por "vagrant ssh -c" usam só aspas simples;
# - o corpo da API vai em bytes UTF-8, e a resposta é lida como UTF-8 (o 5.1 assume ISO-8859-1);
# - ConvertTo-Json com -Depth alto (o padrão 2 corta as operações das ações).

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:Raiz       = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $script:Raiz 'scripts\lib\lab-env.ps1')   # Get-LabValor, Get-LabSaida
$script:InfraLocal = Join-Path $script:Raiz 'infra\local'
$script:Lab04      = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:ZbxUrl     = 'http://zabbix.esteiralab.test/api_jsonrpc.php'
$script:NomeToken  = 'ESTEIRALAB_ZBX_TOKEN'
$script:NomePsk    = 'ESTEIRALAB_ZBX_AUTOREG_PSK'
$script:NomePskProxy = 'ESTEIRALAB_ZBX_PROXY_PSK'   # artigo 5: PSK entre o server e o proxy da AWS
# Artigo 6: segredos do SNMP (só letras e números, para não quebrar a linha de comando do RouterOS)
$script:NomeSnmpCommunity = 'ESTEIRALAB_SNMP_COMMUNITY'  # community do SNMP v2c
$script:NomeSnmpV3Auth    = 'ESTEIRALAB_SNMP_V3_AUTH'    # senha de autenticação do SNMPv3
$script:NomeSnmpV3Priv    = 'ESTEIRALAB_SNMP_V3_PRIV'    # senha de criptografia do SNMPv3
$script:Utf8       = New-Object Text.UTF8Encoding($false)

# infra\localersoes.env mais o labs\*ersoes.env de cada lab.
function Get-Versoes {
    $v = @{}
    $arquivos = @(Join-Path $script:InfraLocal 'versoes.env') + @(Get-ChildItem -Path (Join-Path $script:InfraLocal '..\..\labs') -Filter 'versoes.env' -Recurse -Depth 1 | ForEach-Object { $_.FullName })
    foreach ($arq in $arquivos) {
        foreach ($linha in [IO.File]::ReadAllLines($arq)) {
            $l = $linha.Trim()
            if ($l -eq '' -or $l.StartsWith('#')) { continue }
            $partes = $l.Split('=', 2)
            $v[$partes[0]] = $partes[1]
        }
    }
    return $v
}

function Get-SegredoLab {
    param([Parameter(Mandatory)][string]$Nome)
    # Ordem de leitura dos scripts do laboratório: variável de ambiente do processo, lab.env e, por último, a variável de usuário do Windows.
    $valor = Get-LabValor -Nome $Nome -Opcional
    if (-not $valor) { throw "$Nome ausente (variável de ambiente de usuário do Windows; rode o criar-acesso-api.ps1)." }
    return $valor
}

# Chamada JSON-RPC. Em erro, mostra o método e a mensagem da API, nunca os parâmetros
# (podem ter a PSK).
function Invoke-ZbxApi {
    param(
        [Parameter(Mandatory)][string]$Metodo,
        $Params = @{},
        [string]$Token,
        [switch]$SemToken,
        [string]$Url = $script:ZbxUrl
    )
    $corpo = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 } | ConvertTo-Json -Depth 20 -Compress
    $cab = @{}
    if (-not $SemToken) {
        if (-not $Token) { $Token = Get-SegredoLab $script:NomeToken }
        $cab['Authorization'] = "Bearer $Token"
    }
    $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $Url -Headers $cab -TimeoutSec 30 `
        -ContentType 'application/json-rpc; charset=utf-8' -Body ($script:Utf8.GetBytes($corpo))
    $texto = $script:Utf8.GetString($resp.RawContentStream.ToArray())
    $r = $texto | ConvertFrom-Json
    if ($r.PSObject.Properties['error'] -and $r.error) {
        $detalhe = if ($r.error.data) { $r.error.data } else { $r.error.message }
        throw "API ${Metodo}: $detalhe"
    }
    return $r.result
}

# vagrant na pasta infra\local. Com -ComPsk, a PSK do registro vai só para o ambiente deste
# processo (o Vagrantfile a entrega ao provisionador "agente") e sai dele no fim, mesmo com erro.
function Invoke-Vagrant {
    param([Parameter(Mandatory)][string[]]$Argumentos, [switch]$ComPsk, [switch]$Saida)
    Push-Location $script:InfraLocal
    try {
        if ($ComPsk) { $env:ESTEIRALAB_ZBX_AUTOREG_PSK = Get-SegredoLab $script:NomePsk }
        # No 5.1, com "Stop", uma linha do vagrant no stderr interromperia o script (lição do lab 03).
        $ErrorActionPreference = 'Continue'
        if ($Saida) { $out = & vagrant @Argumentos } else { & vagrant @Argumentos }
        $codigo = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        if ($codigo -ne 0) { throw "vagrant $($Argumentos[0]) saiu com código $codigo" }
        if ($Saida) { return ($out -join "`n") }
    } finally {
        Remove-Item env:ESTEIRALAB_ZBX_AUTOREG_PSK -ErrorAction SilentlyContinue
        Pop-Location
    }
}

# Comando bash numa VM Linux, devolvendo a saída. Só aspas simples dentro de $Comando.
function Get-SaidaDaVm {
    param([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Comando)
    if ($Comando.Contains('"')) { throw "Get-SaidaDaVm: use aspas simples no comando: $Comando" }
    return Invoke-Vagrant @('ssh', $Vm, '-c', $Comando) -Saida
}

# Consulta SQL no banco do Zabbix (zabbix-db), como postgres, sem senha. Devolve linhas "a|b|c".
function Invoke-SqlZabbix {
    param([Parameter(Mandatory)][string]$Sql)
    $b64 = [Convert]::ToBase64String($script:Utf8.GetBytes($Sql))
    $out = Get-SaidaDaVm 'zabbix-db' "echo $b64 | base64 -d | sudo -u postgres psql -d zabbix -At -v ON_ERROR_STOP=1"
    return @($out -split "`n" | Where-Object { $_ -ne '' })
}

function Initialize-Saida {
    param([string]$Pasta)
    if (-not $Pasta) { $Pasta = Get-LabSaida 'artigo-04' }   # saidas\artigo-04 na raiz do repositório (o Git ignora)
    if (-not (Test-Path $Pasta)) { New-Item -ItemType Directory -Path $Pasta | Out-Null }
    $script:Saida = (Resolve-Path $Pasta).Path
    $script:Tempos = Join-Path $script:Saida 'tempos.csv'
    if (-not (Test-Path $script:Tempos)) {
        [IO.File]::WriteAllLines($script:Tempos, [string[]]@('marco,quando,detalhe'), $script:Utf8)
    }
}

function Write-Marco {
    param([Parameter(Mandatory)][string]$Marco, [string]$Detalhe = '')
    if (-not (Test-Path variable:script:Tempos)) { Initialize-Saida }
    [IO.File]::AppendAllText($script:Tempos, "$Marco,$((Get-Date).ToString('o')),$($Detalhe -replace ',', ';')`n", $script:Utf8)
    Write-Host ("[{0}] {1} {2}" -f (Get-Date -Format 'HH:mm:ss'), $Marco, $Detalhe) -ForegroundColor Cyan
}

function Get-AgoraUnix { return [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000 }

function Get-HostId {
    param([Parameter(Mandatory)][string]$Nome)
    $h = @(Invoke-ZbxApi 'host.get' @{ filter = @{ host = @($Nome) }; output = @('hostid') })
    if ($h.Count -eq 0) { return $null }
    return $h[0].hostid
}
