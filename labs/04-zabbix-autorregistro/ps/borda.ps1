<#
.SYNOPSIS
  Testes de borda do autorregistro (artigo 4). Cada teste deixa o laboratório como achou.

.DESCRIPTION
  B1             host apagado que volta: apaga e mede a volta (-Rodadas vezes por sistema)
  B1-desabilitar contraste: host desabilitado com o agente vivo NÃO registra de novo (3 min)
  B2             o clone: host-01 se apresenta como srv-lnx-01 por -Minutos (padrão 10)
  B3             metadado de outro sistema no Windows (os=linux), depois corrigido sem apagar o host
  B4             metadado sem ação (os=lnux): cai na quarentena
  B5             sem PSK, com PSK errada e a migração (aceitar os dois modos)

  Saída: saidas\artigo-04\bordas-<teste>.txt (na raiz do repositório), mais o registro.csv do medir-registro.ps1.
  Usa o token e a PSK do registro (nunca mostrados). A PSK verdadeira não sai das VMs: o B5 guarda
  uma cópia dela na própria VM e a devolve no fim.

.EXAMPLE
  .\borda.ps1 -Teste B1 -Rodadas 2
#>
param(
    [Parameter(Mandatory)][ValidateSet('B1', 'B1-desabilitar', 'B2', 'B3', 'B4', 'B5')][string]$Teste,
    [int]$Rodadas = 2,
    [int]$Minutos = 10
)
. "$PSScriptRoot\zbx-comum.ps1"
Initialize-Saida
$medir = Join-Path $PSScriptRoot 'medir-registro.ps1'
$arq = Join-Path $script:Saida "bordas-$Teste.txt"
$extra = '/etc/zabbix/zabbix_agent2.d/esteiralab-autorregistro.conf'
$pskVm = '/etc/zabbix/esteiralab-autorregistro.psk'

function Write-Nota([string]$Texto) {
    $l = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Texto
    [IO.File]::AppendAllText($arq, "$l`n", $script:Utf8)
    Write-Host $l
}
function Save-Foto([string]$Momento) {
    Invoke-Vagrant @('upload', (Join-Path $script:Lab04 'vm\foto-autorregistro.sql'), '/tmp/foto-autorregistro.sql', 'zabbix-db') | Out-Null
    $f = Get-SaidaDaVm 'zabbix-db' 'sudo -u postgres psql -d zabbix -P pager=off -f /tmp/foto-autorregistro.sql'
    Write-Nota "foto ($Momento):`n$f"
}
function Save-Logs([double]$Desde) {
    $s = Get-SaidaDaVm 'zabbix-app' "sudo grep -iE 'autoreg|psk|tls|cannot link|already exists' /var/log/zabbix/zabbix_server.log | tail -n 15"
    Write-Nota "log do server (últimas linhas de autorregistro/TLS):`n$s"
    $a = Get-SaidaDaVm 'srv-lnx-01' 'sudo tail -n 8 /var/log/zabbix/zabbix_agent2.log'
    Write-Nota "log do agente srv-lnx-01:`n$a"
}
function Remove-HostSeExiste([string]$Nome) {
    $id = Get-HostId $Nome
    if ($id) { Invoke-ZbxApi 'host.delete' @($id) | Out-Null; Write-Nota "host $Nome apagado ($id)" }
}
function Set-LinuxMetadado([string]$Valor) {
    if ($Valor -notmatch '^[a-z0-9=;_-]+$') { throw "metadado inválido: $Valor" }
    Get-SaidaDaVm 'srv-lnx-01' "sudo sed -i -E 's/^HostMetadata=.*/HostMetadata=$Valor/' $extra" | Out-Null
    Write-Nota "srv-lnx-01: HostMetadata=$Valor"
}
function Invoke-Medir([string]$Alvo, [string]$Gatilho, [string]$Rotulo, [int]$Limite = 300) {
    $r = & $medir -Alvo $Alvo -Gatilho $Gatilho -Rotulo $Rotulo -Limite $Limite
    Write-Nota "medição: $r"
}
function Get-ContagemEventos([string]$Nome, [double]$Desde) {
    # @(...) obrigatório: uma linha só volta como string, e "0"[0] é o caractere '0', que [int] lê como 48.
    $n = @(Invoke-SqlZabbix ("select count(*) from events e join autoreg_host a on a.autoreg_hostid = e.objectid " +
        "where e.source = 2 and e.object = 3 and a.host = '$Nome' and e.clock >= {0}" -f [math]::Floor($Desde)))
    return [int]$n[0]
}
function Get-AgoraBanco { return [double](Get-SaidaDaVm 'zabbix-db' 'date +%s') }

Write-Nota "=== $Teste ==="
switch ($Teste) {
    'B1' {
        foreach ($alvo in 'srv-lnx-01', 'srv-win-01') {
            for ($i = 1; $i -le $Rodadas; $i++) { Invoke-Medir $alvo 'apagar' "B1-$i" }
        }
        Save-Foto 'depois do B1'
    }
    'B1-desabilitar' {
        $id = Get-HostId 'srv-lnx-01'
        if (-not $id) { throw 'srv-lnx-01 não existe.' }
        $desde = Get-AgoraBanco
        Invoke-ZbxApi 'host.update' @{ hostid = $id; status = 1 } | Out-Null
        Write-Nota 'srv-lnx-01 desabilitado; agente continua rodando. Esperando 3 min.'
        Start-Sleep -Seconds 180
        Write-Nota ("eventos de autorregistro em 3 min: {0}" -f (Get-ContagemEventos 'srv-lnx-01' $desde))
        Save-Foto 'desabilitado'
        Invoke-ZbxApi 'host.update' @{ hostid = $id; status = 0 } | Out-Null
        Write-Nota 'srv-lnx-01 habilitado de novo'
    }
    'B4' {
        Remove-HostSeExiste 'srv-lnx-01'
        Set-LinuxMetadado 'os=lnux;amb=local'
        Invoke-Medir 'srv-lnx-01' 'reiniciar' 'B4-erro-de-digitacao'
        Save-Foto 'metadado os=lnux'
        Remove-HostSeExiste 'srv-lnx-01'
        Set-LinuxMetadado 'os=linux;amb=local'
        Invoke-Medir 'srv-lnx-01' 'reiniciar' 'B4-volta'
        Save-Foto 'depois do B4'
    }
    'B5' {
        # (a) sem PSK, com o server só em PSK
        $desde = Get-AgoraBanco
        Remove-HostSeExiste 'srv-lnx-01'
        Get-SaidaDaVm 'srv-lnx-01' ("sudo cp -p $extra $extra.b5; sudo sed -i -E " +
            "'s/^TLSConnect=.*/TLSConnect=unencrypted/; s/^TLSAccept=.*/TLSAccept=unencrypted/; s/^(TLSPSK.*)$/# b5: \1/' $extra") | Out-Null
        Write-Nota 'B5a: srv-lnx-01 sem PSK'
        Invoke-Medir 'srv-lnx-01' 'reiniciar' 'B5a-sem-psk' 120
        Save-Logs $desde
        # (b) identidade certa, chave errada (gerada na VM; a verdadeira fica guardada na VM)
        $desde = Get-AgoraBanco
        Get-SaidaDaVm 'srv-lnx-01' ("sudo cp -p $extra.b5 $extra; sudo cp -p $pskVm $pskVm.b5; " +
            "openssl rand -hex 32 | sudo tee $pskVm > /dev/null") | Out-Null
        Write-Nota 'B5b: srv-lnx-01 com PSK errada'
        Invoke-Medir 'srv-lnx-01' 'reiniciar' 'B5b-psk-errada' 120
        Save-Logs $desde
        Get-SaidaDaVm 'srv-lnx-01' "sudo mv -f $pskVm.b5 $pskVm" | Out-Null
        # (c) migração: o server aceita os dois modos; o agente sem PSK entra, e o host nasce sem criptografia
        & (Join-Path $PSScriptRoot 'configurar-autorregistro.ps1') -TlsAccept 3 | ForEach-Object { Write-Nota $_ }
        Get-SaidaDaVm 'srv-lnx-01' ("sudo sed -i -E " +
            "'s/^TLSConnect=.*/TLSConnect=unencrypted/; s/^TLSAccept=.*/TLSAccept=unencrypted/; s/^(TLSPSK.*)$/# b5: \1/' $extra") | Out-Null
        Invoke-Medir 'srv-lnx-01' 'reiniciar' 'B5c-migracao-sem-psk'
        Save-Foto 'modo 3, agente sem PSK'
        # volta: agente com PSK, server só PSK
        Remove-HostSeExiste 'srv-lnx-01'
        Get-SaidaDaVm 'srv-lnx-01' "sudo mv -f $extra.b5 $extra" | Out-Null
        & (Join-Path $PSScriptRoot 'configurar-autorregistro.ps1') -TlsAccept 2 | ForEach-Object { Write-Nota $_ }
        Invoke-Medir 'srv-lnx-01' 'reiniciar' 'B5-volta'
        Save-Foto 'depois do B5'
    }
    'B3' {
        $ajustar = 'C:\Windows\Temp\agente-ajustar.ps1'
        Invoke-Vagrant @('upload', (Join-Path $script:Lab04 'win\agente-ajustar.ps1'), $ajustar, 'srv-win-01') | Out-Null
        function Set-WinMetadado([string]$Valor) {
            Invoke-Vagrant @('winrm', 'srv-win-01', '-e', '-c', "& '$ajustar' -Metadado '$Valor' -SemReiniciar") -Saida | Out-Null
            Write-Nota "srv-win-01: HostMetadata=$Valor"
        }
        # 1. o erro de copiar a configuração do Linux
        Remove-HostSeExiste 'srv-win-01'
        Set-WinMetadado 'os=linux;amb=local'
        Invoke-Medir 'srv-win-01' 'reiniciar' 'B3-metadado-linux'
        Write-Nota 'esperando 4 min para os itens do template errado virarem "não suportados"'
        Start-Sleep -Seconds 240
        Save-Foto 'Windows com o template do Linux'
        # 2. corrigido sem apagar o host: a doc diz que reprocessa
        $desde = Get-AgoraBanco
        Set-WinMetadado 'os=windows;amb=local'
        Invoke-Medir 'srv-win-01' 'reiniciar' 'B3-corrigido-sem-apagar' 120
        Save-Foto 'metadado corrigido, host mantido'
        $s = Get-SaidaDaVm 'zabbix-app' "sudo grep -iE 'link|template|already exists' /var/log/zabbix/zabbix_server.log | tail -n 10"
        Write-Nota "log do server (template):`n$s"
        # 3. o conserto: apagar e deixar registrar de novo
        Invoke-Medir 'srv-win-01' 'apagar' 'B3-conserto'
        Save-Foto 'depois do B3'
    }
    'B2' {
        Invoke-Vagrant @('up', 'host-01') | Out-Null
        $desde = Get-AgoraBanco
        Invoke-Vagrant @('provision', 'host-01', '--provision-with', 'clone') -ComPsk -Saida | ForEach-Object { Write-Nota $_ }
        Write-Nota "host-01 (.41) e srv-lnx-01 (.52) se apresentam como srv-lnx-01 por $Minutos min"
        $sqlIf = "select i.ip from interface i join hosts h on h.hostid = i.hostid where h.host = 'srv-lnx-01' and i.main = 1 and i.type = 1"
        $sqlUp = "select to_char(to_timestamp(hu.clock), 'HH24:MI:SS') || ' ' || hu.value from history_uint hu " +
            "join items it on it.itemid = hu.itemid join hosts h on h.hostid = it.hostid " +
            "where h.host = 'srv-lnx-01' and it.key_ = 'system.uptime' order by hu.clock desc limit 6"
        for ($m = 1; $m -le ($Minutos * 2); $m++) {
            Start-Sleep -Seconds 30
            Write-Nota ("interface: {0}; eventos de autorregistro desde o início: {1}" -f ((Invoke-SqlZabbix $sqlIf) -join ','), (Get-ContagemEventos 'srv-lnx-01' $desde))
        }
        Write-Nota "system.uptime do srv-lnx-01 (duas máquinas = valores misturados):`n$((Invoke-SqlZabbix $sqlUp) -join "`n")"
        Save-Foto 'fim do clone'
        Invoke-Vagrant @('provision', 'host-01', '--provision-with', 'clone-desfazer') -Saida | ForEach-Object { Write-Nota $_ }
        Invoke-Vagrant @('halt', 'host-01') | Out-Null
        Write-Nota 'host-01 de volta à configuração do artigo 1 e desligado'
    }
}
Write-Nota "=== fim do $Teste ==="
