# infra（Lightsail 版のたたき台）

Lightsail 上に Claude Code を 24 時間常駐させ、スマホの Claude アプリから Remote Control で操作するための開発機です。

## ディレクトリ

```
infra/
├── foundation/     # 全環境の土台（state と権限）。管理者の認証情報で最初に 1 回だけ実行。tfstate 用 S3 バケットと各環境用の IAM ユーザー
├── environment/
│   └── dev/        # 環境ごとのルート。provider・backend・tfvars・予算アラート。ここで terraform を実行する
├── module/
│   └── devbox/     # Lightsail 開発機一式（インスタンス・ディスク・ポート・初回起動スクリプト）
└── script/         # 運用スクリプト置き場（今は空）
```

## 構成

| リソース | 内容 |
|---|---|
| `aws_lightsail_instance` | Ubuntu 24.04、既定は 8GB/2vCPU（`large_3_0`, $44/月）。自動スナップショット有効 |
| `aws_lightsail_disk` | 作業領域 `/data`（`~/work` からリンク）。インスタンスを作り直しても残る。`prevent_destroy` 付き |
| `aws_lightsail_instance_public_ports` | 開けるのは Tailscale 用 UDP 41641 と、ブラウザ SSH 用の 22（Lightsail コンソールからのみ）だけ |
| `aws_budgets_budget` | `budget_email` を設定したときだけ作る。AWS アカウント全体の月額予算アラート |

初回起動スクリプト（本体は `module/devbox/templates/devbox-init.sh.tftpl`）で入るもの: 開発ユーザー、Docker、gh、Node.js（LTS）、uv、Kaggle CLI、Tailscale（`--ssh` 付き）、Claude Code、スワップ 4GB、自動セキュリティ更新、データディスクの mount、エージェント起動補助 `agent-start`。

## 使い方

### 1. foundation（最初に 1 回だけ、管理者の認証情報で）

各環境を実行する IAM ユーザー（`remote-workbench-<env>-terraform`）と、tfstate 用の S3 バケット（`remote-workbench-tfstate-<アカウント ID>`）を作ります。

```bash
cd foundation
cp backend.hcl.example backend.hcl   # bucket を記入（git には入らない）
terraform init -backend-config=backend.hcl
terraform apply
terraform output next_steps
```

foundation の state は自身が作った S3 バケット（`foundation/terraform.tfstate`）に置いています。バケット名にはアカウント ID が含まれるため、公開リポジトリに書かず `backend.hcl` で渡します。

- **IAM ユーザーの権限**：Lightsail、Budgets、自分の環境の state（`<env>/` 配下）の読み書きだけです。IAM の権限は持たないので、自分の権限を広げることはできません。
- **アクセスキー**：state に平文で残るのを避けるため、Terraform では作りません。`next_steps` の出力に従って CLI で発行し、`aws configure --profile remote-workbench-dev` で登録してください。
- **まっさらなアカウントで作り直す場合**：バケットがまだないので、`versions.tf` の backend をコメントアウトしてローカル state で一度 apply し、戻してから `terraform init -migrate-state -backend-config=backend.hcl` で S3 に移します。
- **ルートユーザー**：foundation を apply し、dev 用ユーザーで動くことを確かめたら、ルートのアクセスキーをコンソールで削除し、MFA を設定してください。

### 2. dev

```bash
export AWS_PROFILE=remote-workbench-dev
cd environment/dev
cp terraform.tfvars.example terraform.tfvars   # 編集する
cp backend.hcl.example backend.hcl             # bucket に foundation の state_bucket を記入（git には入らない）
terraform init -backend-config=backend.hcl
terraform apply
```

初期化には数分かかります。Tailscale に参加したら手元から接続して進み具合を見ます。

```bash
ssh dev@remote-workbench
sudo tail -f /var/log/devbox-init.log
```

### 初回だけ手作業

```bash
claude                 # 対話起動して Claude アカウントでログイン（Pro/Max）。終わったら /exit
gh auth login          # GitHub を使うなら
agent-start            # tmux セッション "agent" で claude --remote-control を起動
sudo systemctl enable claude-agent.service   # 再起動時も自動で立ち上げる
```

スマホでは Claude アプリの Code タブ、または claude.ai/code でセッションを開きます。手元から入るときは `tmux attach -t agent`。

## 注意

- **Remote Control は Claude アカウントでのログインが必須**です。API キーだけの構成では使えません。Bedrock 経由の認証でも使えない可能性が高いです（未確認）。
- **`user_data` は初回起動時だけ実行されます**。`ignore_changes` にしているので、テンプレートを直しても既存のインスタンスには反映されません。反映するには `terraform apply -replace=module.devbox.aws_lightsail_instance.this` で作り直してください。`/data` の中身は残りますが、ホームディレクトリ（Claude のログイン情報や `~/.claude` の設定など）は消えます。
- **Tailscale の認証キーはインスタンスのメタデータと tfstate に残ります**。使い捨てのキーを使い、state は foundation で作った S3 バケット（暗号化・バージョニング有効）に置いてください。
- **CPU はバースト型です**。ビルドを長時間回すと遅くなります。Lightsail コンソールで CPU バースト残量のアラームを設定してください。
- **初回起動スクリプトは 2 段構成です**。Lightsail は user_data の先頭に自前の処理を足して `/bin/sh` で実行するため、`user_data.sh.tftpl`（sh で動くラッパー）が本体 `devbox-init.sh.tftpl` を `/usr/local/sbin/devbox-init.sh` に書き出して bash で実行します。本体に bash の構文を書くのは構いませんが、ラッパーには書かないでください。
- **AZ は追加ディスクが作れるところにしてください**。東京では 1c と 1d だけで、1a では作れません。
- **`bundle_id` は実在を確認してください**: `aws lightsail get-bundles --query 'bundles[?isActive].[bundleId,price,ramSizeInGb,cpuCount]' --output table`
- **自動スナップショットの対象**: 追加ディスクが含まれるかは未確認です。`/data` は Git に push するか、ディスクのスナップショットを別に取る運用にしてください。
- **Bedrock を使う場合**: Lightsail にはインスタンスプロファイルがありません。OpenClaw ブループリントと同様の AssumeRole 構成が別途必要です（このたたき台には含まれていません）。

## 破棄

`module/devbox/main.tf` の `prevent_destroy` を `false` にしてから `terraform destroy`。
