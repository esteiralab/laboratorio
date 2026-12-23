<#
Muda a memória de uma VM do lab 13 (VBoxManage modifyvm), SÓ com a VM desligada e só nas VMs do lab.
  .\memoria.ps1 -Vm zabbix-db -MB 3072
  .\memoria.ps1 -Vm zabbix-db -Ler          mostra a memória atual
A volta ao snapshot "antes-13" também devolve a memória de antes.
#>
param(
  [Parameter(Mandatory)][ValidateSet('zabbix-app', 'zabbix-db', 'ch-historico')][string]$Vm,
  [int]$MB,
  [switch]$Ler
)
. "$PSScriptRoot\lab13-comum.ps1"
$nomeVb = Get-NomeVbox $Vm
$info = & $script:VBox showvminfo $nomeVb --machinereadable
if ($Ler) { ($info | Select-String '^memory=').ToString(); return }
if ($MB -lt 512 -or $MB -gt 8192) { throw 'Informe -MB entre 512 e 8192' }
if (($info | Select-String '^VMState=').ToString() -notmatch 'poweroff|saved|aborted') { throw "$nomeVb não está desligada" }
& $script:VBox modifyvm $nomeVb --memory $MB
if ($LASTEXITCODE -ne 0) { throw 'VBoxManage modifyvm falhou' }
Add-Tempo 'memoria' "$nomeVb -> $MB MB"
