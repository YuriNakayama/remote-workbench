#!/usr/bin/env bats
# handoff のテスト。開発機を同じ機械の別 HOME に見立てる（HANDOFF_REMOTE_HOST=local）。
# 実行: bats test/handoff

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  H="$REPO/bin/handoff"
  T="$(mktemp -d)"
  export HOME="$T/machome"
  export HANDOFF_CONF=/dev/null
  export HANDOFF_SIDE=mac
  export HANDOFF_ROOT="$T/mac/project"
  export HANDOFF_REMOTE_HOST=local
  export HANDOFF_REMOTE_HOME="$T/devhome"
  export HANDOFF_REMOTE_ROOT="$T/dev/work"
  export HANDOFF_NO_START=1
  export HANDOFF_IDLE_SEC=0
  export HANDOFF_IDLE_TIMEOUT=5
  unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR HANDOFF_STATE_DIR
  mkdir -p "$HOME" "$HANDOFF_REMOTE_HOME" "$HANDOFF_ROOT" "$HANDOFF_REMOTE_ROOT"

  P=my_proj
  SID=11111111-2222-3333-4444-555555555555
  LD="$HANDOFF_ROOT/$P"
  RD="$HANDOFF_REMOTE_ROOT/$P"
  mkdir -p "$LD/src" "$LD/.terraform" "$LD/node_modules/x"
  echo 'print("hi")' > "$LD/src/main.py"
  echo 'SECRET=1' > "$LD/.env"
  echo 'EXAMPLE=1' > "$LD/.env.example"
  echo '{}' > "$LD/prod.tfstate"
  echo 'x' > "$LD/.terraform/t"
  echo 'x' > "$LD/node_modules/x/i.js"
  echo 'placeholder sk-ant-xxxxx' > "$LD/README.md"
  make_transcript "$HOME" "$LD" "$SID" "テスト用セッション"
}

teardown() { rm -rf "$T"; }

enc() { printf '%s' "$1" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g'; }

# make_transcript <home> <cwd> <sid> <title>
make_transcript() {
  local d="$1/.claude/projects/$(enc "$2")"
  mkdir -p "$d/$3/subagents"
  printf '{"type":"user","cwd":"%s","sessionId":"%s","message":"hi"}\n' "$2" "$3" > "$d/$3.jsonl"
  printf '{"type":"custom-title","customTitle":"%s","sessionId":"%s"}\n' "$4" "$3" >> "$d/$3.jsonl"
  echo '{}' > "$d/$3/subagents/a.json"
}

# 開発機側で handoff を実行する
on_devbox() {
  (cd "$1" && shift && env HOME="$HANDOFF_REMOTE_HOME" HANDOFF_SIDE=devbox HANDOFF_ROOT="$HANDOFF_REMOTE_ROOT" "$@")
}

@test "cwd is encoded like Claude Code (one dash per character, Japanese included)" {
  run bash -c ". '$REPO/lib/handoff/common.sh'; . '$REPO/lib/handoff/agents/claude.sh'; agent_encode_cwd /data/work/03_carrier"
  [ "$output" = "-data-work-03-carrier" ]
  run bash -c ". '$REPO/lib/handoff/common.sh'; . '$REPO/lib/handoff/agents/claude.sh'; agent_encode_cwd /Users/u/project/99_temp/テスト用"
  [ "$output" = "-Users-u-project-99-temp-----" ]
}

@test "a folder below the top level is moved on its own" {
  N="$HANDOFF_ROOT/99_temp/test"
  mkdir -p "$N" "$HANDOFF_ROOT/99_temp/other"
  echo 'keep me on the mac' > "$HANDOFF_ROOT/99_temp/other/x.txt"
  echo 'nested' > "$N/a.txt"
  S3=33333333-2222-3333-4444-555555555555
  make_transcript "$HOME" "$N" "$S3" "入れ子のセッション"
  run "$H" push "入れ子のセッション"
  [ "$status" -eq 0 ]
  [[ "$output" == *"project: 99_temp/test"* ]]
  [ -f "$HANDOFF_REMOTE_ROOT/99_temp/test/a.txt" ]
  [ ! -e "$HANDOFF_REMOTE_ROOT/99_temp/other" ]
  [ -f "$HANDOFF_REMOTE_HOME/.claude/projects/$(enc "$HANDOFF_REMOTE_ROOT/99_temp/test")/$S3.jsonl" ]
  # 移した単位の下では、ガードが変更を止める
  run bash -c "$(declare -f guard_input); guard_input '$N/sub' Write | '$H' guard"
  [[ "$output" == *deny* ]]
  # 隣のフォルダは止めない
  run bash -c "$(declare -f guard_input); guard_input '$HANDOFF_ROOT/99_temp/other' Write | '$H' guard"
  [ -z "$output" ]
  echo 'changed' > "$HANDOFF_REMOTE_ROOT/99_temp/test/a.txt"
  run "$H" pull "99_temp/test"
  [ "$status" -eq 0 ]
  grep -q changed "$N/a.txt"
}

@test "a session inside a git repository moves the whole repository" {
  G="$HANDOFF_ROOT/repo"
  mkdir -p "$G/sub"
  git -C "$G" init -q
  echo 'top' > "$G/top.txt"
  S4=44444444-2222-3333-4444-555555555555
  make_transcript "$HOME" "$G/sub" "$S4" "サブフォルダのセッション"
  run "$H" push "サブフォルダのセッション"
  [ "$status" -eq 0 ]
  [[ "$output" == *"project: repo"* ]]
  [ -f "$HANDOFF_REMOTE_ROOT/repo/top.txt" ]
  [ -d "$HANDOFF_REMOTE_ROOT/repo/.git" ]
  [ -f "$HANDOFF_REMOTE_HOME/.claude/projects/$(enc "$HANDOFF_REMOTE_ROOT/repo/sub")/$S4.jsonl" ]
}

@test "a Japanese folder name is handled" {
  J="$HANDOFF_ROOT/99_temp/テスト用"
  mkdir -p "$J"
  echo 'ja' > "$J/a.txt"
  S5=55555555-2222-3333-4444-555555555555
  d="$HOME/.claude/projects/-$(printf '%s' "${J#/}" | perl -CS -pe 's/[^A-Za-z0-9]/-/g')"
  mkdir -p "$d"
  printf '{"type":"user","cwd":"%s","sessionId":"%s"}\n{"type":"custom-title","customTitle":"日本語フォルダ","sessionId":"%s"}\n' "$J" "$S5" "$S5" > "$d/$S5.jsonl"
  run "$H" push "日本語フォルダ"
  [ "$status" -eq 0 ]
  [ -f "$HANDOFF_REMOTE_ROOT/99_temp/テスト用/a.txt" ]
  rd="$HANDOFF_REMOTE_HOME/.claude/projects/-$(printf '%s' "${HANDOFF_REMOTE_ROOT#/}/99_temp/テスト用" | perl -CS -pe 's/[^A-Za-z0-9]/-/g')"
  [ -f "$rd/$S5.jsonl" ]
}

@test "a session opened in the root itself is refused" {
  S6=66666666-2222-3333-4444-555555555555
  make_transcript "$HOME" "$HANDOFF_ROOT" "$S6" "直下のセッション"
  run "$H" push "直下のセッション"
  [ "$status" -eq 1 ]
  [[ "$output" == *"cannot be moved"* ]]
}

@test "idle is judged by the last timestamped record, not by the file time" {
  f="$HOME/.claude/projects/$(enc "$LD")/$SID.jsonl"
  printf '{"type":"assistant","timestamp":"2020-01-01T00:00:00.000Z"}\n{"type":"bridge-session"}\n' >> "$f"
  touch "$f"
  HANDOFF_IDLE_SEC=3600 run "$H" push "$P" --dry-run
  [ "$status" -eq 0 ]
}

@test "push --dry-run reports and changes nothing" {
  run "$H" push "$P" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"session: テスト用セッション ($SID)"* ]]
  [[ "$output" == *"secret scan: clean"* ]]
  [[ "$output" == *"dry-run"* ]]
  [ ! -e "$RD" ]
  [ ! -e "$HOME/.local/state/workbench/handoff/$P.json" ]
}

@test "push copies the tree without secrets and the transcript, and records the owner" {
  run "$H" push "$P"
  [ "$status" -eq 0 ]
  [ -f "$RD/src/main.py" ]
  [ -f "$RD/.env.example" ]
  [ ! -e "$RD/.env" ]
  [ ! -e "$RD/prod.tfstate" ]
  [ ! -e "$RD/.terraform" ]
  [ ! -e "$RD/node_modules" ]
  rt="$HANDOFF_REMOTE_HOME/.claude/projects/$(enc "$RD")"
  [ -f "$rt/$SID.jsonl" ]
  [ -f "$rt/$SID/subagents/a.json" ]
  [ "$(jq -r .owner "$HOME/.local/state/workbench/handoff/$P.json")" = devbox ]
  [ "$(jq -r .owner "$HANDOFF_REMOTE_HOME/.local/state/workbench/handoff/$P.json")" = devbox ]
}

@test "push finds a session by its name" {
  run "$H" push "テスト用セッション" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"project: $P"* ]]
}

@test "push stops on secret-like strings and shows only file:line" {
  printf 'a\nkey=AKIAABCDEFGHIJKLMNOP\n' > "$LD/src/conf.py"
  run "$H" push "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"src/conf.py:2"* ]]
  [[ "$output" != *"AKIAABCDEFGHIJKLMNOP"* ]]
  [ ! -e "$RD" ]
}

@test ".handoffignore keeps a file from being sent and scanned" {
  printf 'key=AKIAABCDEFGHIJKLMNOP\n' > "$LD/local.cfg"
  echo 'local.cfg' > "$LD/.handoffignore"
  run "$H" push "$P"
  [ "$status" -eq 0 ]
  [ ! -e "$RD/local.cfg" ]
}

@test ".handoffallow sends a file but ignores its scan hits" {
  mkdir -p "$LD/tests"
  printf 'key=AKIAABCDEFGHIJKLMNOP\n' > "$LD/tests/fake.py"
  printf '# dummy keys\ntests/*.py\n' > "$LD/.handoffallow"
  run "$H" push "$P"
  [ "$status" -eq 0 ]
  [ -f "$RD/tests/fake.py" ]
  printf 'key=AKIAABCDEFGHIJKLMNOP\n' > "$RD/real.cfg"
  run "$H" pull "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"real.cfg:1"* ]]
  [[ "$output" != *"fake.py"* ]]
}

@test "push refuses a session that is still active" {
  HANDOFF_IDLE_SEC=3600 run "$H" push "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"was active"* ]]
}

@test "push --self uses the current session and skips the idle check" {
  cd "$LD/src"
  CLAUDE_CODE_SESSION_ID="$SID" HANDOFF_IDLE_SEC=3600 run "$H" push --self
  [ "$status" -eq 0 ]
  [ -f "$RD/src/main.py" ]
}

@test "a second push is refused while the devbox owns the project" {
  "$H" push "$P"
  run "$H" push "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"owned by 'devbox'"* ]]
}

@test "pull brings back changes and the transcript and returns ownership" {
  "$H" push "$P"
  echo 'print("changed on devbox")' > "$RD/src/main.py"
  echo '{"type":"assistant"}' >> "$HANDOFF_REMOTE_HOME/.claude/projects/$(enc "$RD")/$SID.jsonl"
  run "$H" pull "$P"
  [ "$status" -eq 0 ]
  grep -q 'changed on devbox' "$LD/src/main.py"
  grep -q '"assistant"' "$HOME/.claude/projects/$(enc "$LD")/$SID.jsonl"
  [ "$(jq -r .owner "$HOME/.local/state/workbench/handoff/$P.json")" = mac ]
  [ "$(jq -r .owner "$HANDOFF_REMOTE_HOME/.local/state/workbench/handoff/$P.json")" = mac ]
  # 秘密情報は手元に残ったまま
  [ -f "$LD/.env" ]
}

@test "pull stops on a conflict and --force backs up the Mac copy" {
  "$H" push "$P"
  echo 'edited on mac' > "$LD/src/main.py"
  run "$H" pull "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"CONFLICT"* ]]
  [[ "$output" == *"src/main.py"* ]]
  grep -q 'edited on mac' "$LD/src/main.py"
  run "$H" pull "$P" --force
  [ "$status" -eq 0 ]
  grep -q 'print("hi")' "$LD/src/main.py"
  grep -rq 'edited on mac' "$HOME/.local/state/workbench/handoff/backup/"
}

@test "pull stops on secret-like strings on the devbox" {
  "$H" push "$P"
  printf 'token=ghp_abcdefghijklmnopqrstuvwxyz0123456789\n' > "$RD/leak.txt"
  run "$H" pull "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"leak.txt:1"* ]]
  [ ! -e "$LD/leak.txt" ]
  [ "$(jq -r .owner "$HOME/.local/state/workbench/handoff/$P.json")" = devbox ]
}

@test "a request from the devbox is picked up by watch --once" {
  "$H" push "$P"
  echo 'from devbox' > "$RD/new.txt"
  run on_devbox "$RD" env CLAUDE_CODE_SESSION_ID="$SID" "$H" request pull --self
  [ "$status" -eq 0 ]
  [ "$(jq -r .owner "$HANDOFF_REMOTE_HOME/.local/state/workbench/handoff/$P.json")" = moving ]
  run "$H" watch --once
  [ "$status" -eq 0 ]
  [ -f "$LD/new.txt" ]
  [ "$(jq -r .status "$HANDOFF_REMOTE_HOME/.local/state/workbench/handoff/requests/$SID.json")" = done ]
  [ "$(jq -r .owner "$HOME/.local/state/workbench/handoff/$P.json")" = mac ]
}

@test "a session started on the devbox can be requested and pulled" {
  P2=dev_only
  S2=99999999-2222-3333-4444-555555555555
  mkdir -p "$HANDOFF_REMOTE_ROOT/$P2"
  echo 'made on devbox' > "$HANDOFF_REMOTE_ROOT/$P2/a.txt"
  make_transcript "$HANDOFF_REMOTE_HOME" "$HANDOFF_REMOTE_ROOT/$P2" "$S2" "開発機のセッション"
  run on_devbox "$HANDOFF_REMOTE_ROOT/$P2" env CLAUDE_CODE_SESSION_ID="$S2" "$H" request pull --self
  [ "$status" -eq 0 ]
  run "$H" watch --once
  [ "$status" -eq 0 ]
  [ -f "$HANDOFF_ROOT/$P2/a.txt" ]
  [ -f "$HOME/.claude/projects/$(enc "$HANDOFF_ROOT/$P2")/$S2.jsonl" ]
}

guard_input() {
  jq -n --arg cwd "$1" --arg tool "$2" --arg cmd "${3:-}" '{cwd: $cwd, tool_name: $tool, tool_input: {command: $cmd}}'
}

@test "guard blocks edits on the side that no longer owns the project" {
  "$H" push "$P"
  run bash -c "$(declare -f guard_input); guard_input '$LD/src' Edit | '$H' guard"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"permissionDecision": "deny"'* ]]
  run bash -c "$(declare -f guard_input); guard_input '$LD' Bash 'rm -rf src' | '$H' guard"
  [[ "$output" == *deny* ]]
  run bash -c "$(declare -f guard_input); guard_input '$LD' Bash 'handoff status' | '$H' guard"
  [ -z "$output" ]
  run bash -c "$(declare -f guard_input); guard_input '$LD' Read | '$H' guard"
  [ -z "$output" ]
}

@test "guard allows edits where there is no record or this side owns it" {
  run bash -c "$(declare -f guard_input); guard_input '$LD' Edit | '$H' guard"
  [ -z "$output" ]
  "$H" push "$P"
  run bash -c "$(declare -f guard_input); guard_input '$RD' Edit | env HOME='$HANDOFF_REMOTE_HOME' HANDOFF_SIDE=devbox HANDOFF_ROOT='$HANDOFF_REMOTE_ROOT' '$H' guard"
  [ -z "$output" ]
}

@test "install adds the guard hook once and keeps other settings" {
  mkdir -p "$HOME/.claude"
  echo '{"hooks":{"PostToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"other"}]}]},"x":1}' > "$HOME/.claude/settings.json"
  mkdir -p "$HOME/.config/workbench"
  HANDOFF_CONF="$HOME/.config/workbench/handoff.conf" run "$H" install
  [ "$status" -eq 0 ]
  HANDOFF_CONF="$HOME/.config/workbench/handoff.conf" run "$H" install
  s="$HOME/.claude/settings.json"
  [ "$(jq '[.hooks.PreToolUse[].hooks[].command | select(contains("handoff guard"))] | length' "$s")" = 1 ]
  [ "$(jq -r '.hooks.PostToolUse[0].hooks[0].command' "$s")" = other ]
  [ "$(jq -r .x "$s")" = 1 ]
  [ -L "$HOME/.local/bin/handoff" ]
}
