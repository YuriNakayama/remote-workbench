terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80"
    }
  }

  # state は infra/foundation が作る S3 バケットに置く。バケット名（アカウント ID を含む）は
  # git に入れない backend.hcl で渡す: terraform init -backend-config=backend.hcl
  # 実行用 IAM ユーザーが読み書きできるのは dev/ 配下だけなので key は変えないこと
  backend "s3" {
    key          = "dev/terraform.tfstate"
    region       = "ap-northeast-1"
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = var.tags
  }
}
