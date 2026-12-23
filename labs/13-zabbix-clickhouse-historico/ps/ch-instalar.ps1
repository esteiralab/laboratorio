<#
ClickHouse do lab 13 (VM ch-historico, 192.168.56.71).
  .\ch-instalar.ps1                simula e instala o canal lts, versão fixa de versoes.env, e cria banco e usuário zabbix
  .\ch-instalar.ps1 -Simular       só simula (nada é instalado)
  .\ch-instalar.ps1 -Esquema       cria as 6 tabelas (history_all.sh, a partir do zabbix-app), com TTL de 90 dias
  .\ch-instalar.ps1 -Esquema -TtlSegundos 2678400     31 dias explícitos
  .\ch-instalar.ps1 -Esquema -TtlPadrao -Banco ttl_teste   sem --ttl, em outro banco (B4)
  .\ch-instalar.ps1 -Canal stable -Versao <serie.build do stable> -ForaDaFaixa   B6: troca o repositório para o stable e sobe a versão fora da faixa
A senha do usuário zabbix do ClickHouse é a LAB_SENHA do lab.env (nível 2); o usuário default não é mexido nem foi conferido (o ufw da VM só libera a porta 8123 para o zabbix-app e para o Windows).
#>
param([switch]$Simular, [switch]$Esquema, [int]$TtlSegundos = 7776000, [switch]$TtlPadrao, [string]$Banco = 'zabbix', [string]$Canal, [string]$Versao, [switch]$ForaDaFaixa)
. "$PSScriptRoot\lab13-comum.ps1"
$v = Get-LabVersoes
if (-not $Canal) { $Canal = $v['CLICKHOUSE_CANAL'] }
if (-not $Versao) { $Versao = $v['CLICKHOUSE_SERIE'] + '.' + $v['CLICKHOUSE_BUILD'] }
$senha = Get-LabValor -Nome 'LAB_SENHA'
if ($Esquema) {
  Invoke-Remoto -Vm 'zabbix-app' -Arquivo 'ch-esquema.sh' -Argumentos @('http://192.168.56.71:8123', $(if ($TtlPadrao) { 'padrao' } else { "$TtlSegundos" }), $Banco) -Variaveis @{ LAB_SENHA = $senha }
  Add-Tempo 'ch-esquema' "banco $Banco, TTL $(if ($TtlPadrao) { 'padrão' } else { "$TtlSegundos s" })"
} else {
  $modo = if ($Simular) { 'simular' } else { 'instalar' }
  $t = [Diagnostics.Stopwatch]::StartNew()
  Invoke-Remoto -Vm 'ch-historico' -Arquivo 'ch-instalar.sh' -Argumentos @($modo, $Canal, $Versao, $(if ($ForaDaFaixa) { 'fora-da-faixa' } else { '' })) -Variaveis @{ LAB_SENHA = $senha }
  Add-Tempo "ch-$modo" ('{0} {1}: {2:n0} s' -f $Canal, $Versao, $t.Elapsed.TotalSeconds)
}
