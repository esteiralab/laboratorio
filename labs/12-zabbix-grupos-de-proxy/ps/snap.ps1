<#
Snapshots das VMs novas do lab 12 (só gp-proxy-01, gp-proxy-02 e gp-agente, com o prefixo esteiralab- ou o de ESTEIRALAB_PREFIXO_VM; recusa outro nome).
  .\snap.ps1 tirar      pronto-12
  .\snap.ps1 restaurar  pronto-12
  .\snap.ps1 apagar     pronto-12
  .\snap.ps1 listar
As VMs precisam estar desligadas. Mede o tempo. O zabbix-app e o zabbix-db não ganham snapshot no lab 12:
o artigo só cadastra objetos pela API e os apaga no fim (carga.ps1 -Acao Apagar).
#>
param(
  [Parameter(Mandatory)][ValidateSet('tirar', 'restaurar', 'apagar', 'listar')][string]$Acao,
  [string]$Nome,
  [string[]]$Vms = @('gp-proxy-01', 'gp-proxy-02', 'gp-agente')
)
$ErrorActionPreference = 'Stop'
$vbox = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
. (Join-Path $PSScriptRoot '..\..\..\scripts\lib\lab-env.ps1')   # Get-LabPrefixoVm
$prefixoVm = Get-LabPrefixoVm

foreach ($vm in $Vms) {
  if ($vm -notmatch '^(gp-proxy-01|gp-proxy-02|gp-agente)$') { throw "VM fora do lab 12: $vm" }
  $nomeVb = "$prefixoVm$vm"
  if ($Acao -eq 'listar') { "== $nomeVb"; & $vbox snapshot $nomeVb list --machinereadable | Select-String '^SnapshotName'; continue }
  if (-not $Nome) { throw 'Falta o nome do snapshot' }
  $estado = (& $vbox showvminfo $nomeVb --machinereadable | Select-String '^VMState=').ToString()
  if ($estado -notmatch 'poweroff|saved|aborted') { throw "$nomeVb não está desligada ($estado)" }
  $t = [Diagnostics.Stopwatch]::StartNew()
  switch ($Acao) {
    'tirar'     { & $vbox snapshot $nomeVb take $Nome --description "lab 12: $Nome" | Out-Null }
    'restaurar' { & $vbox snapshot $nomeVb restore $Nome | Out-Null }
    'apagar'    { & $vbox snapshot $nomeVb delete $Nome | Out-Null }
  }
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage falhou em $nomeVb" }
  '{0} {1} {2}: {3:n1} s' -f $Acao, $Nome, $nomeVb, $t.Elapsed.TotalSeconds
}
