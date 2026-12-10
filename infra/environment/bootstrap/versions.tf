terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80"
    }
  }

  # 初回はローカル state で apply し、バケットができたら S3 に移す:
  #   1. 下のブロックのコメントを外し、bucket を output の state_bucket に合わせる
  #   2. terraform init -migrate-state
  # backend "s3" {
  #   bucket       = "remote-workbench-tfstate-<ACCOUNT_ID>"
  #   key          = "bootstrap/terraform.tfstate"
  #   region       = "ap-northeast-1"
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = var.tags
  }
}
