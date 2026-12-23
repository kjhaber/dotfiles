#!/usr/bin/env bats

# bin/lib/merge-config.sh functions not exercised by claude-config-sync's tests
# (merge_json_partial is used by cursor-agent).

setup() {
  LIB="$(cd "$BATS_TEST_DIRNAME/../../bin/lib" && pwd -P)/merge-config.sh"
  export HOME="$BATS_TEST_TMPDIR/home"
  unset XDG_STATE_HOME MERGE_STATE_DIR MERGE_MODE
  mkdir -p "$HOME/src" "$HOME/dest"
  echo '{"editor":"vim"}' > "$HOME/src/cli.json"
  echo '{"editor":"vim","authInfo":"secret"}' > "$HOME/dest/cli.json"
}

# partial [mode] : runs merge_json_partial on the fixture in a fresh shell.
partial() {
  run bash -c "export MERGE_MODE=${1:-sync}; TMP=\$(mktemp -d); source '$LIB'
    merge_json_partial '$HOME/src/cli.json' '$HOME/none.json' '$HOME/dest/cli.json' cli.json
    echo \"differs=\$MERGE_DIFFERS\"" < /dev/null
}

@test "merge_json_partial: source changes apply and unmanaged dest keys survive" {
  partial
  echo '{"editor":"nvim"}' > "$HOME/src/cli.json"
  partial
  [ "$status" -eq 0 ]
  [ "$(jq -c -S . "$HOME/dest/cli.json")" = '{"authInfo":"secret","editor":"nvim"}' ]
}

@test "merge_json_partial: an edited managed key is drift, reported by check and kept by apply" {
  partial
  echo '{"editor":"emacs","authInfo":"secret"}' > "$HOME/dest/cli.json"
  partial check
  [[ "$output" == *"drifted"* ]]
  [[ "$output" == *"differs=1"* ]]
  partial apply
  [[ "$output" == *"differs=1"* ]]
  [ "$(jq -r .editor "$HOME/dest/cli.json")" = "emacs" ]
}
