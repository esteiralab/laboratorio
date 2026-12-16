<#
.SYNOPSIS
  Roda comandos do RouterOS pela console serial de uma CHR (pipe nomeado do VirtualBox).

.DESCRIPTION
  É o caminho do PRIMEIRO ACESSO, sem rede e sem o autor: entra com o "admin" de fábrica (senha
  vazia), responde às perguntas do primeiro login e roda as linhas de um arquivo .rsc, uma a uma,
  esperando o prompt e parando no primeiro erro.

  Marcadores no arquivo (trocados só dentro deste processo):
    {{ESTEIRALAB_...}}     segredo lido de saidas\lab06\segredos.env (ou da variável de ambiente)
    {{SENHA_DESCARTAVEL}}  senha aleatória gerada aqui e esquecida no fim (usuário esteiralab, e o
                           admin se o RouterOS obrigar a trocar a senha no primeiro login)
    {{CHAVE_PUBLICA}}      conteúdo do .pub da chave das CHRs (não é segredo)

  O log (-Log) guarda tudo o que a console mostrou e o que foi enviado, com cada segredo e a senha
  descartável trocados por <mascarado>.

.EXAMPLE
  .\chr-console.ps1 -Vm sw-core-01 -Arquivo .\routeros\bootstrap-sw-core-01.rsc -Log ..\..\..\saidas\lab06\console-sw-core-01.log
#>
param(
    [Parameter(Mandatory)][string]$Vm,
    [string]$Arquivo,
    [string[]]$Linhas,
    [string]$Log,
    [string]$Usuario = 'admin',
    [int]$EsperaLoginSeg = 180
)
. "$PSScriptRoot\chr-comum.ps1"

$vb = Get-NomeVbox $Vm
if ($Log) { $Log = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Log) }   # relativo à pasta atual do PowerShell
$listaSegredos = New-Object 'System.Collections.Generic.List[string]'
$script:LogTexto = New-Object Text.StringBuilder

function Hide-Segredo([string]$t) {
    foreach ($s in $listaSegredos) { if ($s) { $t = $t.Replace($s, '<mascarado>') } }
    return $t
}
# O log guarda o texto bruto só na memória e mascara o TODO na hora de gravar: um segredo pode chegar
# partido entre duas leituras do pipe (foi o que vazou no primeiro bootstrap). E, enquanto a console
# ecoa uma linha com segredo, nada é guardado: o eco pode vir quebrado pela largura do terminal, e
# pedaços do segredo escapariam da troca.
$script:Silencio = $false
function Add-Log([string]$t) {
    if ($script:Silencio) { return }
    [void]$script:LogTexto.Append($t)
}
function Save-Log { if ($Log) { [IO.File]::WriteAllText($Log, (Hide-Segredo $script:LogTexto.ToString()), $script:Utf8) } }

# --- Linhas a enviar, com os marcadores resolvidos ---
$brutas = if ($Arquivo) { [IO.File]::ReadAllLines((Resolve-Path $Arquivo).Path) } else { $Linhas }
$letras = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
$b = New-Object byte[] 32; $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($b); $rng.Dispose()
$descartavel = -join ($b | ForEach-Object { $letras[$_ % $letras.Length] })
$listaSegredos.Add($descartavel)
$comandos = New-Object 'System.Collections.Generic.List[string]'
foreach ($l in $brutas) {
    $t = $l.Trim()
    if ($t -eq '' -or $t.StartsWith('#')) { continue }
    $t = $t.Replace('{{SENHA_DESCARTAVEL}}', $descartavel)
    if ($t.Contains('{{CHAVE_PUBLICA}}')) { $t = $t.Replace('{{CHAVE_PUBLICA}}', ([IO.File]::ReadAllText("$($script:Chave).pub").Trim())) }
    foreach ($m in [regex]::Matches($t, '\{\{(ESTEIRALAB_[A-Z0-9_]+)\}\}')) {
        $valor = Get-SegredoChr $m.Groups[1].Value
        if (-not $listaSegredos.Contains($valor)) { $listaSegredos.Add($valor) }
        $t = $t.Replace($m.Value, $valor)
    }
    if ($t -match '\{\{') { throw "Marcador desconhecido numa linha do arquivo." }
    $comandos.Add($t)
}

# --- Pipe da console ---
$pipe = New-Object IO.Pipes.NamedPipeClientStream('.', $vb, [IO.Pipes.PipeDirection]::InOut, [IO.Pipes.PipeOptions]::Asynchronous)
$pipe.Connect(15000)
$buf = New-Object byte[] 4096
$script:Pendente = $pipe.ReadAsync($buf, 0, $buf.Length)
$script:Acumulado = ''

function Read-Console([int]$Ms) {
    # Junta o que chegar em até $Ms milissegundos (sem bloquear além disso).
    $fim = (Get-Date).AddMilliseconds($Ms)
    while ((Get-Date) -lt $fim) {
        if ($script:Pendente.Wait(100)) {
            $n = $script:Pendente.Result
            if ($n -le 0) { throw 'A console fechou.' }
            $txt = [Text.Encoding]::ASCII.GetString($buf, 0, $n)
            Add-Log $txt
            $script:Acumulado += $txt
            $script:Pendente = $pipe.ReadAsync($buf, 0, $buf.Length)
        }
    }
}
function Get-Limpo([string]$t) { return ([regex]::Replace($t, '\x1b\[[0-9;?]*[A-Za-z]|\x1b[=>]|\r', '')) }
function Wait-Texto([string]$Regex, [int]$Segundos) {
    $fim = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $fim) {
        Read-Console 300
        $limpo = Get-Limpo $script:Acumulado
        if ($limpo -match $Regex) { return $limpo }
    }
    return $null
}
function Send-Console([string]$Texto, [switch]$Segredo) {
    $script:Silencio = $false
    Add-Log ("`n>>> " + $(if ($Segredo) { '<linha com segredo; eco não registrado>' } else { $Texto }) + "`n")
    $script:Silencio = [bool]$Segredo
    $bytes = [Text.Encoding]::ASCII.GetBytes($Texto + "`r")
    $pipe.Write($bytes, 0, $bytes.Length); $pipe.Flush()
}

$Prompt = '\[[^\]\r\n]+@[^\]\r\n]+\][^\r\n>]*>\s*$'
$erros = 'bad command name|syntax error|expected end of command|failure:|input does not match|no such item|invalid value|ambiguous value|not allowed|denied'

try {
    # --- Login ---
    $fimLogin = (Get-Date).AddSeconds($EsperaLoginSeg)
    $logado = $false
    while (-not $logado -and (Get-Date) -lt $fimLogin) {
        $script:Acumulado = ''
        Send-Console ''
        $t = Wait-Texto "(?i)login:\s*$|$Prompt" 10
        if (-not $t) { continue }
        if ($t -match $Prompt) { $logado = $true; break }
        $script:Acumulado = ''
        Send-Console "$Usuario+ct"          # +c sem cores, +t sem detecção de terminal
        if (-not (Wait-Texto '(?i)password:\s*$' 15)) { continue }
        $script:Acumulado = ''
        Send-Console ''                      # senha vazia de fábrica
        # Perguntas do primeiro login, em qualquer ordem, até o prompt.
        for ($i = 0; $i -lt 8 -and -not $logado; $i++) {
            $t = Wait-Texto "(?i)software license\?.*:\s*$|new password>\s*$|repeat new password>\s*$|press .?enter.? to continue|login incorrect|login:\s*$|$Prompt" 30
            if (-not $t) { break }
            if ($t -match $Prompt) { $logado = $true }
            elseif ($t -match '(?i)software license\?') { $script:Acumulado = ''; Send-Console 'n' }
            elseif ($t -match '(?i)repeat new password>\s*$') { $script:Acumulado = ''; Send-Console $descartavel -Segredo }
            elseif ($t -match '(?i)new password>\s*$') { $script:Acumulado = ''; Send-Console $descartavel -Segredo }
            elseif ($t -match '(?i)press .?enter.? to continue') { $script:Acumulado = ''; Send-Console '' }
            else { throw 'Login recusado pela console (confira o usuário e se a CHR é a de fábrica).' }
        }
    }
    if (-not $logado) { throw "Sem prompt do RouterOS em $EsperaLoginSeg s." }
    Write-Host "[chr-console] $Vm`: prompt do RouterOS ok"

    # --- Comandos ---
    $saida = New-Object Text.StringBuilder
    foreach ($c in $comandos) {
        $script:Acumulado = ''
        $temSegredo = $false; foreach ($s in $listaSegredos) { if ($s -and $c.Contains($s)) { $temSegredo = $true } }
        Send-Console $c -Segredo:$temSegredo
        $t = Wait-Texto $Prompt 60
        if (-not $t) { throw "Sem prompt depois de: $(Hide-Segredo $c)" }
        $script:Silencio = $false
        if ($temSegredo) {
            # Só o veredito: a resposta pode trazer o eco quebrado da linha, com pedaços do segredo.
            $ok = $t -notmatch $erros
            [void]$saida.AppendLine('>>> <linha com segredo>').AppendLine($(if ($ok) { '(aceita)' } else { '(RECUSADA)' }))
            Add-Log "`n<resposta $(if ($ok) { 'sem erro' } else { 'com ERRO' })>`n"
            if (-not $ok) { throw 'O RouterOS recusou uma linha com segredo (o texto não é mostrado).' }
            continue
        }
        $corpo = Hide-Segredo $t
        [void]$saida.AppendLine(">>> $(Hide-Segredo $c)").AppendLine($corpo)
        if ($corpo -match $erros) { throw "O RouterOS recusou: $(Hide-Segredo $c)`n$corpo" }
    }
    $script:Acumulado = ''
    Send-Console '/quit'
    Read-Console 1500
    Write-Host "[chr-console] $Vm`: $($comandos.Count) linhas aplicadas"
    Hide-Segredo $saida.ToString()
} finally {
    Save-Log
    try { $pipe.Dispose() } catch { }
    Remove-Variable descartavel -ErrorAction SilentlyContinue
    $listaSegredos.Clear()
}
