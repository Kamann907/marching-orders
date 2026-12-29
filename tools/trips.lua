-- Dev-only: every town to every other, and whether the planner knows the quickest way: going straight there may never take longer than going by
-- way of a third town.

--   lua5.1 tools/trips.lua . [Alliance|Horde] [fly]      fly: with every flight path known.  SHOW=Theramore: all trips from there.
local repo, SIDE, FLY = arg[1] or ".", arg[2] or "Alliance", arg[3] == "fly"
local src = assert(io.open(repo .. "/tests/run.lua")):read("*a")
src = src:gsub('UnitFactionGroup = function%(%) return "Alliance" end', 'UnitFactionGroup = function() return "' .. SIDE .. '", "' .. SIDE .. '" end', 1)
local H = assert(loadstring(src:sub(1, src:find("\n%-%- Util\n")) .. "\nreturn { G = G, ns = ns, fire = fire, runTimers = runTimers }"))()
local G, ns, fire, runTimers = H.G, H.ns, H.fire, H.runTimers
C_EncodingUtil = dofile(repo .. "/tests/inflate.lua")
local BOUNDS, Flat = dofile(repo .. "/tests/bounds.lua"), C_Map.GetWorldPosFromMapPos
C_Map.GetWorldPosFromMapPos = function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return Flat(m, v) end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end
UnitClass = function() return "Hunter", "HUNTER", 3 end
UnitRace = function() if SIDE == "Horde" then return "Orc", "Orc", 2 end return "Human", "Human", 1 end
C_SpellBook = { IsSpellKnown = function(id) return id == 6603 end }
C_AddOns.IsAddOnLoaded = function() return false end
MarchingOrdersDB, MarchingOrdersCharDB = nil, nil
fire("ADDON_LOADED", "MarchingOrders") fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD", true, false)
for _ = 1, 4 do runTimers() end
G.level = 30
ns.Ways.Forget() ns.Ways.Load(0) ns.Ways.Load(1) ns.Ways.Load(2991)
local L = ns.Loop
MarchingOrdersCharDB.paths = {}
if not FLY then ns.Flight.Knows = function() return false end end

local towns = { { 2521, 0.62, 0.80, "Valanaar" } }
if SIDE == "Alliance" then
	for _, t in ipairs({ { 1453, 0.62, 0.71, "Stormwind" }, { 1455, 0.55, 0.48, "Ironforge" }, { 1457, 0.45, 0.50, "Darnassus" }, { 1438, 0.556, 0.598, "Dolanaar" }, { 1429, 0.43, 0.66, "Goldshire" }, { 1426, 0.47, 0.52, "Kharanos" } }) do towns[#towns + 1] = t end
else
	for _, t in ipairs({ { 1454, 0.50, 0.70, "Orgrimmar" }, { 1456, 0.45, 0.58, "Thunder Bluff" }, { 1458, 0.66, 0.44, "Undercity" }, { 1411, 0.52, 0.43, "Razor Hill" }, { 1420, 0.60, 0.52, "Brill" }, { 1412, 0.47, 0.60, "Bloodhoof Village" } }) do towns[#towns + 1] = t end
end
local seen = {} for _, t in ipairs(towns) do seen[t[4]] = true end
for _, m in ipairs(ns.FlightMasters) do
	if (not m[6] or m[6] == SIDE) and not seen[m[4]] then seen[m[4]] = true towns[#towns + 1] = { m[1], m[2], m[3], m[4] } end
	if FLY and (not m[6] or m[6] == SIDE) then ns.Flight.Learn(m[4]) end
end
L.Reset()
local T, how, start = {}, {}, os.clock()
for i, a in ipairs(towns) do
	T[i], how[i] = {}, {}
	for j, b in ipairs(towns) do
		if i ~= j then
			G.now = G.now + 61
			local s, leg = L.TravelBetween(a[1], a[2], a[3], b[1], b[2], b[3])
			T[i][j], how[i][j] = s or 1e9, L.LegLine(leg) or "on foot"
		else T[i][j] = 0 end
	end
end
local show = os.getenv("SHOW")
if show then
	for i, a in ipairs(towns) do
		if a[4]:lower():find(show:lower(), 1, true) then for j, b in ipairs(towns) do if i ~= j then print(string.format("%-20s %-24s %4d min  %s", a[4], b[4], T[i][j] / 60, how[i][j])) end end end
	end
end
local bad, none = {}, {}
for i, a in ipairs(towns) do
	for j, b in ipairs(towns) do
		if i ~= j then
			if T[i][j] >= 7200 then none[#none + 1] = a[4] .. " - " .. b[4] end
			local best, via = T[i][j], nil
			for k, c in ipairs(towns) do if k ~= i and k ~= j and T[i][k] + T[k][j] < best then best, via = T[i][k] + T[k][j], c[4] end end
			if via and T[i][j] - best > math.max(150, best * 0.15) then bad[#bad + 1] = { T[i][j] - best, string.format("%-20s to %-22s %4d min (%s), by way of %s %d", a[4], b[4], T[i][j] / 60, how[i][j], via, best / 60) } end
		end
	end
end
table.sort(bad, function(x, y) return x[1] > y[1] end)
for i = 1, math.min(#bad, tonumber(os.getenv("MOST") or "") or 25) do print(bad[i][2]) end
if #none > 0 then print(#none .. " trips without any way: " .. table.concat(none, "; "):sub(1, 700)) end
print(string.format("%s%s: %d towns, %d trips, %d where a third town is quicker, %d without a way, %.0f s", SIDE, FLY and " with every flight" or " on foot and by ship", #towns, #towns * (#towns - 1), #bad, #none, os.clock() - start))
