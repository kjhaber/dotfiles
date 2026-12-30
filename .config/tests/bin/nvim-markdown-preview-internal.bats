#!/usr/bin/env bats

# nvim/lua/markdown-preview-internal.lua: :MarkdownPreviewInternal runs
# markdown-preview.nvim's :MarkdownPreview with the preview page sent to
# iterm-browser-open (iTerm2's browser, split right). The module installs
# g:mkdp_browserfunc; opens not requested by :MarkdownPreviewInternal (or when
# iterm-browser-open fails) go to the default browser via vim.ui.open. Runs real
# headless nvim with a fake :MarkdownPreview and stubbed openers.

setup() {
  LUA_DIR="$(cd "$BATS_TEST_DIRNAME/../../nvim/lua" && pwd -P)"
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)"
  export HOME="$ROOT/home"
  mkdir -p "$HOME" "$ROOT/stubs"
  export PATH="$ROOT/stubs:$PATH"
  export LOG="$ROOT/log"
  : > "$LOG"
  cat > "$ROOT/stubs/iterm-browser-open" <<'EOF'
#!/bin/sh
echo "iterm-browser-open $*" >> "$LOG"
[ -n "$IBO_FAIL" ] && { echo "boom" >&2; exit 1; }
exit 0
EOF
  chmod +x "$ROOT/stubs/iterm-browser-open"
  URL="http://localhost:1234/page/1"
  # The fake :MarkdownPreview opens the page through g:mkdp_browserfunc,
  # as markdown-preview.nvim's server does; vim.ui.open is replaced to log.
  cat > "$ROOT/init.vim" <<EOF
lua package.path = '$LUA_DIR/?.lua;' .. package.path
lua vim.ui.open = function(u) vim.fn.writefile({ 'default ' .. u }, '$LOG', 'a') end
lua require('markdown-preview-internal').setup()
command! MarkdownPreview call call(g:mkdp_browserfunc, ['$URL'])
EOF
}

WAIT="lua vim.wait(3000, function() return require('markdown-preview-internal')._idle() end)"

# nvrun <ex cmd>...: runs each ex cmd, waiting for async work after each, then quits.
nvrun() {
  local args=()
  for c in "$@"; do args+=(-c "$c" -c "$WAIT"); done
  nvim --headless -u "$ROOT/init.vim" -i NONE "${args[@]}" -c "qa!" 2>&1
}

@test "setup installs a browserfunc that exists" {
  run nvrun 'call writefile([exists("*" . g:mkdp_browserfunc)], $LOG)'
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "1" ]
}

@test "MarkdownPreviewInternal opens the preview with iterm-browser-open" {
  run nvrun "MarkdownPreviewInternal"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "iterm-browser-open $URL" ]
}

@test "plain MarkdownPreview opens the default browser" {
  run nvrun "MarkdownPreview"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "default $URL" ]
}

@test "the iTerm2 request applies to one open only" {
  run nvrun "MarkdownPreviewInternal" "MarkdownPreview"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "$(printf '%s\n' "iterm-browser-open $URL" "default $URL")" ]
}

@test "falls back to the default browser when iterm-browser-open fails" {
  IBO_FAIL=1 run nvrun "MarkdownPreviewInternal"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "$(printf '%s\n' "iterm-browser-open $URL" "default $URL")" ]
}

@test "a stale iTerm2 request (preview never opened) expires" {
  run nvrun "delcommand MarkdownPreview | command! MarkdownPreview echo" \
    "MarkdownPreviewInternal" \
    "lua local m = require('markdown-preview-internal'); local t = m._now(); m._now = function() return t + 16000 end" \
    "call call(g:mkdp_browserfunc, ['$URL'])"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "default $URL" ]
}

@test "reports an error and leaves no request behind when MarkdownPreview is unavailable" {
  run nvrun "delcommand MarkdownPreview" "MarkdownPreviewInternal" \
    "call call(g:mkdp_browserfunc, ['$URL'])"
  [ "$status" -eq 0 ]
  [[ "$output" == *"markdown"* ]]
  [ "$(cat "$LOG")" = "default $URL" ]
}
