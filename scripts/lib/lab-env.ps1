# Leitura dos valores do laboratório (senha, usuários, pastas) para scripts em Windows PowerShell 5.1.
# Use com ". <caminho>\scripts\lib\lab-env.ps1".
#
# Ordem de leitura de cada valor (a primeira que existir vale):
#   1. o parâmetro do script (quem chama passa em -Valor);
#   2. a variável de ambiente do processo;
#   3. o arquivo lab.env na raiz do repositório (ou, se não existir, o lab.env.example);
#   4. a variável de ambiente de USUÁRIO do Windows (opção de quem guarda os valores no
#      próprio computador; o processo do PowerShell nem sempre a herda).
# O valor nunca é mostrado na tela.

$script:LabRaiz = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

function Get-LabValor {
    param(
        [Parameter(Mandatory)][string]$Nome,
        [string]$Valor,
        [switch]$Opcional
    )
    if ($Valor) { return $Valor }
    $v = [Environment]::GetEnvironmentVariable($Nome, 'Process')
    if ($v) { return $v }
    foreach ($arq in @('lab.env', 'lab.env.example')) {
        $caminho = Join-Path $script:LabRaiz $arq
        if (-not (Test-Path -LiteralPath $caminho)) { continue }
        foreach ($linha in [IO.File]::ReadAllLines($caminho)) {
            $l = $linha.Trim()
            if ($l -eq '' -or $l.StartsWith('#')) { continue }
            $p = $l.Split('=', 2)
            if ($p.Count -eq 2 -and $p[0].Trim() -eq $Nome -and $p[1].Trim() -ne '') { return $p[1].Trim() }
        }
        break   # lab.env existe: o example só entra se o lab.env não existir
    }
    $v = [Environment]::GetEnvironmentVariable($Nome, 'User')
    if ($v) { return $v }
    if ($Opcional) { return $null }
    throw "Falta o valor '$Nome'. Copie lab.env.example para lab.env ou defina a variável de ambiente $Nome."
}

# Pasta de saída dos scripts (relatórios, tempos, chaves geradas): <raiz>\saidas\<nome>.
# A pasta saidas\ está no .gitignore. Um parâmetro -Saida do script tem prioridade.
function Get-LabSaida {
    param([Parameter(Mandatory)][string]$Nome, [string]$Saida)
    if ($Saida) { return $Saida }
    return (Join-Path (Join-Path $script:LabRaiz 'saidas') $Nome)
}

# Lê um arquivo CHAVE=valor (versoes.env, por exemplo) e devolve uma tabela.
function Read-LabEnvArquivo {
    param([Parameter(Mandatory)][string]$Caminho)
    $t = @{}
    foreach ($linha in [IO.File]::ReadAllLines($Caminho)) {
        $l = $linha.Trim()
        if ($l -eq '' -or $l.StartsWith('#')) { continue }
        $p = $l.Split('=', 2)
        if ($p.Count -eq 2) { $t[$p[0]] = $p[1] }
    }
    return $t
}

# Versões das VMs: infra\local\versoes.env mais o versoes.env de cada lab publicado (labs\*\versoes.env).
function Get-LabVersoes {
    $t = Read-LabEnvArquivo (Join-Path $script:LabRaiz 'infra\local\versoes.env')
    foreach ($f in @(Get-ChildItem -Path (Join-Path $script:LabRaiz 'labs') -Filter 'versoes.env' -Recurse -Depth 1 -ErrorAction SilentlyContinue)) {
        foreach ($k in (Read-LabEnvArquivo $f.FullName).GetEnumerator()) { $t[$k.Key] = $k.Value }
    }
    return $t
}

# Prefixo do nome das VMs no VirtualBox (padrão "esteiralab-", e a VM do Vagrant "zabbix-db" vira
# "esteiralab-zabbix-db"). Quem já tem VMs com esses nomes define ESTEIRALAB_PREFIXO_VM (variável de
# ambiente ou lab.env) antes de rodar o vagrant: o Vagrantfile e os scripts passam a usar o mesmo prefixo.
function Get-LabPrefixoVm {
    $p = Get-LabValor -Nome 'ESTEIRALAB_PREFIXO_VM' -Opcional
    if (-not $p) { return 'esteiralab-' }
    if ($p -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { throw "ESTEIRALAB_PREFIXO_VM inválido ('$p'): use letras, números, ponto, hífen e sublinhado." }
    return $p
}

# Pasta do vínculo do Vagrant (.vagrant). Padrão: infra\local\.vagrant. Quem mantém o vínculo
# fora da pasta do repositório (várias cópias do repositório no mesmo computador) define a
# variável ESTEIRALAB_VAGRANT_DOTFILE (ou VAGRANT_DOTFILE_PATH).
function Get-LabVinculo {
    foreach ($n in @('ESTEIRALAB_VAGRANT_DOTFILE', 'VAGRANT_DOTFILE_PATH')) {
        $v = Get-LabValor -Nome $n -Opcional
        if ($v) { return $v }
    }
    return (Join-Path $script:LabRaiz 'infra\local\.vagrant')
}
