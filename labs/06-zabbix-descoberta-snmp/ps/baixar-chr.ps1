<#
.SYNOPSIS
  Baixa a imagem oficial do MikroTik CHR (VirtualBox), confere o SHA256 e extrai o .vdi.

.DESCRIPTION
  O endereço e o SHA256 estão em versoes.env (CHR_URL, CHR_SHA256); o SHA256 é o que a MikroTik publica
  no arquivo .sha256 ao lado da imagem. O repositório não redistribui a imagem (licença da MikroTik).
  Saída: saidas\lab06\imagem\chr-<versão>.vdi. Se o arquivo já existe e confere, não baixa de novo.

.EXAMPLE
  .\baixar-chr.ps1
#>
. "$PSScriptRoot\lab06-comum.ps1"
$v = Get-Versoes
$pasta = Join-Path $script:Saida 'imagem'
if (-not (Test-Path $pasta)) { New-Item -ItemType Directory -Path $pasta | Out-Null }
$zip = Join-Path $pasta "chr-$($v['CHR_VERSAO']).vdi.zip"
$vdi = Join-Path $pasta "chr-$($v['CHR_VERSAO']).vdi"
if (Test-Path $vdi) { "ok: $vdi já existe"; return }
if (-not (Test-Path $zip)) {
    "baixando $($v['CHR_URL'])"
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -UseBasicParsing -Uri $v['CHR_URL'] -OutFile $zip -TimeoutSec 600
}
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
if ($hash -ne $v['CHR_SHA256'].ToLowerInvariant()) {
    Remove-Item -LiteralPath $zip -Force
    throw "SHA256 do download não confere com o de versoes.env (esperado $($v['CHR_SHA256']), veio $hash). Arquivo apagado."
}
"SHA256 confere ($hash)"
Expand-Archive -LiteralPath $zip -DestinationPath $pasta -Force
if (-not (Test-Path $vdi)) { throw "A extração não gerou $vdi (confira a pasta $pasta)." }
"ok: $vdi ($([math]::Round((Get-Item $vdi).Length / 1MB)) MB)"
