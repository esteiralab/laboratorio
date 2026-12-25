<#
O "script de cliente" escrito no estilo do 6.0 (o que muita integração tem em produção),
rodado antes e depois da atualização. Sem -Corrigido: as chamadas como eram no 6.0
(user.login com "user", auth no corpo, selectGroups, selectRights, proxy.get com "host", host.massupdate,
hostinterface.update, template.create com grupo de hosts).
Com -Corrigido: as mesmas operações do jeito que o 8.0 aceita (cabeçalho Bearer, username, selectHostGroups,
selectHostGroupRights, proxy.get com "name", host.update, grupo de templates). O -Corrigido NÃO é para o 6.0:
o cabeçalho Bearer só existe do 6.4 em diante (o Dia 0 registra o que o 6.0 responde).
  .\api-legado-60.ps1                 (entra como Admin com a senha padrão do Zabbix, "zabbix")
  .\api-legado-60.ps1 -Corrigido
#>
param(
  [switch]$Corrigido,
  [switch]$Isolado,   # entra do jeito do 8.0 (username e Bearer) e roda cada chamada do estilo 6.0 sozinha, para ver o erro de cada uma
  [string]$Url = 'http://192.168.56.31/api_jsonrpc.php',
  [string]$Senha = 'zabbix'   # senha padrão do Admin (documentação do Zabbix); o lab 15 não a troca
)
$ErrorActionPreference = 'Stop'
$senha = $Senha

function Chamar($Metodo, $Params, $Sessao) {
  $corpo = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 }
  $h = @{}
  if ($Sessao -and -not $Corrigido -and -not $Isolado) { $corpo['auth'] = $Sessao }            # estilo 6.0: auth no corpo
  if ($Sessao -and ($Corrigido -or $Isolado)) { $h['Authorization'] = "Bearer $Sessao" }   # 6.4 em diante; único no 7.2+
  $json = $corpo | ConvertTo-Json -Depth 10 -Compress
  try {
    $r = Invoke-RestMethod -Uri $Url -Method Post -Headers $h -ContentType 'application/json-rpc' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 60
  } catch { return "HTTP: $($_.Exception.Message)" }
  if ($r.error) { return "ERRO $($r.error.code): $($r.error.message) $($r.error.data)" }
  return $r.result
}
function Linha($Rotulo, $R) {
  if ($R -is [string] -and $R -match '^(ERRO|HTTP)') { "{0,-34} {1}" -f $Rotulo, $R }
  else { "{0,-34} OK {1}" -f $Rotulo, (($R | ConvertTo-Json -Depth 4 -Compress) -replace '(.{140}).*', '$1...') }
}

"# api-legado-60 $(if ($Corrigido) { '(corrigido)' } elseif ($Isolado) { '(isolado: login do 8.0, chamadas do 6.0)' } else { '(estilo 6.0)' }) - $(Get-Date -Format o)"
Linha 'apiinfo.version' (Chamar 'apiinfo.version' @() $null)
$campoUsuario = if ($Corrigido -or $Isolado) { 'username' } else { 'user' }   # "user" está obsoleto desde o 5.4 e não existe no 7.0 em diante
$sess = Chamar 'user.login' @{ $campoUsuario = 'Admin'; password = $senha } $null
if ($sess -match '^(ERRO|HTTP)') { Linha "user.login ($campoUsuario)" $sess; return }
'{0,-34} OK (sessão de {1} caracteres)' -f "user.login ($campoUsuario)", $sess.Length

$g = if ($Corrigido) { 'selectHostGroups' } else { 'selectGroups' }
$hosts = Chamar 'host.get' @{ output = @('hostid', 'host'); $g = @('name'); filter = @{ host = @('carga-01') } } $sess
Linha "host.get + $g" $hosts
$r = if ($Corrigido) { 'selectHostGroupRights' } else { 'selectRights' }
Linha "usergroup.get + $r" (Chamar 'usergroup.get' @{ output = @('name'); $r = 'extend'; filter = @{ name = 'Lab15 Ops' } } $sess)

$campoProxy = if ($Corrigido) { 'name' } else { 'host' }       # o proxy saiu da tabela hosts no 7.0
Linha "proxy.get (output $campoProxy)" (Chamar 'proxy.get' @{ output = @('proxyid', $campoProxy) } $sess)

$hostid = if ($hosts -is [string]) { $null } else { @($hosts)[0].hostid }
if (-not $hostid) {   # sem selectGroups o host.get falha; pega o id sem o parâmetro
  $hostid = @(Chamar 'host.get' @{ output = @('hostid'); filter = @{ host = @('carga-01') } } $sess)[0].hostid
}
$desc = "lab15 $(Get-Date -Format s)"
if ($Corrigido) { Linha 'host.update (descrição)' (Chamar 'host.update' @{ hostid = $hostid; description = $desc } $sess) }
else { Linha 'host.massupdate (descrição)' (Chamar 'host.massupdate' @{ hosts = @(@{ hostid = $hostid }); description = $desc } $sess) }

$if = @(Chamar 'hostinterface.get' @{ output = @('interfaceid', 'ip', 'port', 'type', 'main', 'useip', 'dns'); hostids = @($hostid) } $sess)[0]
if ($Corrigido) {
  Linha 'host.update (interfaces)' (Chamar 'host.update' @{ hostid = $hostid; interfaces = @(@{ interfaceid = $if.interfaceid; type = $if.type; main = $if.main; useip = $if.useip; ip = $if.ip; dns = $if.dns; port = '10050' }) } $sess)
} else {
  Linha 'hostinterface.update' (Chamar 'hostinterface.update' @{ interfaceid = $if.interfaceid; port = '10050' } $sess)
}

# Criar um template: no 6.0 o grupo é um grupo de hosts qualquer; do 6.2 em diante só vale grupo de templates.
$nome = "Lab15 Modelo $(Get-Date -Format HHmmss)"
if ($Corrigido) {
  $tg = @(Chamar 'templategroup.get' @{ output = @('groupid'); filter = @{ name = 'Lab15/Carga' } } $sess)[0].groupid
  Linha 'template.create (templategroup)' (Chamar 'template.create' @{ host = $nome; groups = @(@{ groupid = $tg }) } $sess)
} else {
  $hg = @(Chamar 'hostgroup.get' @{ output = @('groupid'); filter = @{ name = 'Lab15/Carga' } } $sess)[0].groupid
  Linha 'template.create (hostgroup)' (Chamar 'template.create' @{ host = $nome; groups = @(@{ groupid = $hg }) } $sess)
}
if ($Isolado) {   # a propriedade "auth" no corpo da requisição (estilo 6.0), com a mesma sessão
  $corpo = @{ jsonrpc = '2.0'; method = 'host.get'; params = @{ output = @('hostid'); limit = 1 }; auth = $sess; id = 1 } | ConvertTo-Json -Depth 5 -Compress
  try { $x = Invoke-RestMethod -Uri $Url -Method Post -ContentType 'application/json-rpc' -Body ([Text.Encoding]::UTF8.GetBytes($corpo)) -TimeoutSec 60
        Linha 'host.get com "auth" no corpo' $(if ($x.error) { "ERRO $($x.error.code): $($x.error.message) $($x.error.data)" } else { $x.result }) }
  catch { Linha 'host.get com "auth" no corpo' "HTTP: $($_.Exception.Message)" }
}
Linha 'user.logout' (Chamar 'user.logout' @() $sess)
