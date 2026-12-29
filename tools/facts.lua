-- What a player really did against what the data says, for the review. Every pickup and hand-in
-- the recorder saw: is the quest known, is the NPC where the data has it, did it pay what Quests.XP says; where objectives got done.
--   lua5.1 tools/facts.lua <WTF/.../character/SavedVariables/MarchingOrders.lua> <WTF/.../SavedVariables/MarchingOrders.lua> [CLASS]
-- (NPCs that walk around, items that start a quest and quests with several givers show up here too: read it, don't trust it.)
local charSV, acctSV, class = arg[1], arg[2], arg[3] or "HUNTER"
local src = assert(io.open("tests/run.lua")):read("*a")
local H = assert(loadstring(src:sub(1, (src:find("\n%-%- Util\n"))) .. "\nreturn { G = G, ns = ns, fire = fire }"))()
local G, ns = H.G, H.ns
local BOUNDS = dofile("tests/bounds.lua")
C_Map.GetWorldPosFromMapPos = function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end
local function Load(path) local env = {} local f = assert(loadfile(path)) setfenv(f, env) f() return env end
MarchingOrdersDB, MarchingOrdersCharDB = Load(acctSV).MarchingOrdersDB, Load(charSV).MarchingOrdersCharDB
local events = MarchingOrdersCharDB.recording and MarchingOrdersCharDB.recording.events or {}
UnitClass = function() return class, class, 1 end
G.level = 60
H.fire("ADDON_LOADED", "MarchingOrders") H.fire("PLAYER_LOGIN")

local function Yards(e, s)
	local c1, a, b = ns.MapToWorld(e.m, e.x, e.y)
	local c2, c, d = ns.MapToWorld(s.m, s.x, s.y)
	return c1 and c1 == c2 and math.sqrt((a - c) ^ 2 + (b - d) ^ 2) or nil
end
local n = setmetatable({}, { __index = function() return 0 end })
local function Say(kind, ...) n[kind] = n[kind] + 1 if ... then print(string.format("%-9s ", kind) .. string.format(...)) end end
for _, e in ipairs(events) do
	local q = e.q and ns.Quests.Get(e.q)
	if (e.k == "A" or e.k == "T") and e.x then
		n.all = n.all + 1
		local who = q and (e.k == "A" and q.giver or e.k == "T" and (q.taker or q.giver))
		if not q then Say("unknown", "%s %d %s at %d, map %d %.1f,%.1f", e.k, e.q, tostring(e.n), e.l, e.m, e.x * 100, e.y * 100)
		elseif not who then Say("nobody")
		else
			local d = Yards(e, who)
			if d and d <= 60 then Say("right") else Say("elsewhere", "%s %d %s: map %d %.1f,%.1f, the data has %s %d %.1f,%.1f%s", e.k, e.q, q.name, e.m, e.x * 100, e.y * 100, tostring(who.name), who.m, who.x * 100, who.y * 100, d and string.format(", %d yards off", d) or "") end
		end
		local got = e.k == "T" and tonumber(e.v)
		if q and got and got > 0 and q.xp > 0 then
			local want = ns.Quests.XP(e.q, e.l)
			if math.abs(got / math.max(1, want) - 1) <= 0.07 then Say("paid") else Say("pay", "%d %s (level %d%s) at %d: %d, not %d", e.q, q.name, q.level, q.dungeon and ", dungeon" or "", e.l, got, want) end
		end
	elseif e.k == "O" and e.x and q then
		local best
		for _, p in ipairs(q.parts) do for _, s in ipairs(p.spots) do local d = Yards(e, s) if d and (not best or d < best) then best = d end end end
		if best then if best <= 300 then Say("found") else Say("far", "%d %s, %s: %d yards from the closest spot", e.q, q.name, tostring(e.n), best) end end
	end
end
print()
print(string.format("%d pickups and hand-ins: %d where the data has them, %d elsewhere, %d without anybody in the data, %d unknown quests", n.all, n.right, n.elsewhere, n.nobody, n.unknown))
print(string.format("XP: %d as expected, %d not. Objectives: %d done within 300 yards of a spot, %d further off", n.paid, n.pay, n.found, n.far))
local skins = MarchingOrdersDB.skins or {}
for name, k in pairs(skins) do if not k.yes then print("no skin on it: " .. name, (k.no or 0) .. " empty") end end
