#!/usr/bin/env bats

# nvim/lua/sensitive-buffer.lua: buffers for vicrypt temp files get no swap or
# undo file, and the session stops writing shada and using the system
# clipboard. Runs real headless nvim with only this module loaded.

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
}

# nv <file> <vimscript expr> [init cmd]: starts nvim with an init file that
# sets up the module, then runs the optional init cmd (as init.lua does after
# setup), opens file, prints expr.
nv() {
  cat > "$BATS_TEST_TMPDIR/init.vim" <<INIT
set directory=$SWAPDIR// undofile shada='100 clipboard=unnamed
lua package.path = '$LUA_DIR/?.lua;' .. package.path
lua require('sensitive-buffer').setup()
${3:-}
INIT
  nvim --headless -u "$BATS_TEST_TMPDIR/init.vim" -i NONE \
    -c "redir! > $BATS_TEST_TMPDIR/out | silent echon $2 | redir END" \
    -c "qa!" "$1" 2>&1
  cat "$BATS_TEST_TMPDIR/out"
}

@test "vicrypt temp buffer has no swap or undo file" {
  run nv "$SECRET_DIR/plain.md" '&l:swapfile . "," . &l:undofile'
  [ "$output" = "0,0" ]
}

@test "no swap file is created on disk for a vicrypt buffer" {
  run nv "$SECRET_DIR/plain.md" 'len(glob("'"$SWAPDIR"'/*", 0, 1))'
  [ "$output" = "0" ]
}

@test "vicrypt buffer disables shada and clipboard for the session" {
  run nv "$SECRET_DIR/plain.md" '&shada . "|" . &clipboard'
  [ "$output" = "|" ]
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
  [ "$output" = "0,0,," ]
}

@test "no swap file on disk for a command-line file after syntax enable" {
  run nv "$SECRET_DIR/plain.md" 'len(glob("'"$SWAPDIR"'/*", 0, 1))' 'syntax enable'
  [ "$output" = "0" ]
}

@test "ordinary command-line files keep their settings after syntax enable" {
  run nv "$BATS_TEST_TMPDIR/notes.md" '&l:swapfile . "," . &shada' 'syntax enable'
  [ "$output" = "1,'100" ]
}
