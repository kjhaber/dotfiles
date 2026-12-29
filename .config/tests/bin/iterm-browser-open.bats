#!/usr/bin/env bats

# bin/iterm-browser-open: opens a URL or local file in an iTerm2 Web Browser
# profile, in a new split pane to the right of the current session. The shell
# wrapper normalizes the target and hands off to bin/lib/iterm-browser-open.py
# via `uv run`. Wrapper tests stub uv; the Python tests run the real script
# against a fake `iterm2` module that logs the API calls it receives.

load helpers

setup() {
  common_setup
  export LC_TERMINAL=iTerm2
  export ITERM_SESSION_ID="w0t1p2:SESSION-UUID"
  unset TMUX ITERM_BROWSER_PROFILE
  export UV_LOG="$TEST_ROOT/uv.log"
  cat > "$TEST_ROOT/stubs/uv" <<'EOF'
#!/bin/sh
for a in "$@"; do printf '%s\n' "$a"; done > "$UV_LOG"
exit "${UV_EXIT:-0}"
EOF
  chmod +x "$TEST_ROOT/stubs/uv"
}

teardown() { common_teardown; }

# The last three uv args are: url, profile, session id.
uv_tail() { tail -n 3 "$UV_LOG"; }

@test "passes an http URL through unchanged with the default profile and session id" {
  run "$BIN_DIR/iterm-browser-open" "http://localhost:8080/x?a=b"
  [ "$status" -eq 0 ]
  [ "$(uv_tail)" = "$(printf '%s\n' "http://localhost:8080/x?a=b" "Browser" "SESSION-UUID")" ]
}

@test "runs the python helper through uv with the iterm2 package" {
  run "$BIN_DIR/iterm-browser-open" "https://example.com"
  [ "$status" -eq 0 ]
  grep -qx -- "--with" "$UV_LOG"
  grep -qx -- "iterm2" "$UV_LOG"
  grep -qx -- "$BIN_DIR/lib/iterm-browser-open.py" "$UV_LOG"
}

@test "turns an existing local file into an absolute, escaped file:// URL" {
  mkdir -p "$TEST_ROOT/my dir"
  touch "$TEST_ROOT/my dir/index 100%.html"
  cd "$TEST_ROOT"
  run "$BIN_DIR/iterm-browser-open" "my dir/index 100%.html"
  [ "$status" -eq 0 ]
  [ "$(uv_tail | head -1)" = "file://$TEST_ROOT/my%20dir/index%20100%25.html" ]
}

@test "ITERM_BROWSER_PROFILE overrides the profile name" {
  ITERM_BROWSER_PROFILE="Web" run "$BIN_DIR/iterm-browser-open" "https://example.com"
  [ "$status" -eq 0 ]
  [ "$(uv_tail | sed -n 2p)" = "Web" ]
}

@test "inside tmux the session id is left empty so the focused session is used" {
  TMUX="/tmp/tmux-501/default,1,0" run "$BIN_DIR/iterm-browser-open" "https://example.com"
  [ "$status" -eq 0 ]
  [ "$(uv_tail | sed -n 3p)" = "" ]
}

@test "fails without calling uv when not running in iTerm2" {
  unset LC_TERMINAL ITERM_SESSION_ID
  run "$BIN_DIR/iterm-browser-open" "https://example.com"
  [ "$status" -eq 1 ]
  [[ "$output" == *"iTerm2"* ]]
  [ ! -e "$UV_LOG" ]
}

@test "fails for a missing file that is not a URL" {
  run "$BIN_DIR/iterm-browser-open" "$TEST_ROOT/nope.html"
  [ "$status" -eq 1 ]
  [[ "$output" == *"nope.html"* ]]
  [ ! -e "$UV_LOG" ]
}

@test "prints usage and exits 2 with no arguments or too many" {
  run "$BIN_DIR/iterm-browser-open"
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage"* ]]
  run "$BIN_DIR/iterm-browser-open" a b
  [ "$status" -eq 2 ]
}

@test "propagates a failure from the python helper" {
  UV_EXIT=1 run "$BIN_DIR/iterm-browser-open" "https://example.com"
  [ "$status" -eq 1 ]
}

# --- python helper, against a fake iterm2 module ---

make_fake_iterm2() {
  export FAKE_LOG="$TEST_ROOT/iterm2.log"
  mkdir -p "$TEST_ROOT/py/iterm2"
  cat > "$TEST_ROOT/py/iterm2/__init__.py" <<'EOF'
import asyncio, os

def log(msg):
    with open(os.environ["FAKE_LOG"], "a") as f:
        f.write(msg + "\n")

class Session:
    def __init__(self, sid):
        self.session_id = sid
    async def async_split_pane(self, vertical=False, before=False, profile=None, profile_customizations=None):
        if os.environ.get("FAKE_SPLIT_FAIL"):
            raise RuntimeError("no such profile")
        log(f"split {self.session_id} vertical={vertical} before={before} profile={profile}")
        return Session("NEW")
    async def async_load_url(self, url, timeout=None):
        if os.environ.get("FAKE_LOAD_FAIL"):
            raise RuntimeError("FAILED: Invalid URL")
        log(f"load {self.session_id} {url}")
    async def async_close(self, force=False):
        log(f"close {self.session_id} force={force}")

class _Tab:
    current_session = Session("FOCUSED")

class _Window:
    current_tab = _Tab()

class App:
    current_terminal_window = _Window()
    def get_session_by_id(self, sid, include_buried=True):
        return Session(sid) if sid == "SESSION-UUID" else None

async def async_get_app(connection, create_if_needed=True):
    return App()

def run_until_complete(coro, retry=False, debug=False):
    asyncio.run(coro(object()))
EOF
}

py() { PYTHONPATH="$TEST_ROOT/py" python3 "$BIN_DIR/lib/iterm-browser-open.py" "$@"; }

@test "python: splits the given session to the right and loads the URL in the new pane" {
  make_fake_iterm2
  run py "https://example.com" "Browser" "SESSION-UUID"
  [ "$status" -eq 0 ]
  [ "$(cat "$FAKE_LOG")" = "$(printf '%s\n' \
    "split SESSION-UUID vertical=True before=False profile=Browser" \
    "load NEW https://example.com")" ]
}

@test "python: falls back to the focused session when the id is empty or unknown" {
  make_fake_iterm2
  run py "https://example.com" "Browser" ""
  [ "$status" -eq 0 ]
  grep -q "^split FOCUSED " "$FAKE_LOG"
  : > "$FAKE_LOG"
  run py "https://example.com" "Browser" "OTHER"
  [ "$status" -eq 0 ]
  grep -q "^split FOCUSED " "$FAKE_LOG"
}

@test "python: reports an API error and exits 1" {
  make_fake_iterm2
  FAKE_SPLIT_FAIL=1 run py "https://example.com" "Browser" "SESSION-UUID"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no such profile"* ]]
  [[ "$output" == *"Browser"* ]]
}

@test "python: closes the new pane when the URL fails to load" {
  make_fake_iterm2
  FAKE_LOAD_FAIL=1 run py "file:///x/index.html" "Browser" "SESSION-UUID"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid URL"* ]]
  [ "$(tail -n 1 "$FAKE_LOG")" = "close NEW force=True" ]
}
