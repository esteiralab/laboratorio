# Zabbix agent 2 no Windows com autorregistro e PSK, sem nenhuma pergunta (MSI com parâmetros).
#
# Pelo Vagrant (provisionador "agente" da srv-win-01), chamado pelo zbx-lab.ps1, que põe a PSK no
# ambiente só daquele processo. Variáveis de ambiente:
#   MSI_URL, MSI_SHA256 (vazio: só registra o hash), ZBX_SERVER_ACTIVE, ZBX_HOSTNAME, ZBX_METADATA,
#   ZBX_PSK_IDENTITY, ZBX_PSK (64 dígitos hexadecimais), ZBX_SERVER_PASSIVE (padrão 127.0.0.1).
#
# - A PSK vai para C:\ProgramData\esteiralab\autorregistro.psk (sem BOM, ACL só de SYSTEM e
#   Administradores) ANTES da instalação, e o MSI recebe TLSPSKFILE. Não se usa TLSPSKVALUE nem
#   log detalhado do msiexec (/l*v gravaria as propriedades num arquivo).
# - SKIP=fw: o agente é só ativo (sai da VM para a 10051), sem regra de entrada no firewall.
# - DONOTSTART=1 e o serviço sobe no fim, para marcar T0 (base da medição do artigo).
# Nunca imprime a PSK.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
function Write-Log([string]$Texto) { Write-Output "[esteiralab:agente-windows] $Texto" }

$pasta = 'C:\ProgramData\esteiralab'
$arqPsk = Join-Path $pasta 'autorregistro.psk'
foreach ($n in 'MSI_URL', 'ZBX_SERVER_ACTIVE', 'ZBX_HOSTNAME', 'ZBX_METADATA', 'ZBX_PSK_IDENTITY') {
    if (-not [Environment]::GetEnvironmentVariable($n)) { throw "Variável $n vazia." }
}
if ($env:ZBX_PSK -notmatch '^[0-9a-f]{64}$') { throw 'PSK ausente ou fora do formato (rode pelo zbx-lab.ps1).' }
$passivo = if ($env:ZBX_SERVER_PASSIVE) { $env:ZBX_SERVER_PASSIVE } else { '127.0.0.1' }

# 1. Pasta restrita e PSK
New-Item -ItemType Directory -Force -Path $pasta | Out-Null
& icacls $pasta /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls falhou ($LASTEXITCODE)" }
[IO.File]::WriteAllText($arqPsk, $env:ZBX_PSK, (New-Object Text.UTF8Encoding($false)))
Remove-Item env:ZBX_PSK
Write-Log "PSK gravada em $arqPsk ($((Get-Item $arqPsk).Length) bytes, ACL restrita)"

# 2. MSI: download, hash e assinatura
$msi = Join-Path $pasta ([IO.Path]::GetFileName($env:MSI_URL))
if (-not (Test-Path $msi)) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $t = Get-Date
    Invoke-WebRequest -UseBasicParsing -Uri $env:MSI_URL -OutFile $msi -TimeoutSec 300
    Write-Log ("MSI baixado em {0:N1} s: {1} bytes" -f ((Get-Date) - $t).TotalSeconds, (Get-Item $msi).Length)
}
$hash = (Get-FileHash $msi -Algorithm SHA256).Hash.ToLower()
if ($env:MSI_SHA256) {
    if ($hash -ne $env:MSI_SHA256.ToLower()) { throw "SHA256 do MSI diferente do versoes.env: $hash" }
    Write-Log "SHA256 do MSI confere com o versoes.env"
} else {
    Write-Log "SHA256 do MSI (registrar no versoes.env): $hash"
}
$assinatura = Get-AuthenticodeSignature $msi
Write-Log "assinatura: $($assinatura.Status); $($assinatura.SignerCertificate.Subject)"
if ($assinatura.Status -ne 'Valid') { throw 'Assinatura do MSI inválida.' }

# 3. Instalação sem perguntas (só se o agente ainda não existe)
function Get-ServicoAgente { Get-CimInstance Win32_Service | Where-Object { $_.PathName -match 'zabbix_agent2\.exe' } | Select-Object -First 1 }
$servico = Get-ServicoAgente
if (-not $servico) {
    $argumentos = @(
        '/i', "`"$msi`"", '/qn', 'SKIP=fw', 'DONOTSTART=1',
        "SERVER=$passivo", "SERVERACTIVE=$($env:ZBX_SERVER_ACTIVE)",
        "HOSTNAME=$($env:ZBX_HOSTNAME)", "HOSTMETADATA=`"$($env:ZBX_METADATA)`"",
        'TLSCONNECT=psk', 'TLSACCEPT=psk', "TLSPSKIDENTITY=$($env:ZBX_PSK_IDENTITY)", "TLSPSKFILE=`"$arqPsk`""
    )
    $t = Get-Date
    $p = Start-Process -FilePath msiexec.exe -ArgumentList $argumentos -Wait -PassThru
    if ($p.ExitCode -notin 0, 3010) { throw "msiexec saiu com código $($p.ExitCode)" }
    Write-Log ("MSI instalado em {0:N1} s (código {1})" -f ((Get-Date) - $t).TotalSeconds, $p.ExitCode)
    $servico = Get-ServicoAgente
    if (-not $servico) { throw 'O MSI terminou, mas o serviço do agent2 não apareceu.' }
} else {
    Write-Log "agente já instalado ($($servico.Name)); a configuração não foi mexida"
}
$conf = if ($servico.PathName -match '(?:-c|--config)\s+"?([^"]+?\.conf)') { $Matches[1] } else { '(não achado)' }
Write-Log "serviço: '$($servico.Name)' ('$($servico.DisplayName)'), início $($servico.StartMode); configuração: $conf"
if (Test-Path $conf) {
    Get-Content $conf | Where-Object { $_ -match '^(Server|ServerActive|Hostname|HostMetadata|TLS\w+)=' } |
        ForEach-Object { Write-Log "  $_" }
}

# 4. Sobe o serviço e marca T0
if ((Get-Service -Name $servico.Name).Status -eq 'Running') { Restart-Service -Name $servico.Name } else { Start-Service -Name $servico.Name }
(Get-Service -Name $servico.Name).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
$t0 = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000
Write-Log ("T0={0:F3} ({1}) host={2} metadado={3} servidor={4}" -f $t0, (Get-Date -Format o), $env:ZBX_HOSTNAME, $env:ZBX_METADATA, $env:ZBX_SERVER_ACTIVE)
Start-Sleep -Seconds 3
$proc = Get-Process -Name zabbix_agent2 -ErrorAction SilentlyContinue
if ($proc) { Write-Log ("memória do agente: {0:N1} MB" -f (($proc | Measure-Object WorkingSet64 -Sum).Sum / 1MB)) }

# 5. O Vagrant deixa o script enviado (com o ambiente) em C:\Windows\Temp: apaga.
Remove-Item 'C:\Windows\Temp\esteiralab-agente.ps1' -Force -ErrorAction SilentlyContinue
