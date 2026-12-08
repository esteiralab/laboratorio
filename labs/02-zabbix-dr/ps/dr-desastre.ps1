<#
.SYNOPSIS
  Artigo 2: o desastre. Destrói POR COMPLETO a VM pedida (vagrant destroy -f).

.DESCRIPTION
  Travas:
  - só aceita zabbix-db ou zabbix-app;
  - confere no VirtualBox que a VM se chama <prefixo><vm> (padrão esteiralab-<vm>) (nunca a lab-base nem
    outra VM do InfraLocal);
  - exige -ConfirmarNome igual a -Vm;
  - exige que a VM tenha o marcador /etc/esteiralab-lab (a VM precisa estar ligada para o
    script conferir). Para forçar, de propósito: -ForcarSemMarcador.
  O backup fica na zabbix-bkp, que este script nunca toca.

.EXAMPLE
  .\dr-desastre.ps1 -Vm zabbix-db -ConfirmarNome zabbix-db
#>
param(
    [Parameter(Mandatory)][ValidateSet('zabbix-db', 'zabbix-app')][string]$Vm,
    [Parameter(Mandatory)][string]$ConfirmarNome,
    [string]$Saida = '',   # padrão: <raiz do repositório>\saidas\artigo-02
    [switch]$ForcarSemMarcador
)
. (Join-Path $PSScriptRoot 'comum.ps1')
Initialize-Saida (Get-LabSaida 'artigo-02' $Saida)

if ($ConfirmarNome -ne $Vm) { throw "Recusado: -ConfirmarNome ('$ConfirmarNome') diferente de -Vm ('$Vm')." }
Assert-VmDestrutivel $Vm
if (-not $ForcarSemMarcador) {
    if ((Get-EstadoVm $Vm) -ne 'running') { throw "Recusado: a VM $Vm está desligada e o script não consegue conferir o marcador /etc/esteiralab-lab. Ligue com 'vagrant up $Vm' ou use -ForcarSemMarcador." }
    $marcador = (Get-SaidaDaVm $Vm 'test -f /etc/esteiralab-lab && echo sim || echo nao').Trim()
    if ($marcador -ne 'sim') { throw "Recusado: a VM $Vm não tem o marcador /etc/esteiralab-lab (não é uma VM do laboratório de estudo, ou foi criada antes do marcador: rode 'vagrant provision $Vm --provision-with base'). Para forçar, de propósito: -ForcarSemMarcador." }
}
if ((Get-EstadoVm 'zabbix-bkp') -ne 'running') { Write-Warning 'A zabbix-bkp está desligada: confira que há backup recente antes de seguir.' }

$ultimo = Get-SaidaDaVm 'zabbix-bkp' 'sudo tail -n 3 /srv/backup/backup.csv'
Write-Host "Últimos registros de backup:`n$ultimo"

Write-Marco 'desastre' $Vm
Invoke-Vagrant @('destroy', '-f', $Vm)
Write-Marco 'vm-destruida' $Vm
Write-Host "A VM $Vm não existe mais. Reconstrução: .\dr-reconstruir.ps1 -Vm $Vm" -ForegroundColor Yellow
