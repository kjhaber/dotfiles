-- Keeps sensitive buffers (vicrypt's decrypted temp files) from leaking to
-- disk, and limits how long their text stays on the system clipboard.
--
-- Per buffer: no swap file, no undo file, not attached to coc (LSP).
-- Per session, once such a buffer is opened: 'shada' is emptied so registers,
-- search and command history are not written on exit. Registers and history
-- from the session stay in memory until nvim exits.
--
-- Clipboard: yanks (and deletes) work as usual, so with clipboard=unnamed they
-- reach the system clipboard. The clipboard is then cleared after
-- clear_after_ms (default 30s), when the buffer is closed, or when nvim exits,
-- but only if it still holds the yanked text: anything copied since is kept.
--
-- Covers bin/vicrypt's temp dirs (vicrypt.XXXXXX/...) and its older flat
-- temp names (vicrypt.XXXXXX.ext). Tested by tests/bin/nvim-sensitive-buffer.bats.
local M = {}

M.patterns = {
  "*/vicrypt.??????/*",
  "*/vicrypt.??????.*",
}

M.clear_after_ms = 30000

local yanked -- text last yanked from a sensitive buffer, until cleared
local timer

local function trim(s)
  return (s or ""):gsub("\n+$", "")
end

-- Clears the clipboard registers that still hold the yanked text.
function M.clear_clipboard()
  if timer then
    timer:stop()
    timer:close()
    timer = nil
  end
  if not yanked then
    return
  end
  for _, reg in ipairs({ "+", "*" }) do
    local ok, text = pcall(vim.fn.getreg, reg)
    if ok and text ~= "" and trim(text) == trim(yanked) then
      pcall(vim.fn.setreg, reg, "")
    end
  end
  yanked = nil
end

local function on_yank()
  yanked = table.concat(vim.v.event.regcontents, "\n")
  if timer then
    timer:stop()
    timer:close()
  end
  timer = vim.uv.new_timer()
  timer:start(M.clear_after_ms, 0, vim.schedule_wrap(M.clear_clipboard))
end

function M.protect(buf)
  vim.bo[buf].swapfile = false
  vim.bo[buf].undofile = false
  vim.b[buf].coc_enabled = 0
  vim.o.shada = ""
  if vim.b[buf].sensitive_buffer then
    return
  end
  vim.b[buf].sensitive_buffer = true
  local group = vim.api.nvim_create_augroup("SensitiveBuffer", { clear = false })
  vim.api.nvim_create_autocmd("TextYankPost", { group = group, buffer = buf, callback = on_yank })
  vim.api.nvim_create_autocmd({ "BufUnload", "BufDelete", "BufWipeout" }, {
    group = group,
    buffer = buf,
    callback = M.clear_clipboard,
  })
end

function M.matches(name)
  local path = vim.fn.fnamemodify(name, ":p")
  for _, p in ipairs(M.patterns) do
    if vim.fn.match(path, vim.fn.glob2regpat(p)) >= 0 then
      return true
    end
  end
  return false
end

function M.setup(opts)
  opts = opts or {}
  M.clear_after_ms = opts.clear_after_ms or M.clear_after_ms

  -- `syntax enable` in init makes nvim skip BufReadPre for command-line
  -- files, so turn swap/undo off globally up front when one matches. The
  -- BufEnter backstop below then applies the rest once init has finished
  -- (resetting 'swapfile' there also deletes any swap file already made).
  for _, name in ipairs(vim.fn.argv()) do
    if M.matches(name) then
      vim.o.swapfile = false
      vim.o.undofile = false
    end
  end

  local group = vim.api.nvim_create_augroup("SensitiveBuffer", { clear = true })
  vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "BufEnter" }, {
    group = group,
    pattern = M.patterns,
    callback = function(ev)
      M.protect(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.clear_clipboard })
end

return M
