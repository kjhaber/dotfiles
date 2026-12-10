#!/usr/bin/env bats

# claude-config-sync merges $HOME/.config/claude + $HOME/.config-local/claude into
# $HOME/.claude. HOME is faked so the real ~/.claude is never touched.
# Interactive (TTY) runs are simulated with script(1), which gives the child a pty.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  GLOBAL="$HOME/.config/claude"
  DEST="$HOME/.claude"
  mkdir -p "$GLOBAL/skills/foo" "$DEST"
  echo "# global" > "$GLOBAL/CLAUDE.md"
  echo '{"a":1}' > "$GLOBAL/settings.json"
  echo "skill" > "$GLOBAL/skills/foo/SKILL.md"
}

# run_tty <input> : runs claude-config-sync on a pty, feeding <input> to it.
# stdin is held open until script(1) exits: it sends ^D on stdin EOF, which would race
# the input. Process substitution (not a pipe) so nothing waits on the trailing sleep.
run_tty() {
  local feed="printf '$1'; sleep 30"
  if script -q /dev/null true 2>/dev/null; then
    run bash -c "script -q /dev/null '$BIN_DIR/claude-config-sync' < <($feed 2>/dev/null 3>&-)"
  else
    run bash -c "script -qec '$BIN_DIR/claude-config-sync' /dev/null < <($feed 2>/dev/null 3>&-)"
  fi
}

# drift : makes every managed file in DEST differ from the merged config.
drift() {
  "$BIN_DIR/claude-config-sync" < /dev/null
  echo "# installer edit" > "$DEST/CLAUDE.md"
  echo '{"a":1,"hooks":{"x":1}}' > "$DEST/settings.json"
  mkdir -p "$DEST/skills/installer-skill"
  echo "extra" > "$DEST/skills/installer-skill/SKILL.md"
}

@test "first install copies config even when not on a TTY" {
  run "$BIN_DIR/claude-config-sync" < /dev/null
  [ "$status" -eq 0 ]
  diff "$GLOBAL/CLAUDE.md" "$DEST/CLAUDE.md"
  [ "$(jq -c . "$DEST/settings.json")" = '{"a":1}' ]
  [ -f "$DEST/skills/foo/SKILL.md" ]
}

@test "non-TTY stdin: drift is kept without prompting" {
  drift
  run "$BIN_DIR/claude-config-sync" < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" != *"drifted"* ]]
  [ "$(cat "$DEST/CLAUDE.md")" = "# installer edit" ]
  [ "$(jq -c . "$DEST/settings.json")" = '{"a":1,"hooks":{"x":1}}' ]
  [ -f "$DEST/skills/installer-skill/SKILL.md" ]
}

@test "non-TTY stdout (captured output): drift is kept without prompting" {
  drift
  # stdin is a pty but stdout is a pipe, like $(claude -p ...) run from a terminal.
  if script -q /dev/null true 2>/dev/null; then
    run bash -c "script -q /dev/null bash -c '\"$BIN_DIR/claude-config-sync\" | cat' < /dev/null"
  else
    run bash -c "script -qec '\"$BIN_DIR/claude-config-sync\" | cat' /dev/null < /dev/null"
  fi
  [ "$status" -eq 0 ]
  [[ "$output" != *"drifted"* ]]
  [ "$(cat "$DEST/CLAUDE.md")" = "# installer edit" ]
}

@test "TTY: drift prompts and [e] exits non-zero" {
  drift
  run_tty 'e\n'
  [ "$status" -ne 0 ]
  [[ "$output" == *"CLAUDE.md has drifted"* ]]
}

@test "TTY: drift prompts and [o] overwrites" {
  drift
  run_tty 'o\no\no\n'
  [ "$status" -eq 0 ]
  diff "$GLOBAL/CLAUDE.md" "$DEST/CLAUDE.md"
  [ "$(jq -c . "$DEST/settings.json")" = '{"a":1}' ]
  [ ! -e "$DEST/skills/installer-skill" ]
}
