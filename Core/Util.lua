-- Marching Orders: pure helpers (no game state), tested offline in tests/run.lua.
local _, ns = ...

local U = {}
ns.Util = U

-- Forever/Midnight may return "secret" values that error on math or comparison.
function U.IsSecret(v)
	return issecretvalue ~= nil and issecretvalue(v) and true or false
end

-- True when every argument is a plain, usable number.
function U.AreNumbers(...)
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if type(v) ~= "number" or U.IsSecret(v) then
			return false
		end
	end
	return true
end

-- Plain string or nil.
function U.SafeString(v)
	if type(v) == "string" and not U.IsSecret(v) and v ~= "" then
		return v
	end
	return nil
end

function U.Round(v, places)
	local m = 10 ^ (places or 0)
	return math.floor(v * m + 0.5) / m
end

-- Bearing from player to target in radians, counterclockwise from north.
-- World coordinates: X grows to the north, Y grows to the west.
function U.Bearing(px, py, tx, ty)
	return math.atan2(ty - py, tx - px)
end

function U.Distance(px, py, tx, ty)
	local dx, dy = tx - px, ty - py
	return math.sqrt(dx * dx + dy * dy)
end

-- Wrap an angle into -pi..pi.
function U.WrapAngle(a)
	local twoPi = 2 * math.pi
	a = a % twoPi
	if a > math.pi then
		a = a - twoPi
	end
	return a
end

function U.FormatDistance(yards)
	if yards >= 1000 then
		return string.format("%.1fk yd", yards / 1000)
	end
	return string.format("%d yd", math.floor(yards + 0.5))
end

function U.FormatDuration(seconds)
	seconds = math.max(0, math.floor(seconds))
	local h = math.floor(seconds / 3600)
	local m = math.floor((seconds % 3600) / 60)
	if h > 0 then
		return string.format("%dh %02dm", h, m)
	end
	return string.format("%dm", m)
end

-- More than one of a creature: "Diseased Wolves", "Pterrordaxes", "Harpies".
function U.Many(name)
	if name:find("[Ww]olf$") or name:find("[Ee]lf$") then return name:sub(1, -2) .. "ves" end
	if name:find("[^aeiou]y$") then return name:sub(1, -2) .. "ies" end
	if name:find("[sxz]$") or name:find("[cs]h$") then return name .. "es" end
	return name .. "s"
end

function U.FormatNumber(n)
	if n >= 1000000 then
		return string.format("%.1fm", n / 1000000)
	elseif n >= 10000 then
		return string.format("%dk", math.floor(n / 1000 + 0.5))
	elseif n >= 1000 then
		return string.format("%.1fk", n / 1000)
	end
	return tostring(math.floor(n + 0.5))
end

-- Text safe for one export field: no separators, newlines, or WoW escape pipes.
-- 1008 -> "1,008": counts you read exactly (ammo, shards), not rounded like FormatNumber.
function U.Commas(n)
	local s = tostring(math.floor(tonumber(n) or 0))
	local sign, digits = s:match("^(-?)(%d+)$")
	if not digits then return s end
	return sign .. digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

function U.Clean(s)
	if s == nil then
		return ""
	end
	return (tostring(s):gsub("[;\r\n]", ","):gsub("|", "/"))
end

-- Fill missing keys in dst from src, recursively. Never overwrites existing values.
function U.CopyDefaults(dst, src)
	if type(dst) ~= "table" then
		dst = {}
	end
	for k, v in pairs(src) do
		if type(v) == "table" then
			dst[k] = U.CopyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

-- Parse "45.2 60.1" or "45.2, 60.1" (percent) into 0-1 coordinates plus trailing text.
function U.ParseCoords(input)
	local x, y, rest = (input or ""):match("^%s*([%d%.]+)[,%s]+([%d%.]+)%s*(.*)$")
	x, y = tonumber(x), tonumber(y)
	if not (x and y) or x < 0 or x > 100 or y < 0 or y > 100 then
		return nil
	end
	return x / 100, y / 100, (rest ~= "" and rest or nil)
end

-- Text without color codes or textures: "|cffffd100Trainer 2|r" -> "Trainer 2".
function U.StripColors(s)
	if type(s) ~= "string" then return s end
	return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end
