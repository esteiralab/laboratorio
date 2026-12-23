# Lab 13 (ClickHouse como histórico no Zabbix 8): uma VM com o ClickHouse, ao lado do zabbix-app e do
# zabbix-db do lab 01. Carregado pelo infra/local/Vagrantfile. Não sobe sozinha:
#   vagrant up ch-historico
# O ClickHouse entra pelos scripts de labs/13-zabbix-clickhouse-historico (ps/ch-instalar.ps1).
#
# | VM            | Papel                           | IP            | vCPU | RAM  |
# |---------------|---------------------------------|---------------|------|------|
# | ch-historico  | ClickHouse (histórico do Zabbix) | 192.168.56.71 | 2    | 3 GB |
VMS_LAB13 = {
  "ch-historico" => { ip: "192.168.56.71", cpus: 2, memoria: 3072, autostart: false },
}

Vagrant.configure("2") do |config|
  # vm_ubuntu (Vagrantfile): rede, VirtualBox e o provisionador base (MOTD e marcador /etc/esteiralab-lab).
  VMS_LAB13.each do |nome, vm|
    vm_ubuntu(config, nome, vm)
  end
end
