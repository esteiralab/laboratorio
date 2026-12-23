# Funções comuns do lab 13 (Windows PowerShell 5.1). Use com ". $PSScriptRoot\lab13-comum.ps1".
#
# - Valores (senha, token, URL, prefixo das VMs, vínculo do Vagrant) vêm de scripts\lib\lab-env.ps1,
#   na ordem: parâmetro, variável de ambiente, lab.env, variável de usuário do Windows. Nada é impresso.
# - O token da API fica na variável de usuário ESTEIRALAB_LAB13_TOKEN (ps\acesso-api.ps1).
# - Comando remoto vai em base64 (o PowerShell 5.1 come aspas nos argumentos do ssh).
# - As saídas (tempos.csv e o que cada script grava) vão para LAB13_SAIDAS ou, sem ela, para
#   <raiz do repositório>\saidas\lab13 (a pasta saidas\ está no .gitignore).

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\scripts\lib\lab-env.ps1')

$script:Lab13      = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:Utf8       = New-Object Text.UTF8Encoding($false)
$script:Saidas     = Get-LabSaida -Nome 'lab13' -Saida $env:LAB13_SAIDAS
$script:IpVm        = @{ 'zabbix-app' = '192.168.56.21'; 'zabbix-db' = '192.168.56.22'; 'ch-historico' = '192.168.56.71' }
$script:Grupo      = 'Carga lab 13'
$script:Vinculo    = Get-LabVinculo
$script:VBox       = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
if (-not (Test-Path $script:Saidas)) { New-Item -ItemType Directory -Path $script:Saidas -Force | Out-Null }

function Get-Zabbix1Url { $u = Get-LabValor -Nome 'ZABBIX_URL' -Opcional; if (-not $u) { $u = 'http://192.168.56.21' }; return $u.TrimEnd('/') }
function Get-NomeVbox([string]$Vm) { return (Get-LabPrefixoVm) + $Vm }

# Uma linha no tempos.csv: hora ISO; rótulo; nota.
function Add-Tempo([string]$Rotulo, [string]$Nota = '') {
  $linha = '{0};{1};{2}' -f (Get-Date -Format o), $Rotulo, $Nota
  [IO.File]::AppendAllText((Join-Path $script:Saidas 'tempos.csv'), $linha + "`n", $script:Utf8)
  $linha
}

function Get-Chave([string]$Vm) {
  if (-not $script:IpVm.ContainsKey($Vm)) { throw "VM fora do lab 13: $Vm" }
  $c = Join-Path $script:Vinculo "machines\$Vm\virtualbox\private_key"
  if (-not (Test-Path $c)) { throw "Chave SSH não encontrada ($c). A VM existe? Confira o vínculo (ESTEIRALAB_VAGRANT_DOTFILE)." }
  return $c
}
$script:OpcoesSsh = @('-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=NUL', '-o', 'LogLevel=ERROR', '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=30')

# Roda um script bash como root na VM: vm\comum.sh + (opcional) variáveis + o arquivo vm\<Arquivo>.
# -Argumentos viram $1, $2... ; -Variaveis (tabela) viram "export NOME='valor'" (valor nunca é impresso).
function Invoke-Remoto {
  param([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Arquivo,
        [string[]]$Argumentos = @(), [hashtable]$Variaveis = @{}, [string]$Texto)
  $comum = [IO.File]::ReadAllText((Join-Path $script:Lab13 'vm\comum.sh'))
  $corpo = if ($Texto) { $Texto } else { [IO.File]::ReadAllText((Join-Path $script:Lab13 "vm\$Arquivo")) }
  $ex = ($Variaveis.GetEnumerator() | ForEach-Object { "export $($_.Key)='" + ($_.Value -replace "'", "'\''") + "'" }) -join "`n"
  $args1 = ($Argumentos | ForEach-Object { "'" + ($_ -replace "'", "'\''") + "'" }) -join ' '
  $tudo = ($ex + "`nset -- $args1`n" + $comum + "`n" + $corpo).Replace("`r`n", "`n")
  $b64 = [Convert]::ToBase64String($script:Utf8.GetBytes($tudo))
  # O script vai pela entrada padrão: na linha de comando o Windows corta em ~8 KB (script de ~6 KB em base64), e o ssh devolvia o próprio base64 sem rodar nada (erro 6).
  $b64 | & ssh.exe -i (Get-Chave $Vm) @script:OpcoesSsh "vagrant@$($script:IpVm[$Vm])" 'tr -d "[:space:]" | base64 -d | sudo bash'
  if ($LASTEXITCODE -ne 0) { throw "Falhou na $Vm (código $LASTEXITCODE): $Arquivo" }
}

# Copia arquivos locais para /tmp/l13/ na VM.
function Send-Arquivos([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string[]]$Arquivos) {
  & ssh.exe -i (Get-Chave $Vm) @script:OpcoesSsh "vagrant@$($script:IpVm[$Vm])" 'mkdir -p /tmp/l13 && chown vagrant: /tmp/l13'
  & scp.exe -q -i (Get-Chave $Vm) @script:OpcoesSsh @Arquivos "vagrant@$($script:IpVm[$Vm]):/tmp/l13/"
  if ($LASTEXITCODE -ne 0) { throw "scp para $Vm falhou" }
}

# Chamada JSON-RPC. Sem -SemToken, usa ESTEIRALAB_LAB13_TOKEN (ou -Token). Em erro, mostra o método e a
# mensagem da API, nunca os parâmetros.
function Invoke-ZbxApi([Parameter(Mandatory)][string]$Metodo, $Params = @{}, [switch]$SemToken, [string]$Token) {
  $corpo = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 } | ConvertTo-Json -Depth 20 -Compress
  $cab = @{}
  if (-not $SemToken) {
    if (-not $Token) { $Token = Get-LabValor -Nome 'ESTEIRALAB_LAB13_TOKEN' -Opcional }
    if (-not $Token) { throw 'ESTEIRALAB_LAB13_TOKEN ausente. Rode ps\acesso-api.ps1.' }
    $cab['Authorization'] = "Bearer $Token"
  }
  $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri ((Get-Zabbix1Url) + '/api_jsonrpc.php') -Headers $cab -TimeoutSec 180 `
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
