variable "project" {
  description = "リソース名の接頭辞"
  type        = string
  default     = "remote-workbench"
}

variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "environments" {
  description = "IAM ユーザーと state の置き場所（キー接頭辞）を用意する環境"
  type        = list(string)
  default     = ["dev"]
}

variable "state_noncurrent_days" {
  description = "古いバージョンの state を残す日数"
  type        = number
  default     = 90
}

variable "tags" {
  type = map(string)
  default = {
    Project   = "remote-workbench"
    ManagedBy = "terraform"
    Stack     = "foundation"
  }
}
