#!/bin/bash
# Show how ~/.claude differs from the merged ~/.config/claude + ~/.config-local/claude
# config that claude-config-sync would write. Read-only.
#
# Diff direction: "-" lines are the merged sources, "+" lines are ~/.claude. Directories are
# listed as "Only in" / "differ" lines; open those files to see contents.
# Exit 0 = no drift, 1 = drift found.
set -euo pipefail

GLOBAL="$HOME/.config/claude"
LOCAL="$HOME/.config-local/claude"
DEST="$HOME/.claude"

# Sourced for $_MERGE_JSON_DEEP_JQ only, so the merge matches claude-config-sync exactly.
# shellcheck source=../../../bin/lib/merge-config.sh
source "$HOME/.config/bin/lib/merge-config.sh"

OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT/merged" "$OUT/dest"
drift=0

# show_diff <-u|-q> <merged> <dest> [diff args...] : prints a unified diff (-u) or a file list (-q).
show_diff() {
  local fmt="$1" merged="$2" dest="$3"
  shift 3
  diff -r "$fmt" "$@" "$merged" "$dest" | sed -e "s|$OUT/merged|merged|g" -e "s|$OUT/dest|~/.claude|g" -e "s|$DEST|~/.claude|g" || true
  diff -qr "$@" "$merged" "$dest" > /dev/null 2>&1 || drift=1
}

# CLAUDE.md: global, blank line, local
if [[ -f "$GLOBAL/CLAUDE.md" && -f "$DEST/CLAUDE.md" ]]; then
  if [[ -f "$LOCAL/CLAUDE.md" ]]; then
    { cat "$GLOBAL/CLAUDE.md"; echo; cat "$LOCAL/CLAUDE.md"; } > "$OUT/merged/CLAUDE.md"
  else
    cp "$GLOBAL/CLAUDE.md" "$OUT/merged/CLAUDE.md"
  fi
  show_diff -u "$OUT/merged/CLAUDE.md" "$DEST/CLAUDE.md"
fi

# JSON: deep merge, sorted; "model" is unmanaged in settings.json
for f in settings.json keybindings.json; do
  [[ -f "$GLOBAL/$f" && -f "$DEST/$f" ]] || continue
  if [[ -f "$LOCAL/$f" ]]; then
    jq -s "$_MERGE_JSON_DEEP_JQ" "$GLOBAL/$f" "$LOCAL/$f" > "$OUT/$f.raw"
  else
    cp "$GLOBAL/$f" "$OUT/$f.raw"
  fi
  jq -S 'del(.model)' "$OUT/$f.raw" > "$OUT/merged/$f"
  jq -S 'del(.model)' "$DEST/$f" > "$OUT/dest/$f"
  show_diff -u "$OUT/merged/$f" "$OUT/dest/$f"
done

# Directories: local files win over global
for d in commands agents skills scripts; do
  [[ -d "$GLOBAL/$d" || -d "$LOCAL/$d" ]] || continue
  mkdir -p "$OUT/merged/$d"
  [[ -d "$GLOBAL/$d" ]] && cp -Rp "$GLOBAL/$d/." "$OUT/merged/$d/"
  [[ -d "$LOCAL/$d" ]] && cp -Rp "$LOCAL/$d/." "$OUT/merged/$d/"
  [[ -d "$DEST/$d" ]] || continue
  show_diff -q "$OUT/merged/$d" "$DEST/$d" -x synced -x .trash
done

# Top-level entries claude-config-sync neither manages nor treats as runtime state.
managed=" CLAUDE.md settings.json keybindings.json commands agents skills scripts "
runtime=" backups cache debug downloads file-history history.jsonl ide memory paste-cache plans plugins projects session-env sessions shell-snapshots statsig stats-cache.json telemetry todos .DS_Store .credentials.json .last-cleanup "
unsynced=()
for path in "$DEST"/* "$DEST"/.[!.]*; do
  [[ -e "$path" ]] || continue
  name=$(basename "$path")
  [[ "$managed$runtime" == *" $name "* ]] && continue
  unsynced+=("$name")
done
if ((${#unsynced[@]})); then
  echo "Not synced by claude-config-sync (in ~/.claude only):"
  printf '  %s\n' "${unsynced[@]}"
  drift=1
fi

if ((drift == 0)); then
  echo "No drift: ~/.claude matches the merged config."
fi
exit "$drift"
