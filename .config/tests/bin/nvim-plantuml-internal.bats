#!/usr/bin/env bats

# nvim/lua/plantuml-internal.lua: :PlantumlOpenInternal starts the
# plantuml-previewer watcher, serves its viewer directory on localhost (iTerm2's
# browser rejects file:// URLs) and opens it with iterm-browser-open (iTerm2's
# browser, split to the right). If that fails it falls back to open-browser.vim's
# OpenBrowser() with the plain file path. Runs real headless nvim with a fake
# plantuml-previewer autoload and stubbed python3 / iterm-browser-open.

setup() {
  LUA_DIR="$(cd "$BATS_TEST_DIRNAME/../../nvim/lua" && pwd -P)"
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)"
  export HOME="$ROOT/home"
  mkdir -p "$HOME" "$ROOT/stubs" "$ROOT/rtp/autoload"
  export PATH="$ROOT/stubs:$PATH"
  export LOG="$ROOT/log" SERVER_PIDS="$ROOT/server-pids"
  : > "$LOG"
  cat > "$ROOT/stubs/iterm-browser-open" <<'EOF'
#!/bin/sh
echo "iterm-browser-open $*" >> "$LOG"
[ -n "$IBO_FAIL" ] && { echo "boom" >&2; exit 1; }
exit 0
EOF
  # Fake `python3 -u -m http.server ...`: logs args, announces port 54321
  # the way http.server does, then stays alive as the server process.
  cat > "$ROOT/stubs/python3" <<'EOF'
#!/bin/sh
echo "python3 $*" >> "$LOG"
[ -n "$SERVER_FAIL" ] && { echo "OSError: no" >&2; exit 1; }
echo $$ >> "$SERVER_PIDS"
echo "Serving HTTP on 127.0.0.1 port 54321 (http://127.0.0.1:54321/) ..."
exec sleep 300
EOF
  chmod +x "$ROOT/stubs/iterm-browser-open" "$ROOT/stubs/python3"
  cat > "$ROOT/rtp/autoload/plantuml_previewer.vim" <<EOF
function! plantuml_previewer#start()
  call writefile(['start'], '$LOG', 'a')
  return get(g:, 'fake_start_result', v:true)
endfunction
function! plantuml_previewer#default_viewer_path()
  return '$ROOT/viewer'
endfunction
EOF
  cat > "$ROOT/init.vim" <<EOF
set rtp^=$ROOT/rtp
function! OpenBrowser(uri)
  call writefile(['OpenBrowser ' . a:uri], '$LOG', 'a')
endfunction
lua package.path = '$LUA_DIR/?.lua;' .. package.path
lua require('plantuml-internal').setup()
EOF
}

teardown() {
  if [ -f "$SERVER_PIDS" ]; then
    while read -r pid; do kill "$pid" 2>/dev/null || true; done < "$SERVER_PIDS"
  fi
}

WAIT="lua vim.wait(3000, function() return require('plantuml-internal')._idle() end)"

# nvrun <ex cmd>...: runs each ex cmd, waiting for async work after each, then quits.
nvrun() {
  local args=()
  for c in "$@"; do args+=(-c "$c" -c "$WAIT"); done
  nvim --headless -u "$ROOT/init.vim" -i NONE "${args[@]}" -c "qa!" 2>&1
}

@test "serves the viewer on localhost and opens it in iTerm2" {
  run nvrun "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "$(printf '%s\n' start \
    "python3 -u -m http.server --bind 127.0.0.1 --directory $ROOT/viewer 0" \
    "iterm-browser-open http://127.0.0.1:54321/index.html")" ]
}

@test "reuses the running server on a second open" {
  run nvrun "PlantumlOpenInternal" "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^python3 ' "$LOG")" -eq 1 ]
  [ "$(grep -c '^iterm-browser-open ' "$LOG")" -eq 2 ]
}

@test "stops the server when nvim exits" {
  run nvrun "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  pid="$(head -1 "$SERVER_PIDS")"
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
  ! kill -0 "$pid" 2>/dev/null
}

@test "honors g:plantuml_previewer#viewer_path" {
  run nvrun "let g:plantuml_previewer#viewer_path = '/custom/viewer'" "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  grep -q -- "--directory /custom/viewer 0$" "$LOG"
}

@test "falls back to OpenBrowser with the file path when iterm-browser-open fails" {
  IBO_FAIL=1 run nvrun "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  grep -qx "OpenBrowser $ROOT/viewer/index.html" "$LOG"
}

@test "falls back to OpenBrowser when the server fails to start" {
  SERVER_FAIL=1 run nvrun "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  grep -qx "OpenBrowser $ROOT/viewer/index.html" "$LOG"
  ! grep -q "^iterm-browser-open" "$LOG"
}

@test "does not open anything when the previewer fails to start" {
  run nvrun "let g:fake_start_result = v:false" "PlantumlOpenInternal"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "start" ]
}
