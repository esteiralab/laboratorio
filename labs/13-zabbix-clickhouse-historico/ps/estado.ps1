<#
Estado das VMs do lab 13 (só leitura): versões, contagens, o que sobrou de outros labs, disco e memória.
  .\estado.ps1                 as três (zabbix-app, zabbix-db, ch-historico; a ligada tem de existir)
  .\estado.ps1 -Vm zabbix-db   uma só
Cada saída vai para estado-<vm>[-<rotulo>].txt na pasta de saídas (LAB13_SAIDAS) e também para a tela.
#>
param([ValidateSet('todas', 'zabbix-app', 'zabbix-db', 'ch-historico')][string]$Vm = 'todas', [string]$Rotulo = '')
. "$PSScriptRoot\lab13-comum.ps1"
$arq = @{ 'zabbix-app' = 'estado-app.sh'; 'zabbix-db' = 'estado-db.sh'; 'ch-historico' = 'estado-ch.sh' }
$alvo = if ($Vm -eq 'todas') { @('zabbix-app', 'zabbix-db', 'ch-historico') } else { @($Vm) }
foreach ($v in $alvo) {
  $sufixo = if ($Rotulo) { "-$Rotulo" } else { '' }
  $destino = Join-Path $script:Saidas "estado-$v$sufixo.txt"
  Invoke-Remoto -Vm $v -Arquivo $arq[$v] | Tee-Object -FilePath $destino
  Add-Tempo "estado-$v" $destino | Out-Null
}
