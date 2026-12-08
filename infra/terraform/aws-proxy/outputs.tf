output "ip_publico" {
  description = "IP público da EC2 do proxy (o endereço do proxy no server)."
  value       = aws_instance.proxy.public_ip
}

output "ip_privado_proxy" {
  description = "IP privado do proxy: o ServerActive dos agentes da VPC (artigo 5)."
  value       = aws_instance.proxy.private_ip
}

output "instancia_id" {
  description = "ID da instância do proxy."
  value       = aws_instance.proxy.id
}

output "agentes" {
  description = "Agentes do artigo 5: IP privado (SSH pela ponte) e ID de cada instância."
  value = {
    for nome, i in aws_instance.agente : nome => {
      ip_privado = i.private_ip
      id         = i.id
    }
  }
}

output "ami" {
  description = "AMI usada (vai para o TESTADO-EM)."
  value       = "${data.aws_ami.ubuntu.id} (${data.aws_ami.ubuntu.name})"
}

output "comando_ssh" {
  description = "SSH na EC2 do proxy (porta 22 aberta só para o IP de casa)."
  value       = "ssh -i <chave privada> ubuntu@${aws_instance.proxy.public_ip}"
}
