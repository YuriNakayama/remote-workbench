# shellcheck shell=bash
# 作業ツリーの同期と秘密情報の走査。
# 除外は必ず配列で rsync に渡す（変数を引用せずに渡すと zsh では分割されず、除外が効かない）。

# 外せない除外。秘密情報と、OS ごとに作り直すもの
HANDOFF_EXCLUDES=(
  --exclude='*.tfstate'
  --exclude='*.tfstate.*'
  --exclude='.terraform/'
  --exclude='*.tfvars'
  --exclude='backend.hcl'
  --include='.env.example'
  --exclude='.env'
  --exclude='.env.*'
  --exclude='*.pem'
  --exclude='*.p12'
  --exclude='id_rsa*'
  --exclude='id_ecdsa*'
  --exclude='id_ed25519*'
  --exclude='kaggle.json'
  --exclude='.aws/'
  --exclude='.netrc'
  --exclude='.DS_Store'
  --exclude='node_modules/'
  --exclude='.venv/'
)

# 秘密情報らしい文字列。値は表示せず、ファイル名と行番号だけを示す
HANDOFF_SECRET_PATTERNS=(
  -e 'AKIA[0-9A-Z]{16}'
  -e 'ASIA[0-9A-Z]{16}'
  -e 'aws_secret_access_key'
  -e 'tskey-[A-Za-z0-9-]{10,}'
  -e 'sk-ant-[A-Za-z0-9_-]{20,}'
  -e 'gh[pousr]_[A-Za-z0-9]{30,}'
  -e 'github_pat_[A-Za-z0-9_]{20,}'
  -e 'xox[abpr]-[A-Za-z0-9-]{10,}'
  -e '-----BEGIN [A-Z ]*PRIVATE KEY-----'
)

# プロジェクトの .handoffignore を足した除外の一覧を、配列 EX に入れる
build_excludes() {
  local dir="$1"
  EX=("${HANDOFF_EXCLUDES[@]}")
  if [ -f "$dir/.handoffignore" ]; then EX+=(--exclude-from="$dir/.handoffignore"); fi
}

# 転送の対象になるファイルを、相対パスで 1 行ずつ出す
list_files() {
  local dir="$1" tmp line
  build_excludes "$dir"
  tmp="$(mktemp -d)"
  rsync -an -v "${EX[@]}" "$dir/" "$tmp/" 2>/dev/null | while IFS= read -r line; do
    if [ -n "$line" ] && [ -f "$dir/$line" ] && [ ! -L "$dir/$line" ]; then printf '%s\n' "$line"; fi
  done
  rmdir "$tmp"
}

# 秘密情報を走査する。当たりがあれば「ファイル:行」を出して 1 を返す
# .handoffallow に書いたファイルの当たりは無視する（ファイルは送る）
scan_secrets() {
  local dir="$1" hits
  hits="$(cd "$dir" && list_files "$dir" | grep -v '^\.git/' | tr '\n' '\0' \
    | { xargs -0 grep -nIHE "${HANDOFF_SECRET_PATTERNS[@]}" 2>/dev/null || true; } | cut -d: -f1,2)"
  if [ -n "$hits" ] && [ -f "$dir/.handoffallow" ]; then
    hits="$(printf '%s\n' "$hits" | filter_allowed "$dir/.handoffallow")"
  fi
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits"
    return 1
  fi
}

# .handoffallow に書いたパス（glob 可）の当たりを除く。テストのダミー鍵や、走査パターンの定義など
filter_allowed() {
  local allow="$1" hit file pat ok
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    file="${hit%:*}"
    ok=0
    while IFS= read -r pat; do
      case "$pat" in ''|'#'*) continue ;; esac
      # shellcheck disable=SC2254
      case "$file" in $pat) ok=1; break ;; esac
    done < "$allow"
    [ "$ok" = 1 ] || printf '%s\n' "$hit"
  done
}

# 転送対象のハッシュ一覧（パスで整列）。衝突の検出に使う
hash_tree() {
  local dir="$1"
  (cd "$dir" && list_files "$dir" | tr '\n' '\0' | xargs -0 "${SHA256_CMD[@]}" 2>/dev/null | sort -k2)
}

# ファイル数と合計バイト数
tree_summary() {
  local dir="$1" files n bytes
  files="$(list_files "$dir")"
  if [ -z "$files" ]; then echo "0 files, 0 bytes"; return; fi
  n="$(printf '%s\n' "$files" | wc -l | tr -d ' ')"
  bytes="$(cd "$dir" && printf '%s\n' "$files" | tr '\n' '\0' | xargs -0 cat | wc -c | tr -d ' ')"
  printf '%s files, %s bytes\n' "$n" "$bytes"
}

# src/ を dst/ へ写す。削除は反映しない
sync_tree() {
  local src="$1" dst="$2"
  build_excludes "$src"
  rsync -a "${EX[@]}" "$src/" "$dst/"
}

# 相手側の src/ を、こちらの dst/ へ写す。除外は相手側の .handoffignore も含める
sync_tree_from_remote() {
  local rsrc="$1" dst="$2" ignore
  EX=("${HANDOFF_EXCLUDES[@]}")
  ignore="$(mktemp)"
  remote "cat $(sq "$rsrc/.handoffignore") 2>/dev/null" > "$ignore" || true
  [ -s "$ignore" ] && EX+=(--exclude-from="$ignore")
  mkdir -p "$dst"
  rsync -a "${EX[@]}" "$(rpath "$rsrc")/" "$dst/"
  rm -f "$ignore"
}
