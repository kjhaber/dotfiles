-- :MarkdownPreviewInternal: markdown-preview.nvim's :MarkdownPreview, with
-- the preview opened in iTerm2's built-in browser, split to the right of the
-- editor (via bin/iterm-browser-open).
--
-- markdown-preview.nvim reads g:mkdp_browserfunc each time it opens a page,
-- so setup() points it at MarkdownPreviewInternalBrowser(url). That sends the
-- page to iTerm2 when :MarkdownPreviewInternal asked for it within the last
-- 15 seconds (one open per request); every other open, and any iTerm2
-- failure, goes to the default browser via vim.ui.open as before.
local M = {}

local REQUEST_TTL_MS = 15000
local requested_at -- vim.uv.now() of the pending :MarkdownPreviewInternal
local pending = 0

M._now = function() return vim.uv.now() end

local function open_default(url)
  vim.ui.open(url)
end

local function take_request()
  local at = requested_at
  requested_at = nil
  return at ~= nil and M._now() - at <= REQUEST_TTL_MS
end

function M.browse(url)
  if not take_request() then
    return open_default(url)
  end
  pending = pending + 1
  local function done() pending = pending - 1 end
  local ok, err = pcall(vim.system, { "iterm-browser-open", url }, { text = true }, function(res)
    vim.schedule(function()
      if res.code ~= 0 then
        vim.notify("iTerm2 browser unavailable, using default browser: " .. vim.trim(res.stderr or ""),
          vim.log.levels.WARN)
        open_default(url)
      end
      done()
    end)
  end)
  if not ok then -- e.g. iterm-browser-open not on PATH
    vim.notify("iTerm2 browser unavailable, using default browser: " .. tostring(err), vim.log.levels.WARN)
    open_default(url)
    done()
  end
end

function M.open()
  requested_at = M._now()
  local ok, err = pcall(vim.cmd, "MarkdownPreview")
  if not ok then
    requested_at = nil
    vim.notify("MarkdownPreviewInternal: needs a markdown buffer with markdown-preview.nvim: " .. tostring(err),
      vim.log.levels.ERROR)
  end
end

-- For tests: true when no open is still in flight.
function M._idle()
  return pending == 0
end

function M.setup()
  vim.cmd([[
    function! MarkdownPreviewInternalBrowser(url) abort
      call v:lua.require('markdown-preview-internal').browse(a:url)
    endfunction
  ]])
  vim.g.mkdp_browserfunc = "MarkdownPreviewInternalBrowser"
  vim.api.nvim_create_user_command("MarkdownPreviewInternal", M.open,
    { desc = "Open markdown preview in iTerm2's browser, split right" })
end

return M
