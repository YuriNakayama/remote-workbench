# infra（Lightsail 版のたたき台）

Lightsail 上に Claude Code を 24 時間常駐させ、スマホの Claude アプリから Remote Control で操作するための開発機です。

## ディレクトリ

```
infra/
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

初回起動スクリプト（`module/devbox/templates/user_data.sh.tftpl`）で入るもの: 開発ユーザー、Docker、gh、Tailscale（`--ssh` 付き）、Claude Code、スワップ 4GB、自動セキュリティ更新、データディスクの mount、エージェント起動補助 `agent-start`。

## 使い方

```bash
cd environment/dev
cp terraform.tfvars.example terraform.tfvars   # 編集する
terraform init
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
- **Tailscale の認証キーはインスタンスのメタデータと tfstate に残ります**。使い捨てのキーを使い、state は暗号化した S3 backend に置いてください。
- **CPU はバースト型です**。ビルドを長時間回すと遅くなります。Lightsail コンソールで CPU バースト残量のアラームを設定してください。
- **`bundle_id` は実在を確認してください**: `aws lightsail get-bundles --query 'bundles[?isActive].[bundleId,price,ramSizeInGb,cpuCount]' --output table`
- **自動スナップショットの対象**: 追加ディスクが含まれるかは未確認です。`/data` は Git に push するか、ディスクのスナップショットを別に取る運用にしてください。
- **Bedrock を使う場合**: Lightsail にはインスタンスプロファイルがありません。OpenClaw ブループリントと同様の AssumeRole 構成が別途必要です（このたたき台には含まれていません）。

## 破棄

`module/devbox/main.tf` の `prevent_destroy` を `false` にしてから `terraform destroy`。
