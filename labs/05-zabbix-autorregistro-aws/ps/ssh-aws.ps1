<#
.SYNOPSIS
  SSH nas EC2 do artigo 5 pelo ssh_config próprio (ponte pelo proxy), sem tocar no ~\.ssh.

.DESCRIPTION
  gerar                 grava <pasta>\ssh\config a partir do "tofu output" (os IPs ficam só ali)
  esperar               espera o cloud-init terminar no proxy e nos agentes (cloud-init status --wait)
  proxy-psk             manda a PSK do proxy (registro: ESTEIRALAB_ZBX_PROXY_PSK) pela entrada padrão
                        para o proxy-configurar.sh --psk-stdin, que configura e sobe o proxy
  rodar <alvo> <cmd>    roda um comando (alvo: proxy-aws ou o nome do agente)
  relogio <alvo>        diferença de relógio EC2 - Windows (melhor de 3)

.EXAMPLE
  .\ssh-aws.ps1 gerar
  .\ssh-aws.ps1 esperar
  .\ssh-aws.ps1 proxy-psk
  .\ssh-aws.ps1 rodar srv-aws-01 'uname -r'
#>
param(
    [Parameter(Mandatory, Position = 0)][ValidateSet('gerar', 'esperar', 'proxy-psk', 'rodar', 'relogio')][string]$Modo,
    [Parameter(Position = 1)][string]$Alvo,
    [Parameter(Position = 2)][string]$Comando
)
. "$PSScriptRoot\aws-comum.ps1"

switch ($Modo) {
    'gerar' {
        $o = New-SshConfig
        $nomes = @($o.agentes.value.PSObject.Properties | ForEach-Object { $_.Name })
        Write-Host "ssh_config gravado: proxy-aws ($(Hide-Ip $o.ip_publico.value)) e $($nomes.Count) agente(s): $($nomes -join ', ')"
    }
    'esperar' {
        $o = Get-SaidaTofu
        $alvos = @('proxy-aws') + @($o.agentes.value.PSObject.Properties | ForEach-Object { $_.Name })
        foreach ($a in $alvos) {
            $ini = Get-Date
            $r = Invoke-Ec2 $a 'cloud-init status --wait >/dev/null; cloud-init status; cat /var/lib/esteiralab/instalado 2>/dev/null || echo sem-marca' -SemFalhar
            Write-Host ("{0}: {1} (esperou {2:N0} s)" -f $a, ($r -replace "`n", ' | '), ((Get-Date) - $ini).TotalSeconds)
        }
    }
    'proxy-psk' {
        $psk = Get-SegredoLab $script:NomePskProxy
        try { $r = Invoke-Ec2 'proxy-aws' 'sudo /opt/esteiralab/proxy-configurar.sh --psk-stdin' -Entrada $psk }
        finally { Remove-Variable psk -ErrorAction SilentlyContinue }
        # O log do script cita o IP de casa (Server=): na tela, só o último número.
        Write-Host (($r -split "`n" | ForEach-Object { $_ -replace '\b\d+\.\d+\.\d+\.(\d+)\b', 'x.x.x.$1' }) -join "`n")
    }
    'rodar' {
        if (-not $Alvo -or -not $Comando) { throw 'Uso: ssh-aws.ps1 rodar <alvo> <comando>' }
        Invoke-Ec2 $Alvo $Comando
    }
    'relogio' {
        if (-not $Alvo) { throw 'Uso: ssh-aws.ps1 relogio <alvo>' }
        $d = Get-DiferencaEc2 $Alvo
        $inv = [Globalization.CultureInfo]::InvariantCulture
        Write-Host "$Alvo - Windows: $($d.dif.ToString('F3', $inv)) s (ida e volta $($d.rtt.ToString('F3', $inv)) s)"
    }
}
