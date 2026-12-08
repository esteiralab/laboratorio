<#
.SYNOPSIS
  Plano B do artigo 4: todos os passos que usam o token ou a PSK, num comando só.

.DESCRIPTION
  Só é usado se a automação não puder ler os segredos do registro (por exemplo, se a permissão
  automática de uma ferramenta barrar o zbx-lab.ps1). Quem tem acesso roda isto uma vez; o resto do
  laboratório segue sem segredo (medição por SQL; exclusões de host pelo frontend).

  1. configurar-autorregistro.ps1 (grupos, ações e PSK global, só PSK);
  2. agente no srv-lnx-01 e no srv-win-01 (provisionador "agente", com a PSK no ambiente do vagrant).
  As VMs precisam estar ligadas (vagrant up zabbix-db zabbix-app srv-lnx-01 srv-win-01).
#>
. "$PSScriptRoot\zbx-comum.ps1"
Initialize-Saida
Write-Marco 'aplicar-segredos-inicio'
& (Join-Path $PSScriptRoot 'configurar-autorregistro.ps1') -TlsAccept 2
foreach ($vm in 'srv-lnx-01', 'srv-win-01') {
    $out = Invoke-Vagrant @('provision', $vm, '--provision-with', 'agente') -ComPsk -Saida
    [IO.File]::WriteAllText((Join-Path $script:Saida "aplicar-segredos-$vm.txt"), $out, $script:Utf8)
    ($out -split "`n" | Where-Object { $_ -match 'T0=|ERRO|serviço:' }) -join "`n"
}
Write-Marco 'aplicar-segredos-fim'
'FIM.'
