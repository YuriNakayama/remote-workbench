# 管理者の認証情報で最初に 1 回だけ apply する。
# 各環境（environment/<env>）を実行する IAM ユーザーと、tfstate 用の S3 バケットを作る。
# アクセスキーは state に残さないよう Terraform では作らず、CLI で発行する（outputs 参照）。

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  state_bucket = "${var.project}-tfstate-${local.account_id}"
}

# ---- tfstate 用バケット ---------------------------------------------------

resource "aws_s3_bucket" "state" {
  bucket = local.state_bucket

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "expire-noncurrent-state"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.state_noncurrent_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.state]
}

data "aws_iam_policy_document" "state_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.state]
}

# ---- 環境ごとの実行ユーザー ------------------------------------------------

resource "aws_iam_user" "env" {
  for_each = toset(var.environments)

  name = "${var.project}-${each.key}-terraform"
  path = "/${var.project}/"
}

data "aws_iam_policy_document" "env" {
  for_each = toset(var.environments)

  # IAM の権限は与えない（自分の権限を広げられないようにする）
  statement {
    sid       = "Lightsail"
    actions   = ["lightsail:*"]
    resources = ["*"]
  }

  statement {
    sid       = "Budgets"
    actions   = ["budgets:*"]
    resources = ["*"]
  }

  # 一覧は専用バケット内だけ（backend がワークスペース一覧で接頭辞なしに List するため条件は付けない）。
  # 中身の読み書きは自分の環境の state（<env>/ 配下）だけ
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "StateObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/${each.key}/*"]
  }
}

resource "aws_iam_policy" "env" {
  for_each = toset(var.environments)

  name        = "${var.project}-${each.key}-terraform"
  path        = "/${var.project}/"
  description = "Terraform for ${var.project} ${each.key}: Lightsail, Budgets and its own tfstate"
  policy      = data.aws_iam_policy_document.env[each.key].json
}

resource "aws_iam_user_policy_attachment" "env" {
  for_each = toset(var.environments)

  user       = aws_iam_user.env[each.key].name
  policy_arn = aws_iam_policy.env[each.key].arn
}
