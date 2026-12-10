output "instance_name" {
  value = aws_lightsail_instance.this.name
}

output "public_ip" {
  value = aws_lightsail_instance.this.public_ip_address
}

output "ssh_command" {
  description = "Tailscale 参加後はホスト名で接続できる（tailscale ssh も可）"
  value       = "ssh ${var.dev_user}@${var.name}"
}
