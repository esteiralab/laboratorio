<#
API do Zabbix para o lab 15 (Windows PowerShell 5.1).
  .\zbx-api.ps1 psk          gera a PSK do proxy (32 bytes em hexadecimal, como o `openssl rand -hex 32` da doc)
  .\zbx-api.ps1 inicial      entra com o Admin/zabbix padrão e cria o token de API com validade de 72 h (a senha do Admin não muda);
                             o token fica SÓ na variável de usuário ESTEIRALAB_LAB15_TOKEN, nunca em arquivo
  .\zbx-api.ps1 apagar       apaga o token no Zabbix (token.delete) e a variável de usuário
  .\zbx-api.ps1 configurar   proxy, hosts, template mexido, usuários, papéis, mídia, ação e as armadilhas do 6.0
  .\zbx-api.ps1 descobrir    "Executar agora" nas regras de descoberta dos hosts de carga
  .\zbx-api.ps1 retrato -Template 'Linux by Zabbix agent' -Arquivo antes.json   itens, macros e triggers
  .\zbx-api.ps1 importar -Arquivo <yaml> [-Regras tela|pacote]
      tela: o padrão da tela Importar (criar novos, atualizar existentes, sem apagar ausentes)
      pacote: as regras do import_templates.sh do pacote oficial (apagar ausentes em itens, triggers,
              gráficos, descobertas e vínculos)
  . .\zbx-api.ps1 funcoes    só carrega Invoke-Zbx e Get-Cred, para chamadas avulsas
Senhas: o Admin do Zabbix fica com a senha padrão da documentação (zabbix). Os papéis do banco e os
usuários que o laboratório cria usam a senha de laboratório (LAB_SENHA, do lab.env; veja o README).
O que o laboratório GERA (a PSK do proxy) fica no arquivo saidas\lab15\gerados.env,
que o .gitignore barra (ou no arquivo indicado por -Gerados ou pela variável LAB15_GERADOS), linhas
CHAVE=valor. Nada é mostrado na tela.
#>
param(
  [Parameter(Mandatory)][ValidateSet('psk', 'inicial', 'apagar', 'configurar', 'descobrir', 'retrato', 'importar', 'funcoes')][string]$Acao,
  [string]$Template = 'Linux by Zabbix agent',
  [string]$Arquivo,
  [ValidateSet('tela', 'pacote')][string]$Regras = 'tela',
  [switch]$SemPaineis,   # importar sem os painéis dos templates: com eles o 8.0 do lab 15 recusa (dashboardid already exists)
  [string]$Url = 'http://192.168.56.31/api_jsonrpc.php',
  [string]$Gerados = $env:LAB15_GERADOS
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\scripts\lib\lab-env.ps1')   # Get-LabValor, Get-LabSaida
if (-not $Gerados) { $Gerados = Join-Path (Get-LabSaida 'lab15') 'gerados.env' }
if (-not (Test-Path (Split-Path $Gerados))) { New-Item -ItemType Directory -Path (Split-Path $Gerados) | Out-Null }
if (-not (Test-Path $Gerados)) { [IO.File]::WriteAllText($Gerados, '') }
$script:ZbxUrl = $Url
$script:ZbxCred = $Gerados

# Valores gerados pelo laboratório (PROXY_PSK), no arquivo CHAVE=valor de saidas\lab15.
function Get-Cred([string]$Chave) {
  $l = @(Get-Content $script:ZbxCred | Where-Object { $_ -like "$Chave=*" })
  if ($l.Count -eq 0) { return $null }
  return $l[0].Substring($Chave.Length + 1)
}
function Set-Cred([string]$Chave, [string]$Valor) {
  $linhas = @(Get-Content $script:ZbxCred | Where-Object { $_ -notlike "$Chave=*" }) + "$Chave=$Valor"
  Set-Content -Path $script:ZbxCred -Value $linhas -Encoding ASCII
}
# Token do Admin: só na variável de usuário do Windows (registro), com nome do lab; um processo já aberto pode não a herdar,
# por isso a leitura é do escopo 'User'. Nunca impresso.
$script:TokenVar = 'ESTEIRALAB_LAB15_TOKEN'
function Get-Token { [Environment]::GetEnvironmentVariable($script:TokenVar, 'User') }
function Set-Token($Valor) { [Environment]::SetEnvironmentVariable($script:TokenVar, $Valor, 'User') }
# 32 bytes aleatórios em hexadecimal (64 caracteres): o mesmo que `openssl rand -hex 32`, que é o que a
# documentação do Zabbix manda usar para a PSK.
function New-PskHex {
  $b = New-Object byte[] 32
  $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
  $rng.GetBytes($b); $rng.Dispose()
  return (($b | ForEach-Object { $_.ToString('x2') }) -join '')
}

# Versão da API (sem autorização). No 6.0 a autorização vai no corpo (`auth`); do 7.0 em diante, no cabeçalho Bearer.
function Get-ZbxVersao {
  if (-not $script:ZbxVer) {
    $c = @{ jsonrpc = '2.0'; method = 'apiinfo.version'; params = @{}; id = 1 } | ConvertTo-Json -Compress
    $script:ZbxVer = (Invoke-RestMethod -Uri $script:ZbxUrl -Method Post -ContentType 'application/json-rpc' -Body ([Text.Encoding]::UTF8.GetBytes($c)) -TimeoutSec 60).result
  }
  return $script:ZbxVer
}
# Chamada JSON-RPC. -Auth '-' vai sem autorização; sem -Auth, usa o token. Erro vira exceção com a mensagem da API.
function Invoke-Zbx([string]$Metodo, $Params, [string]$Auth) {
  if ($Auth -eq '-') { $Auth = $null } elseif (-not $Auth) { $Auth = Get-Token }
  $c = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 }
  $h = @{}
  if ($Auth) { if ((Get-ZbxVersao) -match '^[56]\.') { $c['auth'] = $Auth } else { $h['Authorization'] = "Bearer $Auth" } }
  $corpo = $c | ConvertTo-Json -Depth 20 -Compress
  $r = Invoke-RestMethod -Uri $script:ZbxUrl -Method Post -Headers $h -ContentType 'application/json-rpc' `
    -Body ([Text.Encoding]::UTF8.GetBytes($corpo)) -TimeoutSec 120
  if ($r.error) { throw "$Metodo -> $($r.error.code) $($r.error.message) $($r.error.data)" }
  return $r.result
}

if ($Acao -eq 'funcoes') { return }

if ($Acao -eq 'psk') {
  if (Get-Cred 'PROXY_PSK') { 'PSK já existe em ' + $script:ZbxCred + '; nada a fazer'; return }
  $psk = New-PskHex
  Set-Cred 'PROXY_PSK' $psk
  # O proxy-60.sh lê a PSK pela entrada padrão: Get-Content saidas\lab15\proxy.psk | vagrant ssh ...
  [IO.File]::WriteAllText((Join-Path (Split-Path $script:ZbxCred) 'proxy.psk'), $psk + "`n")
  "PSK gerada ($($psk.Length) caracteres) em $script:ZbxCred e saidas\lab15\proxy.psk"
  return
}

if ($Acao -eq 'inicial') {
  if (Get-Token) { 'token já existe (variável ESTEIRALAB_LAB15_TOKEN); nada a fazer'; return }
  # Admin com a senha padrão da documentação do Zabbix (nível 1 da regra de senhas): no lab local ela fica.
  $sess = Invoke-Zbx 'user.login' @{ username = 'Admin'; password = 'zabbix' } -Auth '-'
  $expira = [DateTimeOffset]::UtcNow.AddHours(72).ToUnixTimeSeconds()
  $tid = (Invoke-Zbx 'token.create' @{ name = 'lab15-sessao'; userid = '1'; expires_at = "$expira" } -Auth $sess).tokenids[0]
  $tok = (Invoke-Zbx 'token.generate' @($tid) -Auth $sess)[0].token
  Set-Token $tok
  Invoke-Zbx 'user.update' @{ userid = '1'; lang = 'pt_BR' } -Auth $tok | Out-Null
  Invoke-Zbx 'user.logout' @() -Auth $sess | Out-Null
  "token criado ($($tok.Length) caracteres, validade 72 h), idioma do Admin em pt_BR; versão: $(Invoke-Zbx 'apiinfo.version' @() -Auth '-')"
  return
}

if ($Acao -eq 'apagar') {
  if (-not (Get-Token)) { 'sem token na variável; nada a apagar'; return }
  try {
    $ids = @(Invoke-Zbx 'token.get' @{ output = @('tokenid'); filter = @{ name = 'lab15-sessao' } })
    if ($ids.Count -gt 0) { Invoke-Zbx 'token.delete' @($ids.tokenid) | Out-Null; "token apagado no Zabbix ($($ids.Count))" } else { 'token não achado no Zabbix' }
  } catch { "token.get/token.delete falhou (token expirado ou Zabbix desligado): $_" }
  Set-Token $null
  'variável ESTEIRALAB_LAB15_TOKEN apagada'
  return
}

if ($Acao -eq 'descobrir') {
  $hosts = @(Invoke-Zbx 'host.get' @{ output = @('hostid'); search = @{ host = 'carga-' }; startSearch = $true })
  $lld = @(Invoke-Zbx 'discoveryrule.get' @{ output = @('itemid'); hostids = @($hosts.hostid) })
  Invoke-Zbx 'task.create' @($lld | ForEach-Object { @{ type = 6; request = @{ itemid = $_.itemid } } }) | Out-Null
  "executar agora: $($lld.Count) regras de descoberta em $($hosts.Count) hosts"
  return
}

if ($Acao -eq 'retrato') {
  $tid = @(Invoke-Zbx 'template.get' @{ output = @('templateid'); filter = @{ host = $Template } })[0].templateid
  $r = [ordered]@{
    itens    = @(Invoke-Zbx 'item.get' @{ output = @('key_', 'name', 'delay', 'type', 'value_type'); templateids = @($tid) } | Sort-Object key_)
    descobertas = @(Invoke-Zbx 'discoveryrule.get' @{ output = @('key_', 'name', 'delay', 'type'); templateids = @($tid) } | Sort-Object key_)
    prototipos = @(Invoke-Zbx 'itemprototype.get' @{ output = @('key_', 'name', 'delay', 'type'); templateids = @($tid) } | Sort-Object key_)
    macros   = @(Invoke-Zbx 'usermacro.get' @{ output = @('macro', 'value'); hostids = @($tid) } | Sort-Object macro)
    triggers = @(Invoke-Zbx 'trigger.get' @{ output = @('description', 'expression', 'priority'); templateids = @($tid); expandExpression = $true } | Sort-Object description)
  }
  $r | ConvertTo-Json -Depth 6 | Set-Content -Path $Arquivo -Encoding UTF8
  "retrato de '$Template': $($r.itens.Count) itens, $($r.descobertas.Count) descobertas, $($r.prototipos.Count) protótipos, $($r.macros.Count) macros, $($r.triggers.Count) triggers"
  return
}

if ($Acao -eq 'importar') {
  $apagar = ($Regras -eq 'pacote')
  $cua = @{ createMissing = $true; updateExisting = $true }
  $cuad = @{ createMissing = $true; updateExisting = $true; deleteMissing = $apagar }
  $rules = @{ templates = $cua; template_groups = $cua; host_groups = $cua; valueMaps = $cua; templateDashboards = $cua
    templateLinkage = @{ createMissing = $true; deleteMissing = $apagar }
    items = $cuad; triggers = $cuad; graphs = $cuad; discoveryRules = $cuad; httptests = $cuad }
  if ($SemPaineis) { $rules.Remove('templateDashboards') }
  $yaml = [IO.File]::ReadAllText($Arquivo)
  $t = [Diagnostics.Stopwatch]::StartNew()
  $res = Invoke-Zbx 'configuration.import' @{ format = 'yaml'; source = $yaml; rules = $rules }
  "importar $(Split-Path $Arquivo -Leaf) com as regras '$Regras' (apagar ausentes: $apagar): $res em $([math]::Round($t.Elapsed.TotalSeconds,1)) s"
  return
}

# ---- configurar (Zabbix 6.0) ----
function Get-Id($Metodo, $Filtro, $Campo) { @(Invoke-Zbx $Metodo @{ output = @($Campo); filter = $Filtro })[0].$Campo }

$gInfra = Get-Id 'hostgroup.get' @{ name = 'Lab15/Infra' } 'groupid'
if (-not $gInfra) { $gInfra = (Invoke-Zbx 'hostgroup.create' @{ name = 'Lab15/Infra' }).groupids[0] }
$gCarga = Get-Id 'hostgroup.get' @{ name = 'Lab15/Carga' } 'groupid'
if (-not $gCarga) { $gCarga = (Invoke-Zbx 'hostgroup.create' @{ name = 'Lab15/Carga' }).groupids[0] }
$tLinux = Get-Id 'template.get' @{ host = 'Linux by Zabbix agent' } 'templateid'
$tPg = Get-Id 'template.get' @{ host = 'PostgreSQL by Zabbix agent 2' } 'templateid'

# Senha de laboratório (LAB_SENHA, do lab.env): papel zbx_monitor do banco e usuários que o laboratório cria.
$senhaLab = Get-LabValor -Nome 'LAB_SENHA'
if (-not (Get-Cred 'PROXY_PSK')) { throw "Falta a PSK do proxy: rode antes .\zbx-api.ps1 psk" }

# Proxy ativo com PSK
$proxyId = Get-Id 'proxy.get' @{ host = 'upg-proxy' } 'proxyid'
if (-not $proxyId) {
  $proxyId = (Invoke-Zbx 'proxy.create' @{ host = 'upg-proxy'; status = 5; tls_connect = 1; tls_accept = 2
      tls_psk_identity = 'PSK-upg-proxy'; tls_psk = (Get-Cred 'PROXY_PSK') }).proxyids[0]
}
'proxy upg-proxy: ' + $proxyId

function New-Host($Nome, $Ip, $Grupo, $Templates, [switch]$PeloProxy, $Macros = @()) {
  if (Get-Id 'host.get' @{ host = $Nome } 'hostid') { return }
  $p = @{ host = $Nome; groups = @(@{ groupid = $Grupo }); templates = @($Templates | ForEach-Object { @{ templateid = $_ } })
    interfaces = @(@{ type = 1; main = 1; useip = 1; ip = $Ip; dns = ''; port = '10050' }); macros = @($Macros) }
  if ($PeloProxy) { $p['proxy_hostid'] = $proxyId }
  Invoke-Zbx 'host.create' $p | Out-Null
}
Invoke-Zbx 'hostgroup.massadd' @{ groups = @(@{ groupid = $gInfra }); hosts = @(@{ hostid = (Get-Id 'host.get' @{ host = 'Zabbix server' } 'hostid') }) } | Out-Null

# Macros do template do PostgreSQL: usuário e senha do papel de leitura (os nomes vêm do próprio template).
$pgMacros = @(Invoke-Zbx 'usermacro.get' @{ output = @('macro', 'value'); hostids = @($tPg) })
$mUser = @($pgMacros | Where-Object { $_.macro -match 'PG\.USER' })[0].macro
$mPass = @($pgMacros | Where-Object { $_.macro -match 'PG\.PASSWORD' })[0].macro
"macros do PostgreSQL no template: $(($pgMacros.macro) -join ', ')"
New-Host 'upg-db' '192.168.56.32' $gInfra @($tLinux, $tPg) -Macros @(
  @{ macro = $mUser; value = 'zbx_monitor' }, @{ macro = $mPass; value = $senhaLab; type = 1 })
New-Host 'upg-proxy' '192.168.56.33' $gInfra @($tLinux) -PeloProxy
foreach ($n in 1..30) {
  $nome = 'carga-{0:d2}' -f $n
  if ($n -le 20) { New-Host $nome '192.168.56.32' $gCarga @($tLinux) } else { New-Host $nome '192.168.56.33' $gCarga @($tLinux) -PeloProxy }
}
"hosts: $(@(Invoke-Zbx 'host.get' @{ output = @('hostid'); groupids = @($gInfra, $gCarga) }).Count)"

# Template mexido à mão (o erro comum): intervalo de um item de CPU, valor de macro, item e trigger próprios.
$cpu = @(Invoke-Zbx 'item.get' @{ output = @('itemid', 'name', 'key_', 'delay', 'type'); templateids = @($tLinux); search = @{ name = 'CPU' }; filter = @{ type = 0; delay = '1m' } })
$alvo = @($cpu | Where-Object { $_.name -eq 'CPU utilization' })
if ($alvo.Count -eq 0) { $alvo = @($cpu) }
$alvo = $alvo[0]
if ($alvo) { Invoke-Zbx 'item.update' @{ itemid = $alvo.itemid; delay = '30s' } | Out-Null; "template: '$($alvo.name)' ($($alvo.key_)) de 1m para 30s" }
$mCrit = @(Invoke-Zbx 'usermacro.get' @{ output = @('hostmacroid', 'value'); hostids = @($tLinux); filter = @{ macro = '{$CPU.UTIL.CRIT}' } })[0]
if ($mCrit) { Invoke-Zbx 'usermacro.update' @{ hostmacroid = $mCrit.hostmacroid; value = '85' } | Out-Null; "template: {`$CPU.UTIL.CRIT} de $($mCrit.value) para 85" }
if (-not (Get-Id 'item.get' @{ key_ = 'esteiralab.custom[%s]'; hostid = $tLinux } 'itemid')) {
  Invoke-Zbx 'item.create' @{ hostid = $tLinux; name = 'Esteira Lab: relógio do agente'; key_ = 'esteiralab.custom[%s]'
    type = 0; value_type = 3; delay = '1m'; units = 'unixtime' } | Out-Null
  Invoke-Zbx 'trigger.create' @{ description = 'Esteira Lab: relógio do agente parado'; priority = 2
    expression = 'nodata(/Linux by Zabbix agent/esteiralab.custom[%s],10m)=1' } | Out-Null
  'template: item esteiralab.custom[%s] e trigger novos'
}

# Papel "API restrita": lista de permitidos marcada e vazia (a N6 do 8.0 troca por *).
$roleApi = Get-Id 'role.get' @{ name = 'API restrita' } 'roleid'
if (-not $roleApi) {
  $roleApi = (Invoke-Zbx 'role.create' @{ name = 'API restrita'; type = 1; rules = @{ 'api.access' = 1; 'api.mode' = 1; api = @() } }).roleids[0]
}

# Mídia "Script" e usuários
$mt = Get-Id 'mediatype.get' @{ name = 'Registrar alerta (lab)' } 'mediatypeid'
if (-not $mt) {
  $mt = (Invoke-Zbx 'mediatype.create' @{ name = 'Registrar alerta (lab)'; type = 1; status = 0; exec_path = 'registrar-alerta.sh'
      exec_params = "{ALERT.SENDTO}`n{ALERT.SUBJECT}`n{ALERT.MESSAGE}`n" }).mediatypeids[0]
}
$ug = Get-Id 'usergroup.get' @{ name = 'Lab15 Ops' } 'usrgrpid'
if (-not $ug) {
  $ug = (Invoke-Zbx 'usergroup.create' @{ name = 'Lab15 Ops'; rights = @(@{ id = $gInfra; permission = 3 }, @{ id = $gCarga; permission = 3 }) }).usrgrpids[0]
}
function New-Usuario($Nome, $Papel, $Midias = @()) {
  if (Get-Id 'user.get' @{ username = $Nome } 'userid') { return }
  Invoke-Zbx 'user.create' @{ username = $Nome; passwd = $senhaLab; roleid = $Papel; usrgrps = @(@{ usrgrpid = $ug }); medias = @($Midias) } | Out-Null
}
New-Usuario 'ops' '2' @(@{ mediatypeid = $mt; sendto = 'ops@lab15'; active = 0; severity = 63; period = '1-7,00:00-24:00' })
New-Usuario 'leitura' '1'
New-Usuario 'api-integra' $roleApi
$ops = Get-Id 'user.get' @{ username = 'ops' } 'userid'

# Gatilho de propósito no upg-db (arquivo de controle) e a ação com as macros antigas (N5).
$hDb = Get-Id 'host.get' @{ host = 'upg-db' } 'hostid'
$ifDb = @(Invoke-Zbx 'hostinterface.get' @{ output = @('interfaceid'); hostids = @($hDb) })[0].interfaceid
if (-not (Get-Id 'item.get' @{ key_ = 'vfs.file.exists[/tmp/lab15-alerta]'; hostid = $hDb } 'itemid')) {
  Invoke-Zbx 'item.create' @{ hostid = $hDb; interfaceid = $ifDb; name = 'Lab15: arquivo de alerta'; key_ = 'vfs.file.exists[/tmp/lab15-alerta]'; type = 0; value_type = 3; delay = '30s' } | Out-Null
  Invoke-Zbx 'trigger.create' @{ description = 'Lab15: alerta de teste em {HOST.NAME}'; priority = 3
    expression = 'last(/upg-db/vfs.file.exists[/tmp/lab15-alerta])=1'; comments = 'Crie /tmp/lab15-alerta no upg-db para disparar.' } | Out-Null
}
if (-not (Get-Id 'action.get' @{ name = 'Avisar ops' } 'actionid')) {
  Invoke-Zbx 'action.create' @{ name = 'Avisar ops'; eventsource = 0; status = 0; esc_period = '1h'
    filter = @{ evaltype = 0; conditions = @(@{ conditiontype = 0; operator = 0; value = $gInfra }) }
    operations = @(@{ operationtype = 0; opmessage = @{ default_msg = 0; mediatypeid = $mt
          subject = 'Problema: {TRIGGER.NAME} em {HOSTNAME}'
          message = 'Host {HOSTNAME} ({IPADDRESS}) | Trigger {TRIGGER.NAME} | Status {STATUS} | Comentário: {TRIGGER.COMMENT}' }
        opmessage_usr = @(@{ userid = $ops }) }) } | Out-Null
}
# ---- armadilhas do 6.0 que o 8.0 não aceita (o Dia 1 registra a mensagem real de cada uma) ----
# (1) Item e gatilho em cima de zabbix[history] (itens internos removidos no 6.2).
$hSrv = Get-Id 'host.get' @{ host = 'Zabbix server' } 'hostid'
if (-not (Get-Id 'item.get' @{ key_ = 'zabbix[history]'; hostid = $hSrv } 'itemid')) {
  Invoke-Zbx 'item.create' @{ hostid = $hSrv; name = 'Lab15: valores em history (zabbix[history])'; key_ = 'zabbix[history]'; type = 5; value_type = 3; delay = '5m' } | Out-Null
  Invoke-Zbx 'trigger.create' @{ description = 'Lab15: zabbix[history] sem dados'; priority = 2; expression = 'nodata(/Zabbix server/zabbix[history],15m)=1' } | Out-Null
  'item e gatilho com zabbix[history] criados'
}
# (2) Webhook com CurlHttpRequest (objeto removido no 6.2).
if (-not (Get-Id 'mediatype.get' @{ name = 'Webhook antigo (lab)' } 'mediatypeid')) {
  Invoke-Zbx 'mediatype.create' @{ name = 'Webhook antigo (lab)'; type = 4; status = 0; timeout = '10s'; process_tags = 0
    script = "var req = new CurlHttpRequest();`nreq.AddHeader('Content-Type: application/json');`nreturn req.Post('http://127.0.0.1/', JSON.stringify({ text: value }));"
    parameters = @(@{ name = 'value'; value = '{ALERT.MESSAGE}' }) } | Out-Null
  'webhook com CurlHttpRequest criado'
}
# (3) Gatilhos com barra invertida numa função de histórico: um curto e um que passa de 255 caracteres quando o 7.0 dobra as barras.
$ifDb2 = @(Invoke-Zbx 'hostinterface.get' @{ output = @('interfaceid'); hostids = @($hDb) })[0].interfaceid
if (-not (Get-Id 'item.get' @{ key_ = 'vfs.file.contents[/etc/hostname]'; hostid = $hDb } 'itemid')) {
  Invoke-Zbx 'item.create' @{ hostid = $hDb; interfaceid = $ifDb2; name = 'Lab15: nome do host (texto)'; key_ = 'vfs.file.contents[/etc/hostname]'; type = 0; value_type = 4; delay = '5m' } | Out-Null
}
$curta = 'a\\\\b'
$longa = ('a\\\\' * 40) + 'b'
foreach ($par in @(@('curta', $curta), @('longa', $longa))) {
  $desc = "Lab15: barra invertida ($($par[0]))"
  if (-not (Get-Id 'trigger.get' @{ description = $desc } 'triggerid')) {
    Invoke-Zbx 'trigger.create' @{ description = $desc; priority = 1
      expression = ('find(/upg-db/vfs.file.contents[/etc/hostname],#1,"regexp","{0}")=1' -f $par[1]) } | Out-Null
    "gatilho '$desc' criado (parâmetro de $($par[1].Length) caracteres)"
  }
}
# (4) Template dentro de um grupo que também tem hosts (no 6.2 o grupo é dividido em grupo de hosts e grupo de templates).
if (-not (Get-Id 'template.get' @{ host = 'Lab15 Modelo' } 'templateid')) {
  Invoke-Zbx 'template.create' @{ host = 'Lab15 Modelo'; groups = @(@{ groupid = $gCarga }) } | Out-Null
  "template 'Lab15 Modelo' criado no grupo Lab15/Carga (que também tem hosts)"
}

"usuários, papel 'API restrita', mídia e ação 'Avisar ops' prontos; itens: $(Invoke-Zbx 'item.get' @{ countOutput = $true; templated = $false; monitored = $true })"
