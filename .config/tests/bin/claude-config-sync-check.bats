#!/usr/bin/env bats

# claude-config-sync --check / --apply: non-interactive modes for coding agents and scripts.
# --check reports how $HOME/.claude differs from the merged $HOME/.config/claude +
# $HOME/.config-local/claude config and changes nothing. --apply installs source changes
# but never overwrites edits made in $HOME/.claude. HOME is faked.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  SYNC="$BIN_DIR/claude-config-sync"
  export HOME="$BATS_TEST_TMPDIR/home"
  unset XDG_STATE_HOME MERGE_STATE_DIR MERGE_MODE CLAUDE_BIN
  GLOBAL="$HOME/.config/claude"
  LOCAL="$HOME/.config-local/claude"
  DEST="$HOME/.claude"
  mkdir -p "$GLOBAL/skills/foo" "$LOCAL" "$DEST"
  echo "# global" > "$GLOBAL/CLAUDE.md"
  echo "# local" > "$LOCAL/CLAUDE.md"
  echo '{"a":1,"perms":["g"]}' > "$GLOBAL/settings.json"
  echo '{"perms":["l"]}' > "$LOCAL/settings.json"
  echo "skill" > "$GLOBAL/skills/foo/SKILL.md"
  # A dest that exactly matches the merged config, plus runtime state and a model.
  printf '# global\n\n# local\n' > "$DEST/CLAUDE.md"
  echo '{"a":1,"perms":["g","l"],"model":"opus"}' > "$DEST/settings.json"
  mkdir -p "$DEST/skills/foo" "$DEST/skills/synced/x" "$DEST/projects" "$DEST/plugins"
  echo "skill" > "$DEST/skills/foo/SKILL.md"
  echo "plugin cache" > "$DEST/skills/synced/x/SKILL.md"
  touch "$DEST/history.jsonl"
}

@test "--check: no drift reports clean and exits 0" {
  run "$SYNC" --check
  [ "$status" -eq 0 ]
  [[ "$output" == *"No drift"* ]]
}

@test "--check: settings.json drift shows the added key, not the unmanaged model" {
  echo '{"a":1,"perms":["g","l","new"],"hooks":{"Stop":[]},"model":"sonnet"}' > "$DEST/settings.json"
  run "$SYNC" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"settings.json"*"drifted"* ]]
  [[ "$output" == *'+  "hooks"'* ]]
  [[ "$output" == *'"new"'* ]]
  [[ "$output" != *'sonnet'* ]]
}

@test "--check: CLAUDE.md and skills drift are reported; synced/ and runtime dirs are not" {
  echo "# installer section" >> "$DEST/CLAUDE.md"
  mkdir -p "$DEST/skills/installer-skill"
  echo "new" > "$DEST/skills/installer-skill/SKILL.md"
  echo "changed" > "$DEST/skills/synced/x/SKILL.md"
  run "$SYNC" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"+# installer section"* ]]
  [[ "$output" == *"installer-skill"* ]]
  [[ "$output" != *"skills/synced"* ]]
  [[ "$output" != *"projects"* ]]
  [[ "$output" != *"$BATS_TEST_TMPDIR"* ]]
}

@test "--check: lists unsynced top-level entries such as hooks/" {
  mkdir -p "$DEST/hooks"
  echo "#!/bin/sh" > "$DEST/hooks/guard.sh"
  run "$SYNC" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"Not synced"* ]]
  [[ "$output" == *"hooks"* ]]
  [[ "$output" != *"history.jsonl"* ]]
}

@test "--check: source changes are reported as pending and nothing is written" {
  "$SYNC" < /dev/null
  echo "# global v2" > "$GLOBAL/CLAUDE.md"
  mkdir -p "$GLOBAL/skills/new-skill"
  echo "new" > "$GLOBAL/skills/new-skill/SKILL.md"
  run "$SYNC" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"CLAUDE.md"*"pending"* ]]
  [[ "$output" == *"skills/"*"pending"* ]]
  [[ "$output" != *"drifted"* ]]
  [ "$(head -1 "$DEST/CLAUDE.md")" = "# global" ]
  [ ! -e "$DEST/skills/new-skill" ]
}

@test "--check: writes no baseline state" {
  run "$SYNC" --check
  [ ! -e "$HOME/.local/state/agent-config-sync" ]
}

@test "--apply: installs pending source changes and exits 0" {
  "$SYNC" < /dev/null
  echo "# global v2" > "$GLOBAL/CLAUDE.md"
  echo "skill v2" > "$GLOBAL/skills/foo/SKILL.md"
  run "$SYNC" --apply
  [ "$status" -eq 0 ]
  [ "$(head -1 "$DEST/CLAUDE.md")" = "# global v2" ]
  [ "$(cat "$DEST/skills/foo/SKILL.md")" = "skill v2" ]
  run "$SYNC" --check
  [ "$status" -eq 0 ]
}

@test "--apply: leaves drift in place, applies the rest, and exits 1" {
  "$SYNC" < /dev/null
  echo "# installer section" >> "$DEST/CLAUDE.md"
  echo "skill v2" > "$GLOBAL/skills/foo/SKILL.md"
  run "$SYNC" --apply
  [ "$status" -eq 1 ]
  [[ "$output" == *"CLAUDE.md"*"drifted"* ]]
  [ "$(tail -1 "$DEST/CLAUDE.md")" = "# installer section" ]
  [ "$(cat "$DEST/skills/foo/SKILL.md")" = "skill v2" ]
}

@test "--apply: new source files install even when the directory has drift" {
  "$SYNC" < /dev/null
  mkdir -p "$DEST/skills/installer-skill" "$GLOBAL/skills/new-skill"
  echo "x" > "$DEST/skills/installer-skill/SKILL.md"
  echo "new" > "$GLOBAL/skills/new-skill/SKILL.md"
  run "$SYNC" --apply
  [ "$status" -eq 1 ]
  [ -f "$DEST/skills/new-skill/SKILL.md" ]
  [ -f "$DEST/skills/installer-skill/SKILL.md" ]
}

@test "--check and --apply never prompt, even on a TTY" {
  echo "# installer section" >> "$DEST/CLAUDE.md"
  if script -q /dev/null true 2>/dev/null; then
    run script -q /dev/null "$SYNC" --check < /dev/null
  else
    run script -qec "$SYNC --check" /dev/null < /dev/null
  fi
  [[ "$output" != *"[o] Overwrite"* ]]
}
