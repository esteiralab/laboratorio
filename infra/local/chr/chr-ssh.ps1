<#
.SYNOPSIS
  SSH com chave nas CHRs do lab 06, sem senha e sem segredo na linha de comando.

.DESCRIPTION
  chave                      cria a chave ed25519 das CHRs, se não existir, em saidas\lab06\ssh
                             (na raiz do repositório, fora do Git; ACL só do usuário, sem herança)
  <vm> <comando do RouterOS> roda o comando e devolve a saída

  O ssh_config e o known_hosts ficam na mesma pasta, saidas\lab06\ssh (nada vai para o ~\.ssh).
  O PowerShell 5.1 come as aspas duplas dos argumentos de programa nativo: os comandos usam valores
  sem espaço e sem aspas.

  Se a chave se perder: a CHR volta ao snapshot "fabrica" (chr-vm.ps1 restaurar <vm> fabrica) e o
  primeiro acesso pela console é refeito (chr-console.ps1 com o bootstrap da VM).

.EXAMPLE
  .\chr-ssh.ps1 chave
  .\chr-ssh.ps1 sw-core-01 '/system identity print'
#>
param(
    [Parameter(Mandatory, Position = 0)][string]$Alvo,
    [Parameter(Position = 1)][string]$Comando,
    [string]$PastaSaida,         # padrão: saidas\lab06 (o ssh_config e o known_hosts vão para <pasta>\ssh)
    [string]$Ip,                 # outro IP para a mesma CHR (teste B5, troca de IP)
    [int]$TimeoutSeg = 0,        # > 0: desiste depois desse tempo (comando que derruba a própria conexão)
    [switch]$SemFalhar
)
. "$PSScriptRoot\chr-comum.ps1"
if (-not $PastaSaida) { $PastaSaida = $script:SaidaLab06 }

function Set-AclSoUsuario([string]$Caminho) {
    & icacls $Caminho /inheritance:r /grant:r "$($env:USERNAME):F" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls falhou em $Caminho" }
}

if ($Alvo -eq 'chave') {
    if (-not (Test-Path $script:PastaChave)) { New-Item -ItemType Directory -Path $script:PastaChave | Out-Null }
    if (Test-Path $script:Chave) { "ok: a chave já existe ($($script:Chave))"; return }
    $ErrorActionPreference = 'Continue'
    & ssh-keygen.exe -q -t ed25519 -N '""' -C 'esteiralab-sw' -f $script:Chave
    $ErrorActionPreference = 'Stop'
    if (-not (Test-Path $script:Chave)) { throw 'ssh-keygen não criou a chave.' }
    Set-AclSoUsuario $script:Chave
    "ok: chave criada em $($script:Chave) (ACL só do usuário)"
    return
}

Assert-NomeChr $Alvo
if (-not $Comando) { throw 'Uso: chr-ssh.ps1 <vm> <comando do RouterOS>' }
$pastaSsh = Join-Path $PastaSaida 'ssh'
if (-not (Test-Path $pastaSsh)) { New-Item -ItemType Directory -Path $pastaSsh -Force | Out-Null }
$cfg = Join-Path $pastaSsh 'config'
$kh = (Join-Path $pastaSsh 'known_hosts') -replace '\\', '/'
$linhas = @('# Esteira Lab, artigo 6 (gerado por chr-ssh.ps1; não versionar)')
foreach ($n in $script:Chrs.Keys) {
    $linhas += @("Host $n", "  HostName $($script:Chrs[$n].ip)", '  User esteiralab',
        "  IdentityFile $($script:Chave -replace '\\', '/')", '  IdentitiesOnly yes',
        "  UserKnownHostsFile $kh", '  StrictHostKeyChecking accept-new',
        '  ConnectTimeout 10', '  LogLevel ERROR', '')
}
[IO.File]::WriteAllLines($cfg, [string[]]$linhas, $script:Utf8)

$extra = @()
if ($Ip) { $extra = @('-o', "HostName=$Ip") }
if ($TimeoutSeg -gt 0) {
    # O ssh.exe vai num processo à parte, cortado no tempo-limite (a troca de IP derruba a sessão).
    $p = Start-Process -FilePath 'ssh.exe' -ArgumentList (@('-F', "`"$cfg`"", '-n') + $extra + @($Alvo, "`"$Comando`"")) `
        -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\chr-ssh-$PID.out" -RedirectStandardError "$env:TEMP\chr-ssh-$PID.err"
    if (-not $p.WaitForExit($TimeoutSeg * 1000)) { $p.Kill(); "(ssh cortado depois de $TimeoutSeg s, como esperado)" }
    Get-Content "$env:TEMP\chr-ssh-$PID.out", "$env:TEMP\chr-ssh-$PID.err" -ErrorAction SilentlyContinue
    Remove-Item "$env:TEMP\chr-ssh-$PID.out", "$env:TEMP\chr-ssh-$PID.err" -ErrorAction SilentlyContinue
    return
}
# Logo depois do bootstrap a CHR pode levar de 1 a 4 minutos para atender o SSH (o ping já responde).
# Só "tempo esgotado" (código 255) tenta de novo: a cada 15 s, por até 5 minutos. Outro erro sai na hora.
$inicio = Get-Date
$tentativa = 0
while ($true) {
    $tentativa++
    $ErrorActionPreference = 'Continue'
    $out = & ssh.exe -F $cfg -n @extra $Alvo $Comando 2>&1
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $texto = (@($out) | ForEach-Object { "$_" }) -join "`n"
    $esgotou = ($codigo -eq 255 -and $texto -match 'Connection timed out')
    if (-not $esgotou -or ((Get-Date) - $inicio).TotalSeconds -ge 300) { break }
    Write-Host "ssh $Alvo : tempo esgotado (tentativa $tentativa); a CHR ainda não atende o SSH, nova tentativa em 15 s..."
    Start-Sleep -Seconds 15
}
if ($codigo -ne 0 -and -not $SemFalhar) { throw "ssh $Alvo saiu com código ${codigo}: $texto" }
$texto
