terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80"
    }
  }

  # environment/bootstrap を apply したらコメントを外し、bucket を output の state_bucket に合わせて
  # terraform init（ローカル state があれば terraform init -migrate-state）。
  # IAM ユーザーが読み書きできるのは dev/ 配下だけなので key は変えないこと
  # backend "s3" {
  #   bucket       = "remote-workbench-tfstate-<ACCOUNT_ID>"
  #   key          = "dev/terraform.tfstate"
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
