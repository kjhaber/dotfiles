#!/usr/bin/env bats

# nvim/lua/sensitive-buffer.lua: buffers for vicrypt temp files get no swap or
# undo file, and the session stops writing shada. Yanks still reach the
# system clipboard, which is cleared after a delay or when the buffer closes
# or nvim exits (if it still holds the yanked text). Runs real headless nvim
# with only this module loaded and a fake clipboard provider backed by $CLIP.

setup() {
  LUA_DIR="$(cd "$BATS_TEST_DIRNAME/../../nvim/lua" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  mkdir -p "$HOME" "$XDG_STATE_HOME"
  SWAPDIR="$BATS_TEST_TMPDIR/swap"
  mkdir -p "$SWAPDIR"
  SECRET_DIR="$BATS_TEST_TMPDIR/vicrypt.Ab12Cd"
  mkdir -p "$SECRET_DIR"
  echo "hunter2" > "$SECRET_DIR/plain.md"
  echo "ordinary" > "$BATS_TEST_TMPDIR/notes.md"
  CLIP="$BATS_TEST_TMPDIR/clipboard"
  : > "$CLIP"
  SB_OPTS="{}"
}

# write_init [init cmd]: init file that sets up the module (with $SB_OPTS),
# then runs the optional init cmd, as init.lua does after setup.
write_init() {
  cat > "$BATS_TEST_TMPDIR/init.vim" <<INIT
set directory=$SWAPDIR// undofile shada='100 clipboard=unnamed
let g:clipboard = {'name': 'fake', 'cache_enabled': 0,
  \ 'copy': {'+': ['sh', '-c', 'cat > $CLIP'], '*': ['sh', '-c', 'cat > $CLIP']},
  \ 'paste': {'+': ['cat', '$CLIP'], '*': ['cat', '$CLIP']}}
lua package.path = '$LUA_DIR/?.lua;' .. package.path
lua require('sensitive-buffer').setup($SB_OPTS)
${1:-}
INIT
}

# nv <file> <vimscript expr> [init cmd]: opens file, prints expr.
nv() {
  write_init "${3:-}"
  nvim --headless -u "$BATS_TEST_TMPDIR/init.vim" -i NONE \
    -c "redir! > $BATS_TEST_TMPDIR/out | silent echon $2 | redir END" \
    -c "qa!" "$1" 2>&1
  cat "$BATS_TEST_TMPDIR/out"
}

# nvrun <file> <ex cmd>...: opens file, runs each ex cmd, then quits.
nvrun() {
  local file="$1" args=()
  shift
  for c in "$@"; do args+=(-c "$c"); done
  write_init
  nvim --headless -u "$BATS_TEST_TMPDIR/init.vim" -i NONE "${args[@]}" -c "qa!" "$file" 2>&1
}

@test "vicrypt temp buffer has no swap or undo file" {
  run nv "$SECRET_DIR/plain.md" '&l:swapfile . "," . &l:undofile'
  [ "$output" = "0,0" ]
}

@test "no swap file is created on disk for a vicrypt buffer" {
  run nv "$SECRET_DIR/plain.md" 'len(glob("'"$SWAPDIR"'/*", 0, 1))'
  [ "$output" = "0" ]
}

@test "vicrypt buffer disables shada but keeps the clipboard setting" {
  run nv "$SECRET_DIR/plain.md" '&shada . "|" . &clipboard'
  [ "$output" = "|unnamed" ]
}

@test "vicrypt buffer is not attached to coc" {
  run nv "$SECRET_DIR/plain.md" 'b:coc_enabled'
  [ "$output" = "0" ]
}

@test "legacy flat vicrypt temp names are covered too" {
  echo "hunter2" > "$BATS_TEST_TMPDIR/vicrypt.Xy34Zw.md"
  run nv "$BATS_TEST_TMPDIR/vicrypt.Xy34Zw.md" '&l:swapfile . "," . &shada'
  [ "$output" = "0," ]
}

@test "ordinary files keep their settings" {
  run nv "$BATS_TEST_TMPDIR/notes.md" '&l:swapfile . "," . &l:undofile . "," . &shada . "," . &clipboard'
  [ "$output" = "1,1,'100,unnamed" ]
}

@test "files merely named like vicrypt are not matched" {
  echo x > "$BATS_TEST_TMPDIR/vicrypt.bats"
  run nv "$BATS_TEST_TMPDIR/vicrypt.bats" '&l:swapfile'
  [ "$output" = "1" ]
}

# `syntax enable` in init (as ~/.config/nvim/init.lua does) makes nvim skip
# BufReadPre for files given on the command line.
@test "protects a command-line file even when init runs syntax enable" {
  run nv "$SECRET_DIR/plain.md" '&l:swapfile . "," . &l:undofile . "," . &shada . "," . &clipboard' 'syntax enable'
  [ "$output" = "0,0,,unnamed" ]
}

@test "no swap file on disk for a command-line file after syntax enable" {
  run nv "$SECRET_DIR/plain.md" 'len(glob("'"$SWAPDIR"'/*", 0, 1))' 'syntax enable'
  [ "$output" = "0" ]
}

@test "ordinary command-line files keep their settings after syntax enable" {
  run nv "$BATS_TEST_TMPDIR/notes.md" '&l:swapfile . "," . &shada' 'syntax enable'
  [ "$output" = "1,'100" ]
}

@test "yanks in a vicrypt buffer still reach the clipboard" {
  SB_OPTS="{clear_after_ms = 60000}"
  nvrun "$SECRET_DIR/plain.md" 'normal! yy' "call writefile([getreg('+')], '$BATS_TEST_TMPDIR/seen')"
  [ "$(cat "$BATS_TEST_TMPDIR/seen")" = "hunter2" ]
}

# Ex cmds that save the clipboard right after a yank, and later.
save_clip() { echo "call writefile([getreg('+')], '$BATS_TEST_TMPDIR/$1')"; }
yanked_then() { [ "$(cat "$BATS_TEST_TMPDIR/before")" = "hunter2" ] && [ "$(cat "$BATS_TEST_TMPDIR/seen")" = "$1" ]; }

@test "clipboard is cleared after the delay" {
  SB_OPTS="{clear_after_ms = 200}"
  nvrun "$SECRET_DIR/plain.md" 'normal! yy' "$(save_clip before)" 'sleep 600m' "$(save_clip seen)"
  yanked_then ""
}

@test "deletes count as yanks" {
  SB_OPTS="{clear_after_ms = 200}"
  nvrun "$SECRET_DIR/plain.md" 'normal! dd' "$(save_clip before)" 'sleep 600m' "$(save_clip seen)"
  yanked_then ""
}

@test "the default delay is 30 seconds" {
  write_init
  nvim --headless -u "$BATS_TEST_TMPDIR/init.vim" -i NONE \
    -c "lua vim.fn.writefile({tostring(require('sensitive-buffer').clear_after_ms)}, '$BATS_TEST_TMPDIR/seen')" -c 'qa!'
  [ "$(cat "$BATS_TEST_TMPDIR/seen")" = "30000" ]
}

@test "leaves the clipboard alone if something else was copied since" {
  SB_OPTS="{clear_after_ms = 200}"
  nvrun "$SECRET_DIR/plain.md" 'normal! yy' "$(save_clip before)" "call writefile(['other'], '$CLIP')" 'sleep 600m'
  cp "$CLIP" "$BATS_TEST_TMPDIR/seen"
  yanked_then "other"
}

@test "clipboard is cleared when nvim exits" {
  SB_OPTS="{clear_after_ms = 60000}"
  nvrun "$SECRET_DIR/plain.md" 'normal! yy' "$(save_clip before)"
  sleep 0.3
  cp "$CLIP" "$BATS_TEST_TMPDIR/seen"
  yanked_then ""
}

@test "clipboard is cleared when the vicrypt buffer is closed" {
  SB_OPTS="{clear_after_ms = 60000}"
  nvrun "$SECRET_DIR/plain.md" 'normal! yy' "$(save_clip before)" "edit $BATS_TEST_TMPDIR/notes.md" 'bwipeout! #' \
    'sleep 300m' "$(save_clip seen)"
  yanked_then ""
}

@test "yanks in ordinary buffers are left on the clipboard" {
  SB_OPTS="{clear_after_ms = 200}"
  nvrun "$BATS_TEST_TMPDIR/notes.md" 'normal! yy' 'sleep 600m'
  sleep 0.3
  [ "$(cat "$CLIP")" = "ordinary" ]
}
