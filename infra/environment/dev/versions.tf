terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80"
    }
  }

  # 複数端末から apply するなら S3 backend に切り替える
  # backend "s3" {
  #   bucket       = "your-tfstate-bucket"
  #   key          = "devbox/dev/terraform.tfstate"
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
