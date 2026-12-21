<#
Derruba ou volta o gp-proxy-01 (só ele) e grava a hora no tempos.csv.
  .\queda.ps1 -Modo servico -Acao cair   -Rotulo A1     systemctl stop zabbix-proxy
  .\queda.ps1 -Modo servico -Acao voltar -Rotulo A1     systemctl start zabbix-proxy
  .\queda.ps1 -Modo vm      -Acao cair   -Rotulo B1     VBoxManage controlvm <prefixo>gp-proxy-01 poweroff (queda abrupta)
  .\queda.ps1 -Modo vm      -Acao voltar -Rotulo B1     vagrant up gp-proxy-01 (pelo vagrant-lab.ps1)
  .\queda.ps1 -Modo rede    -Acao cair   -Rotulo B2     iptables: sem saída para o server na 10051 (vm\rede.sh)
  .\queda.ps1 -Modo rede-ct -Acao cair   -Rotulo B2     idem, e apaga as conexões abertas do conntrack
  .\queda.ps1 -Modo rede    -Acao voltar -Rotulo B2     tira a regra
No tempos.csv: "queda-cair" ou "queda-voltar", e a nota "<rótulo> <modo> fim=<hora em que o comando voltou>".
A hora da linha é a de antes do comando (T0 ou T4).
#>
param(
  [Parameter(Mandatory)][ValidateSet('servico', 'vm', 'rede', 'rede-ct')][string]$Modo,
  [Parameter(Mandatory)][ValidateSet('cair', 'voltar')][string]$Acao,
  [Parameter(Mandatory)][string]$Rotulo
)
. "$PSScriptRoot\lab12-comum.ps1"
$vm = 'gp-proxy-01'
# O VBoxManage e o vagrant escrevem o progresso no stderr: com 'Stop', o PowerShell 5.1 trata isso como erro
# e aborta no meio da queda (Dia 1, B1). Aqui o erro se confere pelo código de saída.
$ErrorActionPreference = 'Continue'
$inicio = Get-Date
$saida = switch ("$Modo/$Acao") {
  'servico/cair'   { Invoke-Remoto $vm 'systemctl stop zabbix-proxy; echo "zabbix-proxy: $(systemctl is-active zabbix-proxy)"' }
  'servico/voltar' { Invoke-Remoto $vm 'systemctl start zabbix-proxy; echo "zabbix-proxy: $(systemctl is-active zabbix-proxy)"' }
  'vm/cair'        { & $script:VBox controlvm "$(Get-LabPrefixoVm)$vm" poweroff 2>&1 | Out-String; "VBoxManage saiu com $LASTEXITCODE" }
  'vm/voltar'      { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:InfraLocal 'vagrant-lab.ps1') up $vm 2>&1 | Out-String; "vagrant up saiu com $LASTEXITCODE" }
  'rede/cair'      { Invoke-ScriptVm $vm 'rede.sh' @('cair') }
  'rede-ct/cair'   { Invoke-ScriptVm $vm 'rede.sh' @('cair-ct') }
  { $_ -in 'rede/voltar', 'rede-ct/voltar' } { Invoke-ScriptVm $vm 'rede.sh' @('voltar') }
}
$fim = Get-Date
$linha = '{0};queda-{1};{2} {3} fim={4}' -f $inicio.ToString('o'), $Acao, $Rotulo, $Modo, $fim.ToString('o')
[IO.File]::AppendAllText((Join-Path $script:Saidas 'tempos.csv'), $linha + "`n", $script:Utf8)
$linha
$saida
