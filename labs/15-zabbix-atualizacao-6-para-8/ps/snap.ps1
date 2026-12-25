<#
Snapshots das VMs do lab 15 (só <prefixo>upg-*, com o prefixo esteiralab- ou o de ESTEIRALAB_PREFIXO_VM; recusa qualquer outro nome).
  .\snap.ps1 tirar      60-pronto [upg-db,upg-app,upg-proxy]
  .\snap.ps1 restaurar  antes-80  upg-app,upg-db
  .\snap.ps1 listar
As VMs precisam estar desligadas para tirar (snapshot de VM ligada com banco não é backup)
e para restaurar. Mede o tempo de cada operação.
#>
param(
  [Parameter(Mandatory)][ValidateSet('tirar', 'restaurar', 'listar')][string]$Acao,
  [string]$Nome,
  [string[]]$Vms = @('upg-db', 'upg-app', 'upg-proxy')
)
$ErrorActionPreference = 'Stop'
$vbox = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
. (Join-Path $PSScriptRoot '..\..\..\scripts\lib\lab-env.ps1')   # Get-LabPrefixoVm
$prefixoVm = Get-LabPrefixoVm

foreach ($vm in $Vms) {
  if ($vm -notmatch '^upg-(db|app|proxy)$') { throw "VM fora do lab 15: $vm" }
  $nomeVb = "$prefixoVm$vm"
  if ($Acao -eq 'listar') { "== $nomeVb"; & $vbox snapshot $nomeVb list --machinereadable | Select-String '^SnapshotName'; continue }
  if (-not $Nome) { throw 'Falta o nome do snapshot' }
  $estado = (& $vbox showvminfo $nomeVb --machinereadable | Select-String '^VMState=').ToString()
  if ($estado -notmatch 'poweroff|saved|aborted') { throw "$nomeVb não está desligada ($estado)" }
  $t = [Diagnostics.Stopwatch]::StartNew()
  # O VBoxManage escreve o progresso ("0%...10%...") no stderr; com 'Stop' o PowerShell 5.1 trata isso como erro.
  # Conferir só pelo código de saída.
  $ErrorActionPreference = 'Continue'
  if ($Acao -eq 'tirar') { & $vbox snapshot $nomeVb take $Nome --description "lab 15: $Nome" 2>&1 | Out-Null }
  else { & $vbox snapshot $nomeVb restore $Nome 2>&1 | Out-Null }
  $ErrorActionPreference = 'Stop'
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage falhou em $nomeVb" }
  '{0} {1} {2}: {3:n1} s' -f $Acao, $Nome, $nomeVb, $t.Elapsed.TotalSeconds
}
