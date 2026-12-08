<#
.SYNOPSIS
  Mede uma rodada de autorregistro de uma EC2 pelo proxy: do gatilho ao host criado e ao
  primeiro dado (o medir-registro.ps1 do artigo 4, para a AWS).

.DESCRIPTION
  1. Copia o registro-vigiar.sh (lab 04) para o zabbix-db e mede a diferença de relógio do banco
     e da EC2 em relação ao Windows (SSH direto; na EC2, pela ponte do proxy; melhor de 3).
  2. Liga o vigia em segundo plano, a partir de "agora" no relógio do banco.
  3. Dispara o gatilho:
       instalar   agente-linux.sh na EC2, com a PSK do autorregistro pela entrada padrão e
                  ServerActive = IP privado do proxy; T0 = agente no ar
       reiniciar  reinicia o agente na EC2; T0 = agente no ar
       apagar     host.delete do host com o agente vivo; T0 = hora da chamada
       nenhum     só vigia (gatilho feito à mão)
  4. Junta tudo no registro.csv da pasta do artigo, com os tempos no relógio do banco, mais o
     "monitorado por" do host no fim (0 = server, 1 = proxy).

.EXAMPLE
  .\medir-aws.ps1 -Gatilho instalar -Rotulo R1
  .\medir-aws.ps1 -Gatilho reiniciar -Rotulo R2
#>
param(
    [string]$Alvo = 'srv-aws-01',
    [Parameter(Mandatory)][ValidateSet('instalar', 'apagar', 'reiniciar', 'nenhum')][string]$Gatilho,
    [string]$Rotulo = '',
    [string]$Metadado = 'os=linux;amb=aws',
    [int]$Limite = 300
)
. "$PSScriptRoot\aws-comum.ps1"
Initialize-Saida $script:Pasta05
$inv = [Globalization.CultureInfo]::InvariantCulture
if ($Metadado -notmatch '^[a-z0-9=;_-]+$') { throw "metadado inválido: $Metadado" }
$v = Get-Versoes

Invoke-Vagrant @('upload', (Join-Path $script:Lab04 'vm\registro-vigiar.sh'), '/tmp/registro-vigiar.sh', 'zabbix-db') | Out-Null
$db = Get-DiferencaVm 'zabbix-db'
$ec2 = if ($Gatilho -in 'instalar', 'reiniciar') { Get-DiferencaEc2 $Alvo } else { @{ dif = 0.0; rtt = 0.0 } }
$desde = [math]::Floor((Get-AgoraUnix) + $db.dif) - 1
Write-Marco "medir-$Alvo-$Gatilho-inicio" ("{0}; banco-windows {1} s; ec2-windows {2} s (ida e volta {3} s)" -f $Rotulo,
    $db.dif.ToString('F2', $inv), $ec2.dif.ToString('F2', $inv), $ec2.rtt.ToString('F2', $inv))

$cmd = "sudo bash /tmp/registro-vigiar.sh $Alvo $desde $Limite"
$job = Start-Job -ArgumentList $script:InfraLocal, $cmd -ScriptBlock {
    param($pasta, $c)
    Set-Location $pasta
    & vagrant ssh zabbix-db -c $c
}
Start-Sleep -Seconds 3   # o vigia precisa estar rodando antes do gatilho

$arqGatilho = Join-Path $script:Saida ("registro-{0}-{1}-{2}.txt" -f $Alvo, $Gatilho, (Get-Date -Format 'HHmmss'))
switch ($Gatilho) {
    'instalar' {
        $o = Get-SaidaTofu
        $ipProxy = $o.ip_privado_proxy.value
        $env1 = "ACAO=instalar ZABBIX_LINHA=$($v['ZABBIX_LINHA']) ZABBIX_VERSAO=$($v['ZABBIX_VERSAO']) " +
            "ZBX_SERVER_ACTIVE=$ipProxy ZBX_HOSTNAME=$Alvo ZBX_METADATA='$Metadado' " +
            "ZBX_PSK_IDENTITY=$($v['AUTORREG_PSK_IDENTITY']) ZBX_PSK_STDIN=1"
        $psk = Get-SegredoLab $script:NomePsk
        try { $out = Invoke-Ec2 $Alvo "sudo $env1 /opt/esteiralab/agente-linux.sh" -Entrada $psk }
        finally { Remove-Variable psk -ErrorAction SilentlyContinue }
        [IO.File]::WriteAllText($arqGatilho, $out, $script:Utf8)
        if ($out -notmatch 'T0=([0-9.]+)') { throw "T0 não apareceu na saída do agente-linux.sh ($arqGatilho)." }
        $t0Db = [double]::Parse($Matches[1], $inv) - $ec2.dif + $db.dif
    }
    'reiniciar' {
        $r = Invoke-Ec2 $Alvo 'sudo systemctl restart zabbix-agent2; date +%s.%N'
        [IO.File]::WriteAllText($arqGatilho, "T0=$r", $script:Utf8)
        $t0Db = [double]::Parse(($r -split "`n")[-1].Trim(), $inv) - $ec2.dif + $db.dif
    }
    'apagar' {
        $hostid = Get-HostId $Alvo
        if (-not $hostid) { throw "O host $Alvo não existe: nada a apagar." }
        $t0Db = (Get-AgoraUnix) + $db.dif
        Invoke-ZbxApi 'host.delete' @($hostid) | Out-Null
        [IO.File]::WriteAllText($arqGatilho, "host.delete $hostid T0(banco)=$($t0Db.ToString('F3', $inv))", $script:Utf8)
    }
    'nenhum' { $t0Db = [double]$desde }
}
Write-Marco "medir-$Alvo-$Gatilho-gatilho" $Rotulo

Wait-Job $job -Timeout ($Limite + 90) | Out-Null
$saidaVigia = @(Receive-Job $job)
Remove-Job $job -Force
$linha = $saidaVigia | Where-Object { $_ -like "$Alvo,*" } | Select-Object -Last 1
if (-not $linha) { throw "O vigia não devolveu resultado: $($saidaVigia -join ' | ')" }
$c = $linha.Split(',')
function Get-Seg([string]$Valor) { if ($Valor) { ([double]$Valor - $t0Db).ToString('F1', $inv) } else { '' } }

$mon = @(Invoke-SqlZabbix "select h.monitored_by || ';' || coalesce(p.name, '') from hosts h left join proxy p on p.proxyid = h.proxyid where h.host = '$Alvo' and h.flags = 0")
$monTxt = if ($mon.Count -gt 0) { $mon[0] } else { '' }

$registro = Join-Path $script:Saida 'registro.csv'
if (-not (Test-Path $registro)) {
    [IO.File]::WriteAllLines($registro, [string[]]@('quando,alvo,gatilho,rotulo,t0_banco,evento,host_visto,primeiro_dado,s_evento,s_host,s_dado,ip,metadado,monitorado_por'), $script:Utf8)
}
$campos = @((Get-Date).ToString('o'), $Alvo, $Gatilho, $Rotulo, $t0Db.ToString('F3', $inv), $c[2], $c[3], $c[4],
    (Get-Seg $c[2]), (Get-Seg $c[3]), (Get-Seg $c[4]), $c[5], $c[6], $monTxt)
[IO.File]::AppendAllText($registro, (($campos -join ',') + "`n"), $script:Utf8)
Write-Marco "medir-$Alvo-$Gatilho-fim" $Rotulo
"{0} ({1}, {2}): evento em {3} s, host em {4} s, primeiro dado em {5} s; metadado '{6}'; monitorado por '{7}'" -f `
    $Alvo, $Gatilho, $Rotulo, (Get-Seg $c[2]), (Get-Seg $c[3]), (Get-Seg $c[4]), $c[6], $monTxt
