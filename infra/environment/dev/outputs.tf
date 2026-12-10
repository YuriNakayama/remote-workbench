output "public_ip" {
  value = module.devbox.public_ip
}

output "ssh_command" {
  value = module.devbox.ssh_command
}

output "init_log" {
  description = "初期化の進み具合の確認"
  value       = "sudo tail -f /var/log/devbox-init.log"
}
