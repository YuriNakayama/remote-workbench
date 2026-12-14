variable "name" {
  description = "リソース名・ホスト名の接頭辞"
  type        = string
}

variable "availability_zone" {
  type = string
}

variable "blueprint_id" {
  description = "OS イメージ。一覧: aws lightsail get-blueprints"
  type        = string
  default     = "ubuntu_24_04"
}

variable "bundle_id" {
  description = "プラン。一覧と価格: aws lightsail get-bundles"
  type        = string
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
  description = "Mac のプロジェクトの場所（例: /Users/me/project）。指定すると開発機に同じパスから /data/work へのシンボリックリンクを作る（handoff で移した .env などの絶対パスを通すため）。空なら作らない"
  type        = string
  default     = ""
}

variable "ssh_public_key" {
  description = "インスタンスに登録する SSH 公開鍵（中身の文字列）"
  type        = string
}

variable "tailscale_auth_key" {
  description = "Tailscale の事前認証キー。空なら Tailscale を入れるだけで参加はしない"
  type        = string
  default     = ""
  sensitive   = true
}

variable "ssh_allowed_cidrs" {
  description = "公開 SSH(22) を許可する CIDR。Tailscale 経由のみで使うなら空"
  type        = list(string)
  default     = []
}

variable "enable_browser_ssh" {
  description = "Lightsail コンソールのブラウザ SSH を許可する（障害時の非常口）"
  type        = bool
  default     = true
}

variable "auto_snapshot_time_utc" {
  description = "自動スナップショットの時刻（UTC, HH:00）"
  type        = string
  default     = "18:00"
}
