<#
.SYNOPSIS
  Quando o IP público de casa muda: atualiza o security group e o Server= do proxy.

.DESCRIPTION
  Sintoma: o proxy-aws aparece como "não visto" no Zabbix e a conexão do server até a
  10051 da EC2 não abre (o security group recusa o IP novo).

  1. Descobre o IP público atual (https://checkip.amazonaws.com).
  2. Reaplica o OpenTofu com -var meu_ip_cidr=<novo>/32. Só as regras do security group
     mudam: a instância tem lifecycle { ignore_changes = [user_data] } (artigo 5). Sem isso,
     o IP de casa dentro do user_data faria o provider parar e religar a EC2, que ganharia
     outro IP público.
  3. Por SSH (a 22 já aceita o IP novo), grava o IP em /etc/esteiralab-proxy.env e roda o
     proxy-configurar.sh, que reescreve o Server= e reinicia o proxy (a PSK fica a mesma).
  4. Confere que o IP público do proxy não mudou e lembra de olhar o proxy-aws no Zabbix.

  A saída do tofu (que mostra o IP de casa e o da EC2) vai para um arquivo na pasta do
  artigo, e não para a tela. Na tela, os IPs aparecem só com o último número.

.PARAMETER Pasta
  Pasta de saídas do artigo (estado, dados do tofu, known_hosts, logs). Padrão: saidas\artigo-03
  na raiz do repositório (a pasta saidas\ o Git ignora).

.PARAMETER ArquivoVars
  Arquivo .tfvars com as outras variáveis do artigo (artigo 5: agentes_linux, artigo,
  trava_horas). Sem ele, um apply do artigo 5 apagaria os agentes. Não ponha IP nem segredo nele.

.EXAMPLE
  .\labs\03-zabbix-proxy-aws\ps\atualizar-ip-casa.ps1 -ChavePrivada $HOME\.ssh\esteiralab-proxy

.EXAMPLE
  .\labs\03-zabbix-proxy-aws\ps\atualizar-ip-casa.ps1 -ChavePrivada $HOME\.ssh\esteiralab-proxy `
      -Pasta .\saidas\artigo-05 -ArquivoVars .\saidas\artigo-05\artigo-05.tfvars
#>
param(
    [Parameter(Mandatory)][string]$ChavePrivada,
    [string]$ChavePublica = "$ChavePrivada.pub",
    [string]$Pasta,
    [string]$ArquivoVars
)
$ErrorActionPreference = 'Stop'
$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $raiz 'scripts\lib\lab-env.ps1')   # Get-LabSaida
if (-not $Pasta) { $Pasta = Get-LabSaida 'artigo-03' }
$awsLab = Join-Path $PSScriptRoot 'aws-lab.ps1'
$tf = Join-Path $raiz 'infra\terraform\aws-proxy'
$dados = Join-Path $Pasta 'tofu-dados'
$log = Join-Path $Pasta ("atualizar-ip-casa-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$knownHosts = Join-Path $Pasta 'ssh\known_hosts'
if (-not (Test-Path (Split-Path $knownHosts))) { New-Item -ItemType Directory -Path (Split-Path $knownHosts) | Out-Null }
function Hide-Ip([string]$Ip) { return ($Ip -replace '^\d+\.\d+\.\d+\.', 'x.x.x.') }
$inicio = Get-Date

$ip = (& curl.exe -s --max-time 10 https://checkip.amazonaws.com).Trim()
if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw 'IP público de casa em formato inesperado.' }
Write-Host "IP de casa agora: $(Hide-Ip $ip)"

$ipAntes = (& $awsLab tofu "-chdir=$tf" output -raw ip_publico -DadosTofu $dados 2>$null)
$vars = @("-var=meu_ip_cidr=$ip/32", "-var=chave_publica_ssh=$($ChavePublica -replace '\\', '/')")
if ($ArquivoVars) { $vars += "-var-file=$ArquivoVars" }
& $awsLab tofu "-chdir=$tf" apply -input=false -auto-approve -no-color @vars -DadosTofu $dados *> $log
if ($LASTEXITCODE -ne 0) { throw "tofu apply saiu com código $LASTEXITCODE (veja $log)" }
$resumo = Select-String -Path $log -Pattern '^Apply complete' | Select-Object -Last 1
Write-Host "tofu: $($resumo.Line)"

$ipEc2 = (& $awsLab tofu "-chdir=$tf" output -raw ip_publico -DadosTofu $dados).Trim()
if ($LASTEXITCODE -ne 0 -or -not $ipEc2) { throw 'Não consegui ler o IP da EC2 (tofu output).' }
if ($ipAntes -and ($ipAntes.Trim() -ne $ipEc2)) {
    Write-Warning "O IP público do proxy MUDOU ($(Hide-Ip $ipAntes.Trim()) -> $(Hide-Ip $ipEc2)): a instância foi religada. Atualize o endereço do proxy no Zabbix (Administração > Proxies)."
}

# O script vai em base64: no PowerShell 5.1, aspas dentro de argumento de programa nativo quebram.
$conf = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\vm\proxy-configurar.sh')) -replace "`r", ''
$script = "sed -i -E 's/^IP_CASA=.*/IP_CASA=$ip/' /etc/esteiralab-proxy.env`n" + $conf
$b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($script))
& ssh.exe -i $ChavePrivada -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$knownHosts" `
    "ubuntu@$ipEc2" "echo $b64 | base64 -d | sudo bash" *>> $log
if ($LASTEXITCODE -ne 0) { throw "Configuração do proxy por SSH falhou ($LASTEXITCODE; veja $log)." }

Write-Host ("Pronto em {0:N0} s. Confira em Administração > Proxies se o proxy-aws volta a ser visto em poucos segundos." -f ((Get-Date) - $inicio).TotalSeconds)
