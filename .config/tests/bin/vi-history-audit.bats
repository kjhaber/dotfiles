#!/usr/bin/env bats

# vi-history-audit lists the files where nvim (and coc) keep history, counts
# entries containing a fixed string, and with --purge removes them. ShaDa
# files are built and read back with real headless nvim.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  unset XDG_STATE_HOME XDG_CONFIG_HOME
  STATE="$HOME/.local/state/nvim"
  mkdir -p "$STATE/shada" "$STATE/swap" "$STATE/undo" "$BATS_TEST_TMPDIR/stubs"
  export PATH="$BATS_TEST_TMPDIR/stubs:$PATH"
  SHADA="$STATE/shada/main.shada"
  YANK="$HOME/.config/coc/extensions/coc-yank-data/yank"
}

# make_shada <file>: register a + search history hold the secret; register b doesn't.
make_shada() {
  nvim --headless -u NONE -i "$1" \
    -c 'call setreg("a", "pw is hunter2")' -c 'call setreg("b", "keepme")' \
    -c 'call histadd("search", "hunter2")' -c 'call histadd("cmd", "echo ok")' -c 'qa'
}

# shada_eval <file> <expr>: prints expr evaluated in nvim after reading the file.
shada_eval() {
  nvim --headless -u NONE -i "$1" -c "redir! > $BATS_TEST_TMPDIR/out | silent echon $2 | redir END" -c 'set shada= | qa!'
  cat "$BATS_TEST_TMPDIR/out"
}

secret_files() {
  echo "hunter2 in swap" > "$STATE/swap/%tmp%secret.md.swp"
  echo "clean swap" > "$STATE/swap/%tmp%other.md.swp"
  echo "hunter2 undo" > "$STATE/undo/%tmp%secret.md"
  mkdir -p "$(dirname "$YANK")"
  printf '%s\n' 'abc|/tmp/x|1|0|v|md' 'hunter2' > "$YANK"
}

@test "lists history files with no pattern" {
  make_shada "$SHADA"
  secret_files
  run "$BIN_DIR/vi-history-audit"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$SHADA"* ]]
  [[ "$output" == *"%tmp%secret.md.swp"* ]]
  [[ "$output" == *"$STATE/undo/%tmp%secret.md"* ]]
  [[ "$output" == *"$YANK"* ]]
}

@test "notes stale shada temp files" {
  make_shada "$STATE/shada/main.shada.tmp.b"
  run "$BIN_DIR/vi-history-audit"
  [[ "$output" == *"main.shada.tmp.b"*"stale"* ]]
}

@test "counts matching shada entries and file lines" {
  make_shada "$SHADA"
  secret_files
  run "$BIN_DIR/vi-history-audit" hunter2
  [ "$status" -eq 0 ]
  echo "$output" | grep -E "^ *2 .*$SHADA"
  echo "$output" | grep -E "^ *1 .*%tmp%secret.md.swp"
  echo "$output" | grep -E "^ *0 .*%tmp%other.md.swp"
}

@test "never prints the pattern itself" {
  make_shada "$SHADA"
  secret_files
  run "$BIN_DIR/vi-history-audit" hunter2
  [[ "$output" != *hunter2* ]]
  run "$BIN_DIR/vi-history-audit" --purge hunter2
  [[ "$output" != *hunter2* ]]
}

@test "-s reads the pattern from a hidden prompt" {
  make_shada "$SHADA"
  run bash -c "echo hunter2 | '$BIN_DIR/vi-history-audit' -s"
  [ "$status" -eq 0 ]
  echo "$output" | grep -E "^ *2 .*$SHADA"
}

@test "pattern is a fixed string, not a regex" {
  make_shada "$SHADA"
  run "$BIN_DIR/vi-history-audit" 'hunt.r2'
  echo "$output" | grep -E "^ *0 .*$SHADA"
}

@test "purge drops matching shada entries and keeps the rest readable" {
  make_shada "$SHADA"
  run "$BIN_DIR/vi-history-audit" --purge hunter2
  [ "$status" -eq 0 ]
  ! grep -aqF hunter2 "$SHADA"
  [ "$(shada_eval "$SHADA" 'getreg("a") . "|" . getreg("b") . "|" . histget("cmd", -1)')" = "|keepme|echo ok" ]
}

@test "purge deletes matching swap, undo, stale shada and coc-yank files only" {
  secret_files
  make_shada "$STATE/shada/main.shada.tmp.c"
  run "$BIN_DIR/vi-history-audit" --purge hunter2
  [ "$status" -eq 0 ]
  [ ! -e "$STATE/swap/%tmp%secret.md.swp" ]
  [ ! -e "$STATE/undo/%tmp%secret.md" ]
  [ ! -e "$STATE/shada/main.shada.tmp.c" ]
  [ ! -e "$YANK" ]
  [ -e "$STATE/swap/%tmp%other.md.swp" ]
}

@test "purge skips swap files an editor still has open" {
  secret_files
  cat > "$BATS_TEST_TMPDIR/stubs/lsof" <<'EOF'
#!/bin/bash
[[ "${!#}" == *secret.md.swp ]] && echo 4242
exit 0
EOF
  chmod +x "$BATS_TEST_TMPDIR/stubs/lsof"
  run "$BIN_DIR/vi-history-audit" --purge hunter2
  [ -e "$STATE/swap/%tmp%secret.md.swp" ]
  [[ "$output" == *"in use"* ]]
}

@test "purge warns that running nvim sessions rewrite shada on exit" {
  make_shada "$SHADA"
  run "$BIN_DIR/vi-history-audit" --purge hunter2
  [[ "$output" == *"running nvim"* ]]
}

@test "purge without a pattern is a usage error" {
  run "$BIN_DIR/vi-history-audit" --purge
  [ "$status" -eq 2 ]
  [[ "$output" == *Usage* ]]
}

@test "honors XDG_STATE_HOME" {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/xdg"
  mkdir -p "$XDG_STATE_HOME/nvim/shada"
  make_shada "$XDG_STATE_HOME/nvim/shada/main.shada"
  run "$BIN_DIR/vi-history-audit"
  [[ "$output" == *"$XDG_STATE_HOME/nvim/shada/main.shada"* ]]
}

@test "says so when there is nothing on disk" {
  run "$BIN_DIR/vi-history-audit"
  [ "$status" -eq 0 ]
  [[ "$output" == *"No nvim history files"* ]]
}
