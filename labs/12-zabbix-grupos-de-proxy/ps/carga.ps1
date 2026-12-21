<#
Cadastro do lab 12 pela API: grupo de proxy, proxies e hosts de teste (prefixo l12-, grupo "Carga lab 12").
  .\carga.ps1 -Acao Criar                 grupo gp-local (1m, mínimo 1), gp-proxy-01 e -02, 24 hosts no grupo,
                                          l12-fixo-01 (proxy fixo gp-proxy-01) e l12-observador (itens internos)
  .\carga.ps1 -Acao Estado                grupo, proxies e quantos hosts cada proxy recebeu
  .\carga.ps1 -Acao Failover -Valor 10s   muda o "Failover period" do grupo
  .\carga.ps1 -Acao Minimo -Valor 2       muda o "Minimum number of proxies" do grupo
  .\carga.ps1 -Acao Desligar -Valor 16    desativa 16 hosts do grupo, metade passivos e metade ativos (B6)
  .\carga.ps1 -Acao Religar               reativa os hosts l12- desativados
  .\carga.ps1 -Acao Apagar                apaga os hosts l12-, os proxies, o grupo de proxy e o host group
Hosts: l12-pas-01..12 (agente passivo em 192.168.56.63:10050) e l12-at-01..12 (agente ativo, sem
interface), com agent.ping e system.localtime a cada 10 s. Os hosts são cadastros, não máquinas: o agent2
do gp-agente responde por todos.
#>
param(
  [Parameter(Mandatory)][ValidateSet('Criar', 'Estado', 'Failover', 'Minimo', 'Desligar', 'Religar', 'Apagar')][string]$Acao,
  [string]$Valor,
  [int]$PorTipo = 12
)
. "$PSScriptRoot\lab12-comum.ps1"

function Get-Grupo { @(Invoke-ZbxApi 'proxygroup.get' @{ output = 'extend'; filter = @{ name = @($script:GrupoProxy) } }) | Select-Object -First 1 }
function Get-Proxies { @(Invoke-ZbxApi 'proxy.get' @{ output = @('proxyid', 'name', 'state', 'lastaccess', 'version', 'proxy_groupid', 'local_address', 'operating_mode'); filter = @{ name = @($script:Proxies.Keys) } }) }
function Get-HostsL12 {
  @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host', 'status', 'monitored_by', 'proxyid', 'proxy_groupid', 'assigned_proxyid'); search = @{ host = 'l12-' }; startSearch = $true })
}

function New-HostL12([string]$Nome, [int]$MonitoradoPor, [string]$GrupoProxyId, [string]$ProxyId, [switch]$Passivo, [string]$GrupoId) {
  if ($Nome -notlike 'l12-*') { throw "nome fora do prefixo: $Nome" }
  $id = Get-ZbxId 'host.get' @{ host = $Nome } 'hostid'
  if ($id) { return $id }
  $p = @{ host = $Nome; groups = @(@{ groupid = $GrupoId }); monitored_by = $MonitoradoPor }
  if ($MonitoradoPor -eq 2) { $p['proxy_groupid'] = $GrupoProxyId }
  if ($MonitoradoPor -eq 1) { $p['proxyid'] = $ProxyId }
  if ($Passivo) { $p['interfaces'] = @(@{ type = 1; main = 1; useip = 1; ip = $script:IpAgente; dns = ''; port = '10050' }) }
  $hid = (Invoke-ZbxApi 'host.create' $p).hostids[0]
  $iface = $null
  if ($Passivo) { $iface = (@(Invoke-ZbxApi 'hostinterface.get' @{ output = @('interfaceid'); hostids = @($hid) }))[0].interfaceid }
  $tipo = if ($Passivo) { 0 } else { 7 }
  $itens = @(@{ key_ = 'agent.ping'; name = 'Agente: ping' }, @{ key_ = 'system.localtime'; name = 'Hora local do agente' }) | ForEach-Object {
    $it = @{ hostid = $hid; name = $_.name; key_ = $_.key_; type = $tipo; value_type = 3; delay = '10s'; history = '7d'; trends = '0' }
    if ($iface) { $it['interfaceid'] = $iface }
    $it
  }
  Invoke-ZbxApi 'item.create' @($itens) | Out-Null
  return $hid
}

function Write-Estado {
  $g = Get-Grupo
  $ps = Get-Proxies
  $hs = Get-HostsL12
  $nomes = @{}; foreach ($p in $ps) { $nomes[[string]$p.proxyid] = $p.name }
  if ($g) { 'grupo {0}: estado {1} (0 unknown, 1 offline, 2 recovering, 3 online, 4 degrading), failover {2}, mínimo {3}' -f $g.name, $g.state, $g.failover_delay, $g.min_online }
  else { 'grupo não existe' }
  foreach ($p in $ps) { 'proxy {0}: estado {1} (1 offline, 2 online), versão {2}, último contato {3}' -f $p.name, $p.state, $p.version, $(if ([long]$p.lastaccess) { (ConvertFrom-Epoch ([long]$p.lastaccess)).ToString('HH:mm:ss') } else { '-' }) }
  $doGrupo = @($hs | Where-Object { [int]$_.monitored_by -eq 2 })
  $ativos = @($doGrupo | Where-Object { [int]$_.status -eq 0 })
  foreach ($grupoAtrib in @($ativos | Group-Object assigned_proxyid)) {
    $n = if ($nomes.ContainsKey([string]$grupoAtrib.Name)) { $nomes[[string]$grupoAtrib.Name] } else { "proxyid $($grupoAtrib.Name)" }
    $pas = @($grupoAtrib.Group | Where-Object { $_.host -like 'l12-pas-*' }).Count
    '  {0}: {1} hosts ({2} passivos, {3} ativos)' -f $n, $grupoAtrib.Count, $pas, ($grupoAtrib.Count - $pas)
  }
  'hosts l12-: {0} no total, {1} no grupo ({2} ativados), {3} fora do grupo' -f $hs.Count, $doGrupo.Count, $ativos.Count, ($hs.Count - $doGrupo.Count)
}

switch ($Acao) {
  'Criar' {
    $g = Get-Grupo
    if (-not $g) {
      $gid = (Invoke-ZbxApi 'proxygroup.create' @{ name = $script:GrupoProxy; failover_delay = '1m'; min_online = '1'; description = 'Esteira Lab, lab 12' }).proxy_groupids[0]
      Add-Tempo 'criar-grupo' "proxygroup $($script:GrupoProxy) criado (1m, mínimo 1)"
    } else { $gid = $g.proxy_groupid }
    $ps = Get-Proxies
    foreach ($nome in $script:Proxies.Keys) {
      if (-not @($ps | Where-Object { $_.name -eq $nome }).Count) {
        Invoke-ZbxApi 'proxy.create' @{ name = $nome; operating_mode = 0; proxy_groupid = $gid; local_address = $script:Proxies[$nome]; local_port = '10051' } | Out-Null
        Add-Tempo 'criar-proxy' "$nome ativo no grupo, Address for active agents $($script:Proxies[$nome]):10051"
      }
    }
    $p1 = (@(Get-Proxies | Where-Object { $_.name -eq 'gp-proxy-01' }))[0].proxyid
    $hg = Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid'
    if (-not $hg) { $hg = (Invoke-ZbxApi 'hostgroup.create' @{ name = $script:Grupo }).groupids[0] }
    Add-Tempo 'criar-hosts-inicio' "$($PorTipo * 2) hosts no grupo"
    # Primeiro os passivos, depois os ativos. O server distribui os hosts novos alternando os proxies na
    # ordem do cadastro: com passivo e ativo intercalados, um proxy ficou com os 12 ativos e o outro com os
    # 12 passivos (Dia 0, 30/11). Em blocos, cada proxy recebe metade de cada tipo.
    foreach ($n in 1..$PorTipo) { New-HostL12 ('l12-pas-{0:d2}' -f $n) 2 $gid $null -Passivo -GrupoId $hg | Out-Null }
    foreach ($n in 1..$PorTipo) { New-HostL12 ('l12-at-{0:d2}' -f $n) 2 $gid $null -GrupoId $hg | Out-Null }
    Add-Tempo 'criar-hosts-fim' "$($PorTipo * 2) hosts no grupo"
    New-HostL12 'l12-fixo-01' 1 $null $p1 -Passivo -GrupoId $hg | Out-Null
    # Observador: monitorado pelo server, com os itens internos do grupo e dos proxies (no 8.0 eles só
    # funcionam em host do server).
    $obs = Get-ZbxId 'host.get' @{ host = 'l12-observador' } 'hostid'
    if (-not $obs) {
      $obs = (Invoke-ZbxApi 'host.create' @{ host = 'l12-observador'; groups = @(@{ groupid = $hg }); monitored_by = 0 }).hostids[0]
      $g = $script:GrupoProxy
      $chaves = [ordered]@{
        "zabbix[proxy group,$g,state]" = 3; "zabbix[proxy group,$g,available]" = 3; "zabbix[proxy group,$g,pavailable]" = 0
        "zabbix[proxy group,$g,proxies]" = 4; 'zabbix[proxy,gp-proxy-01,lastaccess]' = 3; 'zabbix[proxy,gp-proxy-02,lastaccess]' = 3
        'zabbix[process,proxy group manager,avg,busy]' = 0
      }
      $itens = @($chaves.Keys | ForEach-Object { @{ hostid = $obs; name = "Interno 10s: $_"; key_ = $_; type = 5; value_type = $chaves[$_]; delay = '10s'; history = '7d'; trends = '0' } })
      Invoke-ZbxApi 'item.create' $itens | Out-Null
    }
    Add-Tempo 'criar-fim' 'l12-fixo-01 e l12-observador'
    Write-Estado
  }
  'Estado' { Write-Estado }
  'Failover' {
    if ($Valor -notmatch '^\d+[smh]?$') { throw 'Valor: um período, ex. 1m ou 10s' }
    $g = Get-Grupo
    Invoke-ZbxApi 'proxygroup.update' @{ proxy_groupid = $g.proxy_groupid; failover_delay = $Valor } | Out-Null
    Add-Tempo 'failover' "de $($g.failover_delay) para $Valor"
  }
  'Minimo' {
    if ($Valor -notmatch '^\d+$') { throw 'Valor: um número' }
    $g = Get-Grupo
    Invoke-ZbxApi 'proxygroup.update' @{ proxy_groupid = $g.proxy_groupid; min_online = $Valor } | Out-Null
    Add-Tempo 'minimo' "de $($g.min_online) para $Valor"
  }
  'Desligar' {
    $n = [int]$Valor; if ($n -lt 2 -or $n % 2) { throw 'Valor: um número par (metade passivos, metade ativos)' }
    $hs = Get-HostsL12
    $alvo = @(@($hs | Where-Object { $_.host -like 'l12-pas-*' } | Sort-Object host -Descending | Select-Object -First ($n / 2)) +
              @($hs | Where-Object { $_.host -like 'l12-at-*' } | Sort-Object host -Descending | Select-Object -First ($n / 2)))
    # Desativar não basta: host desativado continua no grupo, conta na divisão e muda de proxy junto (Dia 2,
    # 01/12, 08h10). Para o grupo ficar com menos hosts, eles saem do grupo (monitorados pelo server) e ficam
    # desativados.
    Invoke-ZbxApi 'host.update' @($alvo | ForEach-Object { @{ hostid = $_.hostid; status = 1; monitored_by = 0 } }) | Out-Null
    Add-Tempo 'desligar' "$($alvo.Count) hosts desativados e fora do grupo: $(@($alvo.host) -join ',')"
  }
  'Religar' {
    $alvo = @(Get-HostsL12 | Where-Object { [int]$_.status -eq 1 -and $_.host -match '^l12-(pas|at)-\d+$' })
    $gid = (Get-Grupo).proxy_groupid
    if ($alvo.Count) { Invoke-ZbxApi 'host.update' @($alvo | ForEach-Object { @{ hostid = $_.hostid; status = 0; monitored_by = 2; proxy_groupid = $gid } }) | Out-Null }
    Add-Tempo 'religar' "$($alvo.Count) hosts reativados e de volta ao grupo"
  }
  'Apagar' {
    $hs = Get-HostsL12
    if ($hs.Count) { Invoke-ZbxApi 'host.delete' @($hs.hostid) | Out-Null }
    $ps = Get-Proxies
    if ($ps.Count) { Invoke-ZbxApi 'proxy.delete' @($ps.proxyid) | Out-Null }
    $g = Get-Grupo
    if ($g) { Invoke-ZbxApi 'proxygroup.delete' @($g.proxy_groupid) | Out-Null }
    $hg = Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid'
    $hgApagado = $false
    if ($hg) {
      $resto = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid'); groupids = @($hg) })
      if ($resto.Count -eq 0) { Invoke-ZbxApi 'hostgroup.delete' @($hg) | Out-Null; $hgApagado = $true }
    }
    Add-Tempo 'apagar' "$($hs.Count) hosts l12-, $($ps.Count) proxies, grupo de proxy: $([bool]$g), host group apagado: $hgApagado"
    $sobra = @(Get-HostsL12).Count + @(Get-Proxies).Count + @(Invoke-ZbxApi 'proxygroup.get' @{ output = @('proxy_groupid'); filter = @{ name = @($script:GrupoProxy) } }).Count
    "objetos l12-/gp- que sobraram: $sobra"
  }
}
