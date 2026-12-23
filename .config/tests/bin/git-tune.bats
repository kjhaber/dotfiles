#!/usr/bin/env bats

# git-tune hides files from git locally without touching .gitignore.
# Tracked files use --assume-unchanged; untracked files use .git/info/exclude.
# Uses a real throwaway git repo under a fake $HOME.

setup() {
  BIN_DIR="$(cd "$BATS_TEST_DIRNAME/../../bin" && pwd -P)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$HOME"
  REPO="$BATS_TEST_TMPDIR/repo"
  git init -q "$REPO"
  cd "$REPO"
  git config user.email t@example.com
  git config user.name t
  mkdir -p sub
  echo one > tracked.txt
  echo two > sub/tracked2.txt
  git add tracked.txt sub/tracked2.txt
  git commit -qm init
  EXCLUDE="$(git rev-parse --path-format=absolute --git-path info/exclude)"
}

tune() { "$BIN_DIR/git-tune" "$@"; }

@test "out hides a modified tracked file from status" {
  echo changed >> tracked.txt
  run tune out tracked.txt
  [ "$status" -eq 0 ]
  [ -z "$(git status --porcelain)" ]
}

@test "out hides an untracked file via info/exclude, anchored to repo root" {
  echo secret > notes.txt
  run tune out notes.txt
  [ "$status" -eq 0 ]
  [ -z "$(git status --porcelain)" ]
  grep -qxF '/notes.txt' "$EXCLUDE"
}

@test "out from a subdirectory resolves paths relative to cwd" {
  echo secret > sub/local.txt
  echo changed >> sub/tracked2.txt
  cd sub
  run tune out local.txt tracked2.txt
  [ "$status" -eq 0 ]
  grep -qxF '/sub/local.txt' "$EXCLUDE"
  [ -z "$(git status --porcelain)" ]
}

@test "out is idempotent for untracked files" {
  echo secret > notes.txt
  tune out notes.txt
  tune out notes.txt
  [ "$(grep -cxF '/notes.txt' "$EXCLUDE")" -eq 1 ]
}

@test "in restores an untracked file and leaves other exclude lines alone" {
  printf '# keep me\n*.log\n' >> "$EXCLUDE"
  echo secret > notes.txt
  tune out notes.txt
  run tune in notes.txt
  [ "$status" -eq 0 ]
  ! grep -qxF '/notes.txt' "$EXCLUDE"
  grep -qxF '# keep me' "$EXCLUDE"
  grep -qxF '*.log' "$EXCLUDE"
  [ "$(git status --porcelain)" = "?? notes.txt" ]
}

@test "in restores a tracked file" {
  echo changed >> tracked.txt
  tune out tracked.txt
  run tune in tracked.txt
  [ "$status" -eq 0 ]
  [ "$(git status --porcelain)" = " M tracked.txt" ]
}

@test "list shows both tracked and untracked tuned-out files" {
  echo secret > notes.txt
  tune out tracked.txt notes.txt
  run tune list
  [ "$status" -eq 0 ]
  [[ "$output" == *"tracked.txt"* ]]
  [[ "$output" == *"/notes.txt"* ]]
}

@test "out fails for a path that does not exist" {
  run tune out missing.txt
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing.txt"* ]]
  ! grep -qF 'missing.txt' "$EXCLUDE"
}

@test "unknown subcommand prints usage and fails" {
  run tune bogus
  [ "$status" -ne 0 ]
  [[ "$output" == *"usage"* ]]
}

@test "works when invoked as git subcommand via alias" {
  export PATH="$BIN_DIR:$PATH"
  git config alias.tuneout 'tune out'
  echo secret > sub/local.txt
  cd sub
  run git tuneout local.txt
  [ "$status" -eq 0 ]
  grep -qxF '/sub/local.txt' "$EXCLUDE"
}
