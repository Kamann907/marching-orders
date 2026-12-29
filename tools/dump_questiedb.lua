-- Dumps QuestieDB's fully corrected Forever quest, NPC and object data to JSON.
-- Run from a QuestieDB checkout:  lua5.1 /path/to/dump_questiedb.lua <outdir>
local outdir = arg[1] or "."
local config = dofile("src/config.lua")
local flavorLoader = dofile("generator/flavor.lua")
local flavor
for _, f in ipairs(config.flavors) do if f.name == "Forever" then flavor = f end end
assert(flavor, "Forever flavor not found")
local loaded = flavorLoader.load(flavor, { Quest = true, Npc = true, Object = true, Item = true })

local function enc(v, out)
  local t = type(v)
  if t == "nil" then out[#out+1] = "null"
  elseif t == "boolean" then out[#out+1] = tostring(v)
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then out[#out+1] = "null"
    elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out+1] = string.format("%d", v)
    else out[#out+1] = string.format("%.6g", v) end
  elseif t == "string" then
    out[#out+1] = '"' .. v:gsub('[%c"\\]', function(c)
      if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
      return string.format("\\u%04x", c:byte()) end) .. '"'
  elseif t == "table" then
    -- Objects with string keys (so sparse integer keys survive).
    out[#out+1] = "{"
    local first = true
    for k, val in pairs(v) do
      if not first then out[#out+1] = "," end
      first = false
      enc(tostring(k), out); out[#out+1] = ":"; enc(val, out)
    end
    out[#out+1] = "}"
  else out[#out+1] = "null" end
end

for name, entry in pairs(loaded) do
  local f = assert(io.open(outdir .. "/" .. name:lower() .. ".json", "w"))
  local out = {}
  enc(entry.entities, out)
  f:write(table.concat(out))
  f:close()
  local n = 0 for _ in pairs(entry.entities) do n = n + 1 end
  print(name, n)
end
