<#
.SYNOPSIS
  Artigo 2: foto do banco do Zabbix antes e depois do desastre, e cálculo de RTO e RPO.

.DESCRIPTION
  -Fase antes   grava foto-antes.json (contagens, hashes, último valor do contador).
  -Fase depois  grava foto-depois.json, compara com a de antes e escreve
                comparacao.md com as diferenças, o RTO por fase e o RPO.

  O RPO sai do contador do host-01: último número ACEITO pelo Zabbix antes do
  marco "desastre" menos o último número que voltou no banco, vezes 10 s.
  A consulta roda na zabbix-db, como postgres, sem senha de frontend.

.EXAMPLE
  .\dr-validar.ps1 -Fase antes
  .\dr-validar.ps1 -Fase depois -Cenario A
#>
param(
    [Parameter(Mandatory)][ValidateSet('antes', 'depois')][string]$Fase,
    [ValidateSet('A', 'B')][string]$Cenario = 'A',
    [string]$Saida = ''   # padrão: <raiz do repositório>\saidas\artigo-02
)
. (Join-Path $PSScriptRoot 'comum.ps1')
Initialize-Saida (Get-LabSaida 'artigo-02' $Saida)

$json = Get-SaidaDaVm 'zabbix-db' 'sudo -u postgres psql -X -P pager=off -qAt -d zabbix -f /opt/esteiralab-dr/foto.sql'
$foto = ($json.Trim() -split "`n" | Select-Object -Last 1) | ConvertFrom-Json
$arq = Join-Path $script:Saida "foto-$Fase-$Cenario.json"
[IO.File]::WriteAllText($arq, ($foto | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
Write-Marco "foto-$Fase" "cenario $Cenario"
Write-Host "Foto gravada em $arq"

if ($Fase -eq 'antes') { return }

# --- Comparação ------------------------------------------------------------------
$antesArq = Join-Path $script:Saida "foto-antes-$Cenario.json"
if (-not (Test-Path $antesArq)) { throw "Falta $antesArq (rode -Fase antes primeiro)." }
$antes = [IO.File]::ReadAllText($antesArq) | ConvertFrom-Json

$md = New-Object Collections.Generic.List[string]
$md.Add("# DR, cenário ${Cenario}: antes x depois")
$md.Add('')
$md.Add('| Campo | Antes | Depois | Resultado |')
$md.Add('|---|---|---|---|')
$iguais = @('hosts', 'hosts_md5', 'templates', 'itens', 'triggers', 'usuarios', 'usuarios_md5', 'tipos_midia')
foreach ($c in $iguais) {
    $a = $antes.$c; $d = $foto.$c
    $r = if ("$a" -eq "$d") { 'igual' } else { '**DIFERENTE**' }
    $md.Add("| $c | $a | $d | $r |")
}
foreach ($c in @('banco_bytes', 'linhas_history', 'linhas_history_uint', 'ultimo_clock_history_uint', 'contador_ultimo')) {
    $md.Add("| $c | $($antes.$c) | $($foto.$c) | (informativo) |")
}

# RTO
$fim = if ($Cenario -eq 'A') { 'servidor-no-ar' } else { 'frontend-ok' }
$md.Add('')
$md.Add('## RTO por fase (segundos)')
$md.Add('')
$md.Add('| De | Até | Segundos |')
$md.Add('|---|---|---|')
$fases = Import-Csv $script:Tempos | Where-Object { $_.marco -ne 'foto-antes' }
$ini = @($fases | Where-Object { $_.marco -eq 'desastre' }) | Select-Object -Last 1
if ($ini) {
    $seguintes = @($fases | Where-Object { [datetime]::Parse($_.quando) -ge [datetime]::Parse($ini.quando) })
    for ($i = 1; $i -lt $seguintes.Count; $i++) {
        $s = [math]::Round(([datetime]::Parse($seguintes[$i].quando) - [datetime]::Parse($seguintes[$i - 1].quando)).TotalSeconds)
        $md.Add("| $($seguintes[$i - 1].marco) | $($seguintes[$i].marco) | $s |")
    }
    $rto = Get-Duracao 'desastre' $fim
    $md.Add('')
    $md.Add("**RTO (desastre até $fim): $rto s**")
}

# RPO pelo contador do host-01
$csv = Get-SaidaDaVm 'host-01' 'cat /var/lib/esteiralab/contador.csv'
$envios = $csv -split "`n" | Select-Object -Skip 1 | Where-Object { $_ -match '^\d+,\d+,\d$' } | ForEach-Object {
    $p = $_.Split(','); [pscustomobject]@{ numero = [long]$p[0]; epoch = [long]$p[1]; aceito = ($p[2] -eq '1') }
}
if ($ini) {
    $tDesastre = [DateTimeOffset]::Parse($ini.quando).ToUnixTimeSeconds()
    $ultimoAceito = @($envios | Where-Object { $_.aceito -and $_.epoch -le $tDesastre }) | Select-Object -Last 1
    # O "restaurado" é o maior valor no banco com hora ATÉ o desastre: depois da volta,
    # valores novos continuam chegando e não contam (o primeiro cálculo errava aqui).
    $r = (Get-SaidaDaVm 'zabbix-db' "sudo -u postgres psql -X -P pager=off -qAt -d zabbix -v t=$tDesastre -f /opt/esteiralab-dr/rpo.sql").Trim().Split(',')
    $restaurado = [long]$r[0]; $clockRestaurado = [long]$r[1]
    $md.Add('')
    $md.Add('## RPO')
    $md.Add('')
    if ($ultimoAceito) {
        $perdidos = $ultimoAceito.numero - $restaurado
        $md.Add("- Último número aceito antes do desastre: $($ultimoAceito.numero)")
        $md.Add("- Maior número no banco com hora até o desastre: $restaurado")
        $md.Add("- **Valores perdidos: $perdidos (cerca de $($perdidos * 10) s de dados)**")
        $md.Add("- Pelo relógio: do último valor restaurado ao desastre: **$($tDesastre - $clockRestaurado) s**")
    }
    # Envios entre o desastre e a volta: aceitos (ficaram só no cache do server) e recusados.
    $volta = @(Import-Csv $script:Tempos | Where-Object { $_.marco -eq $fim }) | Select-Object -Last 1
    if ($volta) {
        $tVolta = [DateTimeOffset]::Parse($volta.quando).ToUnixTimeSeconds()
        $naQueda = @($envios | Where-Object { $_.epoch -gt $tDesastre -and $_.epoch -lt $tVolta })
        $aceitos = @($naQueda | Where-Object { $_.aceito }).Count
        $md.Add("- Envios durante a queda: $($naQueda.Count); aceitos pelo server (só no cache, sem banco): $aceitos; recusados: $($naQueda.Count - $aceitos)")
    }
}

$saidaMd = Join-Path $script:Saida "comparacao-$Cenario.md"
[IO.File]::WriteAllLines($saidaMd, [string[]]$md, (New-Object Text.UTF8Encoding($false)))
Write-Host ($md -join "`n")
Write-Host "Comparação gravada em $saidaMd" -ForegroundColor Green
