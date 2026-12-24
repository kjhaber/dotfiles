-- Keeps sensitive buffers (vicrypt's decrypted temp files) from leaking to
-- disk or the system clipboard.
--
-- Per buffer: no swap file, no undo file, not attached to coc (LSP).
-- Per session, once such a buffer is opened: 'shada' is emptied so registers,
-- search and command history are not written on exit, and 'clipboard' is
-- cleared so yanks stay out of the macOS pasteboard (and clipboard managers).
-- Registers and history from the session stay in memory until nvim exits.
--
-- Covers bin/vicrypt's temp dirs (vicrypt.XXXXXX/...) and its older flat
-- temp names (vicrypt.XXXXXX.ext). Tested by tests/bin/nvim-sensitive-buffer.bats.
local M = {}

M.patterns = {
  "*/vicrypt.??????/*",
  "*/vicrypt.??????.*",
}

function M.protect(buf)
  vim.bo[buf].swapfile = false
  vim.bo[buf].undofile = false
  vim.b[buf].coc_enabled = 0
  vim.o.shada = ""
  vim.o.clipboard = ""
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

function M.setup()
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
end

return M
