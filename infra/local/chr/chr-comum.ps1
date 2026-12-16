# Funções comuns das CHRs do lab 06 (MikroTik CHR no VirtualBox). Windows PowerShell 5.1.
# Use com ". $PSScriptRoot\chr-comum.ps1".
#
# As CHRs NÃO são do Vagrant (não há box oficial): são criadas pelo VBoxManage, a partir da imagem
# oficial da MikroTik, e estes scripts só mexem nas VMs sw-core-01 e sw-acesso-01 (nome no VirtualBox:
# <prefixo>sw-core-01, com o mesmo prefixo do Vagrantfile; padrão "esteiralab-").
#
# Nada aqui depende do computador de quem escreveu o laboratório: tudo parte da raiz do repositório.
#   saidas\lab06\vm        discos e pastas das VMs das CHRs (ou a pasta da variável ESTEIRALAB_PASTA_VMS)
#   saidas\lab06\ssh       chave SSH das CHRs, ssh_config e known_hosts
#   saidas\lab06           imagem baixada, tempos, relatórios (a pasta saidas\ está no .gitignore)
#
# Segredos: a community do v2c e as senhas do v3 são gerados pelo laboratório
# (labs\06-zabbix-descoberta-snmp\ps\segredos.ps1 gerar) e ficam em saidas\lab06\segredos.env. Quem
# preferir pode defini-los como variáveis de ambiente (ESTEIRALAB_SNMP_*). Eles só chegam à CHR pela
# console serial (pipe nomeado), dentro deste processo, e nunca são impressos: o log da console troca
# cada segredo por <mascarado>.

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:ChrInfra   = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path           # infra\local
. (Join-Path $script:ChrInfra '..\..\scripts\lib\lab-env.ps1')                    # Get-LabValor, Get-LabSaida, Get-LabPrefixoVm
$script:VBoxManage = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$script:SaidaLab06 = Get-LabSaida 'lab06'
$pv = Get-LabValor -Nome 'ESTEIRALAB_PASTA_VMS' -Opcional
$script:PastaVms   = if ($pv) { $pv } else { Join-Path $script:SaidaLab06 'vm' }
# Chave SSH das CHRs: criada no primeiro uso, em saidas\lab06\ssh (fora do Git).
$script:PastaChave = Join-Path $script:SaidaLab06 'ssh'
$script:Chave      = Join-Path $script:PastaChave 'id_ed25519'
$script:Segredos   = Join-Path $script:SaidaLab06 'segredos.env'
$script:Utf8       = New-Object Text.UTF8Encoding($false)

# Rede das CHRs. A faixa .60 a .69 é a dos equipamentos de rede.
$script:Chrs = [ordered]@{
    'sw-core-01'   = @{ ip = '192.168.56.61'; placas = 2 }   # ether1 gerência, ether2 tronco
    'sw-acesso-01' = @{ ip = '192.168.56.62'; placas = 3 }   # + ether3 porta de acesso (teste B3)
}
$ho = Get-LabValor -Nome 'ESTEIRALAB_HOSTONLY' -Opcional    # nome do adaptador host-only, se não for o padrão do VirtualBox no Windows
$script:HostOnly    = if ($ho) { $ho } else { 'VirtualBox Host-Only Ethernet Adapter' }
$script:RedeTronco  = 'esteiralab-tronco'
$script:RedeAcesso  = 'esteiralab-acesso'
$script:MemoriaMb   = 320     # mínimo do v7: 256 + 8 x CPUs x (interfaces - 1) = 272; folga para 320

function Get-VersoesChr {
    $v = @{}
    # infra\local\versoes.env mais o labs\*\versoes.env de cada lab (as versões da CHR estão no lab 06).
    $arquivos = @(Join-Path $script:ChrInfra 'versoes.env') + @(Get-ChildItem -Path (Join-Path $script:ChrInfra '..\..\labs') -Filter 'versoes.env' -Recurse -Depth 1 | ForEach-Object { $_.FullName })
    foreach ($arq in $arquivos) {
        foreach ($linha in [IO.File]::ReadAllLines($arq)) {
            $l = $linha.Trim()
            if ($l -eq '' -or $l.StartsWith('#')) { continue }
            $p = $l.Split('=', 2); $v[$p[0]] = $p[1]
        }
    }
    return $v
}

function Assert-NomeChr([string]$Nome) {
    if (-not $script:Chrs.Contains($Nome)) { throw "CHR desconhecida: $Nome (conhecidas: $($script:Chrs.Keys -join ', '))" }
}

# Nome da VM no VirtualBox: <prefixo><vm>, o mesmo prefixo do Vagrantfile (padrão "esteiralab-").
function Get-NomeVbox([string]$Nome) { Assert-NomeChr $Nome; return "$(Get-LabPrefixoVm)$Nome" }

# VBoxManage com a saída devolvida. Só as VMs das CHRs passam por aqui (o nome vem de Get-NomeVbox).
function Invoke-VBox {
    param([Parameter(Mandatory)][string[]]$Argumentos, [switch]$SemFalhar)
    $ErrorActionPreference = 'Continue'
    $out = & $script:VBoxManage @Argumentos 2>&1
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $texto = (@($out) | ForEach-Object { "$_" }) -join "`n"
    if ($codigo -ne 0 -and -not $SemFalhar) { throw "VBoxManage $($Argumentos[0]) saiu com código ${codigo}: $texto" }
    return $texto
}

function Get-EstadoChr([string]$Nome) {
    $vb = Get-NomeVbox $Nome
    $info = Invoke-VBox @('showvminfo', $vb, '--machinereadable') -SemFalhar
    if ($info -notmatch 'VMState="([^"]+)"') { return 'inexistente' }
    return $Matches[1]
}

# Segredos (nunca impressos): variável de ambiente, ou a linha CHAVE=valor de saidas\lab06\segredos.env.
function Get-SegredoChr([string]$Nome) {
    $v = [Environment]::GetEnvironmentVariable($Nome, 'Process')
    if ($v) { return $v }
    if (Test-Path -LiteralPath $script:Segredos) {
        foreach ($linha in [IO.File]::ReadAllLines($script:Segredos)) {
            $p = $linha.Split('=', 2)
            if ($p.Count -eq 2 -and $p[0].Trim() -eq $Nome -and $p[1].Trim() -ne '') { return $p[1].Trim() }
        }
    }
    throw "$Nome ausente: rode labs\06-zabbix-descoberta-snmp\ps\segredos.ps1 gerar (ou defina a variável de ambiente)."
}
