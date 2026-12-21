# Lab 12 (grupos de proxy no Zabbix 8): dois proxies 8.0.0 ativos (SQLite3) num grupo e uma VM com o
# agent2 dos 24 hosts de teste. Carregado pelo infra/local/Vagrantfile. Nenhuma sobe sozinha.
# O Zabbix entra pelos scripts de labs/12-zabbix-grupos-de-proxy (vm/proxy-instalar.sh e
# vm/agente-instalar.sh):
#   vagrant up gp-proxy-01 gp-proxy-02 gp-agente
#
# | VM          | Papel                         | IP            | vCPU | RAM    |
# |-------------|-------------------------------|---------------|------|--------|
# | gp-proxy-01 | proxy 8.0.0 ativo, SQLite3    | 192.168.56.61 | 1    | 768 MB |
# | gp-proxy-02 | proxy 8.0.0 ativo, SQLite3    | 192.168.56.62 | 1    | 768 MB |
# | gp-agente   | agent2 8.0.0 (hosts l12-)     | 192.168.56.63 | 1    | 512 MB |
VMS_LAB12 = {
  "gp-proxy-01" => { ip: "192.168.56.61", cpus: 1, memoria: 768,  autostart: false },
  "gp-proxy-02" => { ip: "192.168.56.62", cpus: 1, memoria: 768,  autostart: false },
  "gp-agente"   => { ip: "192.168.56.63", cpus: 1, memoria: 512,  autostart: false },
}

Vagrant.configure("2") do |config|
  # Só o provisionador base (sem o dr-arquivos): como estava antes de a definição sair do Vagrantfile.
  VMS_LAB12.each do |nome, vm|
    config.vm.define nome, autostart: false do |m|
      m.vm.hostname = nome
      m.vm.network "private_network", ip: vm[:ip]
      m.vm.provider "virtualbox" do |vb|
        vb.name   = "#{PREFIXO_VM}#{nome}"
        vb.memory = vm[:memoria]
        vb.cpus   = vm[:cpus]
        vb.gui    = false
        vb.customize ["modifyvm", :id, "--audio-driver", "none"]
        vb.customize ["modifyvm", :id, "--usb", "off"]
      end
      m.vm.provision "base", type: "shell", path: "provision/base.sh", env: { "TZ_LAB" => V.fetch("TZ") }
    end
  end
end
