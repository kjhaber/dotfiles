#!/bin/bash
# shellcheck disable=SC2034  # MERGE_* results are read by the scripts that source this
# Shared config-merge library for agent launcher scripts (claude, cursor-agent, etc.).
# Source this file — do not execute it directly.
#
# Requires: $TMP set to a writable temp dir (caller creates it and traps cleanup).
#
# Functions:
#   merge_json         src_global src_local dest label [key...]     — full-file JSON merge
#   merge_json_partial src_global src_local dest label              — key-scoped JSON merge
#   merge_dir          src_global src_local dest label [pattern...] — recursive dir merge
#   merge_md           src_global src_local dest label              — Markdown concat
#
# Each function compares three things: the merged sources, dest, and a baseline (the
# merged result saved the last time dest matched it, under $MERGE_STATE_DIR):
#   - dest matches merged:          in sync; the baseline is refreshed.
#   - dest matches the baseline:    only the sources changed, so merged is applied.
#   - anything else is drift:       dest was edited outside the sources (by an installer,
#                                   plugin, or the agent itself), or there's no baseline yet.
#
# MERGE_MODE (set before sourcing) decides what happens to drift:
#   sync  (default) prompt when stdin and stdout are both TTYs; otherwise keep it. Scripts
#                   such as `claude -p` from an installer must never block on a prompt.
#   check           report source changes and drift as diffs; write nothing.
#   apply           apply source changes; report drift and leave it as-is.
# In every mode but check, missing files are installed (including new files in a dir
# that has drift), since that can't overwrite anything.
#
# Results: MERGE_DIFFERS=1 when check/apply left something differing. With
# MERGE_OFFER_CAPTURE=1 the drift prompt offers [c]; choosing it sets MERGE_CAPTURE=1 and
# skips the remaining merges, so the caller can run a capture step and sync again.

MERGE_MODE="${MERGE_MODE:-sync}"
MERGE_STATE_DIR="${MERGE_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/agent-config-sync}"
MERGE_OFFER_CAPTURE="${MERGE_OFFER_CAPTURE:-0}"
MERGE_DIFFERS=0
MERGE_CAPTURE=0

# _drift_interactive: true when a human can see and answer the drift prompt.
_drift_interactive() {
  [[ -t 0 && -t 1 ]]
}

# jq: deep-merge two JSON values. Objects recurse; arrays concatenate (global then local);
# local wins for scalars and when types disagree (matches prior $a * $b intent).
# NOTE: jq's object multiply (*) replaces nested arrays with the rhs; we recurse so
# e.g. permissions.allow from global and local both apply.
read -r -d '' _MERGE_JSON_DEEP_JQ <<'JQ' || true
def deep_merge(a; b):
  if (a | type) != "object" or (b | type) != "object" then
    if (a | type) == "array" and (b | type) == "array" then a + b else b end
  else
    (a | keys_unsorted + (b | keys_unsorted) | unique)
    | map(. as $k |
        if (a[$k] | type) == "object" and (b[$k] | type) == "object" then
          {($k): deep_merge(a[$k]; b[$k])}
        elif (a[$k] | type) == "array" and (b[$k] | type) == "array" then
          {($k): (a[$k] + b[$k])}
        elif (b | has($k)) then
          {($k): b[$k]}
        else
          {($k): a[$k]}
        end)
    | add // {}
  end;
(.[0]) as $g | (.[1]) as $l | deep_merge($g; $l)
JQ

# Per-call state read by the helpers and apply functions below.
_MERGE_EXCLUDES=()   # basename patterns ignored in dir comparisons and syncs
_MERGE_SRC=""        # merged result
_MERGE_DEST=""       # real destination
_MERGE_IGNORE="[]"   # merge_json: top-level keys left unmanaged

# _display <path>: path for messages, with $HOME shown as ~.
_display() {
  if [[ "$1" == "$HOME"/* ]]; then printf '~%s\n' "${1#"$HOME"}"; else printf '%s\n' "$1"; fi
}

_diff_excludes() {
  local p
  for p in "${_MERGE_EXCLUDES[@]+"${_MERGE_EXCLUDES[@]}"}"; do printf '%s\0%s\0' -x "$p"; done
}

_rsync_excludes() {
  local p
  for p in "${_MERGE_EXCLUDES[@]+"${_MERGE_EXCLUDES[@]}"}"; do printf '%s\0' "--exclude=$p"; done
}

# _same <a> <b>: true when the files or trees are identical (honoring excludes).
_same() {
  local opts=()
  while IFS= read -r -d '' o; do opts+=("$o"); done < <(_diff_excludes)
  diff -qr "${opts[@]+"${opts[@]}"}" "$1" "$2" > /dev/null 2>&1
}

# _show_diff <merged> <view> <label> [color]: "-" is merged, "+" is dest. Dirs list files.
_show_diff() {
  local merged="$1" view="$2" label="$3" color="${4:-}"
  local opts=() shown
  shown=$(_display "$_MERGE_DEST")
  if [[ -d "$merged" ]]; then
    while IFS= read -r -d '' o; do opts+=("$o"); done < <(_diff_excludes)
    diff -qr "${opts[@]+"${opts[@]}"}" "$merged" "$view" \
      | sed -e "s|$merged|merged/${label%/}|g" -e "s|$view|$shown|g" || true
  else
    diff -u ${color:+--color=always} --label "merged $label" --label "$shown" "$merged" "$view" || true
  fi
}

# _save_baseline <merged> <baseline>: record what dest now matches (not in check mode).
_save_baseline() {
  [[ "$MERGE_MODE" == check ]] && return 0
  if [[ -d "$1" ]]; then
    local opts=()
    while IFS= read -r -d '' o; do opts+=("$o"); done < <(_rsync_excludes)
    mkdir -p "$2"
    rsync -a --delete "${opts[@]+"${opts[@]}"}" "$1/" "$2/"
  else
    mkdir -p "$(dirname "$2")"
    cp "$1" "$2"
  fi
}

# _reconcile <label> <merged> <view> <apply_fn> [pre_drift_fn]
#   merged:       what the sources produce, normalized
#   view:         dest normalized the same way (dest itself for Markdown and dirs)
#   apply_fn:     writes merged into $_MERGE_DEST
#   pre_drift_fn: run before treating a difference as drift (dirs: install new files)
_reconcile() {
  local label="$1" merged="$2" view="$3" apply_fn="$4" pre_drift_fn="${5:-}"
  local baseline="$MERGE_STATE_DIR$_MERGE_DEST" choice prompt

  ((MERGE_CAPTURE)) && return 0

  # Not installed yet.
  if [[ ! -e "$_MERGE_DEST" ]] || [[ -d "$_MERGE_DEST" && -z "$(ls -A "$_MERGE_DEST")" ]]; then
    if [[ "$MERGE_MODE" == check ]]; then
      echo "$label is not installed yet (pending source changes)."
      MERGE_DIFFERS=1
    else
      "$apply_fn"
      _save_baseline "$merged" "$baseline"
    fi
    return 0
  fi

  if _same "$merged" "$view"; then
    _save_baseline "$merged" "$baseline"
    return 0
  fi

  # Dest is unchanged since the last sync, so only the sources changed.
  if [[ -e "$baseline" ]] && _same "$baseline" "$view"; then
    if [[ "$MERGE_MODE" == check ]]; then
      echo "$label has pending source changes (not yet synced):"
      _show_diff "$merged" "$view" "$label"
      echo
      MERGE_DIFFERS=1
    else
      "$apply_fn"
      _save_baseline "$merged" "$baseline"
    fi
    return 0
  fi

  if [[ "$MERGE_MODE" != check && -n "$pre_drift_fn" ]]; then
    "$pre_drift_fn"
    if _same "$merged" "$view"; then
      _save_baseline "$merged" "$baseline"
      return 0
    fi
  fi

  case "$MERGE_MODE" in
    check | apply)
      echo "⚠️  $label has drifted from merged config$([[ "$MERGE_MODE" == apply ]] && echo " (left as-is)"):"
      _show_diff "$merged" "$view" "$label"
      echo
      MERGE_DIFFERS=1
      return 0
      ;;
  esac

  _drift_interactive || return 0
  echo "⚠️  $label has drifted from merged config:"
  _show_diff "$merged" "$view" "$label" color
  echo
  prompt="  [o] Overwrite  [k] Keep"
  ((MERGE_OFFER_CAPTURE)) && prompt+="  [c] Capture into dotfiles"
  printf '%s  [e] Exit: ' "$prompt"
  read -r choice
  case "$choice" in
    o)
      "$apply_fn"
      _save_baseline "$merged" "$baseline"
      ;;
    k) ;;
    c)
      if ((MERGE_OFFER_CAPTURE)); then MERGE_CAPTURE=1; else exit 1; fi
      ;;
    *) exit 1 ;;
  esac
}

_apply_copy() {
  cp "$_MERGE_SRC" "$_MERGE_DEST"
}

# Full-file JSON: replace dest, carrying over dest's values for unmanaged keys.
_apply_json() {
  if [[ -f "$_MERGE_DEST" ]]; then
    jq -S -s --argjson ignore "$_MERGE_IGNORE" \
      '.[0] + (.[1] | with_entries(select(.key as $k | $ignore | index($k))))' \
      "$_MERGE_SRC" "$_MERGE_DEST" > "$TMP/json.patched"
    cp "$TMP/json.patched" "$_MERGE_DEST"
  else
    cp "$_MERGE_SRC" "$_MERGE_DEST"
  fi
}

# Key-scoped JSON: replace only managed keys in dest; leave all other keys untouched.
_apply_json_partial() {
  if [[ -f "$_MERGE_DEST" ]]; then
    jq -s '.[1] as $m | reduce ($m | keys[]) as $k (.[0]; .[$k] = $m[$k])' \
      "$_MERGE_DEST" "$_MERGE_SRC" > "$TMP/json.patched"
    cp "$TMP/json.patched" "$_MERGE_DEST"
  else
    cp "$_MERGE_SRC" "$_MERGE_DEST"
  fi
}

# Dirs: make dest match merged, deleting extras (except excluded patterns).
_apply_dir() {
  local opts=()
  while IFS= read -r -d '' o; do opts+=("$o"); done < <(_rsync_excludes)
  mkdir -p "$_MERGE_DEST"
  rsync -a --delete "${opts[@]+"${opts[@]}"}" "$_MERGE_SRC/" "$_MERGE_DEST/"
}

# Dirs: install files that are new in the sources, never overwriting or deleting.
_install_new_files() {
  local opts=()
  while IFS= read -r -d '' o; do opts+=("$o"); done < <(_rsync_excludes)
  rsync -a --ignore-existing "${opts[@]+"${opts[@]}"}" "$_MERGE_SRC/" "$_MERGE_DEST/"
}

# merge_json: merge global + local JSON -> dest (replaces dest entirely).
# Arrays at any depth are concatenated (global + local); scalars in local override global.
#
# Extra args after label are top-level keys left unmanaged: they are dropped from
# the merged result, ignored in comparisons, and dest's values are preserved on
# overwrite (e.g. "model" in Claude's settings.json, which changes often).
merge_json() {
  local src_global="$1" src_local="$2" dest="$3" label="$4"
  shift 4
  local merged view
  merged="$TMP/$(basename "$dest")"
  view="$TMP/$(basename "$dest").orig"
  _MERGE_EXCLUDES=()
  _MERGE_IGNORE=$(jq -cn '$ARGS.positional' --args "$@")

  [[ -f "$src_global" ]] || return 0

  # Use -r not -f: local may be a FIFO (e.g. process substitution); -f is false for pipes.
  if [[ -r "$src_local" ]]; then
    jq -s "$_MERGE_JSON_DEEP_JQ" "$src_global" "$src_local" > "$merged.raw"
  else
    cp "$src_global" "$merged.raw"
  fi
  jq -S --argjson ignore "$_MERGE_IGNORE" 'delpaths($ignore | map([.]))' "$merged.raw" > "$merged"
  if [[ -f "$dest" ]]; then
    jq -S --argjson ignore "$_MERGE_IGNORE" 'delpaths($ignore | map([.]))' "$dest" > "$view"
  fi

  _MERGE_SRC="$merged" _MERGE_DEST="$dest"
  _reconcile "$label" "$merged" "$view" _apply_json
}

# merge_json_partial: merge global + local JSON -> dest (key-scoped; other dest keys untouched).
# Only top-level keys present in the source files are managed.
# Arrays at any depth are concatenated (global + local); scalars in local override global.
merge_json_partial() {
  local src_global="$1" src_local="$2" dest="$3" label="$4"
  local merged view
  merged="$TMP/$(basename "$dest").merged"
  view="$TMP/$(basename "$dest").subset"
  _MERGE_EXCLUDES=()

  [[ -f "$src_global" ]] || return 0

  if [[ -r "$src_local" ]]; then
    jq -s "$_MERGE_JSON_DEEP_JQ" "$src_global" "$src_local" | jq -S . > "$merged"
  else
    jq -S . "$src_global" > "$merged"
  fi
  if [[ -f "$dest" ]]; then
    # Only the managed keys from dest are compared.
    jq -S --argjson m "$(cat "$merged")" \
      'with_entries(select(.key as $k | $m | has($k)))' "$dest" > "$view"
  fi

  _MERGE_SRC="$merged" _MERGE_DEST="$dest"
  _reconcile "$label (managed keys)" "$merged" "$view" _apply_json_partial
}

# merge_dir: merge global + local dirs -> dest (local wins on conflict).
# Overwrite uses rsync --delete so dest matches merged (drops agent-only files).
#
# Extra args after label are basename patterns to exclude from comparisons and from
# the overwrite's --delete (e.g. "synced" under skills/, which Claude Code's plugin
# system writes into at runtime and is not sourced from GLOBAL/LOCAL).
merge_dir() {
  local src_global="$1" src_local="$2" dest="$3" label="$4"
  shift 4
  local merged="$TMP/${label}_merged"
  _MERGE_EXCLUDES=("$@")

  [[ -d "$src_global" || -d "$src_local" ]] || return 0

  rm -rf "$merged"
  mkdir -p "$merged"
  if [[ -d "$src_global" ]]; then
    cp -Rp "$src_global/." "$merged/"
  fi
  if [[ -d "$src_local" ]]; then
    cp -Rp "$src_local/." "$merged/"
  fi

  _MERGE_SRC="$merged" _MERGE_DEST="$dest"
  _reconcile "$label/" "$merged" "$dest" _apply_dir _install_new_files
}

# merge_md: merge global + local Markdown -> dest (global then local, blank line between).
merge_md() {
  local src_global="$1" src_local="$2" dest="$3" label="$4"
  local merged
  merged="$TMP/$(basename "$dest")"
  _MERGE_EXCLUDES=()

  [[ -f "$src_global" ]] || return 0

  if [[ -f "$src_local" ]]; then
    { cat "$src_global"; echo; cat "$src_local"; } > "$merged"
  else
    cp "$src_global" "$merged"
  fi

  _MERGE_SRC="$merged" _MERGE_DEST="$dest"
  _reconcile "$label" "$merged" "$dest" _apply_copy
}
