module "devbox" {
  source = "../../module/devbox"

  name                   = var.name
  availability_zone      = var.availability_zone
  blueprint_id           = var.blueprint_id
  bundle_id              = var.bundle_id
  data_disk_size_gb      = var.data_disk_size_gb
  dev_user               = var.dev_user
  mac_project_root       = var.mac_project_root
  ssh_public_key         = file(pathexpand(var.ssh_public_key_path))
  tailscale_auth_key     = var.tailscale_auth_key
  ssh_allowed_cidrs      = var.ssh_allowed_cidrs
  enable_browser_ssh     = var.enable_browser_ssh
  auto_snapshot_time_utc = var.auto_snapshot_time_utc
}
