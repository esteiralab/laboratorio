<#
.SYNOPSIS
  Artigo 2: reconstrói a VM destruída e restaura a partir da zabbix-bkp, marcando
  cada fase no tempos.csv (base do RTO).

.DESCRIPTION
  Nos dois casos o timer de backup fica pausado do começo ao fim.
  -Vm zabbix-db (cenário A):
    para o zabbix-server no app (prazo de 60 s e SIGKILL) -> vagrant up com a
    reinstalação automatizada (provisionador "banco") -> leva o backup mais novo do bkp
    para a VM nova (scp -3)
    -> restaura papéis e banco -> refaz a origem do backup -> sobe o zabbix-server
    e espera o "server #0 started".
  -Vm zabbix-app (variante B):
    vagrant up com a reinstalação automatizada (provisionador "app", versão exata)
    -> leva a configuração do bkp -> aplica e sobe os serviços -> espera o server
    e o frontend responderem sem o assistente de instalação.

.EXAMPLE
  .\dr-reconstruir.ps1 -Vm zabbix-db
#>
param(
    [Parameter(Mandatory)][ValidateSet('zabbix-db', 'zabbix-app')][string]$Vm,
    [string]$Saida = '',   # padrão: <raiz do repositório>\saidas\artigo-02
    [int]$EsperaMaxSegundos = 600
)
. (Join-Path $PSScriptRoot 'comum.ps1')
Initialize-Saida (Get-LabSaida 'artigo-02' $Saida)

# Quantas vezes o log do server já registrou a subida (0 se o log não existe).
function Get-ContagemInicios {
    $t = (Get-SaidaDaVm 'zabbix-app' 'sudo grep -c -F ''server #0 started'' /var/log/zabbix/zabbix_server.log 2>/dev/null || true').Trim()
    if ($t -match '^\d+$') { return [int]$t } else { return 0 }
}

function Wait-ServidorNoAr {
    param([int]$LinhasAntes)
    $fim = (Get-Date).AddSeconds($EsperaMaxSegundos)
    while ((Get-Date) -lt $fim) {
        if ((Get-ContagemInicios) -gt $LinhasAntes) { return }
        Start-Sleep -Seconds 3
    }
    throw "O zabbix-server não registrou 'server #0 started' em $EsperaMaxSegundos s."
}

if ((Get-EstadoVm 'zabbix-bkp') -ne 'running') { throw 'A zabbix-bkp precisa estar no ar (é dela que vem o backup).' }
$chave = Get-ChavePublicaBkp
Write-Marco 'reconstrucao-inicio' $Vm

# Durante o DR o backup fica pausado: um ciclo no meio da restauração copiaria um banco
# vazio ou pela metade e ele viraria o "mais recente" (execução de 2026-11-24).
Invoke-NaVm 'zabbix-bkp' 'sudo systemctl stop esteiralab-bkp.timer'
Write-Marco 'backup-pausado'

if ($Vm -eq 'zabbix-db') {
    # O cache do server tem IDs e valores mais novos que o backup: ele para antes de restaurar.
    # Com o banco fora, "systemctl stop" não termina (a unidade tem TimeoutStopSec=infinity):
    # prazo de 60 s e, passando disso, SIGKILL. Feito antes do vagrant up, para não somar tempo.
    Invoke-NaVm 'zabbix-app' 'sudo timeout 60 systemctl stop zabbix-server || sudo systemctl kill -s SIGKILL zabbix-server; systemctl is-active zabbix-server || true'
    Write-Marco 'server-parado'

    Invoke-Vagrant @('up', 'zabbix-db', '--provision-with', 'base,dr-arquivos,banco')
    Write-Marco 'vm-pronta' 'zabbix-db reinstalada'

    Invoke-NaVm 'zabbix-bkp' 'sudo /opt/esteiralab-dr/bkp-preparar-restauracao.sh banco'
    Copy-EntreVms -De 'zabbix-bkp' -Origem '/home/vagrant/restauracao' -Para 'zabbix-db' -Destino '/home/vagrant/' -Recursivo
    Write-Marco 'backup-transferido'

    Invoke-NaVm 'zabbix-db' 'sudo /opt/esteiralab-dr/restaurar-banco.sh /home/vagrant/restauracao'
    Write-Marco 'banco-restaurado'

    $inicios = Get-ContagemInicios
    Invoke-NaVm 'zabbix-app' 'sudo systemctl start zabbix-server'
    Wait-ServidorNoAr -LinhasAntes $inicios
    Write-Marco 'servidor-no-ar' 'fim do RTO do cenário A'

    # Depois do RTO: volta a ser origem do backup e o bkp esquece a chave SSH antiga.
    Invoke-NaVm 'zabbix-db' "sudo BKP_PUBKEY='$chave' /opt/esteiralab-dr/origem-backup.sh banco"
    Invoke-NaVm 'zabbix-bkp' 'sudo -u esteiralab-bkp ssh-keygen -q -R 192.168.56.22 || true'
    Invoke-NaVm 'zabbix-db' 'rm -rf /home/vagrant/restauracao'
}
else {
    Invoke-Vagrant @('up', 'zabbix-app', '--provision-with', 'base,dr-arquivos,app')
    Write-Marco 'vm-pronta' 'zabbix-app reinstalada'

    Invoke-NaVm 'zabbix-bkp' 'sudo /opt/esteiralab-dr/bkp-preparar-restauracao.sh app'
    Copy-EntreVms -De 'zabbix-bkp' -Origem '/home/vagrant/restauracao' -Para 'zabbix-app' -Destino '/home/vagrant/' -Recursivo
    Write-Marco 'backup-transferido'

    $inicios = Get-ContagemInicios
    Invoke-NaVm 'zabbix-app' 'sudo /opt/esteiralab-dr/restaurar-app.sh /home/vagrant/restauracao'
    Write-Marco 'config-aplicada'
    Wait-ServidorNoAr -LinhasAntes $inicios
    Write-Marco 'servidor-no-ar'

    # Frontend sem o assistente: a raiz não pode redirecionar para setup.php.
    $fim = (Get-Date).AddSeconds($EsperaMaxSegundos)
    $ok = $false
    while (-not $ok -and (Get-Date) -lt $fim) {
        try {
            $r = Invoke-WebRequest -Uri 'http://192.168.56.21/' -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 5
            $ok = ($r.StatusCode -eq 200) -and ($r.Content -notmatch 'setup\.php')
        } catch { Start-Sleep -Seconds 3 }
    }
    if (-not $ok) { throw 'O frontend não respondeu (ou caiu no assistente) dentro do tempo.' }
    Write-Marco 'frontend-ok' 'fim do RTO da variante B'

    Invoke-NaVm 'zabbix-app' "sudo BKP_PUBKEY='$chave' /opt/esteiralab-dr/origem-backup.sh app"
    Invoke-NaVm 'zabbix-bkp' 'sudo -u esteiralab-bkp ssh-keygen -q -R 192.168.56.21 || true'
    Invoke-NaVm 'zabbix-app' 'rm -rf /home/vagrant/restauracao'
}

Invoke-NaVm 'zabbix-bkp' 'sudo rm -rf /home/vagrant/restauracao'
Invoke-NaVm 'zabbix-bkp' 'sudo systemctl start esteiralab-bkp.timer'
Write-Marco 'backup-religado'
Write-Marco 'reconstrucao-fim' $Vm
$alvo = if ($Vm -eq 'zabbix-db') { 'servidor-no-ar' } else { 'frontend-ok' }
Write-Host ("RTO (desastre -> {0}): {1} s. Agora: .\dr-validar.ps1 -Fase depois -Cenario {2}" -f `
    $alvo, (Get-Duracao 'desastre' $alvo), $(if ($Vm -eq 'zabbix-db') { 'A' } else { 'B' })) -ForegroundColor Green
