output "node_public_ips" {
  description = "Public IP setiap node untuk koneksi SSH dan inventory Ansible."
  value = {
    for name, instance in aws_instance.k3s_node :
    name => instance.public_ip
  }
}

output "node_private_ips" {
  description = "Private IP setiap node untuk komunikasi internal k3s."
  value = {
    for name, instance in aws_instance.k3s_node :
    name => instance.private_ip
  }
}

output "nodeport_urls" {
  description = "URL NodePort demo pada setiap node."
  value = {
    for name, instance in aws_instance.k3s_node :
    name => "http://${instance.public_ip}:30080"
  }
}
