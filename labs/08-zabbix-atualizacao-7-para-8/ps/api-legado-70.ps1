<#
O "script de cliente" escrito no estilo do 7.0 (o que muita integração tem em produção),
rodado antes e depois da atualização. Sem -Corrigido: as chamadas como eram no 7.0
(auth no corpo, selectGroups, selectRights, host.massupdate, hostinterface.update).
Com -Corrigido: as mesmas operações do jeito que o 8.0 aceita.
  .\api-legado-70.ps1                 (entra como Admin com a senha padrão do Zabbix, "zabbix")
  .\api-legado-70.ps1 -Corrigido
#>
param(
  [switch]$Corrigido,
  [string]$Url = 'http://192.168.56.31/api_jsonrpc.php',
  [string]$Senha = 'zabbix'   # senha padrão do Admin (documentação do Zabbix); o lab 08 não a troca
)
$ErrorActionPreference = 'Stop'
$senha = $Senha

function Chamar($Metodo, $Params, $Sessao) {
  $corpo = @{ jsonrpc = '2.0'; method = $Metodo; params = $Params; id = 1 }
  $h = @{}
  if ($Sessao -and -not $Corrigido) { $corpo['auth'] = $Sessao }            # estilo 6.x/7.0
  if ($Sessao -and $Corrigido) { $h['Authorization'] = "Bearer $Sessao" }   # 6.4 em diante; único no 7.2+
  $json = $corpo | ConvertTo-Json -Depth 10 -Compress
  try {
    $r = Invoke-RestMethod -Uri $Url -Method Post -Headers $h -ContentType 'application/json-rpc' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 60
  } catch { return "HTTP: $($_.Exception.Message)" }
  if ($r.error) { return "ERRO $($r.error.code): $($r.error.message) $($r.error.data)" }
  return $r.result
}
function Linha($Rotulo, $R) {
  if ($R -is [string] -and $R -match '^(ERRO|HTTP)') { "{0,-28} {1}" -f $Rotulo, $R }
  else { "{0,-28} OK {1}" -f $Rotulo, (($R | ConvertTo-Json -Depth 4 -Compress) -replace '(.{140}).*', '$1...') }
}

"# api-legado-70 $(if ($Corrigido) { '(corrigido)' } else { '(estilo 7.0)' }) - $(Get-Date -Format o)"
Linha 'apiinfo.version' (Chamar 'apiinfo.version' @() $null)
$sess = Chamar 'user.login' @{ username = 'Admin'; password = $senha } $null
if ($sess -match '^(ERRO|HTTP)') { Linha 'user.login' $sess; return }
'{0,-28} OK (sessão de {1} caracteres)' -f 'user.login', $sess.Length

$g = if ($Corrigido) { 'selectHostGroups' } else { 'selectGroups' }
$hosts = Chamar 'host.get' @{ output = @('hostid', 'host'); $g = @('name'); filter = @{ host = @('carga-01') } } $sess
Linha "host.get + $g" $hosts
$r = if ($Corrigido) { 'selectHostGroupRights' } else { 'selectRights' }
Linha "usergroup.get + $r" (Chamar 'usergroup.get' @{ output = @('name'); $r = 'extend'; filter = @{ name = 'Lab08 Ops' } } $sess)

$hostid = if ($hosts -is [string]) { $null } else { @($hosts)[0].hostid }
if (-not $hostid) {   # sem selectGroups o host.get falha; pega o id sem o parâmetro
  $hostid = @(Chamar 'host.get' @{ output = @('hostid'); filter = @{ host = @('carga-01') } } $sess)[0].hostid
}
$desc = "lab08 $(Get-Date -Format s)"
if ($Corrigido) { Linha 'host.update (descrição)' (Chamar 'host.update' @{ hostid = $hostid; description = $desc } $sess) }
else { Linha 'host.massupdate (descrição)' (Chamar 'host.massupdate' @{ hosts = @(@{ hostid = $hostid }); description = $desc } $sess) }

$if = @(Chamar 'hostinterface.get' @{ output = @('interfaceid', 'ip', 'port', 'type', 'main', 'useip', 'dns'); hostids = @($hostid) } $sess)[0]
if ($Corrigido) {
  Linha 'host.update (interfaces)' (Chamar 'host.update' @{ hostid = $hostid; interfaces = @(@{ interfaceid = $if.interfaceid; type = $if.type; main = $if.main; useip = $if.useip; ip = $if.ip; dns = $if.dns; port = '10050' }) } $sess)
} else {
  Linha 'hostinterface.update' (Chamar 'hostinterface.update' @{ interfaceid = $if.interfaceid; port = '10050' } $sess)
}
Linha 'user.logout' (Chamar 'user.logout' @() $sess)
