# remote-workbench

コーディングエージェントを 24 時間常駐させ、スマホからでも操作できるリモート開発基盤です。インフラは Terraform で管理します。

現在の実装は AWS Lightsail ＋ Claude Code です。エージェントや置き場所（Codex、EC2 など）は入れ替える前提で、名前や構成をそれらに依存させないようにしています。

## ねらい

- ローカルと同等の開発環境（Docker・git・gh など）をクラウドに置き、PC のスリープや回線断に左右されずにエージェントを動かし続ける
- Claude Code の Remote Control で、スマホの Claude アプリ（Code タブ）や claude.ai/code からセッションを操作する
- Lightsail の月額固定料金で、費用を予測しやすくする

## 全体像

```
スマホ / PC ──(Claude アプリ・claude.ai/code)──▶ Anthropic ◀── Remote Control ──┐
      │                                                                          │
      └──────────(Tailscale: SSH)────────────▶ Lightsail インスタンス (Ubuntu 24.04)
                                               ├── tmux "agent": claude --remote-control
                                               ├── Docker / git / gh
                                               └── /data（作業領域。別ディスクで作り直しても残る）
```

- 公開ポートは Tailscale 用 UDP 41641 と、Lightsail コンソールのブラウザ SSH 用の 22 番だけ
- SSH は Tailscale 経由で行う

## ディレクトリ

```
.
├── README.md
├── handoff/            # /handoff スキルの正本（コマンド本体、テスト、設計書）。ハブにはこのコピーを置く
│   ├── SKILL.md
│   ├── bin/handoff     # セッションを Mac と開発機のあいだで移すコマンド
│   ├── lib/            # 本体（作業ツリーの同期、持ち主の記録、アプリ方式、エージェントごとのアダプタ）
│   ├── config/         # 設定の例
│   ├── references/     # 設計書（design.md）
│   └── test/           # テスト（bats）
└── infra/
    ├── foundation/     # 全環境の土台。tfstate 用バケットと各環境の実行用 IAM ユーザー（管理者が最初に 1 回だけ実行）
    ├── environment/
    │   └── dev/        # 環境ごとのルート。ここで terraform を実行する
    ├── module/
    │   └── devbox/     # Lightsail 開発機一式（インスタンス・ディスク・ポート・初回起動スクリプト）
    └── script/         # 運用スクリプト置き場（今は空）
```

## 前提

- Terraform 1.6 以上、AWS CLI
- AWS の認証情報（ルートユーザーではなく、IAM ユーザーか IAM Identity Center を推奨）
- SSH 鍵ペア
- Tailscale のアカウントと事前認証キー
- Claude の Pro または Max プラン（Remote Control は Claude アカウントでのログインが必須で、API キーだけでは使えない）

## はじめ方

```bash
# 1. 実行用 IAM ユーザーと tfstate 用バケットを作る（管理者の認証情報で 1 回だけ）
#    初回はバケットがまだないので、手順は infra/README.md を参照
cd infra/foundation
cp backend.hcl.example backend.hcl   # bucket を記入（git には入らない）
terraform init -backend-config=backend.hcl && terraform apply

# 2. 発行したアクセスキーのプロファイルで開発機を作る
export AWS_PROFILE=remote-workbench-dev
cd ../environment/dev
cp terraform.tfvars.example terraform.tfvars   # 編集する
cp backend.hcl.example backend.hcl             # bucket を記入（git には入らない）
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

apply 後の初回ログインやエージェント起動の手順、注意点は [infra/README.md](infra/README.md) を参照してください。

## セッションの引き継ぎ（handoff）

作業中のセッションを、プロジェクトのファイルと会話記録ごと Mac と開発機のあいだで移します。移すのは、git リポジトリの中ならリポジトリ全体、そうでなければセッションを開いたフォルダです（`~/project` の下ならどの深さでもよい）。転送は必ず Mac が行います。移した先で同じ作業を続けられるよう、秘密情報（`.env`、tfstate、tfvars など）と作業データも送り、キャッシュ（`.venv`、`node_modules` など）は送らずに移した先で作り直します。開発機には `/Users/<you>/project` から `/data/work` へのリンクを作るので、Mac の絶対パスもそのまま通ります。設計は [handoff/references/design.md](handoff/references/design.md) にあります。

```bash
handoff/bin/handoff install    # Mac に入れる（~/.local/bin/handoff、設定、ガードのフック）
# ~/.config/workbench/handoff.conf の HANDOFF_REMOTE_HOST に、開発機の SSH の Host 名を書く
handoff setup                  # 最初に一度、自分の端末で: 開発機の準備・認証情報と道具・許可ルール・フォルダの信頼をまとめて済ませる
handoff setup --check          # 足りないものが無いか確かめるだけ（push / pull は足りなければ移す前に止まる）
handoff install-remote         # 開発機に入れる（本体、設定、ガードと SessionStart のフック、/handoff スキル）
handoff control start          # Mac に操作用セッション「workbench」とウォッチャーを立てる（スマホから頼むとき）

handoff push 03_carrier --dry-run   # 何を送るか確かめる
handoff push 03_carrier             # Mac → 開発機
handoff pull 03_carrier             # 開発機 → Mac
handoff allowlist show         # 走査の当たりを一覧に出さないファイル（.handoffallow。どの深さのフォルダにも置ける）
handoff status
```

方式は `handoff push` が移すセッションの出どころで選びます（`--via auto`）。デスクトップアプリのセッションをアプリから移すとアプリ方式、CLI・tmux のセッションは tmux 方式です。`--via app|tmux` で明示もできます。アプリ方式では、Mac で会話の写しに公式の compact をかけて開発機へ送り、アプリの SSH 接続で開いた新しいセッションに、開発機の SessionStart フックが要約を読み込ませます。

Claude アプリからは `/handoff` スキルで頼みます（「このセッションを開発機へ」「〇〇を Mac に戻して」）。開発機のセッションが「Mac へ戻して」と頼まれた場合は、依頼を置くだけです。Mac のウォッチャーがそれを拾って移します。テストは `bats handoff/test` で実行します。

`handoff/` が `/handoff` スキルの正本です。このリポジトリで開いたセッションでは、`.claude/skills/handoff`（`handoff/` へのシンボリックリンク）から、正本のスキルをそのまま試せます。直したら、ハブ（`~/project/98_skills/skills/global/handoff/`）にコピーし、ハブでコミットしてから配ります。

## 費用の目安（月額・USD）

| 項目 | 金額 |
|---|---|
| Lightsail `large_3_0`（8GB／2vCPU） | $44 |
| 追加ディスク・スナップショット | 数ドル〜十数ドル |
| Claude Max | $100〜$200 |

CPU はバースト型なので、ビルドを長時間回す用途では上位プランか計算最適化プラン（`c_*`）も検討してください。
