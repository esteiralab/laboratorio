<#
.SYNOPSIS
  Cria o acesso da automação à API do Zabbix (uma vez) e a PSK do autorregistro.

.DESCRIPTION
  Roda UMA vez, por quem tem a senha do Admin. Depois disso, nenhum script do laboratório usa
  senha: só o token, lido do registro do Windows.

  1. Entra na API como Admin (a senha vem de um arquivo ou é pedida sem eco; nunca é mostrada).
  2. Papel "esteiralab-automacao": tipo Super admin, porque o autoregistration.update só aceita
     esse tipo; a API fica em LISTA DE PERMITIDOS, só com os métodos do laboratório.
  3. Grupo de usuários "esteiralab-automacao" SEM acesso ao frontend.
  4. Usuário "esteiralab-automacao", com senha aleatória descartada na hora: só o token entra.
  5. Token com validade (padrão 31/05/2027), gerado e gravado no registro como ESTEIRALAB_ZBX_TOKEN.
  6. PSK do autorregistro (256 bits), gravada como ESTEIRALAB_ZBX_AUTOREG_PSK, se ainda não existir.
  7. Testa o token: um método permitido responde e um fora da lista é negado.

  Pode rodar de novo: atualiza o papel e o usuário e troca o token (o anterior deixa de valer).
  A PSK só é trocada com -NovaPsk (os agentes já instalados param de registrar até receberem a nova).

  -SoPapel (artigo 5): atualiza só a lista de métodos do papel. Grupo, usuário e token ficam
  como estão; o teste do passo 7 usa o token que já está no registro. O próprio token não
  consegue alterar o papel dele (role.update não está na lista): por isso quem roda é o Admin.
  -PskProxy (artigo 5): gera a PSK do proxy da AWS (256 bits) e grava no registro como
  ESTEIRALAB_ZBX_PROXY_PSK, se ainda não existir.
  -SegredosSnmp (artigo 6): gera a community do SNMP v2c (24 caracteres) e as duas senhas do
  SNMPv3 (32 caracteres cada), só letras e números, e grava no registro como
  ESTEIRALAB_SNMP_COMMUNITY, ESTEIRALAB_SNMP_V3_AUTH e ESTEIRALAB_SNMP_V3_PRIV, se não existirem.

.EXAMPLE
  .\criar-acesso-api.ps1                                     # pede a senha do Admin
  .\criar-acesso-api.ps1 -ArquivoSenha C:\caminho\segredo.txt -LinhaSenha 4
  .\criar-acesso-api.ps1 -SoPapel -PskProxy -ArquivoSenha C:\caminho\segredo.txt -LinhaSenha 4
#>
param(
    [string]$ArquivoSenha,
    [int]$LinhaSenha = 1,
    [string]$UsuarioAdmin = 'Admin',
    [datetime]$Validade = '2027-05-31',
    [string]$Url = 'http://zabbix.esteiralab.test/api_jsonrpc.php',
    [switch]$NovaPsk,
    [switch]$SoPapel,
    [switch]$PskProxy,
    [switch]$SegredosSnmp
)
. "$PSScriptRoot\zbx-comum.ps1"

$Nome = 'esteiralab-automacao'
# Só o que o laboratório usa. Qualquer outro método é negado pela API. Os métodos públicos
# (apiinfo.version, user.login, user.logout) não entram: a API os recusa na lista do papel.
$Metodos = @(
    'host.get', 'host.update', 'host.delete', 'hostinterface.get',
    'hostgroup.get', 'hostgroup.create',
    'template.get',
    'action.get', 'action.create', 'action.update', 'action.delete',
    'autoregistration.get', 'autoregistration.update',
    'item.get', 'history.get', 'event.get', 'auditlog.get',
    # Artigo 5: registro e remoção do proxy da AWS, host do proxy e itens internos do server.
    'proxy.get', 'proxy.create', 'proxy.update', 'proxy.delete',
    'host.create', 'item.create', 'item.update', 'item.delete',
    # Artigo 6: descoberta de rede, macros (globais e de host), LLD, interfaces e testes.
    'drule.get', 'drule.create', 'drule.update', 'drule.delete',
    'dcheck.get', 'dhost.get', 'dservice.get',
    'usermacro.get', 'usermacro.createglobal', 'usermacro.updateglobal', 'usermacro.deleteglobal',
    'usermacro.create', 'usermacro.update', 'usermacro.delete',
    # (hostinterface.update não existe para a API no 8.0.0: o ACCESS_RULES do CHostInterface só tem
    # "get". A interface do host muda pelo host.update, que já está na lista.)
    'discoveryrule.get', 'trigger.get', 'problem.get', 'task.create'
)

function Write-Etapa([string]$Texto) { Write-Host "[criar-acesso-api] $Texto" }

function New-Aleatorio([int]$Bytes) {
    $b = New-Object byte[] $Bytes
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return $b
}

# --- 1. Login como Admin ---
if ($ArquivoSenha) {
    $linhas = [IO.File]::ReadAllLines($ArquivoSenha)
    if ($LinhaSenha -lt 1 -or $LinhaSenha -gt $linhas.Count) { throw "O arquivo não tem a linha $LinhaSenha." }
    $senha = $linhas[$LinhaSenha - 1].Trim()
    Remove-Variable linhas
} else {
    $seguro = Read-Host "Senha do $UsuarioAdmin do Zabbix (não aparece na tela)" -AsSecureString
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro)
    try { $senha = [Runtime.InteropServices.Marshal]::PtrToStringAuto($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}
try {
    $sessao = Invoke-ZbxApi 'user.login' @{ username = $UsuarioAdmin; password = $senha } -SemToken -Url $Url
} finally { Remove-Variable senha -ErrorAction SilentlyContinue }
Write-Etapa "ok: login como $UsuarioAdmin (Zabbix $(Invoke-ZbxApi 'apiinfo.version' @() -SemToken -Url $Url))"

try {
    # --- 2. Papel ---
    $regras = @{
        'ui.default_access'      = 0
        'ui'                     = @(@{ name = 'monitoring.dashboard'; status = 1 })
        'modules.default_access' = 0
        'actions.default_access' = 0
        'api.access'             = 1
        'api.mode'               = 1          # 1 = lista de permitidos
        'api'                    = $Metodos
    }
    $papel = @(Invoke-ZbxApi 'role.get' @{ filter = @{ name = @($Nome) }; output = @('roleid') } -Token $sessao -Url $Url)
    try {
        if ($papel.Count -gt 0) {
            $roleid = $papel[0].roleid
            Invoke-ZbxApi 'role.update' @{ roleid = $roleid; type = 3; rules = $regras } -Token $sessao -Url $Url | Out-Null
        } else {
            $roleid = (Invoke-ZbxApi 'role.create' @{ name = $Nome; type = 3; rules = $regras } -Token $sessao -Url $Url).roleids[0]
        }
    } catch {
        # Erro na lista de métodos não se resolve mexendo na interface: para aqui.
        if ($_.Exception.Message -match 'API method') { throw }
        # Se a versão recusar as regras de interface do Super admin, libera a interface no papel: o
        # frontend continua bloqueado pelo grupo de usuários (passo 3).
        Write-Etapa "aviso: papel recusado com as regras de interface ($($_.Exception.Message)); tentando com a interface padrão"
        $regras.Remove('ui'); $regras['ui.default_access'] = 1
        if ($papel.Count -gt 0) {
            Invoke-ZbxApi 'role.update' @{ roleid = $roleid; type = 3; rules = $regras } -Token $sessao -Url $Url | Out-Null
        } else {
            $roleid = (Invoke-ZbxApi 'role.create' @{ name = $Nome; type = 3; rules = $regras } -Token $sessao -Url $Url).roleids[0]
        }
    }
    Write-Etapa "ok: papel $Nome (Super admin; API só com $($Metodos.Count) métodos)"

  if ($SoPapel) {
    $token = Get-SegredoLab $script:NomeToken
    Write-Etapa 'ok: -SoPapel: grupo, usuário e token mantidos (o token do registro continua valendo)'
  } else {
    # --- 3. Grupo sem frontend ---
    $grupo = @(Invoke-ZbxApi 'usergroup.get' @{ filter = @{ name = @($Nome) }; output = @('usrgrpid') } -Token $sessao -Url $Url)
    if ($grupo.Count -gt 0) {
        $usrgrpid = $grupo[0].usrgrpid
        Invoke-ZbxApi 'usergroup.update' @{ usrgrpid = $usrgrpid; gui_access = 3; users_status = 0 } -Token $sessao -Url $Url | Out-Null
    } else {
        $usrgrpid = (Invoke-ZbxApi 'usergroup.create' @{ name = $Nome; gui_access = 3; users_status = 0 } -Token $sessao -Url $Url).usrgrpids[0]
    }
    Write-Etapa "ok: grupo de usuários $Nome (frontend desabilitado)"

    # --- 4. Usuário ---
    $usuario = @(Invoke-ZbxApi 'user.get' @{ filter = @{ username = @($Nome) }; output = @('userid') } -Token $sessao -Url $Url)
    if ($usuario.Count -gt 0) {
        $userid = $usuario[0].userid
        Invoke-ZbxApi 'user.update' @{ userid = $userid; roleid = $roleid; usrgrps = @(@{ usrgrpid = $usrgrpid }) } -Token $sessao -Url $Url | Out-Null
    } else {
        $letras = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
        $descartavel = -join (New-Aleatorio 32 | ForEach-Object { $letras[$_ % $letras.Length] })
        try {
            $userid = (Invoke-ZbxApi 'user.create' @{
                username = $Nome; name = 'Esteira Lab'; surname = 'automacao'
                passwd = $descartavel; roleid = $roleid; usrgrps = @(@{ usrgrpid = $usrgrpid })
            } -Token $sessao -Url $Url).userids[0]
        } finally { Remove-Variable descartavel -ErrorAction SilentlyContinue }
    }
    Write-Etapa "ok: usuário $Nome (senha aleatória descartada)"

    # --- 5. Token ---
    $antigos = @(Invoke-ZbxApi 'token.get' @{ userids = @($userid); filter = @{ name = @($Nome) }; output = @('tokenid') } -Token $sessao -Url $Url)
    if ($antigos.Count -gt 0) {
        Invoke-ZbxApi 'token.delete' @($antigos | ForEach-Object { $_.tokenid }) -Token $sessao -Url $Url | Out-Null
    }
    $expira = ([DateTimeOffset]$Validade.Date.AddDays(1).AddSeconds(-1)).ToUnixTimeSeconds()
    $tokenid = (Invoke-ZbxApi 'token.create' @{
        name = $Nome; userid = $userid; expires_at = $expira; status = 0
        description = 'Esteira Lab: automacao do laboratorio (lab 04 em diante)'
    } -Token $sessao -Url $Url).tokenids[0]
    $gerado = @(Invoke-ZbxApi 'token.generate' @($tokenid) -Token $sessao -Url $Url)
    $token = $gerado[0].token
    if ($token -notmatch '^[0-9a-f]{64}$') { throw 'Token gerado fora do formato esperado.' }
    [Environment]::SetEnvironmentVariable($script:NomeToken, $token, 'User')
    Write-Etapa "ok: token gravado no registro ($($script:NomeToken)), válido até $($Validade.ToString('dd/MM/yyyy'))"
  }

    # --- 6. PSK do autorregistro ---
    if ($NovaPsk -or -not [Environment]::GetEnvironmentVariable($script:NomePsk, 'User')) {
        $psk = -join (New-Aleatorio 32 | ForEach-Object { $_.ToString('x2') })
        [Environment]::SetEnvironmentVariable($script:NomePsk, $psk, 'User')
        Remove-Variable psk
        Write-Etapa "ok: PSK do autorregistro gerada (256 bits) e gravada no registro ($($script:NomePsk))"
    } else {
        Write-Etapa "ok: PSK do autorregistro já existia no registro; mantida"
    }

    # --- 6b. PSK do proxy da AWS (artigo 5) ---
    if ($PskProxy) {
        if (-not [Environment]::GetEnvironmentVariable($script:NomePskProxy, 'User')) {
            $psk = -join (New-Aleatorio 32 | ForEach-Object { $_.ToString('x2') })
            [Environment]::SetEnvironmentVariable($script:NomePskProxy, $psk, 'User')
            Remove-Variable psk
            Write-Etapa "ok: PSK do proxy gerada (256 bits) e gravada no registro ($script:NomePskProxy)"
        } else {
            Write-Etapa "ok: PSK do proxy já existia no registro; mantida"
        }
    }

    # --- 6c. Segredos do SNMP (artigo 6) ---
    if ($SegredosSnmp) {
        $letras = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
        foreach ($s in @(@($script:NomeSnmpCommunity, 24), @($script:NomeSnmpV3Auth, 32), @($script:NomeSnmpV3Priv, 32))) {
            if (-not [Environment]::GetEnvironmentVariable($s[0], 'User')) {
                # 256 % 57 deixa um viés pequeno; aceitável para segredo de laboratório.
                $valor = -join (New-Aleatorio $s[1] | ForEach-Object { $letras[$_ % $letras.Length] })
                [Environment]::SetEnvironmentVariable($s[0], $valor, 'User')
                Remove-Variable valor
                Write-Etapa "ok: $($s[0]) gerado ($($s[1]) caracteres) e gravado no registro"
            } else {
                Write-Etapa "ok: $($s[0]) já existia no registro; mantido"
            }
        }
    }

    # --- 7. Teste do token ---
    $n = Invoke-ZbxApi 'host.get' @{ countOutput = $true } -Token $token -Url $Url
    Write-Etapa "ok: token responde (host.get: $n hosts)"
    $np = Invoke-ZbxApi 'proxy.get' @{ countOutput = $true } -Token $token -Url $Url
    Write-Etapa "ok: método do artigo 5 responde (proxy.get: $np proxies)"
    $nd = Invoke-ZbxApi 'drule.get' @{ countOutput = $true } -Token $token -Url $Url
    Write-Etapa "ok: método do artigo 6 responde (drule.get: $nd regras de descoberta)"
    try {
        Invoke-ZbxApi 'user.get' @{ countOutput = $true } -Token $token -Url $Url | Out-Null
        Write-Etapa 'ATENÇÃO: user.get respondeu, e devia ser negado. Confira a lista de métodos do papel.'
    } catch {
        Write-Etapa 'ok: método fora da lista (user.get) negado, como esperado'
    }
    Remove-Variable token
    Remove-Variable gerado -ErrorAction SilentlyContinue
} finally {
    try { Invoke-ZbxApi 'user.logout' @() -Token $sessao -Url $Url | Out-Null } catch { }
    Remove-Variable sessao -ErrorAction SilentlyContinue
}
Write-Etapa 'FIM.'
