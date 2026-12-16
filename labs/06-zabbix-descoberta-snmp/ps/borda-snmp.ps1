<#
.SYNOPSIS
  Testes de borda do artigo 6. Cada teste mede, registra em bordas-<teste>.txt e desfaz o que fez.

.DESCRIPTION
  B3   porta que cai: (a) desligada pelo administrador; (b) "cabo puxado" no VirtualBox
  B1   community errada: (a) no Zabbix (macro do host); (c) community desligada no equipamento
  B2   v3 com credencial errada: (a) senha de autenticação; (b) de criptografia; (c) usuário inexistente
  B4   equipamento some (energia cortada 12 min), e os contrastes c1/c2 com host desabilitado à mão
  B7   migração do v2c para o v3 no sw-acesso-01 (e o engineID repetido que aparece junto: B6)
  B5   troca de IP (.62 -> .63) e volta

.EXAMPLE
  .\borda-snmp.ps1 -Teste B3
#>
param([Parameter(Mandatory)][ValidateSet('B3', 'B1', 'B2', 'B4', 'B4c', 'B7', 'B5')][string]$Teste)
. "$PSScriptRoot\lab06-comum.ps1"
$chrVm = Join-Path $script:ChrDir 'chr-vm.ps1'
function L([string]$t) { Write-Borda $Teste $t }
function Foto([string]$h) {
    $i = Get-InterfaceSnmp $h
    if (-not $i) { return "$h`: (sem host)" }
    $p = @(Get-Problemas $h | ForEach-Object name)
    return "$h`: host status $($i.status); SNMP disponivel=$($i.available) erro='$($i.error)'; problemas: $($p -join ' | ')"
}

switch ($Teste) {
'B3' {
    $h = 'sw-acesso-01'
    L "antes: $(Foto $h)"
    # (a) o administrador desliga a porta
    Invoke-Chr $h '/interface disable ether3' | Out-Null; $t = Get-Date; L '(a) /interface disable ether3'
    $s = Wait-Ate { @(Get-Problemas $h 'ether3').Count -gt 0 } 240 5 $t
    L "(a) problema da ether3 em 4 min: $(if ($s) { "SIM, em $s s" } else { 'nenhum' })"
    $it = @(Invoke-ZbxApi 'item.get' @{ hostids = @((Get-HostId $h)); search = @{ key_ = 'ifOperStatus.4' }; output = @('key_', 'status', 'lastvalue'); selectItemDiscovery = @('status', 'ts_disable', 'ts_delete', 'disable_source') })
    $it | ForEach-Object { L "(a) item $($_.key_): status=$($_.status) ultimo=$($_.lastvalue) descoberta=$($_.itemDiscovery | ConvertTo-Json -Compress)" }
    Invoke-Chr $h '/interface enable ether3' | Out-Null; L '(a) /interface enable ether3'
    $s = Wait-Ate { @(Invoke-ZbxApi 'item.get' @{ hostids = @((Get-HostId $h)); search = @{ key_ = 'ifOperStatus.4' }; output = @('status') } | Where-Object status -eq '0').Count -gt 0 } 240 5
    L "(a) item da ether3 habilitado de novo em: $s s"
    Start-Sleep 70
    # (b) o cabo é puxado (a porta continua ligada no equipamento)
    & $chrVm cabo $h 3 off | Out-Null; $t = Get-Date; L '(b) cabo da ether3 desconectado (VBoxManage setlinkstate3 off)'
    $s = Wait-Ate { @(Get-Problemas $h 'ether3.*Link down').Count -gt 0 } 300 3 $t
    L "(b) 'Link down' aberto em: $s s"
    $s2 = Wait-Ate { @(Get-Problemas $h 'ether3.*Link down').Count -eq 0 } 150 5 $t
    L "(b) com o cabo ainda fora, o problema fechou sozinho? $(if ($s2) { "SIM, aos $s2 s" } else { 'nao, continua aberto' })"
    & $chrVm cabo $h 3 on | Out-Null; $t = Get-Date; L '(b) cabo reconectado'
    $s = Wait-Ate { @(Get-Problemas $h 'ether3.*Link down').Count -eq 0 } 300 3 $t
    L "(b) problema fechado depois da volta em: $s s"
    $e = @(Invoke-ZbxApi 'event.get' @{ hostids = @((Get-HostId $h)); source = 0; object = 0; time_from = [int](Get-AgoraUnix) - 900; output = @('clock', 'value', 'name'); sortfield = 'clock' } | Where-Object { $_.name -match 'ether3' })
    $e | ForEach-Object { L ("evento {0} valor {1} ({2})" -f ([DateTimeOffset]::FromUnixTimeSeconds($_.clock).LocalDateTime.ToString('HH:mm:ss')), $_.value, $_.name) }
    L "depois: $(Foto $h)"
}
'B1' {
    $h = 'sw-acesso-01'
    L "antes: $(Foto $h)"
    Set-MacroHost $h '{$SNMP_COMMUNITY}' (New-Lixo); $t = Get-Date; L '(a) macro {$SNMP_COMMUNITY} do host trocada por um valor errado'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '2' } 420 5 $t
    L "(a) interface SNMP indisponivel em: $s s; erro: '$((Get-InterfaceSnmp $h).error)'"
    $s = Wait-Ate { @(Get-Problemas $h 'No SNMP data').Count -gt 0 } 480 10 $t
    L "(a) problema 'No SNMP data collection' em: $s s"
    L "(a) descoberta v2c do .62: $((@(Invoke-ZbxApi 'dservice.get' @{ filter = @{ ip = '192.168.56.62' }; output = @('dcheckid', 'status') }) | ForEach-Object { "$($_.dcheckid)=$($_.status)" }) -join ' ')"
    Set-MacroHost $h '{$SNMP_COMMUNITY}' ''; $t = Get-Date; L '(a) macro do host apagada (volta a valer a global)'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '1' } 420 5 $t
    L "(a) interface SNMP disponivel de novo em: $s s"
    $s = Wait-Ate { @(Get-Problemas $h 'No SNMP data').Count -eq 0 } 300 5 $t
    L "(a) problema fechado em: $s s"
    # (c) a community some do equipamento (o "equipamento novo com outra community")
    Invoke-Chr $h '/snmp community disable [find comment=zabbix-v2c]' | Out-Null; $t = Get-Date; L '(c) community v2c desligada no equipamento'
    Start-Sleep 150
    L "(c) depois de 150 s: $(Foto $h)"
    L "(c) descoberta do .62 (dcheck=status; 0 up, 1 down): $((@(Invoke-ZbxApi 'dservice.get' @{ filter = @{ ip = '192.168.56.62' }; output = @('dcheckid', 'status') }) | ForEach-Object { "$($_.dcheckid)=$($_.status)" }) -join ' ')"
    Invoke-Chr $h '/snmp community enable [find comment=zabbix-v2c]' | Out-Null; $t = Get-Date; L '(c) community religada'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '1' } 420 5 $t
    L "(c) SNMP disponivel de novo em: $s s"
    L "depois: $(Foto $h)"
}
'B2' {
    $h = 'sw-core-01'
    L "antes: $(Foto $h)"
    foreach ($caso in @(@('a', '{$SNMPV3_AUTHPASS}'), @('b', '{$SNMPV3_PRIVPASS}'), @('c', '{$SNMPV3_USER}'))) {
        Set-MacroHost $h $caso[1] (New-Lixo); $t = Get-Date; L "($($caso[0])) macro $($caso[1]) do host trocada por um valor errado"
        $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '2' -or (Get-InterfaceSnmp $h).error } 420 5 $t
        $i = Get-InterfaceSnmp $h
        L "($($caso[0])) reacao em: $s s; disponivel=$($i.available); erro: '$($i.error)'"
        $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '2' } 300 5 $t
        L "($($caso[0])) interface indisponivel em: $s s; erro: '$((Get-InterfaceSnmp $h).error)'"
        Set-MacroHost $h $caso[1] ''; $t = Get-Date
        $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '1' } 420 5 $t
        L "($($caso[0])) macro apagada; disponivel de novo em: $s s"
    }
    L "depois: $(Foto $h)"
}
'B4' {
    $h = 'sw-acesso-01'
    L "antes: $(Foto $h)"
    & $chrVm forcar $h | Out-Null; $t = Get-Date; L 'energia do sw-acesso-01 cortada'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '2' } 300 5 $t; L "SNMP indisponivel em: $s s; erro: '$((Get-InterfaceSnmp $h).error)'"
    $s = Wait-Ate { @(Get-Problemas $h 'ICMP').Count -gt 0 } 300 5 $t; L "problema de ICMP em: $s s"
    $s = Wait-Ate { @(Get-Problemas $h 'No SNMP data').Count -gt 0 } 480 10 $t; L "problema 'No SNMP data collection' em: $s s"
    $s = Wait-Ate { (Get-InterfaceSnmp $h).status -eq '1' } 900 10 $t; L "host DESABILITADO pela acao 'sumiu da rede' em: $s s"
    $tags = @(Invoke-ZbxApi 'host.get' @{ filter = @{ host = @($h) }; selectTags = @('tag', 'value'); output = @('hostid') })[0].tags
    L "tags: $(($tags | ForEach-Object { "$($_.tag)=$($_.value)" }) -join ', ')"
    $ate = $t.AddMinutes(12); while ((Get-Date) -lt $ate) { Start-Sleep 10 }
    & $chrVm ligar $h | Out-Null; $t = Get-Date; L 'sw-acesso-01 religada (12 min depois do corte)'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).status -eq '0' } 600 5 $t; L "host HABILITADO pela acao 'voltou' em: $s s"
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '1' } 600 5 $t; L "SNMP disponivel em: $s s"
    $tags = @(Invoke-ZbxApi 'host.get' @{ filter = @{ host = @($h) }; selectTags = @('tag', 'value'); output = @('hostid') })[0].tags
    L "tags: $(($tags | ForEach-Object { "$($_.tag)=$($_.value)" }) -join ', ')"
    L "depois: $(Foto $h)"
}
'B4c' {
    $h = 'sw-acesso-01'; $id = Get-HostId $h
    # c1: desabilitado à mão, equipamento no ar: o "Up" a cada minuto NÃO pode religar
    Invoke-ZbxApi 'host.update' @{ hostid = $id; status = 1 } | Out-Null; $t = Get-Date; L 'c1: host desabilitado a mao (equipamento no ar)'
    Start-Sleep 200
    L "c1: depois de 200 s (3 ciclos da regra), status do host = $((Get-InterfaceSnmp $h).status) (1 = continua desabilitado)"
    # c2: o mesmo host desabilitado cai e volta: o "Descoberto" religa
    & $chrVm forcar $h | Out-Null; L 'c2: energia cortada com o host desabilitado a mao'
    Start-Sleep 150
    & $chrVm ligar $h | Out-Null; $t = Get-Date; L 'c2: religada'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).status -eq '0' } 300 5 $t
    L "c2: o host desabilitado a mao foi HABILITADO pela acao 'voltou'? $(if ($s) { "SIM, em $s s" } else { 'nao' })"
    if ((Get-InterfaceSnmp $h).status -ne '0') { Invoke-ZbxApi 'host.update' @{ hostid = $id; status = 0 } | Out-Null; L 'c2: habilitado de volta pelo teste' }
    L "depois: $(Foto $h)"
}
'B7' {
    $h = 'sw-acesso-01'
    L "antes: $(Foto $h) || $(Foto 'sw-core-01')"
    Invoke-Chr $h '/snmp community enable [find comment=zabbix-v3]' | Out-Null; $t = Get-Date; L '1) usuario v3 ligado no sw-acesso-01 (v2c continua ligado)'
    Start-Sleep 150
    $hs = @(Invoke-ZbxApi 'host.get' @{ search = @{ host = 'sw-acesso' }; output = @('host', 'status'); selectInterfaces = @('type', 'ip', 'details') })
    L "1) hosts sw-acesso*: $(($hs | ForEach-Object { "$($_.host)[status $($_.status)]" }) -join ', ')"
    L "1) dservices do .62: $((@(Invoke-ZbxApi 'dservice.get' @{ filter = @{ ip = '192.168.56.62' }; output = @('dcheckid', 'status', 'value') }) | ForEach-Object { "$($_.dcheckid)=$($_.status):$($_.value)" }) -join ' ')"
    L "1) $(Foto 'sw-core-01')"
    Invoke-Chr $h '/snmp community disable [find comment=zabbix-v2c]' | Out-Null; $t = Get-Date; L '2) community v2c desligada no sw-acesso-01'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '2' } 420 5 $t
    L "2) interface do host (ainda v2c) indisponivel em: $s s; erro: '$((Get-InterfaceSnmp $h).error)'"
    # conserto: a interface do host passa para v3 pelo host.update (hostinterface.update não existe no 8.0.0)
    $id = Get-HostId $h
    $hh = @(Invoke-ZbxApi 'host.get' @{ hostids = @($id); output = @('hostid'); selectInterfaces = 'extend' })[0]
    $ifs = @($hh.interfaces | ForEach-Object {
        $o = @{ interfaceid = $_.interfaceid; type = $_.type; main = $_.main; useip = $_.useip; ip = $_.ip; dns = $_.dns; port = $_.port }
        if ($_.type -eq '2') { $o.details = @{ version = 3; bulk = 1; securityname = '{$SNMPV3_USER}'; securitylevel = 2; authprotocol = 1; authpassphrase = '{$SNMPV3_AUTHPASS}'; privprotocol = 1; privpassphrase = '{$SNMPV3_PRIVPASS}'; contextname = ''; max_repetitions = 10 } }
        $o })
    Invoke-ZbxApi 'host.update' @{ hostid = $id; interfaces = $ifs } | Out-Null; $t = Get-Date; L '3) interface do host trocada para v3 pelo host.update'
    $s = Wait-Ate { (Get-InterfaceSnmp $h).available -eq '1' } 420 5 $t
    L "3) disponivel de novo em: $s s"
    Start-Sleep 90
    foreach ($x in 'sw-core-01', 'sw-acesso-01') {
        $v = @(Invoke-ZbxApi 'item.get' @{ hostids = @((Get-HostId $x)); filter = @{ key_ = @('system.name', 'system.net.uptime[sysUpTime.0]') }; output = @('key_', 'lastvalue', 'lastclock', 'state', 'error') })
        L "4) $x`: $(($v | ForEach-Object { "$($_.key_)='$($_.lastvalue)' estado $($_.state) $($_.error)" }) -join ' | '); $(Foto $x)"
    }
}
'B5' {
    $h = 'sw-acesso-01'
    L "antes: $(Foto $h)"
    & (Join-Path $script:ChrDir 'chr-ssh.ps1') $h '/ip address set [find comment=gerencia] address=192.168.56.63/24' -TimeoutSeg 15 | Out-Null
    $t = Get-Date; L 'IP do sw-acesso-01 trocado de .62 para .63'
    Start-Sleep 200
    $hs = @(Invoke-ZbxApi 'host.get' @{ search = @{ host = 'sw-acesso' }; output = @('host', 'status'); selectInterfaces = @('type', 'ip') })
    L "hosts sw-acesso* depois de 200 s: $(($hs | ForEach-Object { "$($_.host)[status $($_.status); IPs $(($_.interfaces | ForEach-Object ip | Select-Object -Unique) -join '/')]" }) -join ', ')"
    L "dhosts: $((@(Invoke-ZbxApi 'dhost.get' @{ output = @('dhostid', 'status'); selectDServices = @('ip', 'status') }) | ForEach-Object { "$($_.dhostid):$(($_.dservices | ForEach-Object ip | Select-Object -Unique) -join '/')=$($_.status)" }) -join ' ')"
    & (Join-Path $script:ChrDir 'chr-ssh.ps1') $h '/ip address set [find comment=gerencia] address=192.168.56.62/24' -Ip 192.168.56.63 -TimeoutSeg 15 | Out-Null
    L 'IP de volta para .62'
}
}
