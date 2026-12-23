<#
Aponta o histórico do Zabbix para o ClickHouse (ou volta ao PostgreSQL). Roda no zabbix-app.
  .\config-server.ps1 -Ligar          HistoryProvider no zabbix_server.conf e $HISTORY_PROVIDERS no zabbix.conf.php
                                      (cópia de segurança antes; reinicia o server e o php-fpm)
  .\config-server.ps1 -Desligar       tira os dois blocos (volta ao PostgreSQL) e reinicia
  .\config-server.ps1 -Ligar -UrlClickhouse http://192.168.56.71:8123
  .\config-server.ps1 -Ligar -Tipos uint,dbl          só estes value_types vão ao ClickHouse (B7a)
  .\config-server.ps1 -Ligar -SenhaClickhouse x -LogLento   senha errada de propósito e LogSlowQueries=1 (B7b)
A senha do usuário zabbix do ClickHouse é a LAB_SENHA (nível 2), enviada pelo corpo do comando; nunca é impressa.
#>
param([switch]$Ligar, [switch]$Desligar, [string]$UrlClickhouse = 'http://192.168.56.71:8123',
      [string]$Tipos = '', [string]$SenhaClickhouse = '', [switch]$LogLento)
. "$PSScriptRoot\lab13-comum.ps1"
if ($Ligar -eq $Desligar) { throw 'Use -Ligar ou -Desligar' }
$t = [Diagnostics.Stopwatch]::StartNew()
if ($Ligar) {
  $senha = if ($SenhaClickhouse) { $SenhaClickhouse } else { Get-LabValor -Nome 'LAB_SENHA' }
  Invoke-Remoto -Vm 'zabbix-app' -Arquivo 'config-server.sh' -Argumentos @($UrlClickhouse) -Variaveis @{ LAB_SENHA = $senha; LAB13_TIPOS = ($Tipos -replace '\s', ''); LAB13_LOGLENTO = $(if ($LogLento) { '1' } else { '0' }) }
  Add-Tempo 'config-ligar' ('{0:n0} s' -f $t.Elapsed.TotalSeconds)
} else {
  Invoke-Remoto -Vm 'zabbix-app' -Arquivo 'voltar-sql.sh'
  Add-Tempo 'config-desligar' ('{0:n0} s' -f $t.Elapsed.TotalSeconds)
}
