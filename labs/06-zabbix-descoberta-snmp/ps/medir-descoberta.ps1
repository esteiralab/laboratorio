<#
.SYNOPSIS
  Mede o tempo de uma CHR "chegando" até virar host com dados e interfaces (artigo 6, M1).

.DESCRIPTION
  T0 = primeira resposta SNMP da CHR, vista do zabbix-app (laço de snmpget a cada 1 s, no mesmo
  relógio do server). O resto vem do descoberta-vigiar.sh no zabbix-db: evento de descoberta,
  host criado, primeiro dado, itens do LLD e primeiro dado de tráfego. A diferença de relógio
  entre o zabbix-app e o zabbix-db é anotada a cada rodada.

  -Gatilho ligar   liga a CHR (que estava desligada) e mede
  -Gatilho apagar  apaga o host no Zabbix (host.delete) com a CHR ligada e mede a volta
  Resultado em descoberta.csv, na pasta de saída do artigo.

.EXAMPLE
  .\medir-descoberta.ps1 -Rodada R1 -Vm sw-core-01 -Gatilho ligar
#>
param(
    [Parameter(Mandatory)][string]$Rodada,
    [Parameter(Mandatory)][ValidateSet('sw-core-01', 'sw-acesso-01')][string]$Vm,
    [Parameter(Mandatory)][ValidateSet('ligar', 'apagar')][string]$Gatilho,
    [int]$LimiteSeg = 900
)
. "$PSScriptRoot\lab06-comum.ps1"
. (Join-Path $script:ChrDir 'chr-comum.ps1')
$ip = $script:Chrs[$Vm].ip
$modo = if ($Vm -eq 'sw-core-01') { 'v3' } else { 'v2c' }
$csv = Join-Path $script:Saida 'descoberta.csv'
if (-not (Test-Path $csv)) { [IO.File]::WriteAllLines($csv, [string[]]@('rodada;vm;etapa;segundos_desde_t0;detalhe'), $script:Utf8) }
$inv = [Globalization.CultureInfo]::InvariantCulture

# Relógio: zabbix-app - zabbix-db (as duas VMs; o T0 é medido no app, o resto no db)
$dApp = Get-DiferencaVm 'zabbix-app'; $dDb = Get-DiferencaVm 'zabbix-db'
$dif = '{0:F3} s (app - db; ida e volta {1:F2}/{2:F2} s)' -f ($dApp.dif - $dDb.dif), $dApp.rtt, $dDb.rtt
$desde = [int](Get-AgoraUnix) - 5
Write-Marco "$Rodada-inicio" "$Vm $Gatilho; relogio: $dif"

# Vigia em segundo plano, no zabbix-db
$job = Start-Job -ScriptBlock {
    param($raiz, $ip, $limite, $desde)
    . (Join-Path $raiz 'ps\lab06-comum.ps1')
    Invoke-ScriptVm 'zabbix-db' 'descoberta-vigiar.sh' @($ip, "$limite", "$desde") -SemFalhar
} -ArgumentList $script:Lab06, $ip, $LimiteSeg, $desde

# Gatilho
if ($Gatilho -eq 'ligar') {
    & (Join-Path $script:ChrDir 'chr-vm.ps1') ligar $Vm | Out-Null
} else {
    $id = Get-HostId $Vm
    if ($id) { Invoke-ZbxApi 'host.delete' @($id) | Out-Null; Write-Marco "$Rodada-host-apagado" $Vm }
}

# T0: primeira resposta SNMP vista do zabbix-app (só no "ligar"; no "apagar" o T0 é o host.delete)
if ($Gatilho -eq 'ligar') {
    $entrada = Get-EntradaSnmp
    try { $t0 = Invoke-ScriptVm 'zabbix-app' 'snmp-esperar.sh' @($modo, $ip, '300') -Entrada $entrada -SemFalhar }
    finally { Remove-Variable entrada }
    $t0 = [double]::Parse(($t0 -split "`n" | Where-Object { $_ -match '^t0;' } | Select-Object -First 1).Split(';')[1], $inv)
} else {
    $t0 = Get-AgoraUnix
}
Write-Marco "$Rodada-t0" ("{0:F3}" -f $t0)

$saida = Receive-Job $job -Wait -AutoRemoveJob
foreach ($l in @($saida -split "`n" | Where-Object { $_ -match ';' })) {
    $p = $l.Split(';')
    $quando = if ($p[2]) { [double]::Parse($p[2], $inv) } else { [double]::Parse($p[1], $inv) }
    $linha = '{0};{1};{2};{3};{4}' -f $Rodada, $Vm, $p[0], ($quando - $t0).ToString('F1', $inv), ($p[3] -replace ';', ',')
    [IO.File]::AppendAllText($csv, "$linha`n", $script:Utf8)
    $linha
}
