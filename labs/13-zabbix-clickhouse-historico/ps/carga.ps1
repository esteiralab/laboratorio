<#
Cadastros e histórico de carga do lab 13, sempre no grupo "Carga lab 13" e com o prefixo l13-.
  .\carga.ps1 -Criar                 cadastra (3 hosts l13-serie-01..03 com 200 itens trapper cada, e o l13-vivo com 6 itens
                                     de 10 s, DESLIGADOS) e GERA o histórico e as tendências de 30 dias no PostgreSQL
  .\carga.ps1 -Cadastro              só o cadastro (sem gerar histórico)
  .\carga.ps1 -Contar                hosts, itens e linhas l13 em history, history_uint, trends e trends_uint
  .\carga.ps1 -Vivo ligar|desligar   liga ou desliga a coleta dos 6 itens do l13-vivo (item.update status)
  .\carga.ps1 -Criar -ReusarPeriodo  refaz a carga com o período do carga-periodo.txt (mesmo itemid e mesmo período = mesmos valores)
  .\carga.ps1 -Apagar                apaga os hosts l13- e o grupo pela API (o histórico dos itens apagados sai pelo
                                     housekeeper do Zabbix; para voltar ao estado de antes, restaure o snapshot antes-13)
Os 600 itens são trapper (sem coleta): o histórico nasce por SQL (vm\gerar-historico.sql), um valor por minuto,
30 dias terminando numa hora cheia (o período fica em carga-periodo.txt). É dado gerado, não coletado.
#>
param([switch]$Criar, [switch]$Cadastro, [switch]$Contar, [ValidateSet('', 'ligar', 'desligar')][string]$Vivo = '', [switch]$Apagar,
      [int]$Dias = 30, [switch]$ReusarPeriodo)
. "$PSScriptRoot\lab13-comum.ps1"

function Get-Grupo { return (Get-ZbxId 'hostgroup.get' @{ name = $script:Grupo } 'groupid') }

if ($Criar -or $Cadastro) {
  $g = Get-Grupo
  if (-not $g) { $g = (Invoke-ZbxApi 'hostgroup.create' @{ name = $script:Grupo }).groupids[0] }
  $criados = 0
  foreach ($n in 1..3) {
    $nome = 'l13-serie-{0:d2}' -f $n
    $h = Get-ZbxId 'host.get' @{ host = $nome } 'hostid'
    if (-not $h) { $h = (Invoke-ZbxApi 'host.create' @{ host = $nome; groups = @(@{ groupid = $g }) }).hostids[0] }
    $existentes = @(Invoke-ZbxApi 'item.get' @{ output = @('key_'); hostids = @($h) } | ForEach-Object { $_.key_ })
    $defs = @()
    foreach ($i in 1..80) { $defs += @{ k = ('l13.contador[{0:d3}]' -f $i); nome = ('Contador {0:d3}' -f $i); vt = 3 } }
    foreach ($i in 1..80) { $defs += @{ k = ('l13.medidor[{0:d3}]' -f $i);  nome = ('Medidor {0:d3}' -f $i);  vt = 0 } }
    foreach ($i in 1..40) { $defs += @{ k = ('l13.estado[{0:d3}]' -f $i);   nome = ('Estado {0:d3}' -f $i);   vt = 3 } }
    $novos = @($defs | Where-Object { $_.k -notin $existentes } | ForEach-Object {
        @{ hostid = $h; name = $_.nome; key_ = $_.k; type = 2; value_type = $_.vt; history = '90d'; trends = '365d' } })
    if ($novos.Count) { Invoke-ZbxApi 'item.create' $novos | Out-Null; $criados += $novos.Count }
  }
  # l13-vivo: host com a interface do agent2 do zabbix-app (127.0.0.1:10050) e 6 itens de 10 s, desligados
  $hv = Get-ZbxId 'host.get' @{ host = 'l13-vivo' } 'hostid'
  if (-not $hv) {
    $hv = (Invoke-ZbxApi 'host.create' @{ host = 'l13-vivo'; groups = @(@{ groupid = $g });
        interfaces = @(@{ type = 1; main = 1; useip = 1; ip = '127.0.0.1'; dns = ''; port = '10050' }) }).hostids[0]
  }
  $ifid = (@(Invoke-ZbxApi 'hostinterface.get' @{ output = @('interfaceid'); hostids = @($hv) }))[0].interfaceid
  $vivosExist = @(Invoke-ZbxApi 'item.get' @{ output = @('key_'); hostids = @($hv) } | ForEach-Object { $_.key_ })
  $vivos = @(
    @{ k = 'agent.ping'; vt = 3 }, @{ k = 'vm.memory.size[available]'; vt = 3 }, @{ k = 'vm.memory.size[free]'; vt = 3 },
    @{ k = 'system.cpu.load[all,avg1]'; vt = 0 }, @{ k = 'system.cpu.load[all,avg5]'; vt = 0 }, @{ k = 'system.cpu.load[all,avg15]'; vt = 0 })
  $novosV = @($vivos | Where-Object { $_.k -notin $vivosExist } | ForEach-Object {
      @{ hostid = $hv; interfaceid = $ifid; name = "Vivo $($_.k)"; key_ = $_.k; type = 0; value_type = $_.vt; delay = '10s'; history = '90d'; trends = '365d'; status = 1 } })
  if ($novosV.Count) { Invoke-ZbxApi 'item.create' $novosV | Out-Null }
  Add-Tempo 'carga-cadastro' "grupo, 3 hosts l13-serie ($criados itens trapper criados) e l13-vivo ($($novosV.Count) itens, desligados)"
}

if ($Criar) {
  $fim = [int64]([Math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() / 3600) * 3600)
  $ini = $fim - [int64]$Dias * 86400
  if ($ReusarPeriodo) {   # refazer a carga idêntica à de antes (mesmo período; os valores dependem de ini, fim e do itemid)
    $antigo = Get-Content (Join-Path $script:Saidas 'carga-periodo.txt') -Raw
    $fim = [int64]([regex]::Match($antigo, 'fim=(\d+)').Groups[1].Value); $ini = [int64]([regex]::Match($antigo, 'ini=(\d+)').Groups[1].Value)
  }
  "ini=$ini fim=$fim t0=$ini dias=$Dias" | Set-Content -Path (Join-Path $script:Saidas 'carga-periodo.txt') -Encoding ASCII
  Send-Arquivos 'zabbix-db' @((Join-Path $script:Lab13 'vm\gerar-historico.sql'), (Join-Path $script:Lab13 'vm\gerar-tendencias.sql'))
  $dia1 = $ini + 86400
  $sh = @"
set -euo pipefail
LAB13_ETAPA=carga
exigir_marcador_lab
P='sudo -u postgres psql -X -q -t -A zabbix'
rodar() { sudo -u postgres psql -X -q -v ON_ERROR_STOP=1 "`$@" zabbix > /tmp/l13/psql.log 2>&1 || { cat /tmp/l13/psql.log; falhar "psql falhou"; }; grep -E 'Time:' /tmp/l13/psql.log | tail -3 || true; }
tam() { `$P -c "select pg_total_relation_size('history_uint') + pg_total_relation_size('history')"; }
echo "== calibração: 1 dia ($ini a $dia1)"
b0=`$(tam); t0=`$SECONDS
rodar -v ini=$ini -v fim=$dia1 -v t0=$ini -f /tmp/l13/gerar-historico.sql
b1=`$(tam); l=`$(`$P -c "select count(*) from history_uint h join items i on i.itemid=h.itemid join hosts o on o.hostid=i.hostid where o.host like 'l13-serie-%'")
l2=`$(`$P -c "select count(*) from history h join items i on i.itemid=h.itemid join hosts o on o.hostid=i.hostid where o.host like 'l13-serie-%'")
echo "calibração: `$((SECONDS - t0)) s; `$((l + l2)) linhas; `$((b1 - b0)) bytes (inclui índices); `$(( (b1 - b0) / (l + l2) )) bytes por linha"
echo "== restante: $dia1 a $fim"
t0=`$SECONDS
rodar -v ini=$dia1 -v fim=$fim -v t0=$ini -f /tmp/l13/gerar-historico.sql
echo "histórico: `$((SECONDS - t0)) s"
echo "== tendências"; t0=`$SECONDS
rodar -v ini=$ini -v fim=$fim -f /tmp/l13/gerar-tendencias.sql
echo "tendências: `$((SECONDS - t0)) s"
rodar -c "ANALYZE history_uint; ANALYZE history; ANALYZE trends_uint; ANALYZE trends;"
"@
  $t = [Diagnostics.Stopwatch]::StartNew()
  Invoke-Remoto -Vm 'zabbix-db' -Arquivo 'x' -Texto $sh | Tee-Object -FilePath (Join-Path $script:Saidas 'carga-geracao.txt')
  Add-Tempo 'carga-historico' ('{0} dias gerados em {1:n0} s' -f $Dias, $t.Elapsed.TotalSeconds)
}

if ($Contar) {
  $g = Get-Grupo
  if (-not $g) { 'grupo não existe' } else {
    $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid'); groupids = @($g) })
    "grupo '$($script:Grupo)': $($hs.Count) hosts, $(Invoke-ZbxApi 'item.get' @{ countOutput = $true; groupids = @($g) }) itens"
  }
  $sh = @'
P='sudo -u postgres psql -X -q -t -A -F ; zabbix'
for t in history history_uint trends trends_uint; do
  echo "$t;l13;$($P -c "select count(*) from $t x join items i on i.itemid=x.itemid join hosts o on o.hostid=i.hostid where o.host like 'l13-%'")"
  echo "$t;total;$($P -c "select count(*) from $t")"
done
'@
  Invoke-Remoto -Vm 'zabbix-db' -Arquivo 'x' -Texto $sh
}

if ($Vivo) {
  $hv = Get-ZbxId 'host.get' @{ host = 'l13-vivo' } 'hostid'
  if (-not $hv) { throw 'l13-vivo não existe (rode -Criar)' }
  $itens = @(Invoke-ZbxApi 'item.get' @{ output = @('itemid'); hostids = @($hv) })
  $st = if ($Vivo -eq 'ligar') { 0 } else { 1 }
  Invoke-ZbxApi 'item.update' @($itens | ForEach-Object { @{ itemid = $_.itemid; status = $st } }) | Out-Null
  Add-Tempo 'carga-vivo' "$($itens.Count) itens do l13-vivo: $Vivo"
}

if ($Apagar) {
  $g = Get-Grupo
  $hs = @(Invoke-ZbxApi 'host.get' @{ output = @('hostid', 'host') } | Where-Object { $_.host -like 'l13-*' })
  if ($hs.Count) { Invoke-ZbxApi 'host.delete' @($hs.hostid) | Out-Null }
  if ($g) { Invoke-ZbxApi 'hostgroup.delete' @($g) | Out-Null }
  Add-Tempo 'carga-apagar' "$($hs.Count) hosts l13- e o grupo apagados"
}
