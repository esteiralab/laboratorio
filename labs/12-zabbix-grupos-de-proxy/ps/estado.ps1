<#
Estado real antes do cadastro (passo 0.4) e conferências de cada dia, só leitura.
  .\estado.ps1                 versão do server, banco (TimescaleDB?), objetos l12-/gp- que sobraram, log do
                               server sobre grupo de proxy, métodos do token, relógio, memória e disco das VMs
  .\estado.ps1 -SoVms          só relógio, memória e disco das VMs ligadas
Grava em estado-<hora>.txt nas saídas.
#>
param([switch]$SoVms)
. "$PSScriptRoot\lab12-comum.ps1"
$out = New-Object 'System.Collections.Generic.List[string]'
function Add-Linha([string]$t) { $out.Add($t); $t }

if (-not $SoVms) {
  Add-Linha "== $(Get-Date -Format o) estado do lab 12"
  Add-Linha "server (apiinfo.version): $(Invoke-ZbxApi 'apiinfo.version' @() -SemToken)"
  Add-Linha ('banco: ' + ((Invoke-Remoto 'zabbix-db' @'
v=$(runuser -u postgres -- psql -Atc 'show server_version')
ts=$(runuser -u postgres -- psql -d zabbix -Atc "select extversion from pg_extension where extname = 'timescaledb'" 2>&1)
hyp=$(runuser -u postgres -- psql -d zabbix -Atc "select count(*) from timescaledb_information.hypertables" 2>/dev/null || echo '-')
echo "PostgreSQL $v; TimescaleDB: ${ts:-não instalada no banco zabbix}; hypertables: $hyp"
'@) -join ' '))
  $sobra = @(Invoke-ZbxApi 'host.get' @{ output = @('host'); search = @{ host = 'l12-' }; startSearch = $true }).Count
  Add-Linha "hosts l12- existentes: $sobra; host group '$($script:Grupo)': $([bool](Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid'))"
  foreach ($m in 'proxy.get', 'proxygroup.get', 'action.get') {
    try { $n = Invoke-ZbxApi $m @{ countOutput = $true }; Add-Linha "token: $m liberado ($n objetos)" }
    catch { Add-Linha "token: $m -> $($_.Exception.Message)" }
  }
  foreach ($m in 'proxy.delete', 'proxygroup.delete', 'action.delete', 'hostgroup.delete') {
    try { Invoke-ZbxApi $m @('0') | Out-Null; Add-Linha "token: $m liberado" }
    catch { Add-Linha "token: $m -> $(if ($_.Exception.Message -match 'No permissions to call') { 'NEGADO' } else { 'liberado (' + $_.Exception.Message + ')' })" }
  }
  try { $pg = @(Invoke-ZbxApi 'proxygroup.get' @{ output = @('name') }); Add-Linha "grupos de proxy existentes: $(@($pg.name) -join ', ')" } catch { }
  try { $px = @(Invoke-ZbxApi 'proxy.get' @{ output = @('name') }); Add-Linha "proxies existentes: $(@($px.name) -join ', ')" } catch { }
  Add-Linha ('log do server (grupo de proxy): ' + ((Invoke-Remoto 'zabbix-app' @'
f=/var/log/zabbix/zabbix_server.log
echo "LogLevel=$(grep -E '^DebugLevel=' /etc/zabbix/zabbix_server.conf | cut -d= -f2)"
echo "linhas com 'proxy group': $(grep -ci 'proxy group' $f)"; grep -i 'proxy group' $f | tail -3
echo "processos: $(ps -eo args | grep -c '[p]roxy group manager')"
'@) -join ' | '))
}

Add-Linha "== $(Get-Date -Format o) VMs: relógio (VM menos Windows), memória e disco"
foreach ($vm in $script:Vms.Keys) {
  $antes = Get-EpochAgora
  try { $r = @(Invoke-Remoto $vm 'echo "$(date +%s.%N)|$(free -m | awk ''/^Mem:/ {print $2" total, "$3" usados, "$7" disponíveis (MB)"}'')|$(df -h / | awk ''NR==2 {print $3" usados de "$2}'')"' -Timeout 4) }
  catch { $r = @() }
  $depois = Get-EpochAgora
  if (-not $r.Count -or -not $r[0]) { Add-Linha "$vm desligada ou sem SSH"; continue }
  $c = $r[0].Split('|')
  Add-Linha ('{0}: relógio {1:+0.00;-0.00} s (ida e volta {2:n2} s); memória {3}; disco {4}' -f $vm, ([double]$c[0] - ($antes + $depois) / 2), ($depois - $antes), $c[1], $c[2])
}
$arq = Join-Path $script:Saidas ('estado-{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmm'))
[IO.File]::WriteAllText($arq, (($out -join "`n") + "`n"), $script:Utf8)
