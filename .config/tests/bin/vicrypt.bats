#!/usr/bin/env bats

# vicrypt decrypts a file to a private temp file, opens it in $EDITOR, then
# re-encrypts the result. Editors here are stub scripts that log their args,
# the temp file's path and permissions, then apply an edit.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp/"
  mkdir -p "$HOME" "$TMPDIR" "$BATS_TEST_TMPDIR/stubs"
  export PATH="$BATS_TEST_TMPDIR/stubs:$PATH"
  export EDITOR_LOG="$BATS_TEST_TMPDIR/editor.log"
  unset VISUAL
  TARGET="$BATS_TEST_TMPDIR/secrets.md"
}

# make_editor <name> <body>: stub editor on PATH; "$f" in body is the file.
make_editor() {
  cat > "$BATS_TEST_TMPDIR/stubs/$1" <<EOF
#!/bin/bash
f="\${!#}"
echo "args: \$*" >> "\$EDITOR_LOG"
echo "file: \$f" >> "\$EDITOR_LOG"
echo "mode: \$(stat -f %Lp "\$f" 2>/dev/null || stat -c %a "\$f" 2>/dev/null)" >> "\$EDITOR_LOG"
d="\$(dirname "\$f")"
echo "dirmode: \$(stat -f %Lp "\$d" 2>/dev/null || stat -c %a "\$d")" >> "\$EDITOR_LOG"
$2
EOF
  chmod +x "$BATS_TEST_TMPDIR/stubs/$1"
  export EDITOR="$1"
}

encrypt() { printf '%s' "$2" | openssl enc -aes-256-cbc -a -salt -pbkdf2 -iter 100000 -pass "pass:$1" > "$TARGET"; }
decrypt() { openssl enc -d -aes-256-cbc -a -salt -pbkdf2 -iter 100000 -pass "pass:$1" < "$TARGET"; }
vicrypt() { printf '%s\n' "$1" | "$BIN_DIR/vicrypt" "$TARGET"; }

@test "creates a new encrypted file from what the editor writes" {
  make_editor ed 'echo "hunter2" > "$f"'
  run vicrypt pw
  [ "$status" -eq 0 ]
  ! grep -q hunter2 "$TARGET"
  [ "$(decrypt pw)" = "hunter2" ]
}

@test "opens existing contents decrypted and re-encrypts edits" {
  encrypt pw "old secret"
  make_editor ed 'grep -q "old secret" "$f" && echo "new secret" > "$f"'
  run vicrypt pw
  [ "$status" -eq 0 ]
  [ "$(decrypt pw)" = "new secret" ]
}

@test "leaves the target alone when nothing changed" {
  encrypt pw "same"
  before="$(cat "$TARGET")"
  make_editor ed ':'
  run vicrypt pw
  [ "$status" -eq 0 ]
  [ "$(cat "$TARGET")" = "$before" ]
}

@test "fails on a wrong password without opening the editor" {
  encrypt pw "secret"
  before="$(cat "$TARGET")"
  make_editor ed 'echo changed > "$f"'
  run vicrypt wrong
  [ "$status" -eq 1 ]
  [ ! -s "$EDITOR_LOG" ]
  [ "$(cat "$TARGET")" = "$before" ]
}

@test "decrypted temp file is private: mode 600 inside a mode 700 directory" {
  encrypt pw "secret"
  make_editor ed ':'
  run vicrypt pw
  [ "$status" -eq 0 ]
  grep -qx "mode: 600" "$EDITOR_LOG"
  grep -qx "dirmode: 700" "$EDITOR_LOG"
}

@test "temp file keeps the target's extension for filetype detection" {
  make_editor ed 'echo x > "$f"'
  run vicrypt pw
  grep -qE '^file: .*\.md$' "$EDITOR_LOG"
}

@test "removes the temp directory afterwards" {
  encrypt pw "secret"
  make_editor ed 'echo changed > "$f"'
  run vicrypt pw
  [ "$status" -eq 0 ]
  tmpfile="$(sed -n 's/^file: //p' "$EDITOR_LOG")"
  [[ "$tmpfile" == "${TMPDIR%/}/"* ]]
  [ ! -e "$tmpfile" ]
  [ ! -e "$(dirname "$tmpfile")" ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "turns off swap and shada when the editor is nvim or vim" {
  for e in nvim vim; do
    : > "$EDITOR_LOG"
    make_editor "$e" ':'
    run vicrypt pw
    grep -q '^args: -n -i NONE ' "$EDITOR_LOG"
  done
}

@test "passes no extra flags to other editors" {
  make_editor nano ':'
  run vicrypt pw
  grep -qE '^args: [^-]' "$EDITOR_LOG"
}

@test "accepts an editor command with arguments" {
  make_editor ed ':'
  export EDITOR="ed --wait"
  run vicrypt pw
  grep -qE '^args: --wait ' "$EDITOR_LOG"
}

@test "usage error without a filename" {
  run "$BIN_DIR/vicrypt"
  [ "$status" -eq 1 ]
  [[ "$output" == *Usage* ]]
}
