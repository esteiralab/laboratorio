<#
Acesso à API do Zabbix para o lab 13: cria um token do próprio Admin (30 dias) e o grava SÓ na variável
de usuário ESTEIRALAB_LAB13_TOKEN (nunca na tela, nunca em arquivo).
  .\acesso-api.ps1              confere a API, cria o token "lab13" e grava a variável
  .\acesso-api.ps1 -Apagar      apaga o token no Zabbix e a variável (fim do lab)
No Zabbix 8.0 novo a API vem DESLIGADA para todos os papéis. Se o script disser "No permissions to call
the method", ligue no frontend: Usuários > Papéis de usuário > Super admin role > Acesso à API
(habilitado, com *), salve e rode de novo.
A senha do Admin é a padrão da documentação do Zabbix (nível 1); -SenhaAdmin ou ZABBIX_ADMIN_SENHA troca.
#>
param([switch]$Apagar, [string]$SenhaAdmin)
. "$PSScriptRoot\lab13-comum.ps1"

$ver = Invoke-ZbxApi 'apiinfo.version' @{} -SemToken
"Zabbix $ver em $(Get-Zabbix1Url)"
$senha = Get-LabValor -Nome 'ZABBIX_ADMIN_SENHA' -Valor $SenhaAdmin -Opcional
if (-not $senha) { $senha = 'zabbix' }   # padrão da documentação oficial do Zabbix (nível 1)
$sessao = Invoke-ZbxApi 'user.login' @{ username = 'Admin'; password = $senha } -SemToken
try {
  $usuario = @(Invoke-ZbxApi 'user.get' @{ output = @('userid'); filter = @{ username = 'Admin' } } -Token $sessao)
} catch {
  if ($_.Exception.Message -match 'No permissions to call') {
    'API desligada para o papel do Admin (esperado em instalação nova do 8.0).'
    'Ligue no frontend: Usuários > Papéis de usuário > Super admin role > Acesso à API: habilitar, com *. Salve e rode de novo.'
    exit 2
  }
  throw
}
$uid = $usuario[0].userid
$antigos = @(Invoke-ZbxApi 'token.get' @{ output = @('tokenid'); filter = @{ name = 'lab13' } } -Token $sessao)
if ($antigos.Count) { Invoke-ZbxApi 'token.delete' @($antigos.tokenid) -Token $sessao | Out-Null; "token antigo apagado ($($antigos.Count))" }
if ($Apagar) {
  [Environment]::SetEnvironmentVariable('ESTEIRALAB_LAB13_TOKEN', $null, 'User')
  $env:ESTEIRALAB_LAB13_TOKEN = $null
  Add-Tempo 'acesso-api-apagar' 'token lab13 e variável ESTEIRALAB_LAB13_TOKEN apagados'
  return
}
$expira = [int][double]::Parse(([DateTimeOffset]::UtcNow.AddDays(30).ToUnixTimeSeconds()).ToString())
$id = (Invoke-ZbxApi 'token.create' @{ name = 'lab13'; userid = $uid; expires_at = "$expira" } -Token $sessao).tokenids[0]
$tok = (Invoke-ZbxApi 'token.generate' @($id) -Token $sessao)[0].token
[Environment]::SetEnvironmentVariable('ESTEIRALAB_LAB13_TOKEN', $tok, 'User')
$env:ESTEIRALAB_LAB13_TOKEN = $tok
Invoke-ZbxApi 'user.logout' @() -Token $sessao | Out-Null
$teste = Invoke-ZbxApi 'host.get' @{ countOutput = $true }
Add-Tempo 'acesso-api' "token gravado ($($tok.Length) caracteres); API respondendo (hosts: $teste)"
"token gravado ($($tok.Length) caracteres) e a API respondendo"
