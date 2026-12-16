<#
.SYNOPSIS
  Cria e controla as CHRs do lab 06 no VirtualBox (só as VMs sw-core-01 e sw-acesso-01).

.DESCRIPTION
  criar <vm> -Vdi <arquivo.vdi>   cria a VM a partir da imagem oficial (o disco é CLONADO, cada VM
                                  com o próprio UUID); placas: ether1 host-only (gerência),
                                  ether2 rede interna esteiralab-tronco, ether3 (só sw-acesso-01)
                                  rede interna esteiralab-acesso; console serial no pipe
                                  \\.\pipe\<nome da VM no VirtualBox> (<prefixo><vm>)
  ligar <vm>...                   liga sem janela
  desligar <vm>...                botão de energia (ACPI); se não desligar em 60 s, corta a energia
  forcar <vm>...                  corta a energia na hora (o "equipamento some da rede" do B4)
  snapshot <vm> <nome>            tira um snapshot (VM desligada ou ligada)
  restaurar <vm> <nome>           volta a um snapshot (desliga antes, se preciso)
  cabo <vm> <placa> on|off        liga ou "puxa" o cabo virtual de uma placa (1 a 3; teste B3)
  estado [<vm>...]                estado de cada CHR
  apagar <vm>                     remove a VM e os discos (só com -Confirmar)

.EXAMPLE
  .\chr-vm.ps1 criar sw-core-01 -Vdi ..\..\..\saidas\lab06\imagem\chr-7.24.7.vdi
  .\chr-vm.ps1 ligar sw-core-01 sw-acesso-01
  .\chr-vm.ps1 cabo sw-acesso-01 3 off
#>
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('criar', 'ligar', 'desligar', 'forcar', 'snapshot', 'restaurar', 'cabo', 'estado', 'apagar')]
    [string]$Acao,
    [Parameter(Position = 1, ValueFromRemainingArguments)][string[]]$Args2,
    [string]$Vdi,
    [switch]$Confirmar
)
. "$PSScriptRoot\chr-comum.ps1"

function Wait-Estado([string]$Nome, [string[]]$Estados, [int]$Segundos) {
    $fim = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $fim) {
        if ((Get-EstadoChr $Nome) -in $Estados) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

$nomes = @($Args2 | Where-Object { $_ })
switch ($Acao) {
    'criar' {
        $nome = $nomes[0]; $vb = Get-NomeVbox $nome
        if ((Get-EstadoChr $nome) -ne 'inexistente') { throw "$vb já existe." }
        if (-not $Vdi -or -not (Test-Path -LiteralPath $Vdi)) { throw 'Informe -Vdi com a imagem .vdi extraída.' }
        $cfg = $script:Chrs[$nome]
        $pasta = Join-Path $script:PastaVms $vb
        if (-not (Test-Path -LiteralPath $script:PastaVms)) { New-Item -ItemType Directory -Path $script:PastaVms -Force | Out-Null }
        $Vdi = (Resolve-Path -LiteralPath $Vdi).Path
        Invoke-VBox @('createvm', '--name', $vb, '--ostype', 'Linux_64', '--basefolder', $script:PastaVms, '--register') | Out-Null
        $disco = Join-Path $pasta "$vb.vdi"
        try { Invoke-VBox @('clonemedium', 'disk', $Vdi, $disco, '--format', 'VDI') | Out-Null }
        catch {
            # A imagem baixada de novo, em outra pasta, repete o UUID de um disco que o VirtualBox já tem
            # registrado ("already exists"). Clona a partir de uma cópia com UUID novo e apaga a cópia.
            if ("$_" -notmatch 'already exists') { throw }
            $tmp = Join-Path $pasta 'origem-tmp.vdi'
            Copy-Item -LiteralPath $Vdi -Destination $tmp -Force
            try {
                Invoke-VBox @('internalcommands', 'sethduuid', $tmp) | Out-Null
                Invoke-VBox @('clonemedium', 'disk', $tmp, $disco, '--format', 'VDI') | Out-Null
            } finally {
                try { Invoke-VBox @('closemedium', 'disk', $tmp) | Out-Null } catch { }   # tira a cópia do registro do VirtualBox
                Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
            }
        }
        $mod = @('modifyvm', $vb, '--memory', "$($script:MemoriaMb)", '--cpus', '1',
            '--audio-driver', 'none', '--usb-ohci', 'off', '--boot1', 'disk', '--boot2', 'none', '--boot3', 'none', '--boot4', 'none',
            '--graphicscontroller', 'vmsvga', '--vram', '16', '--rtc-use-utc', 'on',
            '--nic1', 'hostonly', '--host-only-adapter1', $script:HostOnly, '--nic-type1', '82540EM', '--cable-connected1', 'on',
            '--nic2', 'intnet', '--intnet2', $script:RedeTronco, '--nic-type2', '82540EM', '--cable-connected2', 'on',
            '--uart1', '0x3F8', '4', '--uart-mode1', 'server', "\\.\pipe\$vb")
        if ($cfg.placas -ge 3) {
            $mod += @('--nic3', 'intnet', '--intnet3', $script:RedeAcesso, '--nic-type3', '82540EM', '--cable-connected3', 'on')
        }
        Invoke-VBox $mod | Out-Null
        Invoke-VBox @('storagectl', $vb, '--name', 'SATA', '--add', 'sata', '--controller', 'IntelAhci', '--portcount', '1') | Out-Null
        Invoke-VBox @('storageattach', $vb, '--storagectl', 'SATA', '--port', '0', '--device', '0', '--type', 'hdd', '--medium', $disco) | Out-Null
        $mac = (Invoke-VBox @('showvminfo', $vb, '--machinereadable')) -split "`n" | Where-Object { $_ -like 'macaddress1=*' }
        "ok: $vb criada em $pasta ($($script:MemoriaMb) MB, $($cfg.placas) placas, serial em \\.\pipe\$vb, $mac)"
    }
    'ligar' {
        foreach ($n in $nomes) {
            $e = Get-EstadoChr $n
            if ($e -eq 'running') { "$n já estava ligada"; continue }
            Invoke-VBox @('startvm', (Get-NomeVbox $n), '--type', 'headless') | Out-Null
            "ok: $n ligada ($((Get-Date).ToString('o')))"
        }
    }
    'desligar' {
        foreach ($n in $nomes) {
            if ((Get-EstadoChr $n) -ne 'running') { "$n já estava desligada"; continue }
            Invoke-VBox @('controlvm', (Get-NomeVbox $n), 'acpipowerbutton') -SemFalhar | Out-Null
            if (Wait-Estado $n @('poweroff', 'aborted') 60) { "ok: $n desligada pelo botão de energia" }
            else { Invoke-VBox @('controlvm', (Get-NomeVbox $n), 'poweroff') | Out-Null; "ok: $n não respondeu ao ACPI em 60 s; energia cortada" }
        }
    }
    'forcar' {
        foreach ($n in $nomes) {
            Invoke-VBox @('controlvm', (Get-NomeVbox $n), 'poweroff') | Out-Null
            "ok: energia de $n cortada ($((Get-Date).ToString('o')))"
        }
    }
    'snapshot' {
        Invoke-VBox @('snapshot', (Get-NomeVbox $nomes[0]), 'take', $nomes[1]) | Out-Null
        "ok: snapshot '$($nomes[1])' de $($nomes[0])"
    }
    'restaurar' {
        $n = $nomes[0]
        if ((Get-EstadoChr $n) -eq 'running') { Invoke-VBox @('controlvm', (Get-NomeVbox $n), 'poweroff') | Out-Null; Wait-Estado $n @('poweroff') 30 | Out-Null }
        Invoke-VBox @('snapshot', (Get-NomeVbox $n), 'restore', $nomes[1]) | Out-Null
        "ok: $n de volta ao snapshot '$($nomes[1])'"
    }
    'cabo' {
        $n = $nomes[0]; $placa = $nomes[1]; $estado = $nomes[2]
        if ($placa -notmatch '^[1-3]$' -or $estado -notin @('on', 'off')) { throw 'Uso: cabo <vm> <1-3> on|off' }
        Invoke-VBox @('controlvm', (Get-NomeVbox $n), "setlinkstate$placa", $estado) | Out-Null
        "ok: cabo da placa $placa de $n em '$estado' ($((Get-Date).ToString('o')))"
    }
    'estado' {
        $lista = if ($nomes.Count) { $nomes } else { @($script:Chrs.Keys) }
        foreach ($n in $lista) { "{0}: {1}" -f $n, (Get-EstadoChr $n) }
    }
    'apagar' {
        $n = $nomes[0]
        if (-not $Confirmar) { throw "Apagar $n remove a VM e o disco. Repita com -Confirmar." }
        if ((Get-EstadoChr $n) -eq 'running') { Invoke-VBox @('controlvm', (Get-NomeVbox $n), 'poweroff') | Out-Null; Start-Sleep 3 }
        Invoke-VBox @('unregistervm', (Get-NomeVbox $n), '--delete') | Out-Null
        "ok: $n apagada"
    }
}
