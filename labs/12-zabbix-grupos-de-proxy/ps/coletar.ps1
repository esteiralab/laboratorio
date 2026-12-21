<#
Coleta contínua do lab 12: a cada 2 s, o estado do grupo e dos proxies, a que proxy cada host está
atribuído e os valores novos dos itens dos hosts l12- (para medir detecção, troca, perda e atraso).
  .\coletar.ps1                       roda até existir o arquivo coletar.parar nas saídas (ou 10 h)
  .\coletar.ps1 -Minutos 15           roda 15 min
Arquivos (pasta csv\ das saídas; acrescenta se já existirem):
  coletar.csv      uma linha por ciclo: estado do grupo, de cada proxy e quantos hosts do grupo cada um tem
  atribuicoes.csv  uma linha por troca de proxy de um host (e o estado inicial de todos)
  chegadas.csv     uma linha por valor novo: itemid, clock e ns do valor, e a hora em que a coleta o viu
  itens.csv        itemid, host, chave e tipo (pas, at, fixo)
Atraso de um valor = "visto" (fim da chamada history.get que o trouxe, relógio do Windows) menos o clock
dele. No agente ativo o clock é o carimbo do agente; no passivo, o do proxy. Resolução: o intervalo.
O history.get lê uma janela móvel (-JanelaS, padrão 15 min) para pegar valor que chega atrasado com
clock antigo (buffer do agente ativo); valor com clock mais velho que a janela só aparece no medir.ps1.
#>
param([int]$Minutos = 600, [double]$Intervalo = 2, [int]$JanelaS = 900)
. "$PSScriptRoot\lab12-comum.ps1"

$dir = Join-Path $script:Saidas 'csv'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$parar = Join-Path $script:Saidas 'coletar.parar'
if (Test-Path $parar) { Remove-Item $parar }

function New-Csv([string]$Nome, [string]$Cabecalho) {
  $caminho = Join-Path $dir $Nome
  $novo = -not (Test-Path $caminho)
  $w = New-Object IO.StreamWriter($caminho, $true, $script:Utf8)
  $w.AutoFlush = $true
  if ($novo) { $w.WriteLine($Cabecalho) }
  return $w
}

# Itens dos hosts l12- (menos o observador).
$hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host'); search = @{ host = 'l12-' }; startSearch = $true })
$nomeHost = @{}; foreach ($h in $hs) { $nomeHost[[string]$h.hostid] = $h.host }
$itens = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid', 'hostid', 'key_'); hostids = @($hs.hostid); filter = @{ key_ = @('agent.ping', 'system.localtime') } })
$itemids = @($itens.itemid)
$wi = New-Object IO.StreamWriter((Join-Path $dir 'itens.csv'), $false, $script:Utf8)
$wi.WriteLine('itemid;host;chave;tipo')
foreach ($it in $itens) {
  $h = $nomeHost[[string]$it.hostid]
  $tipo = if ($h -like 'l12-pas-*') { 'pas' } elseif ($h -like 'l12-at-*') { 'at' } else { 'fixo' }
  $wi.WriteLine(('{0};{1};{2};{3}' -f $it.itemid, $h, $it.key_, $tipo))
}
$wi.Close()

$wc = New-Csv 'coletar.csv' 'hora;epoch;grupo;p1;p1_ultimo;p2;p2_ultimo;g_p1;g_p2;g_sem;pas_p1;pas_p2;ativados;novos;ciclo_ms;erro'
$wa = New-Csv 'atribuicoes.csv' 'hora;epoch;host;de;para'
$wv = New-Csv 'chegadas.csv' 'itemid;clock;ns;visto'
$vistos = New-Object 'System.Collections.Generic.HashSet[string]'
$atrib = @{}
$primeiro = $true
$fimColeta = (Get-Date).AddMinutes($Minutos)
$nomeProxy = @{}
Add-Tempo 'coletar-inicio' "$($itemids.Count) itens, intervalo $Intervalo s, janela $JanelaS s" | Out-Null

while ((Get-Date) -lt $fimColeta -and -not (Test-Path $parar)) {
  $t0 = Get-EpochAgora
  $hora = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fff')
  try {
    $g = (@(Invoke-ZbxApi 'proxygroup.get' @{ output = @('state'); filter = @{ name = @($script:GrupoProxy) } } -TimeoutSec 10))[0]
    $ps = @(Invoke-ZbxApi 'proxy.get' @{ output = @('proxyid', 'name', 'state', 'lastaccess'); filter = @{ name = @($script:Proxies.Keys) } } -TimeoutSec 10)
    foreach ($p in $ps) { $nomeProxy[[string]$p.proxyid] = $p.name }
    $p1 = (@($ps | Where-Object { $_.name -eq 'gp-proxy-01' }))[0]
    $p2 = (@($ps | Where-Object { $_.name -eq 'gp-proxy-02' }))[0]
    $hg = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host', 'status', 'monitored_by', 'assigned_proxyid'); search = @{ host = 'l12-' }; startSearch = $true } -TimeoutSec 10)
    $doGrupo = @($hg | Where-Object { [int]$_.monitored_by -eq 2 -and [int]$_.status -eq 0 })
    $gp1 = @($doGrupo | Where-Object { [string]$_.assigned_proxyid -eq [string]$p1.proxyid })
    $gp2 = @($doGrupo | Where-Object { [string]$_.assigned_proxyid -eq [string]$p2.proxyid })
    foreach ($h in @($hg | Where-Object { [int]$_.monitored_by -eq 2 })) {
      $para = if ($nomeProxy.ContainsKey([string]$h.assigned_proxyid)) { $nomeProxy[[string]$h.assigned_proxyid] } else { "id$($h.assigned_proxyid)" }
      if (-not $atrib.ContainsKey($h.host) -or $atrib[$h.host] -ne $para) {
        $de = if ($atrib.ContainsKey($h.host)) { $atrib[$h.host] } else { 'inicio' }
        $wa.WriteLine(('{0};{1:f3};{2};{3};{4}' -f $hora, $t0, $h.host, $de, $para))
        $atrib[$h.host] = $para
      }
    }
    $novos = 0
    $hist = @(Invoke-ZbxApi 'history.get' @{ output = @('itemid', 'clock', 'ns'); history = 3; itemids = $itemids; time_from = [long]($t0 - $JanelaS) } -TimeoutSec 15)
    $visto = Get-EpochAgora
    foreach ($v in $hist) {
      $k = "$($v.itemid)/$($v.clock)/$($v.ns)"
      if ($vistos.Add($k) -and -not $primeiro) {
        $wv.WriteLine(('{0};{1};{2};{3:f3}' -f $v.itemid, $v.clock, $v.ns, $visto)); $novos++
      }
    }
    # Esquece o que já saiu da janela (a memória não cresce durante horas de coleta).
    if ($vistos.Count -gt 60000) {
      $limite = [long]($t0 - $JanelaS - 120)
      $vistos.RemoveWhere([Predicate[string]] { param($x) [long]($x.Split('/')[1]) -lt $limite }) | Out-Null
    }
    $primeiro = $false
    $wc.WriteLine(('{0};{1:f3};{2};{3};{4};{5};{6};{7};{8};{9};{10};{11};{12};{13};{14};' -f $hora, $t0, $g.state, $p1.state, $p1.lastaccess, $p2.state, $p2.lastaccess,
        $gp1.Count, $gp2.Count, ($doGrupo.Count - $gp1.Count - $gp2.Count),
        @($gp1 | Where-Object { $_.host -like 'l12-pas-*' }).Count, @($gp2 | Where-Object { $_.host -like 'l12-pas-*' }).Count,
        $doGrupo.Count, $novos, [int](((Get-EpochAgora) - $t0) * 1000)))
  } catch {
    $msg = ($_.Exception.Message -replace '[;\r\n]', ' ')
    $wc.WriteLine(('{0};{1:f3};;;;;;;;;;;;;{2};{3}' -f $hora, $t0, [int](((Get-EpochAgora) - $t0) * 1000), $msg))
  }
  $espera = $Intervalo - ((Get-EpochAgora) - $t0)
  if ($espera -gt 0) { Start-Sleep -Milliseconds ([int]($espera * 1000)) }
}
$wc.Close(); $wa.Close(); $wv.Close()
Add-Tempo 'coletar-fim' '' | Out-Null
