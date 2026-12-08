<#
.SYNOPSIS
  Artigo 2, parte 1: prepara o backup por pull sobre as VMs do artigo 1.

.DESCRIPTION
  Precisa das quatro VMs no ar (zabbix-db, zabbix-app, host-01 e zabbix-bkp). Faz:
    1. copia os scripts de DR para zabbix-db, zabbix-app e host-01 (/opt/esteiralab-dr);
    2. cria o papel só de leitura zbx_bckp na zabbix-db e leva a senha até o bkp
       (scp -3, sem passar pelo disco do Windows). A senha é a de laboratório (LAB_SENHA do lab.env);
    3. instala a chave pública do bkp nas origens, com acesso só de leitura (rrsync);
    4. liga o timer de backup no bkp e roda o primeiro ciclo;
    5. instala o contador do RPO no host-01;
    6. faz o teste de restauração (banco zabbix_teste) com o dump mais novo.

  Antes do passo 5, crie no frontend o item trapper "dr.contador" no host-01
  (veja o README). Nada aqui destrói VM.

.EXAMPLE
  .\dr-preparar.ps1      (as saídas vão para saidas\artigo-02, na raiz do repositório)
#>
param(
    [string]$Saida = '',   # padrão: <raiz do repositório>\saidas\artigo-02
    [switch]$PularTesteRestauracao
)
. (Join-Path $PSScriptRoot 'comum.ps1')
Initialize-Saida (Get-LabSaida 'artigo-02' $Saida)
$v = Get-Versoes
$senha = Get-SenhaLab   # senha de laboratório (lab.env); nunca é mostrada

Write-Marco 'preparar-inicio'
Assert-VmsNoAr @('zabbix-db', 'zabbix-app', 'host-01', 'zabbix-bkp')

# 1. Scripts nas VMs que vieram do artigo 1
foreach ($vm in @('zabbix-db', 'zabbix-app', 'host-01')) {
    Invoke-Vagrant @('provision', $vm, '--provision-with', 'dr-arquivos')
    Invoke-NaVm $vm 'sudo bash /tmp/esteiralab-dr/instalar.sh'
}
Write-Marco 'scripts-instalados'

# 2. Papel de backup e senha até o bkp
Invoke-NaVm 'zabbix-db' "sudo LAB_SENHA='$senha' BKP_IP=192.168.56.23 /opt/esteiralab-dr/papel-backup.sh"
Copy-EntreVms -De 'zabbix-db' -Origem '/home/vagrant/.zbx_bckp.senha' -Para 'zabbix-bkp' -Destino '/home/vagrant/.zbx_bckp.senha'
Invoke-NaVm 'zabbix-db' 'shred -u /home/vagrant/.zbx_bckp.senha'
Write-Marco 'papel-backup'

# 3. Origens com a chave do bkp (só leitura)
$chave = Get-ChavePublicaBkp
Invoke-NaVm 'zabbix-db'  "sudo BKP_PUBKEY='$chave' /opt/esteiralab-dr/origem-backup.sh banco"
Invoke-NaVm 'zabbix-app' "sudo BKP_PUBKEY='$chave' /opt/esteiralab-dr/origem-backup.sh app"
Write-Marco 'origens-prontas'

# 4. Timer no bkp e primeiro ciclo
Invoke-NaVm 'zabbix-bkp' 'sudo /opt/esteiralab-dr/bkp-senha.sh'
Invoke-NaVm 'zabbix-bkp' 'sudo systemctl start esteiralab-bkp.service; sudo tail -n 4 /srv/backup/backup.csv'
Write-Marco 'primeiro-backup'

# 5. Contador do RPO
$cmd = "sudo APP_IP=192.168.56.21 ZABBIX_LINHA=$($v.ZABBIX_LINHA) ZABBIX_VERSAO=$($v.ZABBIX_VERSAO) /opt/esteiralab-dr/contador-instalar.sh"
Invoke-NaVm 'host-01' $cmd
Write-Marco 'contador-ligado'

# 6. Teste de restauração
if (-not $PularTesteRestauracao) {
    Invoke-NaVm 'zabbix-bkp' 'sudo /opt/esteiralab-dr/bkp-preparar-restauracao.sh banco'
    Invoke-NaVm 'zabbix-db' 'rm -rf /home/vagrant/restauracao'
    Copy-EntreVms -De 'zabbix-bkp' -Origem '/home/vagrant/restauracao' -Para 'zabbix-db' -Destino '/home/vagrant/' -Recursivo
    Invoke-NaVm 'zabbix-db' 'sudo /opt/esteiralab-dr/teste-restauracao.sh /home/vagrant/restauracao'
    Invoke-NaVm 'zabbix-db' 'rm -rf /home/vagrant/restauracao'
    Invoke-NaVm 'zabbix-bkp' 'sudo rm -rf /home/vagrant/restauracao'
    Write-Marco 'teste-restauracao-ok'
}

Write-Marco 'preparar-fim'
Write-Host "Pronto. Deixe o backup rodar pelo menos 45 minutos (3 ciclos) antes do dr-validar.ps1 -Fase antes." -ForegroundColor Green
