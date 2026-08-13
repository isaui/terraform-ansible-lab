output "server_public_ips" {
  description = "Public IP setiap Docker host untuk inventory Ansible."
  value = {
    for name, instance in aws_instance.docker_host : name => instance.public_ip
  }
}

output "server_urls" {
  description = "HTTP URL setiap Docker host setelah container berjalan."
  value = {
    for name, instance in aws_instance.docker_host : name => "http://${instance.public_ip}"
  }
}
