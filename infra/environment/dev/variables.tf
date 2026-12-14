variable "name" {
  description = "リソース名・ホスト名の接頭辞"
  type        = string
  default     = "remote-workbench"
}

variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "availability_zone" {
  description = "Lightsail の追加ディスクが作れる AZ にする（東京は 1c/1d のみで、1a は不可）"
  type        = string
  default     = "ap-northeast-1c"
}

variable "blueprint_id" {
  description = "OS イメージ。一覧: aws lightsail get-blueprints"
  type        = string
  default     = "ubuntu_24_04"
}

variable "bundle_id" {
  description = "プラン。large_3_0 = 8GB/2vCPU（$44/月）。一覧と価格: aws lightsail get-bundles"
  type        = string
  default     = "large_3_0"
}

variable "data_disk_size_gb" {
  description = "作業領域用の追加ディスク（インスタンスを作り直しても残る）"
  type        = number
  default     = 64
}

variable "dev_user" {
  description = "開発・エージェント実行用の Linux ユーザー"
  type        = string
  default     = "dev"
}

variable "mac_project_root" {
  description = "Mac のプロジェクトの場所。開発機に同じパスから /data/work へのシンボリックリンクを作る（空なら作らない）"
  type        = string
  default     = ""
}

variable "ssh_public_key_path" {
  description = "インスタンスに登録する SSH 公開鍵"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "tailscale_auth_key" {
  description = "Tailscale の事前認証キー（使い捨て・タグ付きを推奨）。空なら Tailscale を入れるだけで参加はしない"
  type        = string
  default     = ""
  sensitive   = true
}

variable "ssh_allowed_cidrs" {
  description = "公開 SSH(22) を許可する CIDR。Tailscale 経由のみで使うなら空のまま"
  type        = list(string)
  default     = []
}

variable "enable_browser_ssh" {
  description = "Lightsail コンソールのブラウザ SSH を許可する（障害時の非常口）"
  type        = bool
  default     = true
}

variable "auto_snapshot_time_utc" {
  description = "自動スナップショットの時刻（UTC, HH:00）。18:00 = 日本時間 3:00"
  type        = string
  default     = "18:00"
}

variable "monthly_budget_usd" {
  description = "AWS アカウント全体の月額予算（USD）。budget_email が空なら作らない"
  type        = number
  default     = 80
}

variable "budget_email" {
  description = "予算アラートの通知先メール"
  type        = string
  default     = ""
}

variable "tags" {
  type = map(string)
  default = {
    Project   = "remote-workbench"
    ManagedBy = "terraform"
  }
}
