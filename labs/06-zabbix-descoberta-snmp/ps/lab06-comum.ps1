# Funções comuns do lab 06 (descoberta de rede com SNMP). Windows PowerShell 5.1.
# Use com ". $PSScriptRoot\lab06-comum.ps1". Autossuficiente: não depende de outro lab. Usa a leitura de
# valores do laboratório (scripts\lib\lab-env.ps1) e as CHRs de infra\local\chr.
#
# Nada aqui depende do computador de quem escreveu o laboratório:
#   - pasta de saída: saidas\lab06 na raiz do repositório (ou a de -Saida, onde o script aceitar);
#   - segredos do SNMP e token da API: arquivo saidas\lab06\segredos.env (CHAVE=valor), gerado por
#     ps\segredos.ps1, ou a variável de ambiente de mesmo nome. Nada é impresso;
#   - o servidor do Zabbix está em 192.168.56.21 (zabbix-app dos labs 01 e 02);
#   - as VMs do Vagrant passam por infra\local\vagrant-lab.ps1 (vínculo e trava "um laboratório por vez").
#
# Cuidados do PowerShell 5.1: comandos mandados às VMs usam só aspas simples; o corpo da API vai em
# bytes UTF-8; ConvertTo-Json com -Depth alto.

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:Raiz       = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $script:Raiz 'scripts\lib\lab-env.ps1')   # Get-LabValor, Get-LabSaida, Get-LabVersoes
$script:InfraLocal = Join-Path $script:Raiz 'infra\local'
$script:Lab06      = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:ChrDir     = Join-Path $script:InfraLocal 'chr'
$script:ZbxUrl     = (Get-LabValor -Nome 'ESTEIRALAB_ZBX_URL' -Opcional)
if (-not $script:ZbxUrl) { $script:ZbxUrl = 'http://192.168.56.21/api_jsonrpc.php' }
$script:NomeToken         = 'ESTEIRALAB_ZBX_TOKEN'         # token da API (ps\segredos.ps1 token)
$script:NomeSnmpCommunity = 'ESTEIRALAB_SNMP_COMMUNITY'    # community do SNMP v2c
$script:NomeSnmpV3Auth    = 'ESTEIRALAB_SNMP_V3_AUTH'      # senha de autenticação do SNMPv3
$script:NomeSnmpV3Priv    = 'ESTEIRALAB_SNMP_V3_PRIV'      # senha de criptografia do SNMPv3
$script:Utf8       = New-Object Text.UTF8Encoding($false)
$script:ArqSegredos = Join-Path (Get-LabSaida 'lab06') 'segredos.env'

function Get-Versoes { return (Get-LabVersoes) }

# Segredo do laboratório: variável de ambiente ou linha CHAVE=valor de saidas\lab06\segredos.env.
function Get-SegredoLab {
    param([Parameter(Mandatory)][string]$Nome)
    $v = [Environment]::GetEnvironmentVariable($Nome, 'Process')
    if ($v) { return $v }
    if (Test-Path -LiteralPath $script:ArqSegredos) {
        foreach ($linha in [IO.File]::ReadAllLines($script:ArqSegredos)) {
            $p = $linha.Split('=', 2)
            if ($p.Count -eq 2 -and $p[0].Trim() -eq $Nome -and $p[1].Trim() -ne '') { return $p[1].Trim() }
        }
    }
    throw "$Nome ausente: rode ps\segredos.ps1 gerar (SNMP) ou ps\segredos.ps1 token (API), ou defina a variável de ambiente."
}

# Chamada JSON-RPC. Em erro, mostra o método e a mensagem da API, nunca os parâmetros.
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
    $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $Url -Headers $cab -TimeoutSec 30 -ContentType 'application/json-rpc; charset=utf-8' -Body ($script:Utf8.GetBytes($corpo))
    $texto = $script:Utf8.GetString($resp.RawContentStream.ToArray())
    $r = $texto | ConvertFrom-Json
    if ($r.PSObject.Properties['error'] -and $r.error) {
        $detalhe = if ($r.error.data) { $r.error.data } else { $r.error.message }
        throw "API ${Metodo}: $detalhe"
    }
    return $r.result
}

# vagrant pelo infra\local\vagrant-lab.ps1 (vínculo das VMs e trava "um laboratório ligado por vez").
function Invoke-Vagrant {
    param([Parameter(Mandatory)][string[]]$Argumentos, [switch]$Saida)
    $vl = Join-Path $script:InfraLocal 'vagrant-lab.ps1'
    # No 5.1, com "Stop", uma linha do vagrant no stderr interromperia o script.
    $ErrorActionPreference = 'Continue'
    if ($Saida) { $out = & $vl @Argumentos } else { & $vl @Argumentos }
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($codigo -ne 0) { throw "vagrant $($Argumentos[0]) saiu com código $codigo" }
    if ($Saida) { return (@($out) -join "`n") }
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
    param([string]$Pasta = (Get-LabSaida 'lab06'))
    if (-not (Test-Path $Pasta)) { New-Item -ItemType Directory -Path $Pasta -Force | Out-Null }
    $script:Saida = (Resolve-Path $Pasta).Path
    $script:Tempos = Join-Path $script:Saida 'tempos.csv'
    if (-not (Test-Path $script:Tempos)) {
        [IO.File]::WriteAllLines($script:Tempos, [string[]]@('marco,quando,detalhe'), $script:Utf8)
    }
}

function Write-Marco {
    param([Parameter(Mandatory)][string]$Marco, [string]$Detalhe = '')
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

Initialize-Saida

# Roda um script do lab 06 (pasta vm\) numa VM Linux pelo ssh.exe, com -Entrada pela entrada
# padrão. O script vai em base64 dentro do comando (o PowerShell 5.1 come aspas duplas) e é
# apagado no fim. A entrada (segredos) nunca aparece na linha de comando.
function Invoke-ScriptVm {
    param(
        [Parameter(Mandatory)][string]$Vm,
        [Parameter(Mandatory)][string]$Script,
        [string[]]$Argumentos = @(),
        [string]$Entrada,
        [switch]$SemFalhar
    )
    $texto = [IO.File]::ReadAllText((Join-Path $script:Lab06 "vm\$Script")) -replace "`r", ''
    $b64 = [Convert]::ToBase64String($script:Utf8.GetBytes($texto))
    foreach ($a in $Argumentos) { if ($a -notmatch '^[A-Za-z0-9._:/=,-]+$') { throw "Argumento fora do padrão: $a" } }
    $cmd = "f=/tmp/esteiralab-cmd.`$`$; echo $b64 | base64 -d > `$f; bash `$f $($Argumentos -join ' '); r=`$?; rm -f `$f; exit `$r"
    $cfg = Join-Path $script:Saida "sshcfg-$Vm.txt"
    if (-not (Test-Path $cfg) -or ((Get-Date) - (Get-Item $cfg).LastWriteTime).TotalMinutes -gt 30) {
        [IO.File]::WriteAllText($cfg, (Invoke-Vagrant @('ssh-config', $Vm) -Saida), $script:Utf8)
    }
    $ErrorActionPreference = 'Continue'
    if ($PSBoundParameters.ContainsKey('Entrada')) {
        $OutputEncoding = New-Object Text.UTF8Encoding($false)
        $out = $Entrada | & ssh.exe -F $cfg -o LogLevel=ERROR $Vm $cmd 2>&1
    } else {
        $out = & ssh.exe -F $cfg -o LogLevel=ERROR -n $Vm $cmd 2>&1
    }
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $saida = (@($out) | ForEach-Object { "$_" }) -join "`n"
    if ($codigo -ne 0 -and -not $SemFalhar) { throw "$Script em $Vm saiu com código ${codigo}: $saida" }
    return $saida
}

# Diferença (VM - Windows), em segundos, pela melhor de 3 idas e voltas por SSH direto (o método
# do lab 04/05, que evita a diferença inventada pelo "vagrant ssh").
function Get-DiferencaVm([string]$Vm) {
    $cfg = Join-Path $script:Saida "sshcfg-$Vm.txt"
    if (-not (Test-Path $cfg)) { [IO.File]::WriteAllText($cfg, (Invoke-Vagrant @('ssh-config', $Vm) -Saida), $script:Utf8) }
    $melhor = $null
    for ($i = 0; $i -lt 3; $i++) {
        $a = Get-AgoraUnix
        $r = & ssh.exe -F $cfg -o LogLevel=ERROR -n $Vm 'date +%s.%N'
        $b = Get-AgoraUnix
        if ($LASTEXITCODE -ne 0) { continue }
        if (-not $melhor -or ($b - $a) -lt $melhor.rtt) {
            $melhor = @{ rtt = $b - $a; dif = [double]::Parse($r, [Globalization.CultureInfo]::InvariantCulture) - (($a + $b) / 2) }
        }
    }
    if (-not $melhor) { throw "Não consegui medir o relógio da $Vm por SSH." }
    return $melhor
}

# --- Apoio aos testes de borda e ao LLD ---

# Registro de um teste: imprime e grava em bordas-<teste>.txt, com a hora.
function Write-Borda([string]$Teste, [string]$Texto) {
    $l = '{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $Texto
    [IO.File]::AppendAllText((Join-Path $script:Saida "bordas-$Teste.txt"), "$l`n", $script:Utf8)
    Write-Host "[$Teste] $l"
}

# Espera até o bloco devolver algo verdadeiro (consulta a cada $Passo s). Devolve os segundos
# decorridos desde $Desde (ou desde a chamada), ou $null se o tempo acabar.
function Wait-Ate([scriptblock]$Condicao, [int]$LimiteSeg = 600, [int]$Passo = 5, [datetime]$Desde = (Get-Date)) {
    $fim = (Get-Date).AddSeconds($LimiteSeg)
    while ((Get-Date) -lt $fim) {
        $r = $null
        try { $r = & $Condicao } catch { $r = $null }
        if ($r) { return [math]::Round(((Get-Date) - $Desde).TotalSeconds, 1) }
        Start-Sleep -Seconds $Passo
    }
    return $null
}

# Interface SNMP de um host: disponibilidade (0 desconhecida, 1 disponível, 2 indisponível) e erro.
function Get-InterfaceSnmp([string]$Host_) {
    $h = @(Invoke-ZbxApi 'host.get' @{ filter = @{ host = @($Host_) }; output = @('hostid', 'status'); selectInterfaces = @('interfaceid', 'type', 'ip', 'available', 'error', 'details') })
    if (-not $h.Count) { return $null }
    $i = @($h[0].interfaces | Where-Object { $_.type -eq '2' })[0]
    return [pscustomobject]@{ hostid = $h[0].hostid; status = $h[0].status; interfaceid = $i.interfaceid; ip = $i.ip; available = $i.available; error = $i.error; details = $i.details }
}

# Problemas abertos de um host cujo nome casa com o padrão.
function Get-Problemas([string]$Host_, [string]$Padrao = '.') {
    $id = Get-HostId $Host_
    if (-not $id) { return @() }
    return @(Invoke-ZbxApi 'problem.get' @{ hostids = @($id); output = @('eventid', 'name', 'clock', 'r_clock') } | Where-Object { $_.name -match $Padrao })
}

# Macro de host (troca de credencial do lado do Zabbix, nos testes B1 e B2). $Valor vazio = apaga.
function Set-MacroHost([string]$Host_, [string]$Macro, [string]$Valor) {
    $id = Get-HostId $Host_
    $m = @(Invoke-ZbxApi 'usermacro.get' @{ hostids = @($id); filter = @{ macro = @($Macro) }; output = @('hostmacroid') })
    if (-not $Valor) { if ($m.Count) { Invoke-ZbxApi 'usermacro.delete' @($m[0].hostmacroid) | Out-Null }; return }
    if ($m.Count) { Invoke-ZbxApi 'usermacro.update' @{ hostmacroid = $m[0].hostmacroid; value = $Valor } | Out-Null }
    else { Invoke-ZbxApi 'usermacro.create' @{ hostid = $id; macro = $Macro; value = $Valor } | Out-Null }
}

function New-Lixo([int]$N = 16) {
    $letras = 'abcdefghijkmnopqrstuvwxyz23456789'; $b = New-Object byte[] $N
    $r = [Security.Cryptography.RandomNumberGenerator]::Create(); $r.GetBytes($b); $r.Dispose()
    return 'errada' + (-join ($b | ForEach-Object { $letras[$_ % $letras.Length] }))
}

function Invoke-Chr([string]$Vm, [string]$Comando, [switch]$SemFalhar) {
    $a = @{ Alvo = $Vm; Comando = $Comando }; if ($SemFalhar) { $a.SemFalhar = $true }
    return ((& (Join-Path $script:ChrDir 'chr-ssh.ps1') @a) -join "`n")
}

# As três linhas de segredo do SNMP, para a entrada padrão de um script na VM.
function Get-EntradaSnmp {
    return ((Get-SegredoLab $script:NomeSnmpCommunity), (Get-SegredoLab $script:NomeSnmpV3Auth), (Get-SegredoLab $script:NomeSnmpV3Priv)) -join "`n"
}
