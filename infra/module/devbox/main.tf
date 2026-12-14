resource "aws_lightsail_key_pair" "this" {
  name       = "${var.name}-key"
  public_key = var.ssh_public_key
}

resource "aws_lightsail_instance" "this" {
  name              = var.name
  availability_zone = var.availability_zone
  blueprint_id      = var.blueprint_id
  bundle_id         = var.bundle_id
  key_pair_name     = aws_lightsail_key_pair.this.name

  # 初回起動時だけ実行される。変更しても既存インスタンスには反映されないため、
  # 作り直したいときは: terraform apply -replace=module.devbox.aws_lightsail_instance.this
  user_data = templatefile("${path.module}/templates/user_data.sh.tftpl", {
    init_script = templatefile("${path.module}/templates/devbox-init.sh.tftpl", {
      hostname           = var.name
      dev_user           = var.dev_user
      tailscale_auth_key = var.tailscale_auth_key
      data_mount         = "/data"
      data_disk_label    = "devdata"
      mac_project_root   = var.mac_project_root
      agent_start_script = file("${path.module}/templates/agent-start.sh")
    })
  })

  add_on {
    type          = "AutoSnapshot"
    snapshot_time = var.auto_snapshot_time_utc
    status        = "Enabled"
  }

  lifecycle {
    # Tailscale キーの更新などで意図せず作り直されないようにする
    ignore_changes = [user_data]
  }
}

# 作業データ用ディスク。インスタンスを作り直しても残る
resource "aws_lightsail_disk" "data" {
  name              = "${var.name}-data"
  size_in_gb        = var.data_disk_size_gb
  availability_zone = var.availability_zone

  lifecycle {
    # 消すときはこの行を false にしてから destroy する
    prevent_destroy = true
  }
}

resource "aws_lightsail_disk_attachment" "data" {
  disk_name     = aws_lightsail_disk.data.name
  instance_name = aws_lightsail_instance.this.name
  disk_path     = "/dev/xvdf"

  lifecycle {
    # インスタンス名は同じまま作り直されるので、明示的に付け直す
    replace_triggered_by = [aws_lightsail_instance.this]
  }
}

# Lightsail は既定で 22/80 が全開放。このリソースで定義したポート以外は閉じる
resource "aws_lightsail_instance_public_ports" "this" {
  instance_name = aws_lightsail_instance.this.name

  lifecycle {
    # 作り直したインスタンスは既定（22/80 全開放）に戻るので、必ず設定し直す
    replace_triggered_by = [aws_lightsail_instance.this]
  }

  # Tailscale の直接接続用（なくても DERP 中継で繋がるが遅くなる）
  port_info {
    protocol  = "udp"
    from_port = 41641
    to_port   = 41641
    cidrs     = ["0.0.0.0/0"]
  }

  dynamic "port_info" {
    for_each = length(var.ssh_allowed_cidrs) > 0 || var.enable_browser_ssh ? [1] : []
    content {
      protocol          = "tcp"
      from_port         = 22
      to_port           = 22
      cidrs             = var.ssh_allowed_cidrs
      cidr_list_aliases = var.enable_browser_ssh ? ["lightsail-connect"] : []
    }
  }
}
