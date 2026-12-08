# Provisionamento mínimo da VM Windows do laboratório (artigo 4): fuso e registro do que veio na box.
# A box (versoes.env) é a AVALIAÇÃO do Windows Server: 180 dias, só para teste. O agente do Zabbix
# não fica aqui: ele entra pelo provisionador "agente", quando pedido.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Write-Log([string]$Texto) { Write-Output "[esteiralab:base-windows] $Texto" }

# Mesmo fuso das VMs Linux (America/Sao_Paulo).
tzutil /s "E. South America Standard Time"
if ($LASTEXITCODE -ne 0) { throw "tzutil falhou ($LASTEXITCODE)" }

$so = Get-CimInstance Win32_OperatingSystem
Write-Log ("{0}, build {1}, {2} MB de RAM" -f $so.Caption, $so.BuildNumber, [math]::Round($so.TotalVisibleMemorySize / 1KB))
Write-Log ("fuso: {0}; hora: {1}" -f (tzutil /g), (Get-Date -Format o))

# Situação da licença de avaliação: dias restantes, rearm restantes e ativação.
$licenca = cscript //nologo "$env:SystemRoot\System32\slmgr.vbs" /dlv
$licenca | Where-Object { $_ -match 'Name|Description|License Status|Remaining|Evaluation|Timebased|rearm' } |
    ForEach-Object { Write-Log $_.Trim() }
