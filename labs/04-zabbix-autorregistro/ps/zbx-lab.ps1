<#
.SYNOPSIS
  Invólucro do lab 04: usa o token da API e a PSK do autorregistro só dentro deste processo.

.DESCRIPTION
  Os dois segredos ficam no registro do Windows, em variáveis de usuário (veja zbx-comum.ps1). Este
  script os lê na hora, entrega ao programa e não os mostra em lugar nenhum. É o mesmo molde do
  aws-lab.ps1 do lab 03.

  checar                         diz se os dois segredos existem e o tamanho deles (nunca o valor)
  api <método> [json|arquivo]    chama a API com o token; imprime o resultado em JSON
  vagrant <args>                 roda o vagrant em infra\local com a PSK no ambiente do processo

.EXAMPLE
  .\zbx-lab.ps1 checar
  .\zbx-lab.ps1 api host.get '{"countOutput": true}'
  .\zbx-lab.ps1 vagrant provision srv-lnx-01 --provision-with agente
#>
param(
    [Parameter(Mandatory, Position = 0)][ValidateSet('checar', 'api', 'vagrant')][string]$Modo,
    [Parameter(Position = 1, ValueFromRemainingArguments)][string[]]$Argumentos
)
. "$PSScriptRoot\zbx-comum.ps1"

switch ($Modo) {
    'checar' {
        foreach ($n in $script:NomeToken, $script:NomePsk, $script:NomePskProxy,
                       $script:NomeSnmpCommunity, $script:NomeSnmpV3Auth, $script:NomeSnmpV3Priv) {
            $v = Get-LabValor -Nome $n -Opcional
            if ($v) { "{0}: presente ({1} caracteres)" -f $n, $v.Length } else { "{0}: AUSENTE" -f $n }
        }
        Remove-Variable v -ErrorAction SilentlyContinue
    }
    'api' {
        if (-not $Argumentos -or $Argumentos.Count -lt 1) { throw 'Uso: zbx-lab.ps1 api <método> [json ou arquivo .json]' }
        $params = @{}
        if ($Argumentos.Count -ge 2) {
            $texto = if (Test-Path -LiteralPath $Argumentos[1]) { [IO.File]::ReadAllText($Argumentos[1]) } else { $Argumentos[1] }
            $params = $texto | ConvertFrom-Json
        }
        Invoke-ZbxApi -Metodo $Argumentos[0] -Params $params | ConvertTo-Json -Depth 20
    }
    'vagrant' {
        if (-not $Argumentos) { throw 'Uso: zbx-lab.ps1 vagrant <argumentos do vagrant>' }
        Invoke-Vagrant -Argumentos $Argumentos -ComPsk
    }
}
