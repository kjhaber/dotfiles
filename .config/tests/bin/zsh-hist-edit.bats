#!/usr/bin/env bats

# zsh-hist-edit opens the zsh history file in $EDITOR via a temp copy,
# then writes the result back in place. Editors here are stub scripts.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME" "$BATS_TEST_TMPDIR/stubs"
  unset HISTFILE VISUAL
  HIST="$HOME/.zsh-histfile"
  printf '%s\n' ': 1:0;ls' ': 2:0;export TOKEN=secret' ': 3:0;git status' > "$HIST"
  chmod 600 "$HIST"
}

# make_editor <body>: writes a stub editor; "$1" inside body is the file to edit.
make_editor() {
  printf '#!/bin/bash\n%s\n' "$1" > "$BATS_TEST_TMPDIR/stubs/ed"
  chmod +x "$BATS_TEST_TMPDIR/stubs/ed"
  export EDITOR="$BATS_TEST_TMPDIR/stubs/ed"
}

DROP_SECRET='grep -v secret "$1" > "$1.new"; cat "$1.new" > "$1"; rm "$1.new"'

@test "edits the default history file in place" {
  make_editor "$DROP_SECRET"
  run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 0 ]
  run cat "$HIST"
  [ "$output" = "$(printf '%s\n' ': 1:0;ls' ': 3:0;git status')" ]
}

@test "prints a reminder to reload open shells after a change" {
  make_editor "$DROP_SECRET"
  run "$BIN_DIR/zsh-hist-edit"
  [[ "$output" == *"exec zsh"* ]]
}

@test "keeps the file's permissions" {
  make_editor "$DROP_SECRET"
  run "$BIN_DIR/zsh-hist-edit"
  [ "$(stat -f %Lp "$HIST" 2>/dev/null || stat -c %a "$HIST")" = 600 ]
}

@test "honors HISTFILE when exported" {
  other="$BATS_TEST_TMPDIR/other-hist"
  printf '%s\n' ': 9:0;echo secret' ': 9:0;pwd' > "$other"
  make_editor "$DROP_SECRET"
  HISTFILE="$other" run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 0 ]
  [ "$(cat "$other")" = ': 9:0;pwd' ]
  grep -q secret "$HIST"
}

@test "a file argument overrides HISTFILE" {
  other="$BATS_TEST_TMPDIR/other-hist"
  printf '%s\n' ': 9:0;echo secret' > "$other"
  make_editor "$DROP_SECRET"
  HISTFILE="$HIST" run "$BIN_DIR/zsh-hist-edit" "$other"
  [ "$status" -eq 0 ]
  [ ! -s "$other" ]
  grep -q secret "$HIST"
}

@test "prefers VISUAL over EDITOR" {
  make_editor 'exit 1'
  printf '#!/bin/bash\n%s\n' "$DROP_SECRET" > "$BATS_TEST_TMPDIR/stubs/vis"
  chmod +x "$BATS_TEST_TMPDIR/stubs/vis"
  VISUAL="$BATS_TEST_TMPDIR/stubs/vis" run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 0 ]
  ! grep -q secret "$HIST"
}

@test "editor command may include arguments" {
  make_editor '[ "$1" = "-f" ] || exit 1; shift; '"$DROP_SECRET"
  EDITOR="$EDITOR -f" run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 0 ]
  ! grep -q secret "$HIST"
}

@test "keeps commands other shells append while editing" {
  make_editor "$DROP_SECRET"' ; echo ": 4:0;make all" >> "'"$HIST"'"'
  run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 0 ]
  run cat "$HIST"
  [ "$output" = "$(printf '%s\n' ': 1:0;ls' ': 3:0;git status' ': 4:0;make all')" ]
}

@test "leaves the file alone when the editor fails" {
  before="$(cat "$HIST")"
  make_editor "$DROP_SECRET"'; exit 1'
  run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -ne 0 ]
  [ "$(cat "$HIST")" = "$before" ]
}

@test "leaves the file untouched when nothing changed" {
  touch -t 202001010000 "$HIST"
  make_editor 'true'
  run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 0 ]
  [ -z "$(find "$HIST" -newermt 2021-01-01)" ]
  [[ "$output" != *"exec zsh"* ]]
}

@test "errors when the history file is missing" {
  rm "$HIST"
  make_editor 'true'
  run "$BIN_DIR/zsh-hist-edit"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not found"* ]]
}

@test "removes its temp copy" {
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  make_editor "$DROP_SECRET"
  run "$BIN_DIR/zsh-hist-edit"
  [ -z "$(ls -A "$TMPDIR")" ]
}
