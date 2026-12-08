# Funções comuns do lab 05 (Windows PowerShell 5.1). Use com ". $PSScriptRoot\aws-comum.ps1".
#
# Junta o zbx-comum.ps1 do lab 04 (API com o token, vagrant, SQL no zabbix-db) com o que o
# artigo 5 precisa da AWS:
# - leitura do "tofu output" sem mostrar nada na tela (os IPs públicos não vão para print nem log);
# - ssh_config próprio em <pasta>\ssh\config, com known_hosts na mesma pasta e ponte (ProxyJump)
#   pelo proxy até os agentes, que não têm porta aberta para a internet. Nada vai para o ~\.ssh;
# - comando numa EC2 com uma linha na entrada padrão (a PSK), nunca na linha de comando.

. (Join-Path $PSScriptRoot '..\..\04-zabbix-autorregistro\ps\zbx-comum.ps1')

$script:Lab05     = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:Pasta05   = Get-LabSaida 'artigo-05'   # saidas\artigo-05 na raiz do repositório (o Git ignora)
$script:Tf        = Join-Path $script:Raiz 'infra\terraform\aws-proxy'
$script:AwsLab    = Join-Path $script:Raiz 'labs\03-zabbix-proxy-aws\ps\aws-lab.ps1'
$script:DadosTofu = Join-Path $script:Pasta05 'tofu-dados'
$script:SshCfg    = Join-Path $script:Pasta05 'ssh\config'
$script:Chave     = Join-Path $HOME '.ssh\esteiralab-proxy'   # a chave criada no lab 03 (ssh-keygen)

function Hide-Ip([string]$Ip) { return ($Ip -replace '^\d+\.\d+\.\d+\.', 'x.x.x.') }

# tofu output -json, como objeto. Nada é impresso.
function Get-SaidaTofu {
    $txt = & $script:AwsLab tofu "-chdir=$script:Tf" output -json -DadosTofu $script:DadosTofu
    if ($LASTEXITCODE -ne 0) { throw 'tofu output falhou.' }
    return (($txt -join "`n") | ConvertFrom-Json)
}

# Grava o ssh_config do artigo a partir do tofu output. Os IPs ficam só nesse arquivo.
function New-SshConfig {
    $o = Get-SaidaTofu
    $pasta = Split-Path $script:SshCfg
    if (-not (Test-Path $pasta)) { New-Item -ItemType Directory -Path $pasta | Out-Null }
    $kh = (Join-Path $pasta 'known_hosts') -replace '\\', '/'
    $chave = $script:Chave -replace '\\', '/'
    $comum = @(
        '  User ubuntu', "  IdentityFile $chave", '  IdentitiesOnly yes',
        "  UserKnownHostsFile $kh", '  StrictHostKeyChecking accept-new',
        '  ServerAliveInterval 15', '  ConnectTimeout 15', '  LogLevel ERROR'
    )
    $linhas = @('# Esteira Lab, artigo 5 (gerado por aws-comum.ps1; não versionar)', 'Host proxy-aws', "  HostName $($o.ip_publico.value)") + $comum
    foreach ($p in $o.agentes.value.PSObject.Properties) {
        $linhas += @('', "Host $($p.Name)", "  HostName $($p.Value.ip_privado)", '  ProxyJump proxy-aws') + $comum
    }
    [IO.File]::WriteAllLines($script:SshCfg, [string[]]$linhas, $script:Utf8)
    return $o
}

# Comando numa EC2 (proxy-aws ou um agente) pelo ssh_config do artigo. -Entrada vai pela entrada
# padrão (uma linha). Devolve a saída; com -SemFalhar, não lança erro quando o código não é 0.
function Invoke-Ec2 {
    param(
        [Parameter(Mandatory)][string]$Alvo,
        [Parameter(Mandatory)][string]$Comando,
        [string]$Entrada,
        [switch]$SemFalhar
    )
    if (-not (Test-Path $script:SshCfg)) { New-SshConfig | Out-Null }
    # O PowerShell 5.1 come as aspas duplas de argumento de programa nativo: o comando vai em
    # base64 e vira um script temporário na EC2. A entrada padrão continua livre para a PSK.
    $b64 = [Convert]::ToBase64String($script:Utf8.GetBytes(($Comando -replace "`r", '')))
    $Comando = "f=/tmp/esteiralab-cmd.`$`$; echo $b64 | base64 -d > `$f; bash `$f; r=`$?; rm -f `$f; exit `$r"
    $ErrorActionPreference = 'Continue'
    if ($PSBoundParameters.ContainsKey('Entrada')) {
        # No PowerShell 5.1 deste laboratório, o texto chega ao ssh.exe com um BOM UTF-8 na frente e
        # \r\n no fim, mesmo com $OutputEncoding sem BOM (teste de fumaça do Dia 0, erro 2). Quem
        # recebe (agente-linux.sh, proxy-configurar.sh) tira os dois e confere o formato.
        $OutputEncoding = New-Object Text.UTF8Encoding($false)
        $out = $Entrada | & ssh.exe -F $script:SshCfg $Alvo $Comando 2>&1
    } else {
        $out = & ssh.exe -F $script:SshCfg -n $Alvo $Comando 2>&1
    }
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $texto = (@($out) | ForEach-Object { "$_" }) -join "`n"
    if ($codigo -ne 0 -and -not $SemFalhar) { throw "ssh $Alvo saiu com código ${codigo}: $texto" }
    return $texto
}

# Diferença (EC2 - Windows), em segundos, pela melhor de 3 idas e voltas (lição do erro 7 do artigo 4).
function Get-DiferencaEc2([string]$Alvo) {
    $melhor = $null
    for ($i = 0; $i -lt 3; $i++) {
        $a = Get-AgoraUnix
        $r = Invoke-Ec2 $Alvo 'date +%s.%N' -SemFalhar
        $b = Get-AgoraUnix
        if ($r -notmatch '^\d+\.\d+$') { continue }
        if (-not $melhor -or ($b - $a) -lt $melhor.rtt) {
            $melhor = @{ rtt = $b - $a; dif = [double]::Parse($r, [Globalization.CultureInfo]::InvariantCulture) - (($a + $b) / 2) }
        }
    }
    if (-not $melhor) { throw "Não consegui medir o relógio de $Alvo por SSH." }
    return $melhor
}

# Diferença (VM local - Windows), por SSH direto (o mesmo método do medir-registro.ps1 do lab 04).
function Get-DiferencaVm([string]$Vm) {
    $cfg = Join-Path $env:TEMP "esteiralab-sshcfg-$Vm.txt"
    [IO.File]::WriteAllText($cfg, (Invoke-Vagrant @('ssh-config', $Vm) -Saida), $script:Utf8)
    $melhor = $null
    try {
        for ($i = 0; $i -lt 3; $i++) {
            $a = Get-AgoraUnix
            $r = & ssh.exe -F $cfg -o LogLevel=ERROR $Vm 'date +%s.%N'
            $b = Get-AgoraUnix
            if ($LASTEXITCODE -ne 0) { continue }
            if (-not $melhor -or ($b - $a) -lt $melhor.rtt) {
                $melhor = @{ rtt = $b - $a; dif = [double]::Parse($r, [Globalization.CultureInfo]::InvariantCulture) - (($a + $b) / 2) }
            }
        }
    } finally { Remove-Item $cfg -ErrorAction SilentlyContinue }
    if (-not $melhor) { throw "Não consegui medir o relógio da $Vm por SSH." }
    return $melhor
}

function Get-ProxyId([string]$Nome = 'proxy-aws') {
    $p = @(Invoke-ZbxApi 'proxy.get' @{ filter = @{ name = @($Nome) }; output = @('proxyid') })
    if ($p.Count -eq 0) { return $null }
    return $p[0].proxyid
}
