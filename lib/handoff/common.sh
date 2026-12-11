# shellcheck shell=bash
# 共通: 設定、ログ、こちら側と相手側でのコマンド実行。
# macOS 標準の bash 3.2 でも動くように書く（連想配列・mapfile は使わない）。

HANDOFF_CONF="${HANDOFF_CONF:-$HOME/.config/workbench/handoff.conf}"
# shellcheck source=/dev/null
[ -f "$HANDOFF_CONF" ] && . "$HANDOFF_CONF"

# こちら側の呼び名。mac か devbox
if [ -z "${HANDOFF_SIDE:-}" ]; then
  if [ "$(uname -s)" = Darwin ]; then HANDOFF_SIDE=mac; else HANDOFF_SIDE=devbox; fi
fi
if [ "$HANDOFF_SIDE" = mac ]; then
  HANDOFF_ROOT="${HANDOFF_ROOT:-$HOME/project}"
else
  HANDOFF_ROOT="${HANDOFF_ROOT:-/data/work}"
fi
HANDOFF_REMOTE_HOST="${HANDOFF_REMOTE_HOST:-}"          # ~/.ssh/config の Host 名（Mac 側だけで使う）
HANDOFF_REMOTE_ROOT="${HANDOFF_REMOTE_ROOT:-/data/work}"
HANDOFF_REMOTE_BIN="${HANDOFF_REMOTE_BIN:-\$HOME/.local/bin/handoff}"
HANDOFF_AGENT="${HANDOFF_AGENT:-claude}"
HANDOFF_AGENT_ARGS="${HANDOFF_AGENT_ARGS:-}"             # 再開時に足す引数（例: --permission-mode auto）
HANDOFF_STATE_DIR="${HANDOFF_STATE_DIR:-$HOME/.local/state/workbench/handoff}"
HANDOFF_IDLE_SEC="${HANDOFF_IDLE_SEC:-30}"               # 会話記録がこの秒数更新されなければ止まっているとみなす
HANDOFF_IDLE_TIMEOUT="${HANDOFF_IDLE_TIMEOUT:-600}"      # 止まるのを待つ上限（秒）
HANDOFF_START_TIMEOUT="${HANDOFF_START_TIMEOUT:-60}"     # 再開したエージェントの起動を待つ上限（秒）
HANDOFF_WATCH_INTERVAL="${HANDOFF_WATCH_INTERVAL:-30}"
HANDOFF_NO_START="${HANDOFF_NO_START:-}"                 # 1 なら再開しない（テスト用）
# テスト用: 相手側を同じ機械の別 HOME に見立てる。HANDOFF_REMOTE_HOST=local と組で使う
HANDOFF_REMOTE_HOME="${HANDOFF_REMOTE_HOME:-}"

# どのシェルでも読める形（単一引用符）で引用する。日本語もそのまま通す
sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

die() { printf 'handoff: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

now_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }

mtime() { if stat -c %Y "$1" >/dev/null 2>&1; then stat -c %Y "$1"; else stat -f %m "$1"; fi; }

# shellcheck disable=SC2034  # workspace.sh で使う
if command -v sha256sum >/dev/null 2>&1; then SHA256_CMD=(sha256sum); else SHA256_CMD=(shasum -a 256); fi

# プロジェクト名は root 直下のディレクトリ名。rsync や tmux で困らない文字に限る
check_project_name() {
  case "$1" in
    ''|.|..|*/*) die "invalid project name: '$1'" ;;
  esac
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9._-]+$' || die "project name must match [A-Za-z0-9._-]+: '$1'"
}

# cwd から、root 直下のプロジェクト名を返す
project_of_dir() {
  local dir="$1" root="$HANDOFF_ROOT"
  case "$dir/" in
    "$root"/*/*) ;;
    *) return 1 ;;
  esac
  local rest="${dir#"$root"/}"
  printf '%s\n' "${rest%%/*}"
}

tmux_name() { printf '%s' "$1" | tr -c 'A-Za-z0-9_-' '_'; }

need_remote() {
  [ "$HANDOFF_SIDE" = mac ] || die "this command runs on the Mac (this side is $HANDOFF_SIDE)"
  [ -n "$HANDOFF_REMOTE_HOST" ] || die "HANDOFF_REMOTE_HOST is not set (see $HANDOFF_CONF)"
}

# 相手側でコマンドを実行する。相手側の handoff は devbox として動かす
remote() {
  local cmd
  cmd="export HANDOFF_SIDE=devbox HANDOFF_ROOT=$(sq "$HANDOFF_REMOTE_ROOT"); $1"
  if [ "$HANDOFF_REMOTE_HOST" = local ]; then
    env HOME="$HANDOFF_REMOTE_HOME" HANDOFF_CONF=/dev/null HANDOFF_STATE_DIR= bash -c "$cmd"
  else
    ssh -o BatchMode=yes "$HANDOFF_REMOTE_HOST" "bash -lc $(sq "$cmd")"
  fi
}

# 相手側の handoff を呼ぶ。引数はそれぞれ引用して渡す
remote_handoff() {
  local args="" a
  for a in "$@"; do args="$args $(sq "$a")"; done
  if [ "$HANDOFF_REMOTE_HOST" = local ]; then
    remote "HANDOFF_NO_START=$(sq "$HANDOFF_NO_START") $(sq "$HANDOFF_BIN")$args"
  else
    remote "$HANDOFF_REMOTE_BIN$args"
  fi
}

remote_home() {
  if [ -z "${_REMOTE_HOME:-}" ]; then
    _REMOTE_HOME="$(remote 'printf %s "$HOME"')" || die "cannot reach $HANDOFF_REMOTE_HOST"
  fi
  printf '%s\n' "$_REMOTE_HOME"
}

# rsync の相手側パス表記
rpath() {
  if [ "$HANDOFF_REMOTE_HOST" = local ]; then printf '%s\n' "$1"; else printf '%s:%s\n' "$HANDOFF_REMOTE_HOST" "$1"; fi
}
