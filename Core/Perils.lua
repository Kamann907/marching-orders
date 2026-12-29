-- Marching Orders: who to keep away from, before it's too late
-- . Data/Perils.lua has the elites, bosses and rares near the ways
-- and quests, and every post of guards. From it:
--   * a warning across the middle of the screen as you come near one that's too much for you, with the key that gets you out;
--   * P.At: is this spot within its reach? The planner (Core/Loop.lua) takes a quieter camp or counts the danger, the walking map
--     (Core/Ways.lua) goes around.
local _, ns = ...
local P = {}
ns.Peril = P

local SEES = 45 -- yards: that's where they notice you, and a bit
local AHEAD = 45 -- and how much earlier you're told
local CELL = 250
local RANK = { [0] = 0, 3, 3, 8 } -- an elite counts three levels more, a boss eight
local POST = 170 -- yards: a post of guards is a town at most (the list has how far its last one stands)

local worlds, whose -- [continent] = { all = { }, grid = { [cell] = { } } }
local function Side() return UnitFactionGroup and UnitFactionGroup("player") == "Horde" and "H" or "A" end
local camps, campsOf, campSide
-- Town's people the data has no side for: [creature number] = whose they are.


local FOLK = { [270571] = "A" }
function P.Reset() worlds, camps = nil, nil end

local function Build()
	local out, any, me = {}, false, Side()
	local function Add(map, x, y, e)
		local c, wx, wy = ns.MapToWorld(map, x, y)
		if not c then return end
		any = true
		if e.roams then
			local _, _, w2 = ns.MapToWorld(map, x + e.roams, y)
			e.reach = w2 and math.min(130, math.abs(w2 - wy)) or 0
		end
		e.c, e.x, e.y, e.m, e.mx, e.my = c, wx, wy, map, x, y
		local w = out[c] or { all = {}, grid = {} }
		out[c] = w
		w.all[#w.all + 1] = e
		local r = e.reach + SEES
		for gx = math.floor((wx - r) / CELL), math.floor((wx + r) / CELL) do
			for gy = math.floor((wy - r) / CELL), math.floor((wy + r) / CELL) do
				local k = gx * 10000 + gy
				w.grid[k] = w.grid[k] or {}
				table.insert(w.grid[k], e)
			end
		end
	end
	for map, list in pairs(ns.Perils or {}) do
		for _, r in ipairs(list) do
			if r[6] ~= me and FOLK[r[8]] ~= me then Add(map, r[1], r[2], { roams = r[3], lv = r[4], rank = r[5], side = r[6] or nil, name = r[7], id = r[8] ~= 0 and r[8] or nil }) end
		end
	end
	for _, g in ipairs(ns.GuardPosts or {}) do
		if g[6] ~= me then Add(g[1], g[2], g[3], { reach = math.min(POST, g[4]), lv = g[5], rank = 0, town = true, name = g[7] }) end
	end
	return any and out or nil -- (asked before the maps were there: ask again)
end

function P.On(c)
	local me = Side()
	if whose ~= me then worlds, whose = nil, me end
	worlds = worlds or Build()
	return worlds and worlds[c] or nil
end

-- How far above you it counts as. 2 and more: not alone.
function P.Threat(e, level) return e.lv + RANK[e.rank] + (e.town and 1 or 0) - (level or ns.PlayerLevel()) end
P.TOOMUCH = 2

-- The worst of them that reaches this spot (extra: yards on top), or nil. except = { [creature number or name] = true }: what you came for.
function P.At(c, x, y, level, except, extra)
	local w = P.On(c)
	local list = w and w.grid[math.floor(x / CELL) * 10000 + math.floor(y / CELL)]
	local worst, how
	for _, e in ipairs(list or {}) do
		local t = P.Threat(e, level)
		if t >= P.TOOMUCH and (not worst or t > how) and not (except and (except[e.id or 0] or except[e.name])) then
			local r = e.reach + SEES + (extra or 0)
			if (e.x - x) ^ 2 + (e.y - y) ^ 2 <= r * r then worst, how = e, t end
		end
	end
	return worst, how
end

-- Is this spot in the middle of a camp? Ordinary creatures, so it's no reason for a warning, but a flower in there costs you fights.
--
-- Data/GoldSpots.lua has the camps: eight or more within 95 yards. Returns { level, names, count } or nil.
local CAMP = 95
function P.Camp(c, x, y, level)
	local side = UnitFactionGroup and UnitFactionGroup("player")
	if not camps or campsOf ~= ns.GoldSpots or campSide ~= side then
		camps, campsOf, campSide = {}, ns.GoldSpots, side
		for _, s in ipairs(ns.GoldSpots or {}) do
			local wc, wx, wy = ns.MapToWorld(s[1], s[2] / 100, s[3] / 100)
			if wc and (not s.side or s.side == side) then camps[#camps + 1] = { c = wc, x = wx, y = wy, low = s[4], lv = s[5], n = s[6], names = s[8] } end
		end
		if #camps == 0 then camps = nil return nil end -- (asked before the maps were there: ask again)
	end
	level = level or ns.PlayerLevel()
	local best, bestD
	for _, e in ipairs(camps) do
		if e.c == c and e.lv > level - 7 then
			local d = (e.x - x) ^ 2 + (e.y - y) ^ 2
			if d <= CAMP * CAMP and (not bestD or d < bestD) then best, bestD = e, d end
		end
	end
	return best
end

-- The nearest one you're about to walk into.
function P.Near(c, x, y, level, except)
	local w = P.On(c)
	local best, bestD
	for _, e in ipairs(w and w.all or {}) do
		local dx, dy = e.x - x, e.y - y
		local r = e.reach + SEES + AHEAD
		if dx < r and dx > -r and dy < r and dy > -r and P.Threat(e, level) >= P.TOOMUCH and not (except and (except[e.id or 0] or except[e.name])) then
			local d = math.sqrt(dx * dx + dy * dy)
			if d <= r and (not bestD or d - e.reach < bestD) then best, bestD = e, d - e.reach end
		end
	end
	return best, bestD
end

------------------------------------------------------------------------
-- The warning
------------------------------------------------------------------------
-- What gets you out, by class, best first; the macro that has it.
local OUT = {
	HUNTER = { { "Feign Death", "MO Escape" }, { "Freezing Trap", "MO Escape" } },
	WARLOCK = { { "Fear", "MO Fear" }, { "Death Coil" } },
	PALADIN = { { "Divine Protection" }, { "Divine Shield" }, { "Lay on Hands" } },
	DRUID = { { "Travel Form" }, { "Entangling Roots" }, { "Barkskin" } },
	PRIEST = { { "Psychic Scream" }, { "Power Word: Shield" } },
	MAGE = { { "Frost Nova" }, { "Blink" }, { "Ice Block" } },
	ROGUE = { { "Vanish" }, { "Sprint" }, { "Evasion" } },
	SHAMAN = { { "Earthbind Totem" }, { "Ghost Wolf" } },
	WARRIOR = { { "Intimidating Shout" }, { "Hamstring" } },
}
-- { what, its key or nil }: the first that's yours and ready.
function P.Way()
	for _, o in ipairs(OUT[select(2, UnitClass("player")) or ""] or {}) do
		if ns.Macros.KnowsSure(o[1]) and ns.Deaths.Ready(o[1]) then return o[1], ns.Macros.Key(o[1], o[2]) end
	end
	local potion = ns.Potions and ns.Macros.BestInBags and ns.Macros.BestInBags(ns.Potions)
	if potion then return "your potion", ns.Macros.Key(nil, "MO Potion") end
end

function P.OutLine()
	local what, key = P.Way()
	if not what then return nil end
	return key and string.format("%s is on %s.", what:gsub("^your", "Your"), key) or (what:gsub("^your", "Your") .. " gets you out.")
end

-- Across the middle of the screen, where nobody misses it.
function P.Shout(text)
	if RaidNotice_AddMessage and RaidWarningFrame then
		pcall(RaidNotice_AddMessage, RaidWarningFrame, text, { r = 1, g = 0.35, b = 0.2 })
	elseif UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage(text, 1, 0.35, 0.2)
	end
	ns.Kit.Sound("RAID_WARNING")
	ns.Print("%s", text)
	P.last = text
end

function P.Words(e)
	if e.town then return string.format("Guards of the other side, level %d, close by: go around.", e.lv) end
	return string.format("%s, %s%d, is around here.", e.name, e.rank == 3 and "a boss of " or e.rank > 0 and "elite " or "level ", e.lv)
end

-- What you came for isn't news.
local function Mine()
	local out = {}
	local h = ns.Loop and ns.Loop.On() and ns.Loop.Hubs(1)[1]
	for _, s in ipairs(h and h.acts or {}) do
		for _, m in ipairs(s.part and s.part.mobs or {}) do out[m[1]] = true if m[2] then out[m[2]] = true end end
	end
	return out
end

local told, lastTold = {}, -100
local AGAIN, APART = 600, 20 -- seconds
function P.Check()
	if not ns.db.options.deathSense then return end
	if InCombatLockdown and InCombatLockdown() or UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") or UnitOnTaxi and UnitOnTaxi("player") then return end
	if IsInInstance and IsInInstance() or IsResting and IsResting() or ns.Loop and ns.Loop.Group and ns.Loop.Group() >= 3 then return end
	local now = GetTime()
	if now - lastTold < APART then return end
	local c, x, y = ns.MapToWorld(ns.GetPlayerMapPos())
	if not c then return end
	local e = P.Near(c, x, y, ns.PlayerLevel(), Mine())
	if not e or now - (told[e.name] or -AGAIN) < AGAIN then return end
	told[e.name], lastTold = now, now
	local out = P.OutLine()
	P.Shout(P.Words(e) .. (out and " " .. out or ""))
	return e
end
function P.Forget() told, lastTold = {}, -100 end -- tests

-- The game reddens the edges of the screen when you're nearly dead (it doesn't tell addons your health): name the key right then.
-- What heals you goes first then: with three on you Fear stops one of them.
function P.Heal()
	local stone = ns.Warlock and ns.Warlock.Healthstone and ns.Warlock.Healthstone() -- (anybody may have one from a warlock)
	if stone and ns.Deaths.ItemReady(stone) then return "your Healthstone", ns.Macros.Key(nil, "MO Stone", stone) end
	local potion = ns.Potions and ns.Macros.BestInBags and ns.Macros.BestInBags(ns.Potions)
	if type(potion) == "number" and ns.Deaths.ItemReady(potion) then return "your potion", ns.Macros.Key(nil, "MO Potion", potion) end
end

local lowTold = -100
function P.Low()
	if not ns.db.options.deathSense or not (InCombatLockdown and InCombatLockdown()) or GetTime() - lowTold < 12 then return end
	local what, key = P.Way()
	if select(2, UnitClass("player")) ~= "HUNTER" or what ~= "Feign Death" then -- (that one ends the fight)
		local heal, on = P.Heal()
		if heal then what, key = heal, on end
	end
	if not what then return end
	lowTold = GetTime()
	P.Shout(key and string.format("%s! Press %s.", what:gsub("^your", "Your"), key) or what:gsub("^your", "Your") .. " now!")
	return true
end

ns:On("MarchingOrders_Ready", function()
	C_Timer.NewTicker(2, ns.Protect(P.Check))
	if LowHealthFrame and LowHealthFrame.HookScript then pcall(LowHealthFrame.HookScript, LowHealthFrame, "OnShow", ns.Protect(P.Low)) end
end)
