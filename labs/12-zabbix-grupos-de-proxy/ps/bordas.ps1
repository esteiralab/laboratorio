<#
Bordas do Dia 2 que são só cadastro pela API (as outras usam carga.ps1, queda.ps1 e agente-instalar.sh).
  .\bordas.ps1 -Borda B1            host l12-trap-01 no grupo de proxy, com interface SNMP e um item "SNMP trap"
                                    (snmptrap.fallback): a API aceita? (o manual: traps não funcionam em grupo)
  .\bordas.ps1 -Borda B7            item interno zabbix[proxy group,gp-local,state] no l12-pas-01 (host do grupo)
  .\bordas.ps1 -Borda Ver           estado e erro dos itens das bordas e do l12-observador
  .\bordas.ps1 -Borda Desfazer      apaga o l12-trap-01 e o item interno do l12-pas-01
  .\bordas.ps1 -Borda B3Abrir       autorregistro (B3): grava o tls_accept de antes em b3-antes.txt, aceita também
                                    conexão sem criptografia (3) e cria a ação "l12 autorregistro B3" (metadado
                                    l12-auto, nome l12-auto-, condição "proxy group" = gp-local, nova no 8.0)
  .\bordas.ps1 -Borda B3Ver         o host l12-auto-01 (monitorado por, proxy atribuído) e os eventos de autorregistro
  .\bordas.ps1 -Borda B3Fechar      volta o tls_accept de antes, apaga a ação e o l12-auto-01
  .\bordas.ps1 -Borda Contar -Desde <hora> -Ate <hora>
                                    valores de agent.ping por host na janela: quantos, esperado, maior buraco e
                                    dobros (dois clocks do mesmo item a menos de 5 s), para o B2 e o B8
Tudo com prefixo l12-; o carga.ps1 -Acao Apagar também leva o que sobrar. O B3 mexe numa configuração
global do autorregistro (os labs 04 e 05 usam só PSK): o B3Fechar volta ao valor gravado no B3Abrir.
#>
param(
  [Parameter(Mandatory)][ValidateSet('B1', 'B7', 'Ver', 'Desfazer', 'B3Abrir', 'B3Ver', 'B3Fechar', 'Contar')][string]$Borda,
  [datetime]$Desde, [datetime]$Ate
)
. "$PSScriptRoot\lab12-comum.ps1"
$acaoB3 = 'l12 autorregistro B3'
$antesB3 = Join-Path $script:Saidas 'b3-antes.txt'
$nomesTls = @{ '1' = 'só sem criptografia'; '2' = 'só PSK'; '3' = 'sem criptografia e PSK' }
$chaveB7 = "zabbix[proxy group,$($script:GrupoProxy),state]"
$hg = Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid'
$gid = Get-ZbxId 'proxygroup.get' @{ name = $script:GrupoProxy } 'proxy_groupid'

switch ($Borda) {
  'B1' {
    $h = Get-ZbxId 'host.get' @{ host = 'l12-trap-01' } 'hostid'
    if (-not $h) {
      $h = (Invoke-ZbxApi 'host.create' @{ host = 'l12-trap-01'; groups = @(@{ groupid = $hg }); monitored_by = 2; proxy_groupid = $gid
          interfaces = @(@{ type = 2; main = 1; useip = 1; ip = $script:IpAgente; dns = ''; port = '161'; details = @{ version = 2; bulk = 1; community = '{$SNMP_COMMUNITY}' } }) }).hostids[0]
    }
    $if = (@(Invoke-ZbxApi 'hostinterface.get' @{ output = @('interfaceid'); hostids = @($h) }))[0].interfaceid
    try {
      $r = Invoke-ZbxApi 'item.create' @{ hostid = $h; interfaceid = $if; name = 'Trap SNMP (fallback)'; key_ = 'snmptrap.fallback'; type = 17; value_type = 2 }
      $res = "a API ACEITOU o item SNMP trap no host do grupo (itemid $($r.itemids[0]))"
    } catch { $res = "a API RECUSOU: $($_.Exception.Message)" }
    Add-Tempo 'borda-b1' $res
  }
  'B7' {
    $h = Get-ZbxId 'host.get' @{ host = 'l12-pas-01' } 'hostid'
    try {
      $r = Invoke-ZbxApi 'item.create' @{ hostid = $h; name = "Interno no host do grupo: $chaveB7"; key_ = $chaveB7; type = 5; value_type = 3; delay = '10s' }
      $res = "a API aceitou o item interno no l12-pas-01 (itemid $($r.itemids[0])); ver o estado com -Borda Ver depois de 1 min"
    } catch { $res = "a API RECUSOU: $($_.Exception.Message)" }
    Add-Tempo 'borda-b7' $res
  }
  'Ver' {
    $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host'); filter = @{ host = @('l12-trap-01', 'l12-pas-01', 'l12-observador') } })
    $its = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'hostid', 'key_', 'state', 'error', 'lastvalue', 'lastclock'); hostids = @($hs.hostid); filter = @{ type = @(5, 17) } })
    $nome = @{}; foreach ($h in $hs) { $nome[[string]$h.hostid] = $h.host }
    foreach ($i in $its) {
      '{0} | {1} | {2} | último valor: {3} ({4}) | erro: {5}' -f $nome[[string]$i.hostid], $i.key_, $(if ($i.state -eq '1') { 'NÃO SUPORTADO' } else { 'normal' }),
        $i.lastvalue, $(if ([long]$i.lastclock) { (ConvertFrom-Epoch ([long]$i.lastclock)).ToString('HH:mm:ss') } else { '-' }), $i.error
    }
  }
  'Desfazer' {
    $h = Get-ZbxId 'host.get' @{ host = 'l12-trap-01' } 'hostid'
    if ($h) { Invoke-ZbxApi 'host.delete' @($h) | Out-Null }
    $hp = Get-ZbxId 'host.get' @{ host = 'l12-pas-01' } 'hostid'
    $it = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid'); hostids = @($hp); filter = @{ key_ = @($chaveB7) } })
    if ($it.Count) { Invoke-ZbxApi 'item.delete' @($it.itemid) | Out-Null }
    Add-Tempo 'bordas-desfazer' "l12-trap-01 apagado: $([bool]$h); item interno do l12-pas-01 apagado: $($it.Count)"
  }
  'B3Abrir' {
    # Só o tls_accept é lido e gravado; a identidade e a PSK não saem da API.
    $antes = [string](Invoke-ZbxApi 'autoregistration.get' @{ output = @('tls_accept') }).tls_accept
    if (-not (Test-Path $antesB3)) { [IO.File]::WriteAllText($antesB3, $antes, $script:Utf8) }
    Invoke-ZbxApi 'autoregistration.update' @{ tls_accept = 3 } | Out-Null
    $depois = [string](Invoke-ZbxApi 'autoregistration.get' @{ output = @('tls_accept') }).tls_accept
    Add-Tempo 'b3-autorregistro' "tls_accept de $antes ($($nomesTls[$antes])) para $depois ($($nomesTls[$depois]))"
    if (-not (Get-ZbxId 'action.get' @{ name = $acaoB3 } 'actionid')) {
      $r = Invoke-ZbxApi 'action.create' @{ name = $acaoB3; eventsource = 2; status = 0
        filter = @{ evaltype = 1; conditions = @(
          @{ conditiontype = 24; operator = 2; value = 'l12-auto' },    # metadado contém l12-auto
          @{ conditiontype = 22; operator = 2; value = 'l12-auto-' },   # nome contém l12-auto- (os l12-at- ficam fora)
          @{ conditiontype = 29; operator = 0; value = $gid }) }         # proxy group = gp-local (8.0)
        operations = @(@{ operationtype = 2 }, @{ operationtype = 4; opgroup = @(@{ groupid = $hg }) }) }
      Add-Tempo 'b3-acao' "ação criada (actionid $($r.actionids[0])): metadado l12-auto, nome l12-auto-, proxy group gp-local; adiciona o host ao grupo $($script:Grupo)"
    }
  }
  'B3Ver' {
    $ps = @(Invoke-ZbxApi 'proxy.get' @{ output = @('proxyid', 'name') })
    $nomeP = @{}; foreach ($p in $ps) { $nomeP[[string]$p.proxyid] = $p.name }
    $h = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host', 'status', 'monitored_by', 'proxyid', 'proxy_groupid', 'assigned_proxyid'); filter = @{ host = @('l12-auto-01') }; selectHostGroups = @('name') })
    if ($h.Count) {
      $x = $h[0]
      'l12-auto-01: hostid {0}, status {5} (0 ativo, 1 desativado), monitored_by {1} (0 server, 1 proxy, 2 grupo), proxy_groupid {2}, proxy atribuído {3}, grupos: {4}' -f $x.hostid, $x.monitored_by, $x.proxy_groupid, $nomeP[[string]$x.assigned_proxyid], (@($x.hostgroups.name) -join ', '), $x.status
    } else { 'l12-auto-01 não existe' }
    $desdeB3 = @(Get-Content (Join-Path $script:Saidas 'tempos.csv') -Encoding UTF8 | Where-Object { $_ -match ';b3-autorregistro;' }) | Select-Object -Last 1
    $t = if ($desdeB3) { ConvertTo-Epoch ([datetime]$desdeB3.Split(';')[0]) } else { [long](Get-EpochAgora) - 3600 }
    $ev = @(Invoke-ZbxApi 'event.get' @{ output = @('eventid', 'clock', 'objectid', 'name'); source = 2; object = 3; time_from = $t; sortfield = @('clock'); sortorder = 'ASC' })
    "eventos de autorregistro desde $((ConvertFrom-Epoch $t).ToString('HH:mm:ss')): $($ev.Count)"
    foreach ($e in $ev) { '  {0} evento {1} (autoreg_host {2}) {3}' -f (ConvertFrom-Epoch ([long]$e.clock)).ToString('HH:mm:ss'), $e.eventid, $e.objectid, $e.name }
  }
  'B3Fechar' {
    $antes = if (Test-Path $antesB3) { [IO.File]::ReadAllText($antesB3).Trim() } else { '2' }
    Invoke-ZbxApi 'autoregistration.update' @{ tls_accept = [int]$antes } | Out-Null
    $agora = [string](Invoke-ZbxApi 'autoregistration.get' @{ output = @('tls_accept') }).tls_accept
    $a = Get-ZbxId 'action.get' @{ name = $acaoB3 } 'actionid'
    if ($a) { Invoke-ZbxApi 'action.delete' @($a) | Out-Null }
    $h = Get-ZbxId 'host.get' @{ host = 'l12-auto-01' } 'hostid'
    if ($h) { Invoke-ZbxApi 'host.delete' @($h) | Out-Null }
    Add-Tempo 'b3-fechar' "tls_accept de volta a $agora ($($nomesTls[$agora])); ação apagada: $([bool]$a); l12-auto-01 apagado: $([bool]$h)"
    if ($agora -ne $antes) { throw "tls_accept ficou $agora, e o de antes era $antes" }
    Remove-Item $antesB3
  }
  'Contar' {
    if (-not $Desde -or -not $Ate) { throw 'Contar pede -Desde e -Ate' }
    $t0 = ConvertTo-Epoch $Desde; $t1 = ConvertTo-Epoch $Ate
    $ps = @(Invoke-ZbxApi 'proxy.get' @{ output = @('proxyid', 'name') })
    $nomeP = @{}; foreach ($p in $ps) { $nomeP[[string]$p.proxyid] = $p.name }
    $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host', 'assigned_proxyid', 'status'); search = @{ host = 'l12-' }; startSearch = $true } | Where-Object { $_.host -like 'l12-pas-*' -or $_.host -like 'l12-at-*' })
    $its = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'hostid'); hostids = @($hs.hostid); filter = @{ key_ = @('agent.ping') } })
    $hist = @(Invoke-ZbxApi 'history.get' @{ output = @('itemid', 'clock', 'ns'); history = 3; itemids = @($its.itemid); time_from = $t0; time_till = $t1; sortfield = 'clock'; sortorder = 'ASC' })
    $porItem = @{}; foreach ($v in $hist) { $k = [string]$v.itemid; if (-not $porItem.ContainsKey($k)) { $porItem[$k] = New-Object 'System.Collections.Generic.List[double]' }; $porItem[$k].Add([double]$v.clock + [double]$v.ns / 1e9) }
    $hostDoItem = @{}; foreach ($i in $its) { $hostDoItem[[string]$i.hostid] = [string]$i.itemid }
    $esperado = [Math]::Floor(($t1 - $t0) / 10)
    "janela $($Desde.ToString('HH:mm:ss')) a $($Ate.ToString('HH:mm:ss')) ($($t1 - $t0) s): esperado ~$esperado valores de agent.ping por host"
    foreach ($h in @($hs | Where-Object { [int]$_.status -eq 0 } | Sort-Object host)) {
      # @(...) em volta: um if que devolve lista vazia vira $null, e o modo estrito para no .Count.
      $c = @(if ($porItem.ContainsKey($hostDoItem[[string]$h.hostid])) { $porItem[$hostDoItem[[string]$h.hostid]].ToArray() })
      $buraco = 0; $dobro = 0
      $pontos = @($t0) + $c + @($t1)
      for ($i = 1; $i -lt $pontos.Count; $i++) { $d = $pontos[$i] - $pontos[$i - 1]; if ($d -gt $buraco) { $buraco = $d }; if ($i -lt $pontos.Count - 1 -and $i -gt 1 -and $d -lt 5) { $dobro++ } }
      '{0} | proxy {1} | valores {2} | maior buraco {3:n0} s | dobros {4}' -f $h.host, $nomeP[[string]$h.assigned_proxyid], $c.Count, $buraco, $dobro
    }
  }
}
