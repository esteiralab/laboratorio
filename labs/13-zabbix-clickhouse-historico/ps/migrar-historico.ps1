<#
Migra o histórico do PostgreSQL para o ClickHouse com os scripts OFICIAIS do Zabbix 8.0 (inteiros, sem filtro).
  .\migrar-historico.ps1                  export, import, conferir e limpar, em ordem, com o tempo de cada um
  .\migrar-historico.ps1 -Passo export    só um passo: export | import | conferir | limpar
Roda no zabbix-app (tem o psql e acesso aos dois bancos). A conferência compara contagem e soma dos 600 itens l13-serie.
Antes, o medir.ps1 (ou carga.ps1) grava a lista de itemid em /tmp/l13/itemids-l13.txt do zabbix-app (este script envia).
#>
param([ValidateSet('tudo', 'export', 'import', 'conferir', 'limpar')][string]$Passo = 'tudo', [string]$UrlClickhouse = 'http://192.168.56.71:8123')
. "$PSScriptRoot\lab13-comum.ps1"
$hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid'); search = @{ host = 'l13-serie-' } })
$ids = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid'); hostids = @($hs.hostid) } | ForEach-Object { $_.itemid })
$arq = Join-Path $script:Saidas 'itemids-l13.txt'
[IO.File]::WriteAllText($arq, ($ids -join "`n") + "`n", $script:Utf8)
Send-Arquivos 'zabbix-app' @($arq)
$t = [Diagnostics.Stopwatch]::StartNew()
$saida = Invoke-Remoto -Vm 'zabbix-app' -Arquivo 'migrar-historico.sh' -Argumentos @($Passo, $UrlClickhouse) -Variaveis @{ LAB_SENHA = (Get-LabValor -Nome 'LAB_SENHA') }
$saida | Tee-Object -FilePath (Join-Path $script:Saidas "migracao-$Passo.txt")
Add-Tempo "migrar-$Passo" ('{0:n0} s' -f $t.Elapsed.TotalSeconds)
