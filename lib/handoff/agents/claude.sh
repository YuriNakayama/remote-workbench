# shellcheck shell=bash
# Claude Code アダプタ。
# 会話記録: ${CLAUDE_CONFIG_DIR:-~/.claude}/projects/<cwd の英数字以外を - にしたもの>/<id>.jsonl と同名ディレクトリ

agent_projects_dir() { printf '%s/projects\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; }

agent_encode_cwd() { char_subst "$1" '' '-'; }

agent_session_dir() { printf '%s/%s\n' "$(agent_projects_dir)" "$(agent_encode_cwd "$1")"; }

agent_transcript() { printf '%s/%s.jsonl\n' "$(agent_session_dir "$1")" "$2"; }

# その cwd で最後に更新されたセッション ID
agent_latest_session() {
  local d f
  d="$(agent_session_dir "$1")"
  [ -d "$d" ] || return 1
  # shellcheck disable=SC2012
  f="$(ls -t "$d"/*.jsonl 2>/dev/null | head -1)"
  [ -n "$f" ] || return 1
  basename "$f" .jsonl
}

# 実行中のセッション自身の ID。Claude Code がツールに渡す環境変数を優先する
agent_current_session() {
  if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && agent_cwd_of "$CLAUDE_CODE_SESSION_ID" >/dev/null; then
    printf '%s\n' "$CLAUDE_CODE_SESSION_ID"
  else
    agent_latest_session "$1"
  fi
}

# セッション ID から、そのセッションの最後の cwd を返す（移した後は、移した先の cwd になる）
agent_cwd_of() {
  local f
  for f in "$(agent_projects_dir)"/*/"$1".jsonl; do
    [ -f "$f" ] || continue
    { grep '"cwd":"' "$f" || true; } | tail -1 | jq -r '.cwd // empty'
    return 0
  done
  return 1
}

# セッションの表示名。利用者・アプリが付けた名前を優先し、無ければ自動の名前
agent_session_title() {
  local f
  f="$(agent_transcript "$1" "$2")"
  [ -f "$f" ] || return 0
  { grep -E '"type":"(custom-title|ai-title)"' "$f" 2>/dev/null || true; } \
    | jq -rs '(map(select(.type == "custom-title")) | last | .customTitle) // (map(select(.type == "ai-title")) | last | .aiTitle) // empty'
}

# セッション名から「ID<TAB>cwd」を、新しい順にすべて返す
agent_find_by_name() {
  local name="$1" f id cwd
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    grep -qF "$name" "$f" || continue
    id="$(basename "$f" .jsonl)"
    cwd="$({ grep '"cwd":"' "$f" || true; } | tail -1 | jq -r '.cwd // empty')"
    [ -n "$cwd" ] || continue
    if [ "$(agent_session_title "$cwd" "$id")" = "$name" ]; then
      printf '%s\t%s\n' "$id" "$cwd"
    fi
  done <<EOF
$(command ls -t "$(agent_projects_dir)"/*/*.jsonl 2>/dev/null)
EOF
}

# 最後の会話（時刻付きの記録）からの秒数。名前の付与や Remote Control の接続で書き足される
# 時刻なしの記録は数えない。時刻付きの記録が無ければファイルの更新時刻を使う
agent_idle_age() {
  local f last
  f="$(agent_transcript "$1" "$2")"
  [ -f "$f" ] || { echo 0; return 1; }
  last="$(tail -n 300 "$f" | jq -r 'select(.timestamp != null) | .timestamp' 2>/dev/null | tail -1 \
    | sed -E 's/\.[0-9]+Z$/Z/' | jq -Rr 'fromdateiso8601? // empty' 2>/dev/null || true)"
  [ -n "$last" ] || last="$(mtime "$f")"
  echo $(( $(date +%s) - last ))
}

agent_bin() {
  if [ -x "$HOME/.local/bin/claude" ]; then printf '%s\n' "$HOME/.local/bin/claude"; else command -v claude; fi
}

# 再開コマンド（Remote Control 付き）
agent_resume_cmd() {
  local name="$1" id="$2" bin
  bin="$(agent_bin)" || return 1
  printf '%s --remote-control %s --resume %s %s\n' "$(sq "$bin")" "$(sq "$name")" "$(sq "$id")" "$HANDOFF_AGENT_ARGS"
}

# 画面の状態: trust（信頼の確認）/ menu（選択肢の確認）/ ready（入力待ち）/ busy / gone
agent_screen_state() {
  local screen
  screen="$(tmux capture-pane -p -t "$1" 2>/dev/null)" || { echo gone; return; }
  if printf '%s' "$screen" | grep -qiE 'trust this folder|Do you trust'; then echo trust
  elif printf '%s' "$screen" | grep -q 'esc to interrupt'; then echo busy
  elif printf '%s' "$screen" | grep -qE '^[[:space:]]*❯ [0-9]+\.'; then echo menu
  elif printf '%s' "$screen" | grep -qE '^❯( |$)'; then echo ready
  else echo busy
  fi
}

agent_stop_keys() { tmux send-keys -t "$1" '/exit' Enter; }
