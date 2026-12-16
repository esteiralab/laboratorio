<#
.SYNOPSIS
  Configura a descoberta de rede do artigo 6 pela API (idempotente): macros, grupos, regras e ações.

.DESCRIPTION
  1. Macros globais: {$SNMP_COMMUNITY} (vem de fábrica com "public") passa a TEXTO SECRETO com a
     community do saidas\lab06\segredos.env; {$SNMPV3_USER} (texto) e {$SNMPV3_AUTHPASS}/{$SNMPV3_PRIVPASS} (secretas).
  2. Grupos Rede/Switches e Rede/MikroTik.
  3. Duas regras na faixa dos equipamentos de rede, uma por versão do SNMP, cada uma com ICMP,
     sysName (que dá o nome do host) e sysObjectID (que diz o fabricante).
  4. Três ações de descoberta: "MikroTik" (Up ou Descoberto + sysObjectID da MikroTik), "sumiu da
     rede" (Down há 10 min: desabilita) e "voltou" (Descoberto: habilita).

  -Literal: grava os segredos direto nas verificações das regras, para o caso de a regra não
  resolver as macros (o valor fica legível no banco; é achado do artigo, não o padrão).
  -Faixa, -Intervalo, -Template e -ValorMikrotik podem ser trocados sem mexer no código.

.EXAMPLE
  .\configurar-descoberta.ps1
  .\configurar-descoberta.ps1 -SoMacros
#>
param(
    [string]$Faixa = '192.168.56.60-69',
    [string]$Intervalo = '1m',
    [string]$Template = 'Mikrotik by SNMP',
    [string]$ValorMikrotik = '14988',
    [int]$ForaSegundos = 600,
    [switch]$Literal,
    [switch]$SoMacros
)
. "$PSScriptRoot\lab06-comum.ps1"
$v = Get-Versoes
$usuarioV3 = $v['SNMPV3_USUARIO']

function Write-Etapa([string]$t) { Write-Host "[configurar-descoberta] $t" }

# --- 1. Macros globais ---
function Set-MacroGlobal([string]$Macro, [string]$Valor, [int]$Tipo, [string]$Descricao) {
    $m = @(Invoke-ZbxApi 'usermacro.get' @{ globalmacro = $true; filter = @{ macro = @($Macro) }; output = @('globalmacroid') })
    $p = @{ value = $Valor; type = $Tipo; description = $Descricao }
    if ($m.Count) { $p.globalmacroid = $m[0].globalmacroid; Invoke-ZbxApi 'usermacro.updateglobal' $p | Out-Null; $acao = 'atualizada' }
    else { $p.macro = $Macro; Invoke-ZbxApi 'usermacro.createglobal' $p | Out-Null; $acao = 'criada' }
    Write-Etapa "ok: macro $Macro $acao ($(if ($Tipo -eq 1) { 'texto secreto' } else { 'texto' }))"
}
$community = Get-SegredoLab $script:NomeSnmpCommunity
$auth = Get-SegredoLab $script:NomeSnmpV3Auth
$priv = Get-SegredoLab $script:NomeSnmpV3Priv
try {
    Set-MacroGlobal '{$SNMP_COMMUNITY}' $community 1 'Community do SNMP v2c (artigo 6). Era "public" de fábrica.'
    Set-MacroGlobal '{$SNMPV3_USER}' $usuarioV3 0 'Usuário do SNMPv3 (artigo 6)'
    Set-MacroGlobal '{$SNMPV3_AUTHPASS}' $auth 1 'Senha de autenticação do SNMPv3, SHA1 (artigo 6)'
    Set-MacroGlobal '{$SNMPV3_PRIVPASS}' $priv 1 'Senha de criptografia do SNMPv3, AES128 (artigo 6)'
    if ($SoMacros) { return }

    # --- 2. Grupos ---
    $grupos = @{}
    foreach ($g in 'Rede/Switches', 'Rede/MikroTik') {
        $r = @(Invoke-ZbxApi 'hostgroup.get' @{ filter = @{ name = @($g) }; output = @('groupid') })
        $grupos[$g] = if ($r.Count) { $r[0].groupid } else { (Invoke-ZbxApi 'hostgroup.create' @{ name = $g }).groupids[0] }
    }
    Write-Etapa "ok: grupos $($grupos.Keys -join ', ')"
    $tpl = @(Invoke-ZbxApi 'template.get' @{ filter = @{ host = @($Template) }; output = @('templateid') })
    if (-not $tpl.Count) { throw "Template '$Template' não existe no server." }
    $templateid = $tpl[0].templateid

    # --- 3. Regras ---
    $sysName = '1.3.6.1.2.1.1.5.0'; $sysObjectID = '1.3.6.1.2.1.1.2.0'
    $c = if ($Literal) { $community } else { '{$SNMP_COMMUNITY}' }
    $v3 = @{
        snmpv3_securityname = if ($Literal) { $usuarioV3 } else { '{$SNMPV3_USER}' }
        snmpv3_securitylevel = 2; snmpv3_authprotocol = 1; snmpv3_privprotocol = 1
        snmpv3_authpassphrase = if ($Literal) { $auth } else { '{$SNMPV3_AUTHPASS}' }
        snmpv3_privpassphrase = if ($Literal) { $priv } else { '{$SNMPV3_PRIVPASS}' }
    }
    $regras = [ordered]@{
        'Rede: SNMPv3' = @(
            @{ type = 12 },
            (@{ type = 13; key_ = $sysName; ports = '161'; host_source = 3; name_source = 3 } + $v3),
            (@{ type = 13; key_ = $sysObjectID; ports = '161' } + $v3)
        )
        'Rede: SNMPv2c (legado)' = @(
            @{ type = 12 },
            @{ type = 11; key_ = $sysName; ports = '161'; snmp_community = $c; host_source = 3; name_source = 3 },
            @{ type = 11; key_ = $sysObjectID; ports = '161'; snmp_community = $c }
        )
    }
    $ids = @{}
    foreach ($nome in $regras.Keys) {
        $p = @{ name = $nome; iprange = $Faixa; delay = $Intervalo; status = 0; dchecks = $regras[$nome] }
        $r = @(Invoke-ZbxApi 'drule.get' @{ filter = @{ name = @($nome) }; output = @('druleid') })
        if ($r.Count) { $p.druleid = $r[0].druleid; Invoke-ZbxApi 'drule.update' $p | Out-Null; $ids[$nome] = $r[0].druleid }
        else { $ids[$nome] = (Invoke-ZbxApi 'drule.create' $p).druleids[0] }
        Write-Etapa "ok: regra '$nome' (faixa $Faixa, a cada $Intervalo)"
    }
    # IDs das verificações de sysObjectID (condição das ações)
    $chk = @(Invoke-ZbxApi 'dcheck.get' @{ druleids = @($ids.Values); output = @('dcheckid', 'druleid', 'key_') })
    $objid = @($chk | Where-Object { $_.key_ -eq $sysObjectID } | ForEach-Object { $_.dcheckid })
    if ($objid.Count -ne 2) { throw "Esperava 2 verificações de sysObjectID, achei $($objid.Count)." }

    # --- 4. Ações (fonte 1 = descoberta). evaltype 0: condições do mesmo tipo em OU, tipos diferentes em E ---
    $base = @()
    foreach ($id in $ids.Values) { $base += @{ conditiontype = 18; operator = 0; value = "$id" } }
    foreach ($id in $objid) { $base += @{ conditiontype = 19; operator = 0; value = "$id" } }
    $acoes = [ordered]@{
        'Descoberta: MikroTik' = @{
            conds = $base + @(
                @{ conditiontype = 10; operator = 0; value = '0' },     # Up
                @{ conditiontype = 10; operator = 0; value = '2' },     # Descoberto (primeira vez)
                @{ conditiontype = 12; operator = 2; value = $ValorMikrotik })
            ops = @(
                @{ operationtype = 2 },
                @{ operationtype = 4; opgroup = @(@{ groupid = $grupos['Rede/Switches'] }, @{ groupid = $grupos['Rede/MikroTik'] }) },
                @{ operationtype = 6; optemplate = @(@{ templateid = $templateid }) },
                @{ operationtype = 13; optag = @(@{ tag = 'fabricante'; value = 'mikrotik' }, @{ tag = 'origem'; value = 'descoberta' }) },
                @{ operationtype = 10; opinventory = @{ inventory_mode = 1 } })
        }
        'Descoberta: sumiu da rede' = @{
            conds = $base + @(
                @{ conditiontype = 10; operator = 0; value = '1' },     # Down
                @{ conditiontype = 11; operator = 5; value = "$ForaSegundos" })
            ops = @(@{ operationtype = 9 }, @{ operationtype = 13; optag = @(@{ tag = 'descoberta'; value = 'fora' }) })
        }
        'Descoberta: voltou' = @{
            conds = $base + @(@{ conditiontype = 10; operator = 0; value = '2' })   # Descoberto (volta)
            ops = @(@{ operationtype = 8 }, @{ operationtype = 14; optag = @(@{ tag = 'descoberta'; value = 'fora' }) })
        }
    }
    foreach ($nome in $acoes.Keys) {
        $p = @{ name = $nome; eventsource = 1; status = 0; filter = @{ evaltype = 0; conditions = $acoes[$nome].conds }; operations = $acoes[$nome].ops }
        $r = @(Invoke-ZbxApi 'action.get' @{ filter = @{ name = @($nome) }; output = @('actionid') })
        if ($r.Count) { $p.actionid = $r[0].actionid; $p.Remove('eventsource'); Invoke-ZbxApi 'action.update' $p | Out-Null }
        else { Invoke-ZbxApi 'action.create' $p | Out-Null }
        Write-Etapa "ok: ação '$nome'"
    }
} finally {
    Remove-Variable community, auth, priv -ErrorAction SilentlyContinue
}
