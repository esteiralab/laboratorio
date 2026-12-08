<#
Vagrant do laboratório com o vínculo das VMs numa pasta à sua escolha (opcional).
  .\vagrant-lab.ps1 status
  .\vagrant-lab.ps1 up zabbix-db
  .\vagrant-lab.ps1 ssh zabbix-db -c hostname

Para quê: quem mantém várias cópias do repositório no mesmo computador (clones ou worktrees do Git)
quer que todas enxerguem as mesmas VMs. O vínculo (a pasta .vagrant, com o id de cada VM no
VirtualBox e a chave SSH) fica então numa pasta fixa, fora do repositório, e remover uma cópia não
apaga o vínculo. Defina a pasta na variável ESTEIRALAB_VAGRANT_DOTFILE (ou no lab.env, ou na variável
de ambiente de usuário do Windows), por exemplo C:\vms\esteiralab\.vagrant.

Sem essa variável, o script só chama o vagrant comum, com o .vagrant padrão em infra\local. Quem tem
uma cópia só do repositório não precisa deste script.

A variável VAGRANT_DOTFILE_PATH vale só neste processo e volta ao valor anterior no fim.

Trava "um laboratório ligado por vez" (scripts\lib\trava-lab.ps1): com o vínculo fora do repositório,
up, reload e resume gravam LAB-EM-USO.json ao lado da pasta do vínculo e recusam (saída 3) se outra
cópia do repositório estiver com VM do laboratório ligada. halt, suspend e destroy liberam a trava
quando nenhuma VM fica ligada.
#>
. (Join-Path $PSScriptRoot '..\..\scripts\lib\lab-env.ps1')
. (Join-Path $PSScriptRoot '..\..\scripts\lib\trava-lab.ps1')
$comando = @($args | Where-Object { -not "$_".StartsWith('-') } | Select-Object -First 1) -join ''
if (-not (Invoke-LabTravaAntes -Comando $comando)) { exit 3 }
$vinculo = Get-LabValor -Nome 'ESTEIRALAB_VAGRANT_DOTFILE' -Opcional
$anterior = $env:VAGRANT_DOTFILE_PATH
if ($vinculo) { $env:VAGRANT_DOTFILE_PATH = $vinculo }
Push-Location $PSScriptRoot
try {
  & vagrant @args
  $codigo = $LASTEXITCODE
} finally {
  Pop-Location
  $env:VAGRANT_DOTFILE_PATH = $anterior
}
Invoke-LabTravaDepois -Comando $comando
exit $codigo
