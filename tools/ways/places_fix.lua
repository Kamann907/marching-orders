-- The last step of the bake: for every place Marching Orders sends you to, does the addon find a point you can really run there from? Where
-- it doesn't (the closest one is up a cliff, or on the other side of a wall), the right one is written into the data by name.
-- usage: lua5.1 tools/ways/places_fix.lua <continent> <Data/Ways file> <places file of the baker>
local cont, data, places = tonumber(arg[1]), arg[2], arg[3]
local zlib = require("zlib")
local B = {} for i = 1, 64 do B[("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"):byte(i)] = i - 1 end
C_EncodingUtil = {
	DecodeBase64 = function(t) local out, n = {}, 0 for i = 1, #t, 4 do local a, b, c, d = t:byte(i, i + 3) local v = B[a] * 262144 + B[b] * 4096 + (B[c] or 0) * 64 + (B[d] or 0) n = n + 1 out[n] = string.char(math.floor(v / 65536), math.floor(v / 256) % 256, v % 256):sub(1, B[d] and 3 or B[c] and 2 or 1) end return table.concat(out) end,
	DecompressString = function(s) return (zlib.inflate()(s)) end,
}
Enum = { CompressionMethod = { Zlib = 1 } }
GetTime, IsIndoors, C_Timer, UnitFactionGroup = function() return 0 end, function() return false end, { After = function() end }, function() return "Alliance" end
local ns = { On = function() end, After = function() end }
assert(loadfile("Core/Ways.lua"))("Marching Orders", ns)
assert(loadfile(data))("Marching Orders", ns)
assert(ns.Ways.Load(cont), "no map")
local UNDER = { [1455] = true, [1458] = true }
local out, seen, fine, none = {}, {}, 0, 0
for line in io.lines(places) do
	local v = {}
	for t in line:gmatch("%S+") do v[#v + 1] = t end
	local key = string.format("%s:%d:%d", v[1], math.floor(tonumber(v[2]) * 1000 + 0.5), math.floor(tonumber(v[3]) * 1000 + 0.5))
	if not seen[key] then
		seen[key] = true
		local n = ns.Ways.NodeAt(cont, tonumber(v[4]), tonumber(v[5]), v[7] == "1" or UNDER[tonumber(v[1])] or false)
		local first, ok
		for i = 8, #v do
			local p, cost = v[i]:match("^(%d+):(%d+)$")
			p, cost = tonumber(p), tonumber(cost)
			first = first or { p, cost }
			if p == n and cost <= first[2] + 60 then ok = true end
		end
		if ok then fine = fine + 1 elseif first then out[#out + 1] = key .. "=" .. first[1] else none = none + 1 end
	end
end
table.sort(out)
local f = assert(io.open(data)) local text = f:read("*a") f:close()
text = text:gsub('places = "[^"]*",\n', "")
local a, b = text:find('inside = "[^"]*",\n')
text = text:sub(1, b) .. 'places = "' .. table.concat(out, " ") .. '",\n' .. text:sub(b + 1)
f = assert(io.open(data, "w")) f:write(text) f:close()
print(string.format("continent %d: %d places fine, %d with their point by name, %d without one", cont, fine, #out, none))
