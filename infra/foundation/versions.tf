terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80"
    }
  }

  # state は自身が作る S3 バケットに置く。バケット名（アカウント ID を含む）は
  # git に入れない backend.hcl で渡す: terraform init -backend-config=backend.hcl
  # まっさらなアカウントで作り直すときは、このブロックをコメントアウトしてローカル state で
  # 一度 apply し、戻してから terraform init -migrate-state -backend-config=backend.hcl
  backend "s3" {
    key          = "foundation/terraform.tfstate"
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
