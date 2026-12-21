<#
Acrescenta ao papel "esteiralab-automacao" (lab 04) os métodos da API que o lab 12 usa.
  $env:LAB12_ADMIN_SENHA = '<senha do Admin>'; .\papel.ps1            # acrescenta e grava antes/depois
  .\papel.ps1 -SoLer                                                 # só mostra a lista atual
Quem roda é o Admin (o token não tem role.update). A senha vem de LAB12_ADMIN_SENHA, só no processo,
ou é pedida sem eco; nunca é mostrada nem gravada. O token não muda.
Só SOMA métodos: lê a lista atual, junta os do lab 12 e grava. Todas as outras regras do papel voltam
como foram lidas. A lista antes e depois vai para papel.txt nas saídas.
#>
param([switch]$SoLer, [string]$UsuarioAdmin = 'Admin')
. "$PSScriptRoot\lab12-comum.ps1"

$Nome = 'esteiralab-automacao'
$Lab12 = @(
  'proxy.get', 'proxy.create', 'proxy.update', 'proxy.delete',
  'proxygroup.get', 'proxygroup.create', 'proxygroup.update', 'proxygroup.delete',
  'action.get', 'action.create', 'action.delete',
  'hostgroup.delete'
)

$senha = $env:LAB12_ADMIN_SENHA
if (-not $senha) {
  $seguro = Read-Host "Senha do $UsuarioAdmin do Zabbix (não aparece na tela)" -AsSecureString
  $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro)
  try { $senha = [Runtime.InteropServices.Marshal]::PtrToStringAuto($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}
try { $sessao = Invoke-ZbxApi 'user.login' @{ username = $UsuarioAdmin; password = $senha } -SemToken }
finally { Remove-Variable senha -ErrorAction SilentlyContinue; $env:LAB12_ADMIN_SENHA = $null }

try {
  $papel = @(Invoke-ZbxApi 'role.get' @{ filter = @{ name = @($Nome) }; output = 'extend'; selectRules = 'extend' } -Sessao $sessao)
  if ($papel.Count -ne 1) { throw "papel $Nome não encontrado" }
  $r = $papel[0].rules
  $antes = @($r.api | Sort-Object)
  $faltam = @($Lab12 | Where-Object { $_ -notin $antes })
  $saida = New-Object 'System.Collections.Generic.List[string]'
  $saida.Add("== $(Get-Date -Format o) papel $Nome (roleid $($papel[0].roleid), tipo $($papel[0].type)); api.access=$($r.'api.access') api.mode=$($r.'api.mode')")
  $saida.Add("antes ($($antes.Count)): $($antes -join ', ')")
  $saida.Add("do lab 12 que faltavam ($($faltam.Count)): $($faltam -join ', ')")
  if ($SoLer -or $faltam.Count -eq 0) {
    $saida.Add($(if ($SoLer) { 'só leitura: nada mudou' } else { 'nada a acrescentar' }))
  } else {
    $regras = @{}
    foreach ($prop in $r.PSObject.Properties) { $regras[$prop.Name] = $prop.Value }
    $regras['api'] = @($antes + $faltam | Sort-Object -Unique)
    Invoke-ZbxApi 'role.update' @{ roleid = $papel[0].roleid; rules = $regras } -Sessao $sessao | Out-Null
    $depois = @((@(Invoke-ZbxApi 'role.get' @{ roleids = @($papel[0].roleid); output = @('roleid'); selectRules = 'extend' } -Sessao $sessao))[0].rules.api | Sort-Object)
    $saida.Add("depois ($($depois.Count)): $($depois -join ', ')")
    $perdidos = @($antes | Where-Object { $_ -notin $depois })
    $saida.Add("métodos que sumiram: $($perdidos.Count)")
  }
  # Teste com o token (não com a sessão): cada método do lab 12 com um id que não existe. "No permissions
  # to call" = o método não está no papel; qualquer outro erro (ou nada) = o método está liberado.
  foreach ($m in $Lab12) {
    $params = switch -Wildcard ($m) {
      '*.get'    { @{ countOutput = $true } }
      '*.delete' { ,@('0') }
      default    { $null }
    }
    if ($null -eq $params) { continue }
    try { Invoke-ZbxApi $m $params | Out-Null; $res = 'liberado' }
    catch { $res = if ($_.Exception.Message -match 'No permissions to call') { 'NEGADO' } else { "liberado ($($_.Exception.Message))" } }
    $saida.Add("token: $m -> $res")
  }
  $saida | ForEach-Object { $_ }
  [IO.File]::AppendAllText((Join-Path $script:Saidas 'papel.txt'), (($saida -join "`n") + "`n"), $script:Utf8)
} finally {
  try { Invoke-ZbxApi 'user.logout' @() -Sessao $sessao | Out-Null } catch { }
}
