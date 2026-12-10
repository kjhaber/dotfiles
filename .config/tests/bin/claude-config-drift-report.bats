#!/usr/bin/env bats

# drift-report.sh (bundled with the claude-config-capture skill) shows how $HOME/.claude
# differs from the merged $HOME/.config/claude + $HOME/.config-local/claude config.
# HOME is faked; the real bin/lib/merge-config.sh is linked in so the merge logic is shared.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd -P)"
  REPORT="$REPO/claude/skills/claude-config-capture/drift-report.sh"
  export HOME="$BATS_TEST_TMPDIR/home"
  GLOBAL="$HOME/.config/claude"
  LOCAL="$HOME/.config-local/claude"
  DEST="$HOME/.claude"
  mkdir -p "$HOME/.config/bin" "$GLOBAL/skills/foo" "$LOCAL" "$DEST"
  ln -s "$REPO/bin/lib" "$HOME/.config/bin/lib"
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

@test "no drift: reports clean and exits 0" {
  run "$REPORT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"No drift"* ]]
}

@test "settings.json drift shows the added key, not the unmanaged model" {
  echo '{"a":1,"perms":["g","l","new"],"hooks":{"Stop":[]},"model":"sonnet"}' > "$DEST/settings.json"
  run "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *'"hooks"'* ]]
  [[ "$output" == *'"new"'* ]]
  [[ "$output" != *'sonnet'* ]]
}

@test "CLAUDE.md and skills drift are reported; synced/ and runtime dirs are not" {
  echo "# installer section" >> "$DEST/CLAUDE.md"
  mkdir -p "$DEST/skills/installer-skill"
  echo "new" > "$DEST/skills/installer-skill/SKILL.md"
  echo "changed" > "$DEST/skills/synced/x/SKILL.md"
  run "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"installer section"* ]]
  [[ "$output" == *"installer-skill"* ]]
  [[ "$output" != *"skills/synced"* ]]
  [[ "$output" != *"projects"* ]]
}

@test "lists unsynced top-level entries such as hooks/" {
  mkdir -p "$DEST/hooks"
  echo "#!/bin/sh" > "$DEST/hooks/guard.sh"
  run "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Not synced"* ]]
  [[ "$output" == *"hooks"* ]]
  [[ "$output" != *"history.jsonl"* ]]
}
