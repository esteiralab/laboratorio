# Funções comuns dos scripts de DR (Windows PowerShell 5.1 ou mais novo).
# Use com ". $PSScriptRoot\comum.ps1".
#
# Cuidados do PowerShell 5.1 seguidos aqui:
# - "&&" e "||" não existem; cada chamada nativa confere $LASTEXITCODE;
# - nada de 2>&1 em comando nativo (vira ErrorRecord e quebra com -ErrorAction Stop);
# - aspas duplas DENTRO de um argumento de programa nativo são mal repassadas no 5.1:
#   os comandos enviados às VMs usam só aspas simples;
# - arquivos lidos pelo ssh são gravados em UTF-8 sem BOM ([IO.File]::WriteAllLines).

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:Raiz       = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $script:Raiz 'scripts\lib\lab-env.ps1')   # Get-LabValor, Get-LabSaida, Get-LabVersoes, Get-LabVinculo, Get-LabPrefixoVm
$script:InfraLocal = Join-Path $script:Raiz 'infra\local'
$script:VBoxManage = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$script:Scp        = Join-Path $env:SystemRoot 'System32\OpenSSH\scp.exe'
$script:VmsDestrutiveis = @('zabbix-db', 'zabbix-app')

# infra\localersoes.env mais o versoes.env de cada lab (labs\*ersoes.env).
function Get-Versoes { return (Get-LabVersoes) }

# Senha de laboratório (LAB_SENHA, do lab.env). Vai para dentro de comandos entre aspas simples
# enviados às VMs, por isso não pode ter aspa, espaço nem caractere especial do shell.
function Get-SenhaLab {
    $s = Get-LabValor -Nome 'LAB_SENHA'
    if ($s -notmatch '^[A-Za-z0-9._@%+=:,-]+$') { throw "LAB_SENHA só pode ter letras, números e . _ @ % + = : , - (sem aspas nem espaço)." }
    return $s
}

function Initialize-Saida {
    param([Parameter(Mandatory)][string]$Pasta)
    if (-not (Test-Path $Pasta)) { New-Item -ItemType Directory -Path $Pasta | Out-Null }
    $script:Saida = (Resolve-Path $Pasta).Path
    $script:Tempos = Join-Path $script:Saida 'tempos.csv'
    if (-not (Test-Path $script:Tempos)) {
        [IO.File]::WriteAllLines($script:Tempos, [string[]]@('marco,quando,detalhe'), (New-Object Text.UTF8Encoding($false)))
    }
}

# Carimbo de hora num marco (ISO 8601 com fuso). A base do RTO.
function Write-Marco {
    param([Parameter(Mandatory)][string]$Marco, [string]$Detalhe = '')
    $quando = (Get-Date).ToString('o')
    [IO.File]::AppendAllText($script:Tempos, "$Marco,$quando,$($Detalhe -replace ',', ';')`n", (New-Object Text.UTF8Encoding($false)))
    Write-Host ("[{0}] {1} {2}" -f (Get-Date -Format 'HH:mm:ss'), $Marco, $Detalhe) -ForegroundColor Cyan
}

function Invoke-Vagrant {
    param([Parameter(Mandatory)][string[]]$Argumentos)
    Push-Location $script:InfraLocal
    try {
        & vagrant @Argumentos
        if ($LASTEXITCODE -ne 0) { throw "vagrant $($Argumentos -join ' ') saiu com código $LASTEXITCODE" }
    } finally { Pop-Location }
}

# Roda um comando bash na VM. Use só aspas simples dentro de $Comando.
function Invoke-NaVm {
    param([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Comando)
    if ($Comando.Contains('"')) { throw "Invoke-NaVm: use aspas simples no comando (limite do PowerShell 5.1): $Comando" }
    Invoke-Vagrant @('ssh', $Vm, '-c', $Comando)
}

# Mesma coisa, devolvendo a saída (texto) em vez de mostrar.
function Get-SaidaDaVm {
    param([Parameter(Mandatory)][string]$Vm, [Parameter(Mandatory)][string]$Comando)
    if ($Comando.Contains('"')) { throw "Get-SaidaDaVm: use aspas simples no comando: $Comando" }
    Push-Location $script:InfraLocal
    try {
        $out = & vagrant ssh $Vm -c $Comando
        if ($LASTEXITCODE -ne 0) { throw "vagrant ssh $Vm saiu com código $LASTEXITCODE" }
        return ($out -join "`n")
    } finally { Pop-Location }
}

function Get-EstadoVm {
    param([Parameter(Mandatory)][string]$Vm)
    Push-Location $script:InfraLocal
    try {
        $linhas = & vagrant status $Vm --machine-readable
        $estado = $linhas | Where-Object { $_ -match ',state,' } | Select-Object -First 1
        if (-not $estado) { return 'desconhecido' }
        return ($estado -split ',')[3]
    } finally { Pop-Location }
}

function Assert-VmsNoAr {
    param([Parameter(Mandatory)][string[]]$Vms)
    foreach ($vm in $Vms) {
        $e = Get-EstadoVm $vm
        if ($e -ne 'running') { throw "A VM $vm está '$e'. Suba com: vagrant up $vm (na pasta infra\local)" }
    }
}

# Trava de segurança: só destrói VM deste laboratório, conferindo o nome no VirtualBox.
function Assert-VmDestrutivel {
    param([Parameter(Mandatory)][string]$Vm)
    if ($script:VmsDestrutiveis -notcontains $Vm) {
        throw "Recusado: '$Vm' não está na lista de VMs que o DR pode destruir ($($script:VmsDestrutiveis -join ', '))."
    }
    $arqId = Join-Path (Get-LabVinculo) "machines\$Vm\virtualbox\id"
    if (-not (Test-Path $arqId)) { throw "Recusado: a VM $Vm não existe neste Vagrantfile ($arqId)." }
    $id = ([IO.File]::ReadAllText($arqId)).Trim()
    $info = & $script:VBoxManage showvminfo $id --machinereadable
    if ($LASTEXITCODE -ne 0) { throw "VBoxManage showvminfo $id falhou." }
    $nome = ($info | Where-Object { $_ -like 'name=*' } | Select-Object -First 1) -replace '^name="(.*)"$', '$1'
    $esperado = (Get-LabPrefixoVm) + $Vm
    if ($nome -ne $esperado) {
        throw "Recusado: a VM do VirtualBox se chama '$nome', e não '$esperado'."
    }
}

# Arquivo de configuração do ssh gerado pelo Vagrant, para o scp -3 entre VMs.
function New-SshConfig {
    param([Parameter(Mandatory)][string[]]$Vms)
    Push-Location $script:InfraLocal
    try {
        $linhas = & vagrant ssh-config @Vms
        if ($LASTEXITCODE -ne 0) { throw "vagrant ssh-config falhou." }
    } finally { Pop-Location }
    $arq = Join-Path $env:TEMP ("esteiralab-ssh-{0}.config" -f [guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllLines($arq, [string[]]$linhas, (New-Object Text.UTF8Encoding($false)))
    return $arq
}

# Copia de uma VM para outra passando pelo Windows só em trânsito (scp -3): nada é
# gravado no disco do Windows.
function Copy-EntreVms {
    param(
        [Parameter(Mandatory)][string]$De, [Parameter(Mandatory)][string]$Origem,
        [Parameter(Mandatory)][string]$Para, [Parameter(Mandatory)][string]$Destino,
        [switch]$Recursivo
    )
    $cfg = New-SshConfig @($De, $Para)
    try {
        $argsScp = @('-3', '-q', '-F', $cfg)
        if ($Recursivo) { $argsScp += '-r' }
        $argsScp += @("${De}:$Origem", "${Para}:$Destino")
        & $script:Scp @argsScp
        if ($LASTEXITCODE -ne 0) { throw "scp -3 de ${De}:$Origem para ${Para}:$Destino falhou ($LASTEXITCODE)." }
    } finally { Remove-Item $cfg -Force -ErrorAction SilentlyContinue }
}

function Get-ChavePublicaBkp {
    $chave = (Get-SaidaDaVm 'zabbix-bkp' 'sudo cat /var/lib/esteiralab-bkp/.ssh/id_ed25519.pub').Trim()
    if (-not $chave.StartsWith('ssh-ed25519 ')) { throw "Chave pública do bkp inesperada: $chave" }
    return $chave
}

# Duração entre dois marcos do tempos.csv, em segundos.
function Get-Duracao {
    param([Parameter(Mandatory)][string]$De, [Parameter(Mandatory)][string]$Ate)
    $linhas = Import-Csv $script:Tempos
    $a = @($linhas | Where-Object { $_.marco -eq $De })  | Select-Object -Last 1
    $b = @($linhas | Where-Object { $_.marco -eq $Ate }) | Select-Object -Last 1
    if (-not $a -or -not $b) { return $null }
    return [math]::Round(([datetime]::Parse($b.quando) - [datetime]::Parse($a.quando)).TotalSeconds)
}
