<#
.SYNOPSIS
  snmpget/snmpwalk no zabbix-app contra uma CHR, com os segredos de saidas\lab06\segredos.env pela entrada padrão.

.EXAMPLE
  .\snmp-teste.ps1 v3 192.168.56.61 get 1.3.6.1.2.1.1.5.0 1.3.6.1.2.1.1.2.0
  .\snmp-teste.ps1 v2c 192.168.56.62 walk 1.3.6.1.2.1.2.2.1.2
  .\snmp-teste.ps1 public 192.168.56.62 get 1.3.6.1.2.1.1.5.0     # deve dar tempo esgotado
#>
param(
    [Parameter(Mandatory, Position = 0)][ValidateSet('v2c', 'v3', 'public')][string]$Modo,
    [Parameter(Mandatory, Position = 1)][string]$Ip,
    [Parameter(Mandatory, Position = 2)][ValidateSet('get', 'walk')][string]$Op,
    [Parameter(Mandatory, Position = 3, ValueFromRemainingArguments)][string[]]$Oids
)
. "$PSScriptRoot\lab06-comum.ps1"
$entrada = Get-EntradaSnmp
try {
    Invoke-ScriptVm 'zabbix-app' 'snmp-teste.sh' (@($Modo, $Ip, $Op) + $Oids) -Entrada $entrada -SemFalhar
} finally { Remove-Variable entrada }
