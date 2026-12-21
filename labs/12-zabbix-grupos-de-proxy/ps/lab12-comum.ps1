# Funções comuns do lab 12 (Windows PowerShell 5.1). Use com ". $PSScriptRoot\lab12-comum.ps1".
# Cópia do lab10-comum.ps1 (lab 10), com as VMs do grupo de proxy.
#
# - O token da API fica na variável de usuário do Windows ESTEIRALAB_ZBX_TOKEN (lab 04,
#   criar-acesso-api.ps1). É lido a cada uso (variável de ambiente, lab.env, usuário do Windows) e
#   nunca é impresso nem gravado em arquivo do repositório.
# - Comando remoto vai em base64 (o PowerShell 5.1 come aspas nos argumentos do ssh).
# - As saídas vão para LAB12_SAIDAS, ou para labs\12-zabbix-grupos-de-proxy\saidas (fora do Git).

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
# Números com ponto nos CSVs e nas contas (o -f usa a cultura do Windows, que no pt-BR põe vírgula).
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture

$script:Lab12      = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:Raiz       = (Resolve-Path (Join-Path $script:Lab12 '..\..')).Path
$script:InfraLocal = Join-Path $script:Raiz 'infra\local'
$script:ZbxUrl     = 'http://zabbix.esteiralab.test/api_jsonrpc.php'
$script:NomeToken  = 'ESTEIRALAB_ZBX_TOKEN'
$script:Utf8       = New-Object Text.UTF8Encoding($false)
$script:Saidas     = if ($env:LAB12_SAIDAS) { $env:LAB12_SAIDAS } else { Join-Path $script:Lab12 'saidas' }
$script:Vms        = [ordered]@{
  'zabbix-app' = '192.168.56.21'; 'zabbix-db' = '192.168.56.22'
  'gp-proxy-01' = '192.168.56.61'; 'gp-proxy-02' = '192.168.56.62'; 'gp-agente' = '192.168.56.63'
}
$script:Grupo      = 'Carga lab 12'          # host group dos hosts l12-
$script:GrupoProxy = 'gp-local'              # proxy group
$script:Proxies    = [ordered]@{ 'gp-proxy-01' = '192.168.56.61'; 'gp-proxy-02' = '192.168.56.62' }
$script:IpAgente   = '192.168.56.63'
$script:VBox       = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
if (-not (Test-Path $script:Saidas)) { New-Item -ItemType Directory -Path $script:Saidas | Out-Null }

# Onde está o vínculo do Vagrant: o da variável (ESTEIRALAB_VAGRANT_DOTFILE ou VAGRANT_DOTFILE_PATH,
# a mesma do infra\local\vagrant-lab.ps1) ou o padrão do repositório (infra\local\.vagrant).
. (Join-Path $script:Raiz 'scripts\lib\lab-env.ps1')   # Get-LabVinculo, Get-LabValor
$script:Vinculo = @((Get-LabVinculo), (Join-Path $script:InfraLocal '.vagrant')) |
  Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

# Uma linha no tempos.csv: hora ISO; rótulo; nota.
function Add-Tempo([string]$Rotulo, [string]$Nota = '') {
  $linha = '{0};{1};{2}' -f (Get-Date -Format o), $Rotulo, $Nota
  [IO.File]::AppendAllText((Join-Path $script:Saidas 'tempos.csv'), $linha + "`n", $script:Utf8)
  $linha
}

# vagrant pelo vagrant-lab.ps1 (vínculo fora das worktrees). O stderr do vagrant não vira erro aqui.
function Invoke-Vagrant {
  $vl = Join-Path $script:InfraLocal 'vagrant-lab.ps1'
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $vl @args
  if ($LASTEXITCODE -ne 0) { throw "vagrant $($args -join ' ') saiu com $LASTEXITCODE" }
}

# Roda um script bash como root na VM, por ssh direto (mais rápido que o vagrant ssh) com a chave do vínculo.
function Invoke-Remoto([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Script, [int]$Timeout = 10) {
  if (-not $script:Vms.Contains($Vm)) { throw "VM fora do lab 12: $Vm" }
  $chave = Join-Path $script:Vinculo "machines\$Vm\virtualbox\private_key"
  $b64 = [Convert]::ToBase64String($script:Utf8.GetBytes($Script.Replace("`r`n", "`n")))
  & ssh.exe -i $chave -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR -o ConnectTimeout=$Timeout `
    "vagrant@$($script:Vms[$Vm])" "echo $b64 | base64 -d | sudo bash"
}

# Roda um script do vm\ do lab na VM, com argumentos (os scripts vão juntos para /tmp/l12).
function Invoke-ScriptVm([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Arquivo, [string[]]$Argumentos = @()) {
  $corpo = [IO.File]::ReadAllText((Join-Path $script:Lab12 "vm\$Arquivo"), $script:Utf8)
  $set = if ($Argumentos.Count) { 'set -- ' + (($Argumentos | ForEach-Object { "'" + $_.Replace("'", "'\''") + "'" }) -join ' ') } else { 'set --' }
  Invoke-Remoto $Vm ($set + "`n" + $corpo)
}

# Chamada JSON-RPC (cópia do lab 04, com o token do registro). -Sessao usa uma sessão de login (papel.ps1).
# Em erro, mostra o método e a mensagem da API, nunca os parâmetros.
function Invoke-ZbxApi([Parameter(Mandatory)][string]$Metodo, $Params = @{}, [switch]$SemToken, [string]$Sessao, [int]$TimeoutSec = 60) {
  $corpo = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 } | ConvertTo-Json -Depth 20 -Compress
  $cab = @{}
  if ($Sessao) { $cab['Authorization'] = "Bearer $Sessao" }
  elseif (-not $SemToken) {
    # Ordem de leitura do laboratório: variável de ambiente, lab.env e, por último, a variável de usuário do Windows.
    $token = Get-LabValor -Nome $script:NomeToken -Opcional
    if (-not $token) { throw "$($script:NomeToken) ausente (variável de ambiente de usuário do Windows; lab 04, criar-acesso-api.ps1)." }
    $cab['Authorization'] = "Bearer $token"
  }
  $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $script:ZbxUrl -Headers $cab -TimeoutSec $TimeoutSec `
    -ContentType 'application/json-rpc; charset=utf-8' -Body ($script:Utf8.GetBytes($corpo))
  $r = $script:Utf8.GetString($resp.RawContentStream.ToArray()) | ConvertFrom-Json
  if ($r.PSObject.Properties['error'] -and $r.error) {
    $detalhe = if ($r.error.data) { $r.error.data } else { $r.error.message }
    throw "API ${Metodo}: $detalhe"
  }
  return $r.result
}

function Get-ZbxId([string]$Metodo, $Filtro, [string]$Campo) {
  $r = @(Invoke-ZbxApi $Metodo @{ output = @($Campo); filter = $Filtro })
  if ($r.Count -eq 0) { return $null }
  return $r[0].$Campo
}

function ConvertTo-Epoch([datetime]$Hora) { [DateTimeOffset]::new($Hora).ToUnixTimeSeconds() }
function ConvertFrom-Epoch([double]$Seg) { [DateTimeOffset]::FromUnixTimeMilliseconds([long]($Seg * 1000)).ToLocalTime().DateTime }
function Get-EpochAgora { [DateTimeOffset]::Now.ToUnixTimeMilliseconds() / 1000.0 }
