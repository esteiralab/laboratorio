<#
.SYNOPSIS
  Configura o autorregistro no server pela API: grupos, as quatro ações e a PSK global.

.DESCRIPTION
  Idempotente: cria o que falta e atualiza o que existe (pelo nome). Usa o token do registro.

  Convenção do metadado (HostMetadata do agente): chave=valor em minúsculas, separados por ";".
    os=windows;amb=local   |   os=linux;amb=local   |   (artigo 5) os=linux;amb=aws

  Ações que se somam (o evento de autorregistro passa por todas as que casarem):
    Autorregistro: Windows        metadado contém os=windows -> host, grupo, template, tag, inventário
    Autorregistro: Linux          metadado contém os=linux   -> idem
    Autorregistro: ambiente local metadado contém amb=local  -> grupo Ambiente/Local, tag ambiente=local
    Autorregistro: quarentena     metadado NÃO casa com os=(linux|windows) -> host DESABILITADO para revisão

  -TlsAccept: 1 = só sem criptografia, 2 = só PSK (padrão), 3 = os dois (só durante a migração).

.EXAMPLE
  .\configurar-autorregistro.ps1
  .\configurar-autorregistro.ps1 -TlsAccept 3
#>
param([ValidateSet(1, 2, 3)][int]$TlsAccept = 2)
. "$PSScriptRoot\zbx-comum.ps1"
$v = Get-Versoes

# --- Grupos ---
$grupos = @{}
foreach ($g in 'Servidores/Windows', 'Servidores/Linux', 'Ambiente/Local', 'Quarentena/Autorregistro') {
    $achado = @(Invoke-ZbxApi 'hostgroup.get' @{ filter = @{ name = @($g) }; output = @('groupid') })
    $grupos[$g] = if ($achado.Count -gt 0) { $achado[0].groupid } else { (Invoke-ZbxApi 'hostgroup.create' @{ name = $g }).groupids[0] }
}
Write-Host "grupos: $(($grupos.Keys | Sort-Object) -join ', ')"

# --- Templates ---
$tpl = @{}
foreach ($t in 'Windows by Zabbix agent active', 'Linux by Zabbix agent active') {
    $achado = @(Invoke-ZbxApi 'template.get' @{ filter = @{ host = @($t) }; output = @('templateid') })
    if ($achado.Count -ne 1) { throw "Template '$t' não encontrado." }
    $tpl[$t] = $achado[0].templateid
}

# Números do objeto action (doc 8.0): condição 24 = metadado; operador 2 contém, 9 não casa (regex);
# operação 2 adicionar host, 4 adicionar a grupo, 6 ligar template, 9 desabilitar host,
# 10 modo de inventário (1 = automático), 13 adicionar tags.
function New-Condicao([int]$Operador, [string]$Valor) { @{ conditiontype = 24; operator = $Operador; value = $Valor } }

$acoes = @(
    @{
        name = 'Autorregistro: Windows'
        filter = @{ evaltype = 0; conditions = @(New-Condicao 2 'os=windows') }
        operations = @(
            @{ operationtype = 2 },
            @{ operationtype = 4; opgroup = @(@{ groupid = $grupos['Servidores/Windows'] }) },
            @{ operationtype = 6; optemplate = @(@{ templateid = $tpl['Windows by Zabbix agent active'] }) },
            @{ operationtype = 13; optag = @(@{ tag = 'os'; value = 'windows' }) },
            @{ operationtype = 10; opinventory = @{ inventory_mode = 1 } }
        )
    },
    @{
        name = 'Autorregistro: Linux'
        filter = @{ evaltype = 0; conditions = @(New-Condicao 2 'os=linux') }
        operations = @(
            @{ operationtype = 2 },
            @{ operationtype = 4; opgroup = @(@{ groupid = $grupos['Servidores/Linux'] }) },
            @{ operationtype = 6; optemplate = @(@{ templateid = $tpl['Linux by Zabbix agent active'] }) },
            @{ operationtype = 13; optag = @(@{ tag = 'os'; value = 'linux' }) },
            @{ operationtype = 10; opinventory = @{ inventory_mode = 1 } }
        )
    },
    @{
        name = 'Autorregistro: ambiente local'
        filter = @{ evaltype = 0; conditions = @(New-Condicao 2 'amb=local') }
        operations = @(
            @{ operationtype = 4; opgroup = @(@{ groupid = $grupos['Ambiente/Local'] }) },
            @{ operationtype = 13; optag = @(@{ tag = 'ambiente'; value = 'local' }) }
        )
    },
    @{
        name = 'Autorregistro: quarentena'
        filter = @{ evaltype = 0; conditions = @(New-Condicao 9 'os=(linux|windows)') }
        operations = @(
            @{ operationtype = 2 },
            @{ operationtype = 4; opgroup = @(@{ groupid = $grupos['Quarentena/Autorregistro'] }) },
            @{ operationtype = 9 },
            @{ operationtype = 13; optag = @(@{ tag = 'revisar'; value = 'sim' }) }
        )
    }
)

foreach ($a in $acoes) {
    $existe = @(Invoke-ZbxApi 'action.get' @{ filter = @{ name = @($a.name); eventsource = 2 }; output = @('actionid') })
    if ($existe.Count -gt 0) {
        Invoke-ZbxApi 'action.update' @{ actionid = $existe[0].actionid; status = 0; filter = $a.filter; operations = $a.operations } | Out-Null
        Write-Host "ação atualizada: $($a.name)"
    } else {
        Invoke-ZbxApi 'action.create' @{ name = $a.name; eventsource = 2; status = 0; filter = $a.filter; operations = $a.operations } | Out-Null
        Write-Host "ação criada: $($a.name)"
    }
}

# --- PSK global do autorregistro ---
$params = @{ tls_accept = $TlsAccept }
if ($TlsAccept -band 2) {
    $params['tls_psk_identity'] = $v['AUTORREG_PSK_IDENTITY']
    $params['tls_psk'] = Get-SegredoLab $script:NomePsk
}
Invoke-ZbxApi 'autoregistration.update' $params | Out-Null
Remove-Variable params
$nomes = @{ 1 = 'só sem criptografia'; 2 = 'só PSK'; 3 = 'sem criptografia e PSK' }
Write-Host "autorregistro: $($nomes[$TlsAccept]) (identidade $($v['AUTORREG_PSK_IDENTITY']))"
