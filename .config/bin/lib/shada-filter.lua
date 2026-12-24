-- shada-filter.lua: count or drop ShaDa entries containing a fixed string.
--
--   VI_AUDIT_PATTERN=... nvim -l shada-filter.lua count|purge <file>
--
-- ShaDa is a stream of msgpack entries: type, timestamp, length, then
-- <length> bytes of data. Entries are matched and dropped by byte range, so
-- kept entries are copied byte for byte. The header entry (type 1) is always
-- kept. Prints the number of matching entries. Used by bin/vi-history-audit.
local mode, file = arg[1], arg[2]
local pattern = os.getenv("VI_AUDIT_PATTERN") or ""
if (mode ~= "count" and mode ~= "purge") or not file or pattern == "" then
  io.stderr:write("usage: VI_AUDIT_PATTERN=... nvim -l shada-filter.lua count|purge <file>\n")
  os.exit(2)
end

local fh = assert(io.open(file, "rb"))
local data = fh:read("*a")
fh:close()

local unpack = vim.mpack.Unpacker()
local kept, matches, pos = {}, 0, 1
while pos <= #data do
  local start, typ, len, _ = pos, nil, nil, nil
  typ, pos = unpack(data, pos)
  _, pos = unpack(data, pos)
  len, pos = unpack(data, pos)
  if type(len) ~= "number" or pos + len - 1 > #data then
    io.stderr:write(file .. ": not a valid ShaDa file\n")
    os.exit(1)
  end
  local body = data:sub(pos, pos + len - 1)
  pos = pos + len
  if typ ~= 1 and body:find(pattern, 1, true) then
    matches = matches + 1
  else
    kept[#kept + 1] = data:sub(start, pos - 1)
  end
end

if mode == "purge" and matches > 0 then
  local tmp = file .. ".vi-history-audit"
  local out = assert(io.open(tmp, "wb"))
  out:write(table.concat(kept))
  out:close()
  assert(os.rename(tmp, file))
end
io.stdout:write(matches .. "\n")
