#!/usr/bin/env bats

# claude-config-sync merges $HOME/.config/claude + $HOME/.config-local/claude into
# $HOME/.claude. HOME is faked so the real ~/.claude is never touched.
# Interactive (TTY) runs are simulated with script(1), which gives the child a pty.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  unset XDG_STATE_HOME MERGE_STATE_DIR MERGE_MODE CLAUDE_BIN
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

@test "non-TTY: new source files are installed while drifted files are kept" {
  drift
  mkdir -p "$GLOBAL/skills/new-skill"
  echo "new" > "$GLOBAL/skills/new-skill/SKILL.md"
  run "$BIN_DIR/claude-config-sync" < /dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$DEST/skills/new-skill/SKILL.md")" = "new" ]
  [ -f "$DEST/skills/installer-skill/SKILL.md" ]
  [ "$(cat "$DEST/CLAUDE.md")" = "# installer edit" ]
}

@test "a changed source file does not overwrite a file also edited in dest" {
  "$BIN_DIR/claude-config-sync" < /dev/null
  echo "changed in source" > "$GLOBAL/skills/foo/SKILL.md"
  echo "edited in dest" > "$DEST/skills/foo/SKILL.md"
  run "$BIN_DIR/claude-config-sync" < /dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$DEST/skills/foo/SKILL.md")" = "edited in dest" ]
}

@test "TTY: new source files alone install without a drift prompt" {
  "$BIN_DIR/claude-config-sync" < /dev/null
  mkdir -p "$GLOBAL/skills/new-skill"
  echo "new" > "$GLOBAL/skills/new-skill/SKILL.md"
  run_tty ''
  [ "$status" -eq 0 ]
  [[ "$output" != *"drifted"* ]]
  [ "$(cat "$DEST/skills/new-skill/SKILL.md")" = "new" ]
}

@test "TTY: new source files are installed and remaining drift still prompts" {
  drift
  mkdir -p "$GLOBAL/skills/new-skill"
  echo "new" > "$GLOBAL/skills/new-skill/SKILL.md"
  run_tty 'k\nk\nk\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"skills/ has drifted"* ]]
  [[ "$output" != *"new-skill"* ]]
  [ -f "$DEST/skills/new-skill/SKILL.md" ]
  [ -f "$DEST/skills/installer-skill/SKILL.md" ]
}

# change_sources : edits every source file after a sync, leaving dest untouched.
change_sources() {
  echo "# global v2" > "$GLOBAL/CLAUDE.md"
  echo '{"a":2}' > "$GLOBAL/settings.json"
  echo "skill v2" > "$GLOBAL/skills/foo/SKILL.md"
}

assert_sources_applied() {
  [ "$(cat "$DEST/CLAUDE.md")" = "# global v2" ]
  [ "$(jq -c . "$DEST/settings.json")" = '{"a":2}' ]
  [ "$(cat "$DEST/skills/foo/SKILL.md")" = "skill v2" ]
}

@test "TTY: source changes apply without a prompt when dest is unchanged since the last sync" {
  "$BIN_DIR/claude-config-sync" < /dev/null
  change_sources
  run_tty ''
  [ "$status" -eq 0 ]
  [[ "$output" != *"drifted"* ]]
  assert_sources_applied
}

@test "non-TTY: source changes apply when dest is unchanged since the last sync" {
  "$BIN_DIR/claude-config-sync" < /dev/null
  change_sources
  run "$BIN_DIR/claude-config-sync" < /dev/null
  [ "$status" -eq 0 ]
  assert_sources_applied
}

@test "unmanaged model is preserved when source changes are applied" {
  "$BIN_DIR/claude-config-sync" < /dev/null
  echo '{"a":1,"model":"opus"}' > "$DEST/settings.json"
  change_sources
  run "$BIN_DIR/claude-config-sync" < /dev/null
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$DEST/settings.json")" = '{"a":2,"model":"opus"}' ]
}

@test "baseline is stored under XDG_STATE_HOME when set" {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  "$BIN_DIR/claude-config-sync" < /dev/null
  [ -f "$XDG_STATE_HOME/agent-config-sync$DEST/CLAUDE.md" ]
  [ -f "$XDG_STATE_HOME/agent-config-sync$DEST/skills/foo/SKILL.md" ]
}

@test "TTY: without a saved baseline, any difference prompts as before" {
  "$BIN_DIR/claude-config-sync" < /dev/null
  rm -rf "$HOME/.local/state/agent-config-sync"
  change_sources
  run_tty 'k\nk\nk\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLAUDE.md has drifted"* ]]
  [ "$(cat "$DEST/CLAUDE.md")" = "# global" ]
}

@test "TTY: [k] keeps drift and prompts again next time" {
  drift
  run_tty 'k\nk\nk\n'
  run_tty 'e\n'
  [ "$status" -ne 0 ]
  [[ "$output" == *"CLAUDE.md has drifted"* ]]
}

@test "TTY: [c] runs the capture skill in claude, then re-syncs" {
  drift
  # Stub claude: records its args and "captures" by copying dest changes into the sources.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/claude" <<STUB
#!/bin/bash
echo "\$*" > "$BATS_TEST_TMPDIR/claude-args"
cp "$DEST/CLAUDE.md" "$GLOBAL/CLAUDE.md"
jq . "$DEST/settings.json" > "$GLOBAL/settings.json"
cp -R "$DEST/skills/installer-skill" "$GLOBAL/skills/"
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  export CLAUDE_BIN="$BATS_TEST_TMPDIR/bin/claude"
  run_tty 'c\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"[c] Capture"* ]]
  [ "$(cat "$BATS_TEST_TMPDIR/claude-args")" = "/claude-config-capture" ]
  # Only the first prompt appeared; after capture the re-sync found nothing left.
  [ "$(grep -c 'has drifted' <<< "$output")" -eq 1 ]
  [ "$(cat "$DEST/CLAUDE.md")" = "# installer edit" ]
}

@test "rejects unknown arguments with usage" {
  run "$BIN_DIR/claude-config-sync" --bogus < /dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage"* ]]
}
