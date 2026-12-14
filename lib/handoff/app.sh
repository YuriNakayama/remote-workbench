# shellcheck shell=bash
# アプリ方式: 公式の compact をかけた写しを送り、開発機の新しいセッション（デスクトップアプリの
# SSH 接続で開く）に、SessionStart フックで要約を読み込ませる。設計: docs/design/session-handoff.md
#
# 受け取り箱（開発機）: $HANDOFF_STATE_DIR/inbox/<project の / を %2F にしたもの>/
#   transcript.jsonl  compact をかけた写しの会話記録（全文。検索用も兼ねる）
#   meta.json         project, subdir, source_session_id, source_session_name, from, created_at, consumed_at

# compact にそえる指示。要約の形は公式に任せ、残してほしい観点だけを書く
HANDOFF_COMPACT_PROMPT="${HANDOFF_COMPACT_PROMPT:-このあと開発機（Lightsail）の新しいセッションで作業を続けるための引き継ぎとして要約してください。利用者の指示と決まったこと、未完了の作業と次にやること、扱っているファイルのパスを必ず残してください。}"

inbox_dir() { printf '%s/inbox/%s\n' "$HANDOFF_STATE_DIR" "$(state_key "$1")"; }

# inbox_set <project> <subdir> <source sid> <source name> <from dir>: 受け取り箱の meta.json を書く（未使用にする）
inbox_set() {
  local d tmp
  d="$(inbox_dir "$1")"
  mkdir -p "$d"
  tmp="$d/meta.json.tmp.$$"
  jq -n --arg p "$1" --arg sub "$2" --arg sid "$3" --arg name "$4" --arg from "$5" --arg at "$(now_iso)" \
    '{project: $p, subdir: $sub, source_session_id: $sid, source_session_name: $name, from: $from, created_at: $at, consumed_at: null}' > "$tmp"
  mv "$tmp" "$d/meta.json"
}

# inbox_consume <project> <session id>: 使用済みの印を付ける
inbox_consume() {
  local f tmp
  f="$(inbox_dir "$1")/meta.json"
  tmp="$f.tmp.$$"
  jq --arg at "$(now_iso)" --arg sid "$2" '.consumed_at = $at | .consumed_by = $sid' "$f" > "$tmp"
  mv "$tmp" "$f"
}

# scan_file <file>: 1 つのファイルを秘密情報のパターンで走査し、当たった行番号だけを出す
scan_file() {
  local hits
  hits="$({ grep -nIE "${HANDOFF_SECRET_PATTERNS[@]}" "$1" 2>/dev/null || true; } | cut -d: -f1 | tr '\n' ' ')"
  if [ -n "$hits" ]; then printf 'lines %s\n' "$hits"; return 1; fi
}

# app_context_header <from dir> <to dir> <source name> <transcript>
app_context_header() {
  printf '%s' "【handoff】この会話は、Mac のセッション「$3」を開発機へ移して引き継いだものです。以下は前の会話に公式の compact をかけた結果（要約と、その後に続いた記録）です。作業場所は Mac の $1 から開発機の $2 に変わりました。要約に出てくる $1 のパスは $2 に読み替えてください。元の会話の全文は $4 にあります。要約にない細部が要るときは、このファイルを検索してください。移動はすでに完了しています。利用者の最初の指示に従って、続きから作業してください。"
}

# ---------------------------------------------------------------------------
# Mac 側: push --via app の本体。cmd_push が P, SID, SNAME, SCWD, SUB を決めてから呼ぶ
# push_app <Mac のプロジェクト> <開発機のプロジェクト> <会話記録の当たりを許すなら 1>

push_app() {
  local ld="$1" rd="$2" allow_hits="$3" copy cpath hits idir
  echo "compact: making a compacted copy of the conversation (the original is not changed)"
  copy="$(agent_compact_copy "$SCWD" "$SID" "$HANDOFF_COMPACT_PROMPT")" || die "compact failed; nothing was sent"
  cpath="$(agent_transcript "$SCWD" "$copy")"
  [ -f "$cpath" ] || die "compacted copy not found: $cpath"
  if ! agent_has_compact "$cpath"; then
    agent_remove_session "$SCWD" "$copy"
    die "the copy has no compact summary; nothing was sent"
  fi
  if ! hits="$(scan_file "$cpath")"; then
    if [ "$allow_hits" = 1 ]; then
      echo "secret-like strings in the conversation ($hits); sending anyway (--allow-transcript-hits)"
    else
      agent_remove_session "$SCWD" "$copy"
      echo "secret-like strings found in the conversation ($hits). Nothing was sent."
      echo "The whole conversation goes to the devbox. If these are known to be harmless, re-run with --allow-transcript-hits."
      exit 1
    fi
  fi

  push_tree "$ld" "$rd" "$(remote_home)"
  idir="$(remote_handoff _inbox-dir "$P")"
  rsync -a "$cpath" "$(rpath "$idir/transcript.jsonl")"
  remote_handoff _inbox-set "$P" "$SUB" "$SID" "$SNAME" "$ld$SUB"
  agent_remove_session "$SCWD" "$copy"

  remote_handoff _manifest-set "$P" devbox "$SID" "$SNAME" "" "$SUB"
  manifest_set "$P" devbox "$SID" "$SNAME" "" "$SUB"

  echo "moved: $P is now owned by the devbox"
  echo "inbox: $idir"
  echo "prepare: rebuilding caches on the devbox (log: $(remote_handoff _prepare-bg "$P"))"
  echo "open-session: host=$HANDOFF_REMOTE_HOST cwd=$rd$SUB"
  echo "Open a new session in the desktop app with the SSH connection '$HANDOFF_REMOTE_HOST' in $rd$SUB. The summary is loaded when it starts."
  echo "The session on the Mac stays; archive it once the new session has picked up the work."
}

# ---------------------------------------------------------------------------
# 開発機側: SessionStart フック。受け取り箱があれば、compact の結果を読み込ませる

cmd_session_start() {
  local input cwd src sid P d meta ctx from to name
  input="$(cat)"
  [ "$HANDOFF_SIDE" = devbox ] || exit 0
  cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)" || exit 0
  src="$(printf '%s' "$input" | jq -r '.source // empty' 2>/dev/null)" || exit 0
  sid="$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)" || exit 0
  [ "$src" = startup ] || exit 0
  [ -n "$cwd" ] || exit 0
  P="$(manifest_of_dir "$cwd")" || P="$(unit_of_dir "$cwd")" || exit 0
  d="$(inbox_dir "$P")"
  meta="$d/meta.json"
  [ -f "$meta" ] && [ -f "$d/transcript.jsonl" ] || exit 0
  [ "$(jq -r '.consumed_at // empty' "$meta")" = "" ] || exit 0

  from="$(jq -r '.from // empty' "$meta")"
  name="$(jq -r '.source_session_name // empty' "$meta")"
  to="$HANDOFF_ROOT/$P$(jq -r '.subdir // empty' "$meta")"
  if ctx="$(agent_after_compact "$d/transcript.jsonl")"; then
    ctx="$(app_context_header "$from" "$to" "$name" "$d/transcript.jsonl")

$ctx"
  else
    ctx="【handoff】Mac のセッション「$name」からの引き継ぎを受け取りましたが、compact の要約が見つかりませんでした。元の会話の全文は $d/transcript.jsonl にあります。作業場所は Mac の $from から開発機の $to に変わりました。"
  fi
  inbox_consume "$P" "$sid" || true
  # 開発機の新しいセッションを、このプロジェクトのセッションとして記録する（Mac への pull で使う）
  if [ -n "$sid" ] && [ -f "$(manifest_path "$P")" ]; then
    local f tmp
    f="$(manifest_path "$P")"; tmp="$f.tmp.$$"
    jq --arg sid "$sid" '.session_id = $sid' "$f" > "$tmp" && mv "$tmp" "$f"
  fi
  jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
}
