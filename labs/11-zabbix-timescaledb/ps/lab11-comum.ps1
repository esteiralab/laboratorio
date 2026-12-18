# Funções comuns do lab 11 (Windows PowerShell 5.1). Use com ". $PSScriptRoot\lab11-comum.ps1".
#
# - O token da API fica na variável de usuário do Windows ESTEIRALAB_ZBX_TOKEN (lab 04,
#   criar-acesso-api.ps1). É lido a cada uso (variável de ambiente, lab.env, usuário do Windows) e
#   nunca é impresso nem gravado em arquivo do repositório.
# - Comando remoto vai em base64 (o PowerShell 5.1 come aspas nos argumentos do ssh).
# - As saídas vão para LAB11_SAIDAS, ou para labs\11-zabbix-timescaledb\saidas (fora do Git).

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:Lab11      = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:Raiz       = (Resolve-Path (Join-Path $script:Lab11 '..\..')).Path
$script:InfraLocal = Join-Path $script:Raiz 'infra\local'
$script:ZbxUrl     = 'http://zabbix.esteiralab.test/api_jsonrpc.php'
$script:NomeToken  = 'ESTEIRALAB_ZBX_TOKEN'
$script:Utf8       = New-Object Text.UTF8Encoding($false)
$script:Saidas     = if ($env:LAB11_SAIDAS) { $env:LAB11_SAIDAS } else { Join-Path $script:Lab11 'saidas' }
$script:Vms        = @{ 'zabbix-app' = '192.168.56.21'; 'zabbix-db' = '192.168.56.22'; 'host-01' = '192.168.56.41' }
$script:Grupo      = 'Carga lab 11'
if (-not (Test-Path $script:Saidas)) { New-Item -ItemType Directory -Path $script:Saidas | Out-Null }

# Onde está o vínculo do Vagrant: o da variável (ESTEIRALAB_VAGRANT_DOTFILE ou VAGRANT_DOTFILE_PATH,
# a mesma do infra\local\vagrant-lab.ps1) ou o padrão do repositório (infra\local\.vagrant).
. (Join-Path $script:Raiz 'scripts\lib\lab-env.ps1')   # Get-LabVinculo
$script:Vinculo = @((Get-LabVinculo), (Join-Path $script:InfraLocal '.vagrant')) |
  Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

# Uma linha no tempos.csv: hora ISO; rótulo; nota.
function Add-Tempo([string]$Rotulo, [string]$Nota = '') {
  $linha = '{0};{1};{2}' -f (Get-Date -Format o), $Rotulo, $Nota
  [IO.File]::AppendAllText((Join-Path $script:Saidas 'tempos.csv'), $linha + "`n", $script:Utf8)
  $linha
}

# Roda um script bash como root na VM, por ssh direto (mais rápido que o vagrant ssh) com a chave do vínculo.
function Invoke-Remoto([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Script) {
  if (-not $script:Vms.ContainsKey($Vm)) { throw "VM fora do lab 11: $Vm" }
  $chave = Join-Path $script:Vinculo "machines\$Vm\virtualbox\private_key"
  $b64 = [Convert]::ToBase64String($script:Utf8.GetBytes($Script.Replace("`r`n", "`n")))
  & ssh.exe -i $chave -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR -o ConnectTimeout=10 `
    "vagrant@$($script:Vms[$Vm])" "echo $b64 | base64 -d | sudo bash"
}

# Copia arquivos locais para /tmp/l11/ na VM.
function Send-Arquivos([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string[]]$Arquivos) {
  $chave = Join-Path $script:Vinculo "machines\$Vm\virtualbox\private_key"
  Invoke-Remoto $Vm 'mkdir -p /tmp/l11 && chown vagrant: /tmp/l11' | Out-Null
  & scp.exe -q -i $chave -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR @Arquivos "vagrant@$($script:Vms[$Vm]):/tmp/l11/"
  if ($LASTEXITCODE -ne 0) { throw "scp para $Vm falhou" }
}

# Chamada JSON-RPC (cópia do lab 04, com o token do registro). Em erro, mostra o método e a mensagem
# da API, nunca os parâmetros.
function Invoke-ZbxApi([Parameter(Mandatory)][string]$Metodo, $Params = @{}, [switch]$SemToken) {
  $corpo = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 } | ConvertTo-Json -Depth 20 -Compress
  $cab = @{}
  if (-not $SemToken) {
    # Ordem de leitura do laboratório: variável de ambiente, lab.env e, por último, a variável de usuário do Windows.
    $token = Get-LabValor -Nome $script:NomeToken -Opcional
    if (-not $token) { throw "$($script:NomeToken) ausente (variável de ambiente de usuário do Windows; lab 04, criar-acesso-api.ps1)." }
    $cab['Authorization'] = "Bearer $token"
  }
  $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $script:ZbxUrl -Headers $cab -TimeoutSec 120 `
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
