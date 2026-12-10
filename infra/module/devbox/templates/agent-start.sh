#!/bin/bash
# Claude Code を tmux セッション "agent" の中で Remote Control 付きで起動する。
# スマホの Claude アプリ（Code タブ）や claude.ai/code から操作できる。
# 事前に一度 `claude` を対話起動して Claude アカウントでログインしておくこと。
set -euo pipefail

SESSION="${AGENT_SESSION:-agent}"
WORKDIR="${AGENT_WORKDIR:-$HOME/work}"

if tmux has-session -t "$SESSION" 2>/dev/null; then
  echo "tmux session '$SESSION' is already running (attach: tmux attach -t $SESSION)"
  exit 0
fi

mkdir -p "$WORKDIR"
# ログインシェルの中で起動するので、claude が終了してもセッションは残る
tmux new-session -d -s "$SESSION" -c "$WORKDIR"
tmux send-keys -t "$SESSION" 'claude --remote-control' Enter
echo "started tmux session '$SESSION' in $WORKDIR"
