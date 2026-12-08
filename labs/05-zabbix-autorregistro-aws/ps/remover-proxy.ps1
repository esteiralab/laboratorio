<#
.SYNOPSIS
  Tira do server, de vez, o que o artigo 5 (e o artigo 3) cadastrou para a AWS.

.DESCRIPTION
  Ordem (a mais conservadora; a documentação do proxy.delete não cita restrição):
    1. ação "Autorregistro: ambiente AWS" (ela cita o proxy numa condição);
    2. hosts srv-aws-01 e proxy-aws (monitorados pelo proxy);
    3. itens zabbix[proxy,proxy-aws,*] do host "Zabbix server" (vão junto com o proxy? confere);
    4. proxy proxy-aws.
  O grupo Ambiente/AWS fica, vazio. Sem isso, o server continuaria tentando o proxy destruído, e
  o alerta de uso dos pollers de proxy apareceria nos artigos seguintes.

  Se a API recusar o proxy.delete, o script PARA e mostra a mensagem: nada de apagar pelo banco.

.EXAMPLE
  .\remover-proxy.ps1
#>
. "$PSScriptRoot\aws-comum.ps1"

& (Join-Path $PSScriptRoot 'configurar-acao-aws.ps1') -Remover

foreach ($h in 'srv-aws-01', 'proxy-aws') {
    $id = Get-HostId $h
    if ($id) { Invoke-ZbxApi 'host.delete' @($id) | Out-Null; Write-Host "host apagado: $h ($id)" }
    else { Write-Host "host não existe: $h" }
}

$srv = Get-HostId 'Zabbix server'
$itens = @(Invoke-ZbxApi 'item.get' @{ hostids = @($srv); search = @{ key_ = 'zabbix[proxy,proxy-aws,' }; output = @('itemid', 'key_', 'templateid') })
Write-Host "itens internos do proxy no host Zabbix server: $($itens.Count) ($(($itens | ForEach-Object { $_.key_ }) -join ', '))"

$proxyid = Get-ProxyId
if ($proxyid) {
    try { Invoke-ZbxApi 'proxy.delete' @($proxyid) | Out-Null }
    catch { throw "proxy.delete recusado; parado aqui, sem tocar no banco: $($_.Exception.Message)" }
    Write-Host "proxy apagado: proxy-aws ($proxyid)"
} else { Write-Host 'proxy não existe: proxy-aws' }

$restam = @(Invoke-ZbxApi 'item.get' @{ hostids = @($srv); search = @{ key_ = 'zabbix[proxy,proxy-aws,' }; output = @('itemid', 'key_', 'templateid') })
# Item interno de um proxy que não existe fica "não suportado" para sempre: sai também
# (só os criados à mão no server; item de template não se apaga no host).
$deletaveis = @($restam | Where-Object { $_.templateid -eq '0' } | ForEach-Object { $_.itemid })
if ($deletaveis.Count -gt 0) {
    Invoke-ZbxApi 'item.delete' $deletaveis | Out-Null
    Write-Host "itens internos do proxy apagados: $($deletaveis.Count)"
}
Write-Host "itens internos do proxy que sobraram: $(@(Invoke-ZbxApi 'item.get' @{ hostids = @($srv); search = @{ key_ = 'zabbix[proxy,proxy-aws,' }; output = @('itemid') }).Count)"
Write-Host "proxies cadastrados agora: $(Invoke-ZbxApi 'proxy.get' @{ countOutput = $true })"
