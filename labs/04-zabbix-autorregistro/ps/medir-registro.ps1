<#
.SYNOPSIS
  Mede uma rodada de autorregistro: do gatilho (agente subindo, host apagado) ao host criado e ao
  primeiro dado.

.DESCRIPTION
  1. Copia o registro-vigiar.sh para o zabbix-db e mede a diferença de relógio entre o banco, a VM
     do agente e o Windows (pelo meio do tempo de cada chamada; resolução de 1 a 2 s).
  2. Liga o vigia em segundo plano, a partir de "agora" no relógio do banco.
  3. Dispara o gatilho:
       instalar   provisionador "agente" da VM (com a PSK do registro); T0 = agente no ar
       apagar     host.delete do host; T0 = hora da chamada
       reiniciar  reinicia o agente na VM; T0 = agente no ar (depois de mudar metadado ou PSK)
       nenhum     só vigia (o gatilho é feito à mão, em outro terminal)
  4. Junta tudo no registro.csv da pasta de saída, com os tempos já no relógio do banco.

.EXAMPLE
  .\medir-registro.ps1 -Alvo srv-lnx-01 -Gatilho instalar -Rotulo 'parte2'
  .\medir-registro.ps1 -Alvo srv-win-01 -Gatilho apagar -Rotulo 'B1-1'
#>
param(
    [Parameter(Mandatory)][ValidateSet('srv-lnx-01', 'srv-win-01')][string]$Alvo,
    [Parameter(Mandatory)][ValidateSet('instalar', 'apagar', 'reiniciar', 'nenhum')][string]$Gatilho,
    [string]$Rotulo = '',
    [int]$Limite = 300
)
. "$PSScriptRoot\zbx-comum.ps1"
Initialize-Saida
$windows = $Alvo -eq 'srv-win-01'

# Diferença (VM - Windows), em segundos. Nas VMs Linux, por SSH direto (ida e volta de uns 0,2 s;
# a melhor de 3). O "vagrant ssh" e o "vagrant winrm" não servem para isso: o tempo de abrir a
# conexão entra antes do comando e inventava de 1 a 4 s de diferença (erro 7 do artigo 4).
# Na VM Windows, 0: as Guest Additions e o w32time a mantêm na hora do hospedeiro.
function Get-DiferencaRelogio([string]$Vm, [switch]$Windows) {
    if ($Windows) { return 0.0 }
    $cfg = Join-Path $env:TEMP "esteiralab-sshcfg-$Vm.txt"
    [IO.File]::WriteAllText($cfg, (Invoke-Vagrant @('ssh-config', $Vm) -Saida), $script:Utf8)
    $melhor = $null
    for ($i = 0; $i -lt 3; $i++) {
        $a = Get-AgoraUnix
        $r = & ssh.exe -F $cfg -o LogLevel=ERROR $Vm 'date +%s.%N'
        $b = Get-AgoraUnix
        if ($LASTEXITCODE -ne 0) { continue }
        if (-not $melhor -or ($b - $a) -lt $melhor.rtt) { $melhor = @{ rtt = $b - $a; dif = [double]$r - (($a + $b) / 2) } }
    }
    Remove-Item $cfg -ErrorAction SilentlyContinue
    if (-not $melhor) { throw "Não consegui medir o relógio da $Vm por SSH." }
    return $melhor.dif
}
$inv = [Globalization.CultureInfo]::InvariantCulture

Invoke-Vagrant @('upload', (Join-Path $script:Lab04 'vm\registro-vigiar.sh'), '/tmp/registro-vigiar.sh', 'zabbix-db') | Out-Null
$difDb = Get-DiferencaRelogio 'zabbix-db'
$difVm = if ($Gatilho -in 'instalar', 'reiniciar') { Get-DiferencaRelogio $Alvo -Windows:$windows } else { 0 }
$desde = [math]::Floor((Get-AgoraUnix) + $difDb) - 1
Write-Marco "medir-$Alvo-$Gatilho-inicio" ("{0}; banco-windows {1:N2} s; vm-windows {2:N2} s" -f $Rotulo, $difDb, $difVm)

$cmd = "sudo bash /tmp/registro-vigiar.sh $Alvo $desde $Limite"
$job = Start-Job -ArgumentList $script:InfraLocal, $cmd -ScriptBlock {
    param($pasta, $c)
    Set-Location $pasta
    & vagrant ssh zabbix-db -c $c
}
Start-Sleep -Seconds 3   # o vigia precisa estar rodando antes do gatilho

$arqGatilho = Join-Path $script:Saida ("registro-{0}-{1}-{2}.txt" -f $Alvo, $Gatilho, (Get-Date -Format 'HHmmss'))
switch ($Gatilho) {
    'instalar' {
        $out = Invoke-Vagrant @('provision', $Alvo, '--provision-with', 'agente') -ComPsk -Saida
        [IO.File]::WriteAllText($arqGatilho, $out, $script:Utf8)
        if ($out -notmatch 'T0=([0-9.]+)') { throw "T0 não apareceu na saída do provisionador ($arqGatilho)." }
        $t0Db = [double]$Matches[1] - $difVm + $difDb
    }
    'reiniciar' {
        if ($windows) {
            $out = Invoke-Vagrant @('winrm', $Alvo, '-e', '-c',
                '$s = Get-CimInstance Win32_Service | Where-Object { $_.PathName -match ''zabbix_agent2'' }; Restart-Service -Name $s.Name; [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()') -Saida
            $t0Vm = [double](($out -split "`n" | Where-Object { $_ -match '^\s*\d{13}\s*$' } | Select-Object -Last 1).Trim()) / 1000
        } else {
            $t0Vm = [double](Get-SaidaDaVm $Alvo 'sudo systemctl restart zabbix-agent2; date +%s.%N')
        }
        [IO.File]::WriteAllText($arqGatilho, "T0=$t0Vm", $script:Utf8)
        $t0Db = $t0Vm - $difVm + $difDb
    }
    'apagar' {
        $hostid = Get-HostId $Alvo
        if (-not $hostid) { throw "O host $Alvo não existe: nada a apagar." }
        $t0Db = (Get-AgoraUnix) + $difDb
        Invoke-ZbxApi 'host.delete' @($hostid) | Out-Null
        [IO.File]::WriteAllText($arqGatilho, "host.delete $hostid T0(banco)=$t0Db", $script:Utf8)
    }
    'nenhum' { $t0Db = [double]$desde }
}
Write-Marco "medir-$Alvo-$Gatilho-gatilho" $Rotulo

Wait-Job $job -Timeout ($Limite + 90) | Out-Null
$saidaVigia = @(Receive-Job $job)
Remove-Job $job -Force
$linha = $saidaVigia | Where-Object { $_ -like "$Alvo,*" } | Select-Object -Last 1
if (-not $linha) { throw "O vigia não devolveu resultado: $($saidaVigia -join ' | ')" }
$c = $linha.Split(',')
# Números com ponto (cultura invariante): a vírgula do pt-BR quebraria o CSV.
function Get-Seg([string]$Valor) { if ($Valor) { ([double]$Valor - $t0Db).ToString('F1', $inv) } else { '' } }

$registro = Join-Path $script:Saida 'registro.csv'
if (-not (Test-Path $registro)) {
    [IO.File]::WriteAllLines($registro, [string[]]@('quando,alvo,gatilho,rotulo,t0_banco,evento,host_visto,primeiro_dado,s_evento,s_host,s_dado,ip,metadado'), $script:Utf8)
}
$campos = @((Get-Date).ToString('o'), $Alvo, $Gatilho, $Rotulo, $t0Db.ToString('F3', $inv), $c[2], $c[3], $c[4],
    (Get-Seg $c[2]), (Get-Seg $c[3]), (Get-Seg $c[4]), $c[5], $c[6])
[IO.File]::AppendAllText($registro, (($campos -join ',') + "`n"), $script:Utf8)
Write-Marco "medir-$Alvo-$Gatilho-fim" $Rotulo
"{0} ({1}, {2}): evento em {3} s, host em {4} s, primeiro dado em {5} s; ip {6}; metadado '{7}'" -f `
    $Alvo, $Gatilho, $Rotulo, (Get-Seg $c[2]), (Get-Seg $c[3]), (Get-Seg $c[4]), $c[5], $c[6]
