output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}

output "terraform_users" {
  value = { for env, u in aws_iam_user.env : env => u.name }
}

output "next_steps" {
  description = "apply 後にやること（アクセスキーは state に残さないよう CLI で発行する）"
  value = { for env, u in aws_iam_user.env : env => join("\n", [
    "aws iam create-access-key --user-name ${u.name}",
    "aws configure --profile ${var.project}-${env}",
    "export AWS_PROFILE=${var.project}-${env}",
    "# infra/environment/${env}/backend.hcl に bucket = \"${aws_s3_bucket.state.bucket}\" を書いて terraform init -backend-config=backend.hcl",
  ]) }
}
