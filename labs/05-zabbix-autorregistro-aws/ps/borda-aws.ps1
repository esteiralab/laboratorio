<#
.SYNOPSIS
  Testes de borda do autorregistro pela AWS (artigo 5). Cada teste deixa o laboratório como achou.

.DESCRIPTION
  B6      metadado que mente: host-01 (casa, direto no server) diz os=linux;amb=aws como
          falso-aws-01. A ação AWS não pode rodar (o pedido não veio pelo proxy-aws).
  B2-AWS  mesmo nome em casa e na AWS: host-01 se apresenta como srv-aws-01, direto no server,
          por -Minutos (padrão 10), com a srv-aws-01 viva pelo proxy. A cada 10 s: monitorado por,
          proxy, IP da interface e eventos de autorregistro. No fim, o system.uptime (duas séries
          misturadas = dados das duas máquinas no mesmo host).
  B7      instância que nasce com o link fora: link.sh cair na zabbix-app, host.delete da
          srv-aws-01 e reinício do agente; -Minutos (padrão 5) sem link; link.sh voltar e medição
          da volta até o host criado e o primeiro dado.

  Saída: saidas\artigo-05\bordas-<teste>.txt (na raiz do repositório). Usa o token e a PSK do registro
  (nunca mostrados). Nenhum IP público vai para o arquivo.

.EXAMPLE
  .\borda-aws.ps1 -Teste B6
  .\borda-aws.ps1 -Teste B2-AWS -Minutos 10
#>
param(
    [Parameter(Mandatory)][ValidateSet('B6', 'B2-AWS', 'B7')][string]$Teste,
    [int]$Minutos = 0
)
. "$PSScriptRoot\aws-comum.ps1"
Initialize-Saida $script:Pasta05
$medir = Join-Path $PSScriptRoot 'medir-aws.ps1'
$arq = Join-Path $script:Saida "bordas-$Teste.txt"

function Write-Nota([string]$Texto) {
    $l = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Texto
    [IO.File]::AppendAllText($arq, "$l`n", $script:Utf8)
    Write-Host $l
}
function Save-Foto([string]$Momento) {
    Invoke-Vagrant @('upload', (Join-Path $script:Lab05 'vm\foto-aws.sql'), '/tmp/foto-aws.sql', 'zabbix-db') | Out-Null
    $f = Get-SaidaDaVm 'zabbix-db' 'sudo -u postgres psql -d zabbix -P pager=off -f /tmp/foto-aws.sql'
    Write-Nota "foto ($Momento):`n$f"
}
function Get-ContagemEventos([string]$Nome, [double]$Desde) {
    $n = @(Invoke-SqlZabbix ("select count(*) from events e join autoreg_host a on a.autoreg_hostid = e.objectid " +
        "where e.source = 2 and e.object = 3 and a.host = '$Nome' and e.clock >= {0}" -f [math]::Floor($Desde)))
    return [int]$n[0]
}
function Get-AgoraBanco { return [double](Get-SaidaDaVm 'zabbix-db' 'date +%s') }
function Remove-HostSeExiste([string]$Nome) {
    $id = Get-HostId $Nome
    if ($id) { Invoke-ZbxApi 'host.delete' @($id) | Out-Null; Write-Nota "host $Nome apagado ($id)" }
}
function Get-LogServer([string]$Padrao) {
    return Get-SaidaDaVm 'zabbix-app' "sudo grep -iE '$Padrao' /var/log/zabbix/zabbix_server.log | tail -n 15"
}

Write-Nota "=== $Teste ==="
switch ($Teste) {
    'B6' {
        Invoke-Vagrant @('up', 'host-01') | Out-Null
        Remove-HostSeExiste 'falso-aws-01'
        $desde = Get-AgoraBanco
        Invoke-Vagrant @('provision', 'host-01', '--provision-with', 'falso-aws') -ComPsk -Saida | ForEach-Object { Write-Nota $_ }
        Write-Nota 'host-01 se apresenta como falso-aws-01 (os=linux;amb=aws), direto no server. Esperando o host (até 3 min).'
        for ($i = 0; $i -lt 36 -and -not (Get-HostId 'falso-aws-01'); $i++) { Start-Sleep -Seconds 5 }
        Start-Sleep -Seconds 20   # as operações das ações (grupos, tags) entram logo depois do host
        Write-Nota ("eventos de autorregistro do falso-aws-01: {0}" -f (Get-ContagemEventos 'falso-aws-01' $desde))
        Save-Foto 'B6: metadado amb=aws vindo de casa'
        Invoke-Vagrant @('provision', 'host-01', '--provision-with', 'clone-desfazer') -Saida | ForEach-Object { Write-Nota $_ }
        Remove-HostSeExiste 'falso-aws-01'
        Write-Nota 'host-01 de volta à configuração do artigo 1 (continua ligado para o B2-AWS)'
    }
    'B2-AWS' {
        if ($Minutos -le 0) { $Minutos = 10 }
        if (-not (Get-HostId 'srv-aws-01')) { throw 'srv-aws-01 não existe: o B2-AWS precisa dela registrada pelo proxy.' }
        Invoke-Vagrant @('up', 'host-01') | Out-Null
        Save-Foto 'B2-AWS: antes'
        $desde = Get-AgoraBanco
        Invoke-Vagrant @('provision', 'host-01', '--provision-with', 'clone-aws') -ComPsk -Saida | ForEach-Object { Write-Nota $_ }
        Write-Nota "host-01 (casa, direto no server) e a EC2 (pelo proxy) se apresentam como srv-aws-01 por $Minutos min"
        $sqlEstado = "select h.monitored_by || ';' || coalesce(p.name, '-') || ';' || coalesce(i.ip, '') from hosts h " +
            "left join proxy p on p.proxyid = h.proxyid left join interface i on i.hostid = h.hostid and i.main = 1 and i.type = 1 " +
            "where h.host = 'srv-aws-01' and h.flags = 0"
        $anterior = ''
        for ($s = 0; $s -lt ($Minutos * 6); $s++) {
            Start-Sleep -Seconds 10
            $estado = (@(Invoke-SqlZabbix $sqlEstado) -join ',')
            $ev = Get-ContagemEventos 'srv-aws-01' $desde
            $l = "monitorado_por;proxy;ip = $estado | eventos desde o início: $ev"
            if ($l -ne $anterior -or ($s % 6) -eq 5) { Write-Nota $l; $anterior = $l }
        }
        $sqlUp = "select to_char(to_timestamp(hu.clock), 'HH24:MI:SS') || ' ' || hu.value from history_uint hu " +
            "join items it on it.itemid = hu.itemid join hosts h on h.hostid = it.hostid " +
            "where h.host = 'srv-aws-01' and it.key_ = 'system.uptime' and hu.clock >= $([math]::Floor($desde)) order by hu.clock"
        Write-Nota "system.uptime do srv-aws-01 desde o início (duas máquinas = valores misturados):`n$((Invoke-SqlZabbix $sqlUp) -join "`n")"
        Write-Nota "log do server:`n$(Get-LogServer 'srv-aws-01|autoreg')"
        Write-Nota "log do proxy:`n$(Invoke-Ec2 'proxy-aws' 'sudo grep -iE ''srv-aws-01|autoreg'' /var/log/zabbix/zabbix_proxy.log | tail -n 15' -SemFalhar)"
        Save-Foto 'B2-AWS: fim do clone'
        Invoke-Vagrant @('provision', 'host-01', '--provision-with', 'clone-desfazer') -Saida | ForEach-Object { Write-Nota $_ }
        Invoke-Vagrant @('halt', 'host-01') | Out-Null
        Write-Nota 'host-01 de volta à configuração do artigo 1 e desligado'
        # Estado do srv-aws-01 depois que o clone sai: o conserto (se precisar) é decidido pelo resultado.
        Start-Sleep -Seconds 60
        Save-Foto 'B2-AWS: 1 min depois de o clone sair'
    }
    'B7' {
        if ($Minutos -le 0) { $Minutos = 5 }
        $o = Get-SaidaTofu
        $ipPub = $o.ip_publico.value
        Invoke-Vagrant @('upload', (Join-Path $script:Raiz 'labs\03-zabbix-proxy-aws\vm\link.sh'), '/tmp/link.sh', 'zabbix-app') | Out-Null
        # Apaga ANTES de derrubar o link: com o link fora, o proxy não receberia a configuração sem o
        # host e continuaria atendendo o agente como se nada tivesse mudado.
        Remove-HostSeExiste 'srv-aws-01'
        Start-Sleep -Seconds 25
        # O IP vai para a VM pela linha de comando do vagrant ssh, e não para o arquivo de notas.
        Get-SaidaDaVm 'zabbix-app' "sudo bash /tmp/link.sh cair $ipPub" | Out-Null
        Write-Nota "link do server até o proxy CAÍDO (ufw na zabbix-app); $Minutos min sem link"
        try {
            $r = Invoke-Ec2 'srv-aws-01' 'sudo systemctl restart zabbix-agent2; date -Is'
            Write-Nota "agente da srv-aws-01 reiniciado com o link fora: $r"
            Start-Sleep -Seconds ($Minutos * 60)
            Write-Nota "buffer do proxy: $(Invoke-Ec2 'proxy-aws' 'sudo sqlite3 /var/lib/zabbix/zabbix_proxy.db ''select count(*) from proxy_autoreg_host;''' -SemFalhar) pedidos de autorregistro guardados no SQLite"
        } finally {
            Get-SaidaDaVm 'zabbix-app' "sudo bash /tmp/link.sh voltar $ipPub" | Out-Null
            Write-Nota 'link de volta'
        }
        $m = & $medir -Gatilho nenhum -Rotulo 'B7-volta-do-link' -Limite 300
        Write-Nota "medição (T0 = volta do link): $m"
        Save-Foto 'B7: depois da volta'
    }
}
Write-Nota "=== fim do $Teste ==="
