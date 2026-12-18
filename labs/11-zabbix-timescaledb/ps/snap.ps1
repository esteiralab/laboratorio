<#
Snapshots das VMs do lab 11 (só zabbix-app, zabbix-db e host-01, com o prefixo esteiralab- ou o de ESTEIRALAB_PREFIXO_VM; recusa outro nome).
  .\snap.ps1 tirar      antes-11
  .\snap.ps1 restaurar  antes-11
  .\snap.ps1 apagar     antes-11
  .\snap.ps1 listar
As VMs precisam estar desligadas (snapshot de VM ligada com banco não é backup). Mede o tempo.
#>
param(
  [Parameter(Mandatory)][ValidateSet('tirar', 'restaurar', 'apagar', 'listar')][string]$Acao,
  [string]$Nome,
  [string[]]$Vms = @('zabbix-db', 'zabbix-app', 'host-01')
)
$ErrorActionPreference = 'Stop'
$vbox = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
. (Join-Path $PSScriptRoot '..\..\..\scripts\lib\lab-env.ps1')   # Get-LabPrefixoVm
$prefixoVm = Get-LabPrefixoVm

foreach ($vm in $Vms) {
  if ($vm -notmatch '^(zabbix-app|zabbix-db|host-01)$') { throw "VM fora do lab 11: $vm" }
  $nomeVb = "$prefixoVm$vm"
  if ($Acao -eq 'listar') { "== $nomeVb"; & $vbox snapshot $nomeVb list --machinereadable | Select-String '^SnapshotName'; continue }
  if (-not $Nome) { throw 'Falta o nome do snapshot' }
  $estado = (& $vbox showvminfo $nomeVb --machinereadable | Select-String '^VMState=').ToString()
  if ($estado -notmatch 'poweroff|saved|aborted') { throw "$nomeVb não está desligada ($estado)" }
  $t = [Diagnostics.Stopwatch]::StartNew()
  switch ($Acao) {
    'tirar'     { & $vbox snapshot $nomeVb take $Nome --description "lab 11: $Nome" | Out-Null }
    'restaurar' { & $vbox snapshot $nomeVb restore $Nome | Out-Null }
    'apagar'    { & $vbox snapshot $nomeVb delete $Nome | Out-Null }
  }
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage falhou em $nomeVb" }
  '{0} {1} {2}: {3:n1} s' -f $Acao, $Nome, $nomeVb, $t.Elapsed.TotalSeconds
}
