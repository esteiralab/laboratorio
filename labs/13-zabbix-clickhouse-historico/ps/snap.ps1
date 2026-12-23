<#
Snapshots das VMs do lab 13 (zabbix-app, zabbix-db e ch-historico; recusa outro nome).
  .\snap.ps1 tirar      antes-13 -Vms zabbix-db,zabbix-app
  .\snap.ps1 restaurar  antes-13 -Vms zabbix-db,zabbix-app
  .\snap.ps1 apagar     antes-13 -Vms zabbix-db,zabbix-app
  .\snap.ps1 listar
As VMs precisam estar desligadas (snapshot de VM ligada com banco não é backup). Mede o tempo.
O nome da VM no VirtualBox leva o prefixo de ESTEIRALAB_PREFIXO_VM (padrão esteiralab-).
#>
param(
  [Parameter(Mandatory)][ValidateSet('tirar', 'restaurar', 'apagar', 'listar')][string]$Acao,
  [string]$Nome,
  [string[]]$Vms = @('zabbix-db', 'zabbix-app', 'ch-historico')
)
. "$PSScriptRoot\lab13-comum.ps1"
# Com "powershell -File snap.ps1 ... -Vms a,b" o PowerShell 5.1 entrega "a,b" como uma string só: separar aqui.
$Vms = @($Vms | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
foreach ($vm in $Vms) {
  if ($vm -notmatch '^(zabbix-app|zabbix-db|ch-historico)$') { throw "VM fora do lab 13: $vm" }
  $nomeVb = Get-NomeVbox $vm
  if ($Acao -eq 'listar') { "== $nomeVb"; & $script:VBox snapshot $nomeVb list --machinereadable | Select-String '^SnapshotName'; continue }
  if (-not $Nome) { throw 'Falta o nome do snapshot' }
  $estado = (& $script:VBox showvminfo $nomeVb --machinereadable | Select-String '^VMState=').ToString()
  if ($estado -notmatch 'poweroff|saved|aborted') { throw "$nomeVb não está desligada ($estado)" }
  $t = [Diagnostics.Stopwatch]::StartNew()
  switch ($Acao) {
    'tirar'     { & $script:VBox snapshot $nomeVb take $Nome --description "lab 13: $Nome" | Out-Null }
    'restaurar' { & $script:VBox snapshot $nomeVb restore $Nome | Out-Null }
    'apagar'    { & $script:VBox snapshot $nomeVb delete $Nome | Out-Null }
  }
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage falhou em $nomeVb" }
  $r = Add-Tempo "snap-$Acao" ('{0} {1}: {2:n1} s' -f $Nome, $nomeVb, $t.Elapsed.TotalSeconds)
  $r
}
