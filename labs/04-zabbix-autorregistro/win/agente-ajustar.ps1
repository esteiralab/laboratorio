# Troca o HostMetadata do agent2 já instalado e reinicia o serviço (teste B3 do artigo 4).
# Uso (elevado, na VM): powershell -File agente-ajustar.ps1 -Metadado 'os=linux;amb=local'
# Imprime T0 (hora do reinício). Com -SemReiniciar, só grava (o medir-registro.ps1 reinicia e mede).
# Não mexe na PSK.
param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9=;_-]+$')][string]$Metadado, [switch]$SemReiniciar)
$ErrorActionPreference = 'Stop'

$servico = Get-CimInstance Win32_Service | Where-Object { $_.PathName -match 'zabbix_agent2\.exe' } | Select-Object -First 1
if (-not $servico) { throw 'agent2 não instalado.' }
if ($servico.PathName -notmatch '(?:-c|--config)\s+"?([^"]+?\.conf)') { throw "configuração não achada em: $($servico.PathName)" }
$conf = $Matches[1]

$linhas = [IO.File]::ReadAllLines($conf)
$achou = $false
for ($i = 0; $i -lt $linhas.Count; $i++) {
    if ($linhas[$i] -match '^HostMetadata=') { $linhas[$i] = "HostMetadata=$Metadado"; $achou = $true }
}
if (-not $achou) { $linhas += "HostMetadata=$Metadado" }
[IO.File]::WriteAllLines($conf, $linhas, (New-Object Text.UTF8Encoding($false)))
if ($SemReiniciar) { Write-Output "[esteiralab:agente-ajustar] HostMetadata=$Metadado gravado (sem reiniciar)"; return }

Restart-Service -Name $servico.Name
(Get-Service -Name $servico.Name).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
$t0 = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000
Write-Output ("[esteiralab:agente-ajustar] T0={0:F3} ({1}) HostMetadata={2}" -f $t0, (Get-Date -Format o), $Metadado)
