-- :PlantumlOpenInternal: like plantuml-previewer.vim's :PlantumlOpen, but
-- opens the live viewer in iTerm2's built-in browser, split to the right of
-- the editor (via bin/iterm-browser-open). iTerm2's browser won't load file://
-- URLs, so the viewer directory is served on 127.0.0.1 (random port) by a
-- python3 http.server that lives until nvim exits. Falls back to
-- open-browser.vim's OpenBrowser() (the default browser) with the plain file
-- path if anything fails. Other link opening (gx, :PlantumlOpen) is unaffected.
local M = {}

local pending = 0
local server -- { proc = vim.SystemObj, dir = string, port = string|nil, waiting = fn[] }

local function viewer_dir()
  local path = vim.g["plantuml_previewer#viewer_path"]
  if path == nil or path == 0 or path == "" then
    path = vim.fn["plantuml_previewer#default_viewer_path"]()
  end
  return path
end

local function done()
  pending = pending - 1
end

local function fallback(dir, err)
  vim.notify("iTerm2 browser unavailable, using default browser: " .. vim.trim(err or ""),
    vim.log.levels.WARN)
  if vim.fn.exists("*OpenBrowser") == 1 then
    vim.fn.OpenBrowser(dir .. "/index.html")
  end
end

local function stop_server()
  if server then
    server.proc:kill("sigterm")
    server = nil
  end
end

-- with_server(dir, cb): calls cb(port) once a server for dir is listening,
-- or cb(nil, err) if it could not start. Reuses a running server.
local function with_server(dir, cb)
  if server and server.dir ~= dir then
    stop_server()
  end
  if server then
    if server.port then
      cb(server.port)
    else
      table.insert(server.waiting, cb)
    end
    return
  end

  local s = { dir = dir, waiting = { cb }, out = "" }
  local function finish(port, err)
    local waiting = s.waiting
    s.waiting = {}
    for _, w in ipairs(waiting) do w(port, err) end
  end
  local ok, proc = pcall(vim.system,
    { "python3", "-u", "-m", "http.server", "--bind", "127.0.0.1", "--directory", dir, "0" },
    {
      text = true,
      stdout = function(_, data)
        if not data or s.port then return end
        s.out = s.out .. data
        local port = s.out:match("port (%d+)")
        if port then
          vim.schedule(function()
            s.port = port
            finish(port)
          end)
        end
      end,
    },
    function(res)
      vim.schedule(function()
        if server == s then server = nil end
        finish(nil, "viewer server exited: " .. (res.stderr or ""))
      end)
    end)
  if not ok then
    cb(nil, proc)
    return
  end
  s.proc = proc
  server = s
end

function M.open()
  if not vim.fn["plantuml_previewer#start"]() then
    return
  end
  local dir = viewer_dir()
  pending = pending + 1
  with_server(dir, function(port, err)
    if not port then
      fallback(dir, err)
      return done()
    end
    local url = "http://127.0.0.1:" .. port .. "/index.html"
    local ok, perr = pcall(vim.system, { "iterm-browser-open", url }, { text = true }, function(res)
      vim.schedule(function()
        if res.code ~= 0 then fallback(dir, res.stderr) end
        done()
      end)
    end)
    if not ok then -- e.g. iterm-browser-open not on PATH
      fallback(dir, perr)
      done()
    end
  end)
end

-- For tests: true when no open is still in flight.
function M._idle()
  return pending == 0
end

function M.setup()
  vim.api.nvim_create_user_command("PlantumlOpenInternal", M.open,
    { desc = "Open PlantUML live preview in iTerm2's browser, split right" })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("plantuml_internal", { clear = true }),
    callback = stop_server,
  })
end

return M
