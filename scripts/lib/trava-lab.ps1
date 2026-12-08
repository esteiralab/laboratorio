# Trava "um laboratório ligado por vez" para quem mantém várias cópias do repositório no mesmo
# computador (clones ou worktrees do Git). Use com ". <caminho>\scripts\lib\trava-lab.ps1".
#
# Como funciona: o infra\local\vagrant-lab.ps1 grava LAB-EM-USO.json ao ligar VM (up, reload,
# resume), com a cópia do repositório que ligou (o "dono") e a hora. Outra cópia que tente ligar
# VM enquanto houver VM do laboratório ligada recebe a recusa, com o nome do dono. Ao desligar
# (halt, suspend, destroy) sem nenhuma VM ligada, a trava sai.
#
# A trava só vale quando o vínculo do Vagrant fica fora do repositório (ESTEIRALAB_VAGRANT_DOTFILE),
# que é o caso de quem tem várias cópias. Quem tem uma cópia só não precisa dela.
#
# Valores (variável de ambiente ou lab.env, pela ordem do lab-env.ps1):
#   ESTEIRALAB_TRAVA_LAB       arquivo da trava (padrão: LAB-EM-USO.json ao lado da pasta do vínculo);
#   ESTEIRALAB_LAB_DONO        nome do dono (padrão: a pasta desta cópia do repositório);
#   ESTEIRALAB_TRAVA_IGNORAR   VMs que não contam, separadas por vírgula (padrão: lab-base);
#   ESTEIRALAB_TRAVA_ASSUMIR=1 assume a trava mesmo com VM ligada (só quando você sabe que as VMs
#                              ligadas são desta cópia);
#   ESTEIRALAB_TRAVA_VMS_SIMULADAS  só para teste: lista de VMs "ligadas", sem chamar o VBoxManage
#                              ("-" = nenhuma, porque variável vazia some no PowerShell).

$script:TravaLiga = @('up', 'reload', 'resume')
$script:TravaDesliga = @('halt', 'suspend', 'destroy')

function Get-LabTravaCaminho {
    $c = Get-LabValor -Nome 'ESTEIRALAB_TRAVA_LAB' -Opcional
    if ($c) { return $c }
    $vinculo = Get-LabValor -Nome 'ESTEIRALAB_VAGRANT_DOTFILE' -Opcional
    if (-not $vinculo) { return $null }
    return (Join-Path (Split-Path -Parent $vinculo) 'LAB-EM-USO.json')
}

function Get-LabTravaDono {
    $d = Get-LabValor -Nome 'ESTEIRALAB_LAB_DONO' -Opcional
    if ($d) { return $d }
    return $script:LabRaiz
}

# Nomes das VMs ligadas no VirtualBox, sem as ignoradas.
function Get-LabVmsLigadas {
    $ignorar = Get-LabValor -Nome 'ESTEIRALAB_TRAVA_IGNORAR' -Opcional
    if (-not $ignorar) { $ignorar = 'lab-base' }
    $fora = @($ignorar.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $simuladas = [Environment]::GetEnvironmentVariable('ESTEIRALAB_TRAVA_VMS_SIMULADAS', 'Process')
    if ($null -ne $simuladas) {
        $nomes = @($simuladas.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' })
    } else {
        $vbox = Get-Command VBoxManage -ErrorAction SilentlyContinue
        $exe = if ($vbox) { $vbox.Source } else { Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe' }
        if (-not (Test-Path -LiteralPath $exe)) { return @() }
        $nomes = @(& $exe list runningvms 2>$null | ForEach-Object { if ($_ -match '^"(.+)" \{') { $Matches[1] } })
    }
    return @($nomes | Where-Object { $fora -notcontains $_ })
}

function Get-LabTrava {
    param([Parameter(Mandatory)][string]$Caminho)
    if (-not (Test-Path -LiteralPath $Caminho)) { return $null }
    try { return ([IO.File]::ReadAllText($Caminho) | ConvertFrom-Json) } catch { return $null }
}

function Set-LabTrava {
    param([Parameter(Mandatory)][string]$Caminho, [Parameter(Mandatory)][string]$Dono, [string]$Comando)
    $pasta = Split-Path -Parent $Caminho
    if ($pasta -and -not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Force -Path $pasta | Out-Null }
    $t = [ordered]@{ dono = $Dono; desde = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); comando = $Comando }
    [IO.File]::WriteAllText($Caminho, ($t | ConvertTo-Json))
}

# Decisão pura (sem efeito), usada pelo vagrant-lab.ps1 e pelos testes.
# Devolve @{ Acao = 'seguir' | 'assumir' | 'recusar'; Motivo = '...' }.
function Test-LabTrava {
    param(
        [Parameter(Mandatory)][string]$Dono,
        $Trava,
        [string[]]$Ligadas = @(),
        [switch]$Assumir
    )
    $Ligadas = @($Ligadas | Where-Object { $_ })
    $lista = $Ligadas -join ', '
    if ($Assumir) { return @{ Acao = 'assumir'; Motivo = 'ESTEIRALAB_TRAVA_ASSUMIR=1' } }
    if ($Trava -and $Trava.dono -eq $Dono) { return @{ Acao = 'seguir'; Motivo = 'a trava já é desta cópia' } }
    if ($Trava -and $Ligadas.Count -gt 0) {
        return @{ Acao = 'recusar'; Motivo = "o laboratório está em uso por '$($Trava.dono)' desde $($Trava.desde) (VMs ligadas: $lista). Espere esse dono desligar (vagrant-lab.ps1 halt) ou combine com ele." }
    }
    if ($Trava) { return @{ Acao = 'assumir'; Motivo = "trava antiga de '$($Trava.dono)', sem VM ligada" } }
    if ($Ligadas.Count -gt 0) {
        return @{ Acao = 'recusar'; Motivo = "há VM do laboratório ligada sem trava (VMs: $lista), provavelmente de outra cópia do repositório. Desligue-a pela cópia que a ligou, ou, se ela é desta cópia, rode de novo com ESTEIRALAB_TRAVA_ASSUMIR=1." }
    }
    return @{ Acao = 'seguir'; Motivo = 'nenhuma VM do laboratório ligada' }
}

# Chamada antes do vagrant. Devolve $false se o comando deve ser recusado.
function Invoke-LabTravaAntes {
    param([string]$Comando)
    if ($script:TravaLiga -notcontains $Comando) { return $true }
    $caminho = Get-LabTravaCaminho
    if (-not $caminho) { return $true }
    $dono = Get-LabTravaDono
    $assumir = (Get-LabValor -Nome 'ESTEIRALAB_TRAVA_ASSUMIR' -Opcional) -eq '1'
    $d = Test-LabTrava -Dono $dono -Trava (Get-LabTrava $caminho) -Ligadas (Get-LabVmsLigadas) -Assumir:$assumir
    if ($d.Acao -eq 'recusar') {
        [Console]::Error.WriteLine("RECUSADO pela trava do laboratório ($caminho): $($d.Motivo)")
        return $false
    }
    if ($d.Acao -eq 'assumir') { Write-Host "Trava do laboratório assumida por esta cópia: $($d.Motivo)." }
    Set-LabTrava -Caminho $caminho -Dono $dono -Comando $Comando
    return $true
}

# Chamada depois do vagrant: sem VM ligada, a trava sai.
function Invoke-LabTravaDepois {
    param([string]$Comando)
    if ($script:TravaDesliga -notcontains $Comando) { return }
    $caminho = Get-LabTravaCaminho
    if (-not $caminho -or -not (Test-Path -LiteralPath $caminho)) { return }
    $ligadas = @(Get-LabVmsLigadas)
    if ($ligadas.Count -eq 0) {
        Remove-Item -LiteralPath $caminho -Force
        Write-Host "Trava do laboratório liberada (nenhuma VM ligada)."
    } else {
        Write-Host "Trava do laboratório mantida: ainda há VM ligada ($($ligadas -join ', '))."
    }
}
