---
name: claude-config-capture
description: Capture drift in ~/.claude (changes from installers, plugins, or Claude Code itself) into ~/.config-local/claude so claude-config-sync keeps it. Use when claude-config-sync reports drift, or the user wants ~/.claude changes saved to their dotfiles.
---

# Capture ~/.claude drift into dotfiles

`claude-config-sync` writes `~/.claude` from `~/.config/claude` (global, public repo) merged with `~/.config-local/claude` (machine-specific, private repo). Anything written straight into `~/.claude` is **drift**: on the next interactive launch the user is asked to overwrite or keep it. **Capturing** drift means adding it to the source files, so the merged result matches `~/.claude` again.

Captures default to `~/.config-local/claude`. Use `~/.config/claude` only when the user says a change belongs on every machine.

## Steps

1. **Report.** Run `~/.config/bin/claude-config-sync --check`. It writes nothing. Exit 0 means there is no drift, so stop. Sections that say **pending source changes** are source edits that haven't been synced yet; they aren't drift, so skip them. In the sections that say **drifted**, `+` lines and `Only in ~/.claude` entries are **candidates** for capture. `-` lines and `Only in merged` entries are source content that `~/.claude` lacks. Usually those are just unsynced, but if a `-` line looks like something an installer deliberately removed, raise it under **Flag**. The **Not synced** list holds top-level entries the sync doesn't manage (see below).
2. **Plan.** Open each candidate file and build a table with one row per candidate: what it is, where it probably came from, destination (`config-local`, `config`, or `drop`), and the capture method from the reference below. Mark anything that matches **Flag** below. Show the table and get the user's decision on every row.
3. **Capture** each approved row using the method from the reference.
4. **Verify.** Run `~/.config/bin/claude-config-sync --apply`, then `--check` again. `--apply` installs pending source changes but never overwrites drift. You're done when every remaining line is either a row the user chose to drop or a flagged item the user chose to leave. Rows marked `drop` stay as drift until the user picks `[o] Overwrite` at the next interactive `claude-config-sync`.
5. **Hand off.** Show `git --git-dir=$HOME/.config-local/meta/repo/ --work-tree=$HOME status --short` (plus the equivalent with `~/.config/meta/repo/` if you captured anything there). Commit only when the user asks.

## Capture methods by file

How each file merges decides what to write into the local copy:

- **`settings.json`, `keybindings.json`**: deep merge, global then local. Objects merge recursively, arrays concatenate (global entries, then local entries), and local scalars win. Add only the **delta** to the local file: new keys, changed scalars, and the array entries that aren't already in global. Copying a whole array duplicates the global entries. Edit with `jq`, then check that the file still parses. `model` is unmanaged, so ignore it.
- **`CLAUDE.md`**: the merged file is global, then a blank line, then local. Append text added after the global portion to the local `CLAUDE.md`. Whitespace counts: step 4 catches stray blank lines.
- **`commands/`, `agents/`, `skills/`, `scripts/`**: copy each new file or directory into the same path under `~/.config-local/claude/`. Local files win over global ones at the same path. `skills/synced/` is plugin-managed and isn't reported.
- **Not synced** (top-level entries such as `hooks/`): `claude-config-sync` never touches these, so they survive syncs but aren't version-controlled. If `settings.json` refers to one, offer to move it into `~/.config-local/claude/scripts/` and point the reference at `~/.claude/scripts/...`. Otherwise, mention it to the user and leave it where it is.

## Flag

These can't be captured as-is. Raise each one with the user:

- **Removals and edits to global content**, such as a deleted key, an array entry that was removed or reordered, or edited lines in the global part of `CLAUDE.md`. A local file can only add or override, so these need an edit to `~/.config/claude`, and that affects every machine.
- **Secrets**, such as API keys, tokens, or credentials in `env` blocks or MCP server configs. Both dotfile repos are git repos, so capture a reference to an environment variable in place of the value.
- **Global destinations**: content headed for `~/.config/claude` goes into a public repo. Check it for machine paths, employer names, and internal URLs.
