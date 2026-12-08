# Lab 04 (autorregistro): VMs e provisionadores deste lab. Carregado pelo infra/local/Vagrantfile.
#
# | VM         | Papel                                  | IP             | vCPU | RAM  |
# |------------|----------------------------------------|----------------|------|------|
# | srv-win-01 | Windows Server 2025 Core (avaliação)   | 192.168.56.51  | 2    | 2 GB |
# | srv-lnx-01 | Ubuntu que se registra sozinho         | 192.168.56.52  | 1    | 1 GB |
#
# As VMs novas não sobem sozinhas, e o agente só é instalado quando pedido, com a PSK vinda do
# registro do Windows pelo labs/04-zabbix-autorregistro/ps/zbx-lab.ps1:
#   vagrant up srv-lnx-01 srv-win-01                    (só o provisionamento base)
#   zbx-lab.ps1 vagrant provision srv-lnx-01 --provision-with agente
#
# Provisionadores extras:
#   agente      só quando pedido: agente 2 com autorregistro e PSK
#   clone, clone-desfazer  só quando pedido: host-01 se passando pelo srv-lnx-01 (teste B2)
#   clone-aws, falso-aws   só quando pedido (lab 05): host-01 com metadado amb=aws, direto no
#                          server, como srv-aws-01 (B2-AWS) ou falso-aws-01 (B6); desfaz com clone-desfazer

AUTORREG = File.expand_path(__dir__)

VMS_LAB04 = {
  # A Windows usa a box de avaliação (versoes.env) e o WinRM.
  "srv-win-01" => { ip: "192.168.56.51", cpus: 2, memoria: 2048, autostart: false, windows: true },
  "srv-lnx-01" => { ip: "192.168.56.52", cpus: 1, memoria: 1024, autostart: false },
}

# Agente com autorregistro. A PSK NÃO está em arquivo: o zbx-lab.ps1 a lê do registro
# do Windows e a coloca só no ambiente do processo do vagrant. Sem ela, o provisionador recusa.
AGENTE = {
  "ZABBIX_LINHA"      => V.fetch("ZABBIX_LINHA"),
  "ZABBIX_VERSAO"     => V.fetch("ZABBIX_VERSAO"),
  "ZBX_SERVER_ACTIVE" => REDE["app"],
  "ZBX_PSK_IDENTITY"  => V.fetch("AUTORREG_PSK_IDENTITY"),
  "ZBX_PSK"           => ENV.fetch("ESTEIRALAB_ZBX_AUTOREG_PSK", ""),
}
AGENTE_WIN = AGENTE.merge(
  "MSI_URL"    => V.fetch("ZABBIX_AGENT2_MSI_URL"),
  "MSI_SHA256" => V.fetch("ZABBIX_AGENT2_MSI_SHA256", ""),
)

Vagrant.configure("2") do |config|
  VMS_LAB04.each do |nome, vm|
    if vm[:windows]
      config.vm.define nome, autostart: vm.fetch(:autostart, true) do |m|
        m.vm.hostname = nome
        m.vm.network "private_network", ip: vm[:ip]
        m.vm.box = V.fetch("WINDOWS_BOX")
        m.vm.box_version = V.fetch("WINDOWS_BOX_VERSION")
        m.vm.guest = :windows
        m.vm.communicator = "winrm"
        m.vm.boot_timeout = 900            # primeiro boot de box com Sysprep é lento
        m.winrm.retry_limit = 30
        m.winrm.retry_delay = 10
        m.vm.provider "virtualbox" do |vb|
          vb.name   = "#{PREFIXO_VM}#{nome}"
          vb.memory = vm[:memoria]
          vb.cpus   = vm[:cpus]
          vb.gui    = false
          vb.customize ["modifyvm", :id, "--audio-driver", "none"]
          vb.customize ["modifyvm", :id, "--usb", "off"]
        end
        m.vm.provision "base", type: "shell", path: "provision/base-windows.ps1"
        m.vm.provision "agente", type: "shell", run: "never", path: "#{AUTORREG}/win/agente-windows.ps1",
          upload_path: "C:/Windows/Temp/esteiralab-agente.ps1",
          env: AGENTE_WIN.merge("ZBX_HOSTNAME" => nome, "ZBX_METADATA" => "os=windows;amb=local")
      end
    else
      vm_ubuntu(config, nome, vm) do |m|
        # Confere que a PSK chega ao provisionador (só o tamanho; nada é gravado nem mostrado).
        m.vm.provision "psk-teste", type: "shell", run: "never", env: { "ZBX_PSK" => AGENTE["ZBX_PSK"] },
          inline: 'echo "[esteiralab:psk-teste] PSK recebida: ${#ZBX_PSK} caracteres"; [[ "$ZBX_PSK" =~ ^[0-9a-f]{64}$ ]] && echo "[esteiralab:psk-teste] formato ok"'
        m.vm.provision "agente", type: "shell", run: "never", path: "#{AUTORREG}/vm/agente-linux.sh",
          upload_path: "/tmp/esteiralab-agente.sh",
          env: AGENTE.merge("ZBX_HOSTNAME" => nome, "ZBX_METADATA" => "os=linux;amb=local")
      end
    end
  end

  # host-01 (VM do lab 01, definida no Vagrantfile): o Vagrant junta esta definição com a de lá.
  config.vm.define "host-01" do |m|
    # Teste B2: o host-01 se apresenta como srv-lnx-01 (a "imagem clonada"). O modo passivo
    # dele (host-01 do lab 01) continua atendendo o server; clone-desfazer volta tudo.
    m.vm.provision "clone", type: "shell", run: "never", path: "#{AUTORREG}/vm/agente-linux.sh",
      upload_path: "/tmp/esteiralab-agente.sh",
      env: AGENTE.merge("ZBX_HOSTNAME" => "srv-lnx-01", "ZBX_METADATA" => "os=linux;amb=local",
                        "ZBX_SERVER_PASSIVE" => REDE["app"])
    m.vm.provision "clone-desfazer", type: "shell", run: "never", path: "#{AUTORREG}/vm/agente-linux.sh",
      upload_path: "/tmp/esteiralab-agente.sh", env: { "ACAO" => "desfazer" }
    # Lab 05: o mesmo metadado da AWS, mas direto no server (sem o proxy).
    { "clone-aws" => "srv-aws-01", "falso-aws" => "falso-aws-01" }.each do |prov, nome_aws|
      m.vm.provision prov, type: "shell", run: "never", path: "#{AUTORREG}/vm/agente-linux.sh",
        upload_path: "/tmp/esteiralab-agente.sh",
        env: AGENTE.merge("ZBX_HOSTNAME" => nome_aws, "ZBX_METADATA" => "os=linux;amb=aws",
                          "ZBX_SERVER_PASSIVE" => REDE["app"])
    end
  end
end
