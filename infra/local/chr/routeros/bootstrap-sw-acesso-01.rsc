# Primeiro acesso do sw-acesso-01 (artigo 6), rodado pelo chr-console.ps1 na console serial.
# Os marcadores {{...}} são trocados só dentro do processo (segredos de saidas\lab06\segredos.env).
# O admin NÃO é desativado aqui: isso vem depois do teste do SSH com chave (chr-ssh.ps1).
/system identity set name=sw-acesso-01
/ip dhcp-client remove [find]
/ip address add address=192.168.56.62/24 interface=ether1 comment=gerencia
/system clock set time-zone-autodetect=no time-zone-name=America/Sao_Paulo
/system ntp client set enabled=no
/user add name=esteiralab group=full password={{SENHA_DESCARTAVEL}} comment=automacao-esteiralab
/user ssh-keys add user=esteiralab key="{{CHAVE_PUBLICA}}"
/ip service disable telnet,ftp,www,www-ssl,api,api-ssl,winbox,reverse-proxy
/ip service set ssh address=192.168.56.0/24
/snmp community set [find name=public] disabled=yes
/snmp community add name={{ESTEIRALAB_SNMP_COMMUNITY}} addresses=192.168.56.21/32 security=none read-access=yes write-access=no comment=zabbix-v2c
# Usuário v3 já criado, mas DESLIGADO: o teste B7 (migração do v2c para o v3) só o liga.
/snmp community add name=zbx-monitor addresses=192.168.56.21/32 security=private authentication-protocol=SHA1 authentication-password={{ESTEIRALAB_SNMP_V3_AUTH}} encryption-protocol=AES encryption-password={{ESTEIRALAB_SNMP_V3_PRIV}} read-access=yes write-access=no comment=zabbix-v3 disabled=yes
/snmp set enabled=yes contact=esteiralab-lab location=laboratorio-local
