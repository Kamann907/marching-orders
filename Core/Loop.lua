-- Marching Orders: the quest planner
-- . It works from your own quest log and character: where every quest
-- is picked up, done and handed in, how long a kill takes you (the fight coach measures it), how fast you
-- travel, your rested XP, which flight paths you have, the boats and your hearthstone. Since v0.70 it plans the way a
-- guide does, town by town (below, "Town by town"): the zone you're in while it has anything for you, everything each
-- town gives that's worth its way, then the zone that has the most for your level. The arrow moves from stop to stop
-- by itself. (Until then it built the best loop it could in every zone and took the one that paid the most XP for the
-- time: Assemble and the second half of Compare, still used when you go straight for a goal.)
local _, ns = ...
local U = ns.Util

local L = {}
ns.Loop = L

-- Ways to play. ahead = minutes looked at,
-- cut = how much of the loop's pace a detour has to pay, trip = what a long way off and all there is to do there have to pay, against plain killing, low = how far below you a quest may be.
-- hubs = town by town (below, "Town by town"): everything a zone's towns give, and floor = the share of plain killing a quest has to pay for its own way to be on it (cut and trip
-- are for a goal you go straight for, which is still built quest by quest).
-- hand-ins say the same), and on the audit's lists with the lower quests left open the ones 7 below made 10 to 13k XP an hour of their
-- own work against 16 to 20k at your level. With 5 a list pays half a percent to a percent more an hour, both sides. A quest you hold
-- is finished whatever its level: this is about what gets picked up.)
L.STYLES = {
	{ key = "fast", name = "Fastest", about = "A zone that fits your level, town by town. Leaves out only what isn't worth the walk.", ahead = 120, cut = 0.33, trip = 1.5, low = 5, hubs = true, floor = 0.5 },
	{ key = "dungeons", name = "Fast + dungeons", about = "Lines up a dungeon's quests, then sends you in when it pays.", ahead = 200, cut = 0.33, trip = 1, low = 5, dungeons = true, hubs = true, floor = 0.5 },
	{ key = "all", name = "See it all", about = "Every quest in the zone, story and all, before you move on.", ahead = 240, cut = 0, low = 11, hubs = true, floor = 0 },
}
local FLY, FLY_COST, BOARD = 22, 40, 12 -- a flight nobody has timed: yards a second as the crow flies; seconds to talk, take off and land; to talk
local BOAT = 240 -- seconds, waiting for it included
local HEARTH, KEEP = 25, 150 -- casting the hearthstone; it's gone for an hour then, so it has to save at least this much
local TALK, GATHER, GO = 9, 22, 15 -- seconds
local UNKNOWN, EVENT = 150, 240 -- something the data has no words for; an escort, or holding out against waves
local NEAR = 28 -- yards: same place
local MOST = 34 -- quests looked at for one zone
local RUN, MOBS = 1900, 110 -- a dungeon: seconds inside, creatures killed
local INSIDE = 0.6 -- what a kill in there pays on Forever, of what it did in the old game (Blizzard, November 8: up from 40% to 60%)
local ZONES = 7 -- zones compared
local KILLING = 0.85 -- a quest has to pay this much of what just killing things your level would (unless you want to see it all)

local function Num(v) return U.AreNumbers(v) and v or nil end

------------------------------------------------------------------------
-- Your pace
------------------------------------------------------------------------
-- Travel speed in yards a second, measured while you run around (GetUnitSpeed), else what your level allows.
local function Sample()
	if not ns.char or (InCombatLockdown and InCombatLockdown()) or (UnitOnTaxi and UnitOnTaxi("player")) then return end
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
	local v = GetUnitSpeed and Num((GetUnitSpeed("player")))
	if not v or v < 5 or v > 40 then return end -- standing, walking or falling
	ns.char.speed = U.Round((ns.char.speed or v) * 0.97 + v * 0.03, 2)
end

function L.Speed()
	return math.max(6.5, math.min(20, ns.char and ns.char.speed or 7))
end

-- Seconds one kill takes you, from one pull to the next.
function L.KillTime()
	local sum = ns.Fights and ns.Fights.Sum(30)
	if sum and sum.measured >= 8 and sum.length then
		return math.max(10, math.min(70, sum.length + math.min(25, sum.between or 12)))
	end
	return 28
end

-- Real play is slower than the sums: looting, vendors, respawns, a drink, a death. His levels 31-37 took 1.7 times
-- what the quests alone add up to. Learned from your own loops as you finish them.
function L.Slack()
	return ns.char and ns.char.loopSlack or (S and S.ways and 1.4 or 1.45) -- (the walking map already counts the way around things)
end

-- How many of you there are: 1 alone, up to 5 in a party (a raid doesn't quest).
function L.Group()
	if not (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) then return 1 end
	return math.max(1, math.min(5, (Num(GetNumGroupMembers and GetNumGroupMembers()) or 1) - ns.Party.Away()))
end

-- XP for a level (Classic's table), scaled to what the game says about the level you're on.
local NEEDS = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,
	25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,
	95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
local function Needs(level)
	local mine = ns.PlayerLevel()
	local max = Num(UnitXPMax and UnitXPMax("player"))
	local scale = max and max > 0 and NEEDS[mine] and max / NEEDS[mine] or 1
	return (NEEDS[level] or 209800) * scale
end

-- Your own XP an hour at your last levels, or nil.
function L.Usual()
	local _, seconds = ns.Levels.Averages()
	return seconds and seconds > 600 and Needs(math.max(1, ns.PlayerLevel() - 3)) / seconds * 3600 or nil
end

------------------------------------------------------------------------
-- What the plan starts from
------------------------------------------------------------------------
local S -- { level, xp, rested, group, style, wanted, done = {}, here, home, homeName, log = { id }, held = {}, speed, kill, works = {}, ahead }

-- Quests in the log, by ID.
local function LogIDs()
	local out = {}
	local QL = C_QuestLog
	if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return out end
	for i = 1, Num(QL.GetNumQuestLogEntries()) or 0 do
		local ok, info = pcall(QL.GetInfo, i)
		if ok and info and not info.isHeader and not info.isHidden and Num(info.questID) and info.questID > 0 then out[#out + 1] = info.questID end
	end
	return out
end

L.LogIDs = LogIDs

-- Your part of the XP for a kill, by how many you are.
local SHARE = { 1, 0.5, 0.39, 0.325, 0.28 }

-- XP a mob of this level gives you (Classic rules), without rested.
local function MobXP(mob)
	local level = S.level
	local base = level * 5 + 45
	if mob >= level then return base * (1 + 0.05 * math.min(4, mob - level)) end
	local zero = level < 40 and 5 + math.floor(level / 10) + 1 or 12
	return base * math.max(0, 1 - (level - mob) / zero)
end

local function KillPay()
	return MobXP(S.level) * SHARE[S.group] * S.group ^ 0.85 / S.kill
end

------------------------------------------------------------------------
-- Places and travel
------------------------------------------------------------------------
local worldOf = {}
local function World(m, x, y)
	local key = m .. ":" .. x .. ":" .. y
	local w = worldOf[key]
	if w == nil then
		local c, wx, wy = ns.MapToWorld(m, x, y)
		w = c and { c = c, x = wx, y = wy, m = m, mx = x, my = y } or false
		worldOf[key] = w
	end
	return w or nil
end

-- What carries you for free: harbor, its dock, the other harbor, its dock, whose, then what's special: one = only that way round, sec = seconds
-- (waiting included), stay = it stops there first, by = "Zeppelin", "Skyship", "Tram".

L.BOATS = {
	{ "Stormwind Harbor", { 1453, 0.218, 0.569 }, "Auberdine", { 1439, 0.305, 0.409 }, "Alliance" },
	{ "Menethil Harbor", { 1437, 0.049, 0.637 }, "Theramore", { 1445, 0.717, 0.567 } },
	{ "Menethil Harbor", { 1437, 0.046, 0.569 }, "Auberdine", { 1439, 0.323, 0.441 }, nil, { one = true, sec = 540, stay = "Southshore" } },
	{ "Menethil Harbor", { 1437, 0.046, 0.569 }, "Southshore", { 1424, 0.507, 0.704 }, "Alliance", { one = true, sec = 390 } },
	{ "Southshore", { 1424, 0.507, 0.704 }, "Auberdine", { 1439, 0.323, 0.441 }, "Alliance", { one = true, sec = 330 } },
	{ "Auberdine", { 1439, 0.323, 0.441 }, "Menethil Harbor", { 1437, 0.046, 0.569 }, nil, { one = true, sec = 330 } },
	{ "Auberdine", { 1439, 0.333, 0.398 }, "Rut'theran Village", { 1438, 0.548, 0.972 }, "Alliance", { sec = 180 } },
	{ "Booty Bay", { 1434, 0.257, 0.731 }, "Ratchet", { 1413, 0.638, 0.388 } },
	{ "Steamwheedle Port", { 1446, 0.686, 0.230 }, "Powderfuse Port", { 2548, 0.806, 0.546 } },
	{ "Feathermoon Stronghold", { 1444, 0.310, 0.395 }, "Forgotten Coast", { 1444, 0.431, 0.428 }, "Alliance", { sec = 120 } },
	{ "Dalaran", { 1416, 0.126, 0.515 }, "Valanaar", { 2521, 0.658, 0.836 }, "Alliance", { by = "Skyship" } },
	{ "Skywatcher Plateau", { 1412, 0.343, 0.259 }, "Valanaar", { 2521, 0.578, 0.809 }, "Horde", { by = "Skyship" } },
	{ "Orgrimmar", { 1411, 0.510, 0.139 }, "Undercity", { 1420, 0.606, 0.589 }, "Horde", { by = "Zeppelin" } },
	{ "Orgrimmar", { 1411, 0.505, 0.127 }, "Grom'gol", { 1434, 0.312, 0.304 }, "Horde", { by = "Zeppelin" } },
	{ "Undercity", { 1420, 0.619, 0.589 }, "Grom'gol", { 1434, 0.315, 0.291 }, "Horde", { by = "Zeppelin" } },
	{ "Stormwind", { 1453, 0.720, 0.276 }, "Ironforge", { 1455, 0.841, 0.531 }, "Alliance", { sec = 120, by = "Tram" } },
	-- (a druid's own way home from Moonglade: two people there fly nobody else)
	{ "Nighthaven", { 1450, 0.4415, 0.4523 }, "Rut'theran Village", { 1438, 0.584, 0.940 }, "Alliance", { one = true, by = "Flight", class = "DRUID" } },
	{ "Nighthaven", { 1450, 0.4428, 0.4587 }, "Thunder Bluff", { 1456, 0.470, 0.498 }, "Horde", { one = true, by = "Flight", class = "DRUID" } },
	{ "Dalaran", { 1416, 0.120, 0.562 }, "Stormwind", { 1453, 0.490, 0.870 }, "Alliance", { one = true, sec = 20, by = "Portal", race = { [95] = true, [96] = true } } },
}
local boats
local function Boats()
	if boats then return boats end
	boats = {}
	local side = UnitFactionGroup("player")
	for _, b in ipairs(L.BOATS) do
		local from, to = World(b[2][1], b[2][2], b[2][3]), World(b[4][1], b[4][2], b[4][3])
		local o = b[6] or {}
		if from and to and (not b[5] or b[5] == side) and (not o.race or o.race[select(3, UnitRace("player")) or 0]) and (not o.class or o.class == select(2, UnitClass("player"))) then
			local BOAT = o.by == "Flight" and FLY_COST + U.Distance(from.x, from.y, to.x, to.y) / FLY or BOAT
			boats[#boats + 1] = { from = from, to = to, name = b[1], toName = b[3], by = o.by, sec = o.sec or BOAT, stay = o.stay }
			if not o.one then boats[#boats + 1] = { from = to, to = from, name = b[3], toName = b[1], by = o.by, sec = o.sec or BOAT } end
		end
	end
	return boats
end

local masters -- flight masters you know: { c, x, y, name }
local function Masters()
	if masters then return masters end
	masters = {}
	local side = UnitFactionGroup("player")
	for i, m in ipairs(ns.FlightMasters or {}) do
		if (not m[6] or m[6] == side) and ns.Flight.Knows(m[4]) and ns.Party.AllFly(i) then
			local w = World(m[1], m[2], m[3])
			if w then masters[#masters + 1] = { c = w.c, x = w.x, y = w.y, m = w.m, mx = w.mx, my = w.my, name = m[4] } end
		end
	end
	return masters
end

local function NearMaster(w)
	if w.fm == nil then
		local best, bestD
		for _, m in ipairs(Masters()) do
			if m.c == w.c then
				local d = U.Distance(w.x, w.y, m.x, m.y)
				if not bestD or d < bestD then best, bestD = m, d end
			end
		end
		w.fm, w.fd = best or false, bestD
	end
	return w.fm or nil, w.fd
end

local Travel -- (below)
local Breathe -- (below: lets the game draw a frame when a long plan has had its milliseconds)

-- A walk through half a continent: to a town or dock close by, from there to another (each pair is worked out once) and on from there.

local Far
do
	local towns, apart, NONE = {}, {}, 1e9
	local function Close(w, pause) -- the three closest: { town, yards }, ...
		if w.towns then return w.towns end
		local list = towns[w.c]
		if not list then
			list = {}
			local function Add(m)
				local c, x, y = ns.MapToWorld(m[1], m[2], m[3])
				if c == w.c then list[#list + 1] = { c = c, x = x, y = y, m = m[1], mx = m[2], my = m[3], n = #list + 1 } end
			end
			for _, m in ipairs(ns.FlightMasters or {}) do Add(m) end
			for _, s in ipairs(L.BOATS) do Add(s[2]) Add(s[4]) end -- (the docks: most of the long questions start or end at one)
			towns[w.c] = list
		end
		local out = {}
		for i = 1, 3 do
			local best, bestD
			for _, t in ipairs(list) do
				local d = U.Distance(w.x, w.y, t.x, t.y)
				for j = 1, i - 1 do if U.Distance(t.x, t.y, out[j][1].x, out[j][1].y) < 500 then d = nil break end end -- (the city's other door)
				if d and (not bestD or d < bestD) then best, bestD = t, d end
			end
			if best then out[i] = { best, ns.Ways.Cost(w, best, pause) or NONE } Breathe() else break end
		end
		w.towns = out
		return out
	end
	function Far(a, b, pause)
		local best = NONE
		for _, p in ipairs(Close(a, pause)) do
			for _, q in ipairs(Close(b, pause)) do
				local key = a.c * 1e6 + math.min(p[1].n, q[1].n) * 1000 + math.max(p[1].n, q[1].n)
				local on = p[1] == q[1] and 0 or apart[key]
				if not on then
					on = ns.Ways.Cost(p[1], q[1], pause, true) or NONE
					apart[key] = on
					Breathe()
				end
				if p[2] + on + q[2] < best then best = p[2] + on + q[2] end
			end
		end
		return best < NONE and best or nil
	end
end

-- Seconds on foot between two places: from the walking map (Core/Ways.lua) once that's read; without it a straight line plus a bit,
-- because roads bend and a long way has mountains in it.
local function Walk(a, b, d)
	if S.ways or ns.Ways and ns.Ways.Ready(a.c) then
		local known = a.foot
		if not known then known = {} a.foot = known end
		local yards = known[b]
		if yards == nil then
			local pause = coroutine.running() and coroutine.yield or nil
			yards = ns.Ways.Cost(a, b, pause) or d > ns.Ways.FAR and Far(a, b, pause) or false
			known[b] = yards
			Breathe()
		end
		if yards then return yards / S.speed end
	end
	return d * (d > 900 and 1.4 or 1.25) / S.speed
end

-- Seconds from one place to another: on foot, by a flight you know, or by boat. Second value: how, when it isn't
-- on foot: { kind = "fly" | "boat", from, to }.
do
local NOWAY = 7200
-- Land you can't walk to from the rest of its continent.
local function Isle(w)
	if w.isle == nil then
		w.isle = w.c == 1 and w.x > 8400 and w.y > 100 and "Teldrassil" or w.m == 1444 and w.mx < 0.37 and w.my > 0.30 and w.my < 0.60 and "Sardor" or false
	end
	return w.isle
end
local function Land(a, b) -- without a boat
	if a == b then return 0 end
	if a.c == b.c then
		local d = U.Distance(a.x, a.y, b.x, b.y)
		local walk = Isle(a) == Isle(b) and Walk(a, b, d) or NOWAY
		if d > 1100 or walk * S.speed > 2000 then -- (over the mountain from Ironforge, the Wetlands are close by only for a bird)
			local fa, da = NearMaster(a)
			local fb, db = NearMaster(b)
			if fa and fb and fa ~= fb then
				local air = ns.Flight.Seconds(fa.name, fb.name)
				if air ~= false then
					local fly = Walk(a, fa, da) + Walk(fb, b, db) + (air and air + BOARD or U.Distance(fa.x, fa.y, fb.x, fb.y) / FLY + FLY_COST)
					if fly < walk then return fly, { kind = "fly", from = fa.name, to = fb.name } end
				end
			end
		end
		return walk
	end
	return NOWAY
end
-- Every ship with every other: seconds from the dock of one until you're ashore after the other, by as many as it takes.

local function Sea()
	local list = Boats()
	local net, n = list.net, #list
	if net and net.speed == S.speed and net.masters == Masters() then return net end
	net = { speed = S.speed, masters = Masters() }
	for k, one in ipairs(list) do
		local row = {}
		for l, other in ipairs(list) do
			row[l] = k == l and one.sec or one.to.c == other.from.c and one.sec + Land(one.to, other.from) + other.sec or NOWAY
		end
		net[k] = row
	end
	for m = 1, n do
		local on, aboard = net[m], list[m].sec
		for k = 1, n do
			local row = net[k]
			local far = row[m] - aboard
			if far < NOWAY then for l = 1, n do if far + on[l] < row[l] then row[l] = far + on[l] end end end
		end
	end
	list.net = net
	return net
end
local function Sail(a, b)
	local net = Sea()
	local list = Boats()
	local on, dock = b.ashore, a.dock
	if not on or on.net ~= net then -- from each ship to this place
		local off = {}
		for l, boat in ipairs(list) do off[l] = boat.to.c == b.c and Land(boat.to, b) or NOWAY end
		on = { net = net }
		for k = 1, #list do
			local best, row = NOWAY, net[k]
			for l = 1, #list do local t = row[l] + off[l] if t < best then best = t end end
			on[k] = best
		end
		b.ashore = on
	end
	if not dock or dock.net ~= net then -- from here to each ship
		dock = { net = net }
		for k, boat in ipairs(list) do dock[k] = boat.from.c == a.c and Land(a, boat.from) or NOWAY end
		a.dock = dock
	end
	local best, boat = NOWAY, nil
	for k = 1, #list do local t = dock[k] + on[k] if t < best then best, boat = t, list[k] end end
	return best, boat and { kind = "boat", from = boat.name, to = boat.toName, by = boat.by, stay = boat.stay, dock = boat.from } or nil
end
Travel = function(a, b)
	if a == b then return 0 end
	local best, leg = Land(a, b)
	if a.c ~= b.c or Isle(a) ~= Isle(b) or best > 500 then -- (on one piece of land a boat is only worth a thought when it's far)
		local t, ship = Sail(a, b)
		if ship and t < best then best, leg = t, ship end
	end
	return best, leg
end
end
local from -- where the last "how far is it" was asked from: usually you, and you move (so it isn't kept with the places)
L.TravelBetween = function(m1, x1, y1, m2, x2, y2)
	if not (from and from.m == m1 and from.mx == x1 and from.my == y1 and GetTime() - from.at < 60 and GetTime() >= from.at) then
		local c, wx, wy = ns.MapToWorld(m1, x1, y1)
		from = c and { c = c, x = wx, y = wy, m = m1, mx = x1, my = y1, at = GetTime() }
	end
	local b = World(m2, x2, y2)
	if not S or S.loose then S = { speed = L.Speed(), wanted = {}, loose = true } end -- (no plan yet)
	if from and b then return Travel(from, b) end
end
local function NewPaths() if not coroutine.running() then masters, worldOf, from = nil, {}, nil end end
ns:On("TAXIMAP_OPENED", function() ns.After(1, NewPaths) end) -- a flight path you didn't know a minute ago
-- The first flight map on this continent: up to now the loop went by where you've been. wrong = the ones you don't have after all.
ns:On("MarchingOrders_Paths", function(wrong)
	NewPaths()
	if not (L.On() and L.Plan()) then return end
	local t = ns.Waypoint.Target()
	local to = t and t.flight and t.to
	if to and wrong[to:lower()] then
		ns.Flight.Hold()
		L.because = "no flight path"
		ns.Notify("No flight to " .. to .. " yet", "You've been there, but you don't have the flight path. Your loop is planned again without it.", "Interface\\Icons\\Ability_Mount_Gryphon_01", "quests")
		L.Make(nil, "hold")
	else -- (the flight you came for goes first: then it waits until you're down)
		ns.After(6, function() if L.On() then L.Make(nil, "hold") end end)
	end
end)

-- Leaving a stop of the route: the very first one is where you stand, where the hearthstone may be quicker.
local function Leave(stop, b)
	local t, leg = Travel(stop.at, b)
	if stop.home then
		local h = HEARTH + Travel(stop.home, b)
		if h < t - KEEP then return h, { kind = "hearth", to = S.homeName } end
	end
	return t, leg
end

-- Your inn: its place (from the flight master in the same town) and name.
local function Bound()
	local bind = GetBindLocation and U.SafeString(GetBindLocation())
	if not bind then return nil end
	local at = ns.char.bindAt -- where you stood when you set it
	if at and at.name == bind then
		local w = World(at.m, at.x, at.y)
		if w then return w, bind end
	end
	local lower = bind:lower()
	for _, m in ipairs(ns.FlightMasters or {}) do
		local town = m[4]:lower()
		if #town > 4 and (lower:find(town, 1, true) or town:find(lower, 1, true)) then
			local w = World(m[1], m[2], m[3])
			if w then return w, bind end
		end
	end
end
-- The same, when the hearthstone is ready.
local function Home()
	local ok, start, length = pcall(function()
		if C_Container and C_Container.GetItemCooldown then return C_Container.GetItemCooldown(6948) end
		if C_Item and C_Item.GetItemCooldown then return C_Item.GetItemCooldown(6948) end
		return GetItemCooldown(6948)
	end)
	if ok and Num(start) and Num(length) and start > 0 and start + length - GetTime() > 90 then return nil end
	return Bound()
end
function L.Home() -- your inn's name, and whether the hearthstone is ready
	local _, name = Bound()
	return name, name ~= nil and Home() ~= nil
end

------------------------------------------------------------------------
-- Quests as work: the stops each one still needs
------------------------------------------------------------------------
local function Words(s)
	local out = {}
	s = (s or ""):lower():gsub("%d+%s*/%s*%d+", "")
	for w in s:gmatch("%a%a%a+") do out[w:sub(1, 5)] = true end
	for n in s:gmatch("%d+") do out[n] = true end -- ("Page 1", "Page 14": only the number tells them apart)
	return out
end

-- The quest log's own line for a part: { done, left } (matched by name; the two lists aren't in the same order).
local function Progress(q, part, objectives, used)
	local want, best, score = Words(part.name), nil, 0
	for i, o in ipairs(objectives) do
		if not used[i] then
			local text = Words(U.SafeString(o.text) or "")
			local n = 0
			for w in pairs(want) do if text[w] then n = n + 1 end end
			if n > score then best, score = i, n end
		end
	end
	if not best and #objectives == #q.parts then
		for i, p in ipairs(q.parts) do if p == part and not used[i] then best = i end end
	end
	if not best then return nil end
	used[best] = true
	local o = objectives[best]
	local need, have = Num(o.numRequired), Num(o.numFulfilled)
	return { done = o.finished == true, left = need and have and need > 0 and math.max(0, (need - have) / need) or 1, need = need, have = have, text = U.SafeString(o.text) }
end

L.Progress = Progress

-- In a group: a kill
-- counts for everyone and goes faster, while everyone needs their own drops and the things on the ground are
-- shared. Kill XP is split, with the game's bonus for three and up (SHARE). needs = how many of you still want it.
-- Quests above your level: longer fights, more drinking, and now and then a walk back from the graveyard.

local ABOVE = { [0] = 1, 1.1, 1.3, 1.7, 2.3 }
local ESCORT = { Escort = true, Protect = true, Defend = true, Lead = true, Help = true, Rescue = true, Free = true, ["Reginald's"] = true }
-- What isn't fighting.
-- There's one of it: somebody has just killed it, or it's at another of its places. And more of anything than there are places for means
-- waiting until they're back.
local BACK, MAYBE, LOOK, LOOKMOST = 300, 150, 40, 480 -- seconds until they're back; for "not there right now"; for each other place; at most
local function Waiting(part, many, sec)
	local seats = part.seats
	if not seats or seats == 0 or many <= 0 then return 0 end
	if (part.kind == "k" or part.kind == "i") and (part.one or seats <= 2) then
		local at = part.one and 1 or seats
		return MAYBE + (part.one and math.min(LOOKMOST, LOOK * (seats - 1)) or 0) + math.max(0, many - at) * BACK / at
	end
	return math.max(0, (many - seats) * BACK / seats - sec) -- (the first ones are back while you're still at it)
end
L.Waiting = Waiting

local function Dry(part, left, q, needs)
	local work, n = math.max(1, (part.fights or part.work) * left), S.group
	local faster = n ^ 0.85
	needs = needs or n
	if part.kind == "k" or part.kind == "i" then
		local above = math.max(0, (part.lv or q.level) - S.level)
		local kills = part.kind == "i" and work * needs or work
		local hard = (q.elite or part.elite) and math.max(1.3, 2.5 / n ^ 0.6) or 1
		local sec = kills * S.kill * hard * (ABOVE[above] or 3) / faster
		return sec + Waiting(part, part.fights and part.fights > part.work and part.work * left * (part.kind == "i" and needs or 1) or kills, sec), kills
	elseif part.kind == "o" then
		local sec = work * GATHER * (1 + 0.35 * (needs - 1))
		return sec + Waiting(part, work, sec), 0
	elseif part.kind == "v" then return TALK, 0
	elseif part.kind == "x" then return UNKNOWN, 0 end
	if (ns.NoAutoAccept and ns.NoAutoAccept[q.id]) or ESCORT[part.name:match("^%S+") or ""] then return EVENT, 0 end -- (it used to count as a walk: 15 seconds)
	return GO, 0
end

-- Under water: down and up
-- again for each, and what lives around it. More than one breath's worth is left out until you have air of your own (Helpers.Breathes).
local BREATH = 60 -- seconds
local function Wet(q, share)
	local dive = 0
	for i, part in ipairs(q.parts) do if part.deep then dive = dive + part.work * (share and share[i] or 1) * (part.deep * 2 / 4.7 + 8) end end
	if dive <= BREATH then return false end
	if S.air == nil then S.air = ns.Helpers.Breathes() end
	return not S.air
end
--
-- Dangerous
-- . ns.Danger has the real creatures: the level of what you're after and who stands around it (tools/gen_danger.py).
-- RISK: how often a fight ends at the graveyard, by how far they're above you, alone and one at a time; an elite counts three levels
-- more, company makes it worse. A death costs you five minutes, and work that's likely to end with one isn't for today.
local DEATH, TOOMUCH = 300, 0.3
local OUTDOORS = 1.2 -- everything outdoors hits a fifth harder since December 1 (four sources agree)
local RISK = { [-3] = 0.0005, [-2] = 0.001, [-1] = 0.002, [0] = 0.003, [1] = 0.006, [2] = 0.012, [3] = 0.06, [4] = 0.18, [5] = 0.3 }
local function Lost(level, elite, crowd)
	local d = level + (elite and 3 or 0) - S.level
	return OUTDOORS * (RISK[math.max(-3, math.min(5, d))] + math.max(0, d - 5) * 0.1) * (1 + 0.35 * math.max(0, crowd - 1)) / S.group ^ 1.5
end
-- What has to go first at a thing on the ground, a place to reach or a "kill" that's really a tower: fights, and how likely this ends
-- badly. Where you're after creatures, the others around them join in now and then; around a single one they all stand in the way.
--
-- Things on the ground with a camp around most of them (Core/Perils.lua, Camp): the quiet ones are enough, or you fight for the rest.
local function Camped(part, left)
	if part.kind ~= "o" or part.near or not (ns.Peril and ns.Peril.Camp) then return nil end
	local seen = part.camped
	if not seen or seen.level ~= S.level then
		seen = { level = S.level, quiet = 0, all = 0 }
		for _, p in ipairs(ns.Quests.Places(part)) do
			local w = World(p.m, p.x, p.y)
			local camp = w and ns.Peril.Camp(w.c, w.x, w.y, S.level)
			if w then seen.all = seen.all + 1 end
			if camp then seen.camp = camp elseif w then seen.quiet = seen.quiet + 1 end
		end
		if seen.all > 0 then part.camped = seen end -- (else the maps weren't there yet)
	end
	return seen.camp and seen.quiet < 1.5 * part.work * left and seen.camp or nil
end
local function Guards(part, left)
	local camp = Camped(part, left)
	local near, nearLv = part.near or camp and 2, part.nearLv or camp and camp.lv
	local n = near and part.kind ~= "v" and nearLv > S.level - 7 and math.min(3, near) or 0
	if n == 0 then return 0, 0, 0 end
	local each = math.max(1, part.work * left)
	local kills = (part.fights or part.work) * left
	if part.lv then return 0, (kills <= 3 and n or kills * n / 6) * Lost(nearLv, false, near), nearLv end
	local fights = math.min(each, 3) * n + math.max(0, each - 3) * n * 0.5 -- (a camp once cleared stays empty for a while)
	return fights, fights * Lost(nearLv, false, near), nearLv
end
local function PartRisk(part, left, q)
	local _, risk = Guards(part, left)
	if (part.kind == "k" or part.kind == "i") and part.lv then
		risk = risk + math.max(1, (part.fights or part.work) * left) * Lost(part.lv, part.elite or q.elite, 1)
	end
	return risk
end

local function Seconds(part, left, q, needs)
	local sec, kills = Dry(part, left, q, needs)
	local fights, _, nearLv = Guards(part, left)
	if fights > 0 then
		sec, kills = sec + fights * S.kill * (ABOVE[math.max(0, nearLv - S.level)] or 3) / S.group ^ 0.85, kills + fights
	end
	sec = sec + PartRisk(part, left, q) * DEATH
	if part.deep then
		local each = kills > 0 and kills or math.max(1, part.work * left)
		if S.air == nil then S.air = ns.Helpers.Breathes() end
		sec = S.air and sec * 1.2 + each * 5 or (sec + each * (part.deep * 2 / 4.7 + 15)) * 1.5
	end
	return sec, kills
end

-- Where the auction house is, for your side. (The goblins' ones in Booty Bay, Gadgetzan and Everlook sell other people's things
-- at other prices: Auctionator's scan says nothing about them.)
local AUCTION, EACH = 60, 5 -- seconds there and at the mailbox next to it, and for each thing on the list
local function AuctionHouses()
	local out, side = {}, (UnitFactionGroup("player") or ""):sub(1, 1)
	for _, a in ipairs(ns.Auctions or {}) do
		local w = a[5] == side and World(a[1], a[2], a[3])
		if w then w.who, out[#out + 1] = a[4], w end
	end
	return out
end

-- What a quest still needs that's quicker bought than gathered
-- : { [part] = { id, count, each } }, what it all costs, and whether that's everything it needs. A price counts
-- as the time it takes to earn it. left, share = how many of each part are missing, and how much of the work that is.
local function Buyable(q, left, share)
	if S.ahead or ns.db.options.shopping == false or not (ns.QuestGoods and ns.QuestGoods[q.id]) then return nil end
	local goods = ns.Shop.Goods(q.id, left)
	if not goods then return nil end
	local out, cost, all = nil, 0, true
	local income = ns.Shop.Income(S.level)
	for i, part in ipairs(q.parts) do
		local g = goods[i]
		local price = g and g.count * g.each
		-- by hand: the kills it takes, or never when nobody knows where
		if g and part.kind ~= "v" and price / income + EACH < 0.6 * (#part.spots > 0 and Seconds(part, share and share[i] or 1, q) or 1e6) then
			out = out or {}
			g.quest = q.id
			out[i], cost = g, cost + price
		elseif not (left and left[i] == 0) then all = false end
	end
	if not out or cost > (S.purse or 0) then return nil end
	return out, cost, all
end
-- Coin you spend is time you spent earning it: what that time would have brought in XP.
local function CoinXP(copper) return copper / ns.Shop.Income(S.level) * KillPay() end

-- Quests nobody should start alone. With company they're on the list, and so are the ones a goal of yours needs. What counts alone is the
-- creature, not the quest: a pet holds an elite two levels below you, everybody else wants four.

local PETS = { HUNTER = true, WARLOCK = true }
-- Data/QuestNotes.lua has what people who did it say: alone from this level, or this many of you. Without them it takes three levels more than
-- the quest for two, five for a group, eight for a full one; a pet is worth one of those.
L.MORE = { 0, 3, 5, 5, 8 }
function L.Said(q)
	local how = ns.QuestPlan and ns.QuestPlan[q.id]
	if not how or not (how.solo or how.group) then return nil end
	if how.solo and S.level >= how.solo then return false end
	if S.group >= (how.group or 2) then return q.level > S.level + S.group - 1 end
	if S.group > 1 then return S.level < q.level + 2 end
	if how.solo then return true end
	return S.level < q.level + (L.MORE[how.group] or 5) - (PETS[select(2, UnitClass("player")) or ""] and 1 or 0)
end
local function TooHard(q)
	if q.dungeon then return true end
	if S.wanted[q.id] and q.level <= S.level + 3 then return false end
	local said = L.Said(q)
	if said ~= nil then return said end
	if not q.elite then return false end
	if S.group >= 2 then return q.level > S.level + S.group - 2 end
	local worst
	for _, part in ipairs(q.parts or {}) do if part.lv and (not worst or part.lv > worst) then worst = part.lv end end
	return not worst or q.level > S.level + 2 or worst > S.level - (PETS[select(2, UnitClass("player")) or ""] and 2 or 4)
end

-- Not worth picking up, say those who did (all the same when you want to see it all, or a goal of yours needs it).
function L.Unwanted(id)
	local how = ns.QuestPlan and ns.QuestPlan[id]
	return how and how.skip and S.style.key ~= "all" and not S.wanted[id] or false
end

-- What a quest leads to: the XP of the
-- quests it opens that suit your level, and of those they open, so the first step of a good line isn't passed over
-- for a slightly better single quest.
local function Chain(id, depth)
	local sum, n = 0, 0
	for _, nextID in ipairs(ns.Quests.Follows(id)) do
		local q = ns.Quests.Get(nextID)
		if q and q.level <= S.level + 4 and q.level >= S.level - 5 and not TooHard(q) and not S.done[nextID] and not ns.QuestDone(nextID) and ns.Quests.Fits(q) then
			local more, m = 0, 0
			if depth < 5 then more, m = Chain(nextID, depth + 1) end
			sum, n = sum + ns.Quests.XP(nextID, S.level) + more, n + 1 + m
		end
	end
	return sum, n
end

-- Where a part can be done: the four spots closest to the quest's own people.
local function Places(spots, near)
	local out = {}
	for _, s in ipairs(spots or {}) do
		local w = World(s.m, s.x, s.y)
		if w then out[#out + 1] = w end
	end
	if #out > 4 and near then
		table.sort(out, function(a, b)
			local da = a.c == near.c and U.Distance(a.x, a.y, near.x, near.y) or 1e6
			local db = b.c == near.c and U.Distance(b.x, b.y, near.x, near.y) or 1e6
			if da ~= db then return da < db end
			return a.x < b.x
		end)
		for i = #out, 5, -1 do out[i] = nil end
	end
	return out
end

-- Somebody too much for you around a place (Core/Perils.lua): a quieter one, when there is one; else who it is. What you're after doesn't count.
function L.Quiet(places, part)
	if not ns.Peril or S.group >= 3 then return places end
	local mine = {}
	for _, m in ipairs(part.mobs or {}) do mine[m[1]] = true if m[2] then mine[m[2]] = true end end
	mine[part.name] = true
	local out, who, how = {}, nil, nil
	for _, p in ipairs(places) do
		local e, t = ns.Peril.At(p.c, p.x, p.y, S.level, mine)
		if not e then out[#out + 1] = p elseif not who or t < how then who, how = e, t end
	end
	if #out > 0 then return out end
	return places, who
end
-- How likely it finds you: guards see everybody, what walks a round passes by now and then (that costs, and you're warned on the way, but it
-- alone never keeps a quest from you).
function L.Met(e)
	if not e then return 0 end
	local risk = Lost(e.lv + (e.rank == 3 and 5 or 0), e.rank > 0, 1)
	return e.town and risk or math.min(TOOMUCH - 0.05, risk * 0.4)
end

-- The game's own marker for a quest in your log, as a place (when the data has none).
local function Marker(id)
	if S.ahead then return nil end
	local pin = ns.Waypoint.QuestPin(id)
	return pin and World(pin.mapID, pin.x, pin.y) or nil
end

-- Which parts of a quest are still open: { [part] = the log's line or false }, how many are missing, and which share that is.
local function Missing(q, objectives, used, inLog)
	local how, left, share = {}, inLog and {} or nil, inLog and {} or nil
	for i, part in ipairs(q.parts) do
		local p = inLog and Progress(q, part, objectives, used) or nil
		how[i] = p or false
		if left and p then left[i], share[i] = p.done and 0 or p.need and p.need - p.have or nil, p.done and 0 or p.left end
	end
	return how, left, share
end

local function ShopStop(buy, cost)
	local stop = { kind = "buy", places = AuctionHouses(), sec = AUCTION, goods = {}, cost = cost }
	for _, g in pairs(buy) do stop.goods[#stop.goods + 1] = g end
	table.sort(stop.goods, function(a, b) return a.id < b.id end)
	stop.sec = stop.sec + EACH * #stop.goods
	return #stop.goods > 0 and #stop.places > 0 and stop or nil
end

local function Objectives(id)
	local ok, list = pcall(C_QuestLog.GetQuestObjectives or error, id)
	return ok and type(list) == "table" and list or {}
end

-- One quest of yours, for the others in the party: { ready, push = can be shared, parts = { { needed, had } } }.
function L.State(id)
	local q = ns.Quests.Get(id)
	local e = { ready = ns.QuestReady(id), push = ns.Party.Pushable(id), parts = {} }
	if q then
		local how = Missing(q, Objectives(id), {}, true)
		for i in ipairs(q.parts) do
			local p = how[i]
			local need = p and p.need and p.need > 0 and p.need or 1
			e.parts[i] = { need, (e.ready or p and p.done) and need or p and p.need and p.have or 0 }
		end
	end
	return e
end

-- A plan for several of you (S.team = the others, from Core/Party.lua; S.mine = what you hold yourself, S.own = your level).
-- Where someone stands with a quest: "ready", "has", "can" (pick it up), or nil: it's not for them.
local function Stand(id, m, assume)
	if not m then
		if S.mine[id] then
			if ns.Quests.Lacks(ns.Quests.Get(id)) then return nil end -- (it wants a profession you've dropped: nothing in it for you)
			return ns.QuestReady(id) and "ready" or "has"
		end
		return ns.Quests.Can(id, assume or S.done, S.own) and "can" or nil
	end
	local e = m.log[id]
	if e then return e.ready and "ready" or "has" end
	return ns.Quests.Can(id, assume or S.done, m.level, m) and "can" or nil
end
-- Could any of you pick it up?
local function Open(id, assume)
	if ns.Quests.Can(id, assume or S.done, S.own or S.level) then return true end
	for _, m in ipairs(S.team or {}) do if not m.log[id] and ns.Quests.Can(id, assume or S.done, m.level, m) then return true end end
	-- The main road is worked out with the level you'll have by then (tools/roadgen.lua sets S.reach; in the game it's nil and nothing changes):
	-- a quest that opens a level or two up may be on the list, after the stop that brings that level (L.Reached).
	local q = S.reach and not S.team and ns.Quests.Get(id) -- (where you are: nobody crosses the sea for a quest that isn't open yet)
	return q and q.giver and (q.giver.m == S.here.m or S.style.hubs) and ns.Quests.Can(id, assume or S.done, S.level + S.reach) or false
end
-- Is it done for everyone who holds it?
local function Ready(id)
	if not S.team then return ns.QuestReady(id) end
	if S.mine[id] and not ns.QuestReady(id) then return false end
	for _, m in ipairs(S.team) do
		local e = m.log[id]
		if e and not e.ready then return false end
	end
	return S.held[id] or false
end

-- Handed in inside a dungeon: there's somebody who gives it, nobody out here takes it, and the data knows which dungeon.
local function Within(q) return q and q.door and not q.taker and true or false end

-- A quest as work for all of you. What one holds and can share the others don't have to pick up. The one who needs the most
-- kills sets the pace; drops are needed by each. Its XP is what it brings each of you on average, so quests that help more
-- of you come first. who = { [key] = true }: the ones a stop is for.
local function TeamWork(q, assume)
	local id, me = q.id, ns.Party.Me()
	local lacks = S.mine[id] and ns.Quests.Lacks(q) or nil
	local get, hand, need, holder, inLog, xp = {}, {}, {}, false, false, 0
	for i = 0, #S.team do
		local m = S.team[i] -- (nothing at 0: that's you)
		local key, state = m and m.key or me, Stand(id, m, assume)
		if state then
			hand[key] = true
			xp = xp + ns.Quests.XP(id, m and m.level or not S.mine[id] and S.own or nil)
			if state == "can" then get[key] = true
			else
				inLog = true
				if m and m.log[id].push or not m and ns.Party.Pushable(id) then holder = true end
			end
			if state ~= "ready" then need[#need + 1] = { key = key, m = m, has = state == "has" } end
		end
	end
	if not next(hand) then return nil, lacks and "skill" or "none" end
	local giver = q.giver and World(q.giver.m, q.giver.x, q.giver.y)
	local taker = q.taker and World(q.taker.m, q.taker.x, q.taker.y)
	local work = { q = q, xp = math.floor(xp / (#S.team + 1)), kills = 0, stops = {}, inLog = inLog, who = hand }
	local function Stop(kind, places, sec, who, part, text, left) work.stops[#work.stops + 1] = { kind = kind, places = places, sec = sec, part = part, text = text, left = left, who = who } end
	if next(get) then
		if holder then work.share = get
		else
			if not giver then return nil, "nowhere" end
			Stop("get", { giver }, TALK, get)
		end
	end
	if #need > 0 then
		if q.dungeon then return nil, "dungeon" end
		local mine, how, share = S.mine[id] and Objectives(id) or {}, nil, nil
		if S.mine[id] then how, _, share = Missing(q, mine, {}, true) end
		if Wet(q, share) then return nil, "water" end
		for i, part in ipairs(q.parts) do
			local most, sum, who, text, left = 0, 0, {}, nil, nil
			for _, e in ipairs(need) do
				local part_ = 1
				if e.has and e.m then
					local c = e.m.log[id].parts[i]
					part_ = c and c[1] > 0 and math.max(0, (c[1] - c[2]) / c[1]) or 1
				elseif e.has then
					part_ = share[i] or 1
					local p = how[i]
					if p and part_ > 0 then text, left = p.text, p.need and (p.need - p.have) or nil end
				end
				if part_ > 0 then who[e.key], most, sum = true, math.max(most, part_), sum + part_ end
			end
			if sum > 0 then
				if part.kind == "q" then -- what another quest pays: that one first
					for _, e in ipairs(need) do
						local by = S.done[part.work]
						if who[e.key] and not by and not (e.m and e.m.done[part.work] or not e.m and ns.QuestDone(part.work)) then return nil, "after" end
					end
				else
					local places = Places(part.spots, taker or giver)
					if #places == 0 and S.mine[id] then places = { Marker(id) } end
					if #places == 0 then return nil, "nowhere" end
					local sec, kills = Seconds(part, most, q, sum / most + S.group - #S.team - 1)
					work.kills = work.kills + kills
					Stop("do", places, sec, who, part, text, left)
				end
			end
		end
		if S.mine[id] and not lacks and #q.parts == 0 and #mine > 0 and not ns.QuestReady(id) then
			local at = Marker(id)
			if at then Stop("do", { at }, GO, { [me] = true }, nil, U.SafeString(mine[1].text)) end
		end
	end
	if Within(q) then return nil, "dungeon" end
	local at = taker or (S.mine[id] and Marker(id)) -- (never the giver)
	if not at then return nil, "nowhere" end
	Stop("hand", { at }, TALK, hand)
	return work
end

local function MakeWork(id, assume)
	local q = ns.Quests.Get(id)
	if S.team and q then return TeamWork(q, assume) end
	local inLog = (S.mine or S.held)[id] or false
	-- It wants a profession you don't have any more: nobody takes it from you like that, whatever the log says about its parts.
	if inLog and q and ns.Quests.Lacks(q) then return nil, "skill" end
	local ready = inLog and ns.QuestReady(id)
	if not q then
		-- Not in the data (a brand-new quest): the game's marker is still good for handing it in.
		if not inLog then return nil, "unknown" end
		local at = Marker(id)
		if not at then return nil, "nowhere" end
		q = { id = id, name = ns.QuestTitle(id), level = S.level, parts = {}, xp = 0 }
		return { q = q, xp = ns.Quests.XP(id), kills = 0, inLog = true, stops = { { kind = ready and "hand" or "do", places = { at }, sec = 60 } } }
	end
	local work = { q = q, xp = ns.Quests.XP(id, not inLog and S.level or nil), kills = 0, stops = {}, inLog = inLog }
	local function Stop(kind, places, sec, part, text, left) work.stops[#work.stops + 1] = { kind = kind, places = places, sec = sec, part = part, text = text, left = left } end
	local giver = q.giver and World(q.giver.m, q.giver.x, q.giver.y)
	local taker = q.taker and World(q.taker.m, q.taker.x, q.taker.y)
	if not inLog then
		if not giver then return nil, "nowhere" end
		Stop("get", { giver }, TALK)
	end
	if not ready then
		if q.dungeon then return nil, "dungeon" end
		local objectives = inLog and Objectives(id) or {}
		local how, left, share = Missing(q, objectives, {}, inLog)
		if Wet(q, share) then return nil, "water" end
		local buy, cost = Buyable(q, left, share)
		if buy and CoinXP(cost) <= 0.8 * work.xp then
			local shop = ShopStop(buy, cost)
			if shop and not (S.room and S.room < #shop.goods + 2) then
				work.stops[#work.stops + 1] = shop
				work.buys, work.cost = true, cost
			else buy = nil end
		else buy = nil end
		for i, part in ipairs(q.parts) do
			local p = how[i] or nil
			if p and p.done or buy and buy[i] then -- in your bags, or on the shopping list
			elseif part.kind == "q" then -- what another quest pays: that one first
				if not (S.done[part.work] or ns.QuestDone(part.work) or assume and assume[part.work]) then return nil, "after" end
			else
				local places = Places(part.spots, taker or giver)
				if #places == 0 and inLog then places = { Marker(id) } end
				if #places == 0 then return nil, "nowhere" end
				local sec, kills = Seconds(part, p and p.left or 1, q)
				local who
				places, who = L.Quiet(places, part)
				work.kills = work.kills + kills
				work.risk = (work.risk or 0) + L.Met(who)
				Stop("do", places, sec + L.Met(who) * DEATH, part, p and p.text, p and p.need and (p.need - p.have) or nil)
				work.stops[#work.stops].share = p and p.left or nil -- (how much of it is still open: its danger is that much, like its time)
			end
		end
		if inLog and #q.parts == 0 and #objectives > 0 then
			local at = Marker(id)
			if at then Stop("do", { at }, GO, nil, U.SafeString(objectives[1].text)) end
		end
		-- as long as people say it takes (few flowers, waits for others), when the sums say less
		local said = ns.QuestPlan and ns.QuestPlan[id] and ns.QuestPlan[id].minutes
		if said then
			local sum, dos = 0, 0
			for _, s in ipairs(work.stops) do if s.kind == "do" then sum, dos = sum + s.sec, dos + 1 end end
			local short = dos > 0 and said * 60 / L.Slack() - sum or 0
			if short > 0 then for _, s in ipairs(work.stops) do if s.kind == "do" then s.sec = s.sec + short / dos end end end
		end
	end
	-- Nobody out here takes it: never hand it in to whoever gave it.
-- The game's own marker only leads to that dungeon's door.
	if Within(q) then return nil, "dungeon" end
	local at = taker or (ready and Marker(id))
	if not at then return nil, "nowhere" end
	Stop("hand", { at }, TALK)
	return work
end

-- You died there twice at this level, not long ago: it's back when you're a level up. (Whatever the numbers say.)
local AGO, CLOSE = 4 * 3600, 120 -- seconds, yards
local function Buried(w)
	if not S.graves then
		S.graves = {}
		for _, d in ipairs(ns.char.deaths or {}) do
			local at = d.l == S.level and d.t and time() - d.t < AGO and d.m and World(d.m, d.x, d.y)
			if at then S.graves[#S.graves + 1] = at end
		end
	end
	if #S.graves < 2 then return false end
	for _, s in ipairs(w.stops) do
		if s.kind == "do" then
			local quiet = false
			for _, p in ipairs(s.places) do
				local n = 0
				for _, g in ipairs(S.graves) do if g.c == p.c and U.Distance(g.x, g.y, p.x, p.y) <= CLOSE then n = n + 1 end end
				if n < 2 then quiet = true break end
			end
			if not quiet then return true end
		end
	end
	return false
end

-- In company.



-- The guards around a thing are no fights of their own when another quest on the list has you kill them anyway. What that quest counts
-- already comes off: the time, and the danger as far as it's the same fight. What's left has to stay under the limit like anything
-- else, so nothing gets on a list this way that is too much by itself: no elites, nobody more than two levels above you.
-- Such a quest rides (w.rides = the other quest): it's only on a list that has that one too (Settle), and goes when that one goes
-- (L.Unride). ns.db.options.company = false turns it off (tools: the same list without it, to compare).
do
local C = { CAMP = 110, PILE = 45, STAY = 400, ABOVE = 2, HOLD = 1.6 } -- yards: one camp, one pile of guards, still there; levels its guards may be above you; the limit while you're at it
local function Gap(places, spots) -- yards between the nearest two
	local best
	for _, a in ipairs(places) do
		for _, b in ipairs(spots) do
			if a.c == b.c then
				local d = U.Distance(a.x, a.y, b.x, b.y)
				if not best or d < best then best = d end
			end
		end
	end
	return best
end
local function Is(who, part) -- is that one what this part is after?
	if not who then return false end
	if who.name and who.name == part.name then return true end
	for _, m in ipairs(part.mobs or {}) do if who.name and who.name == m[1] or who.id and who.id == m[2] then return true end end
	return false
end
-- The danger of w that's left when the quest `a` is on the list with it, and what comes off each of its stops: nil when a is no help.
local function With(w, mine, a, assume)
	local id = a.id
	local held = (S.mine or S.held)[id]
	if a.elite or a.dungeon or a.door or #a.parts == 0 then return nil end
	if held then if Ready(id) then return nil end
	elseif a.level > S.level + 3 or a.level < S.level - S.style.low then return nil end
	-- (the places first: of all the quests at your level one or two are in this camp)
	local close = false
	for _, pa in ipairs(a.parts) do
		if not close and pa.spots[1] and (pa.lv or pa.near) then
			for _, b in ipairs(mine) do if pa.spots[1].m == b.s.places[1].m then close = true end end
		end
	end
	if not close then return nil end
	if L.IsSkipped(id) or not held and (TooHard(a) or L.Unwanted(id) or not Open(id, assume)) then return nil end
	local _, _, share = Missing(a, held and Objectives(id) or {}, {}, held)
	local own, kills, piles = 0, {}, {}
	for i, pa in ipairs(a.parts) do
		local left = held and share and share[i] or 1
		if pa.kind ~= "q" and left > 0 then
			own = own + PartRisk(pa, left, a)
			local spots = Places(pa.spots)
			if (pa.kind == "k" or pa.kind == "i") and pa.lv and not pa.elite then kills[#kills + 1] = { part = pa, spots = spots, n = (pa.fights or pa.work) * left, each = Lost(pa.lv, false, 1) }
			elseif pa.near and pa.kind ~= "v" then piles[#piles + 1] = { part = pa, spots = spots, n = (Guards(pa, left)) } end
		end
	end
	if own >= TOOMUCH then return nil end -- (it wouldn't be on a list itself)
	local risk, cut, any = 0, {}, false
	for n, b in ipairs(mine) do
		local fights, off = b.fights, 0
		local each = fights > 0 and b.guard / fights or 0
		local shared = 0
		for _, o in ipairs(piles) do -- the same guards: counted once
			local d = fights > shared and o.n > 0 and Gap(b.s.places, o.spots)
			if d and d <= C.PILE then
				local n_ = math.min(fights - shared, o.n)
				o.n, shared, off = o.n - n_, shared + n_, off + n_ * each
			end
		end
		for _, k in ipairs(kills) do -- kills you need anyway: what each of those counts for itself comes off
			local d = fights > shared and k.n > 0 and math.abs(k.part.lv - b.lv) <= 1 and Gap(b.s.places, k.spots)
			if d and d <= C.CAMP then
				local n_ = math.min(fights - shared, k.n)
				k.n, shared, off = k.n - n_, shared + n_, off + n_ * math.min(each, k.each)
			end
		end
		local met = b.met
		for _, k in ipairs(kills) do if met > 0 and Is(b.who, k.part) then off, met = off + met, 0 end end -- (the one who stands in the way is the one you came for)
		if off > 0 then any = true end
		risk = risk + b.all + b.met - off
		cut[n] = { sec = shared * b.sec + off * DEATH, kills = shared }
	end
	if not any then return nil end
	return risk, cut
end
-- May this quest, too dangerous by itself (`risk`), be on a list in company? Then it's marked and its stops cost what's left.
function L.Rides(w, risk, assume)
	if S.team or S.reach or S.ahead or S.careful or S.only or not S.style.hubs or w.runs or w.q.elite or not w.stops[1] then return false end
	if ns.db and ns.db.options and ns.db.options.company == false then return false end
	local q, mine = w.q, {}
	for _, s in ipairs(w.stops) do
		local part = s.kind == "do" and s.part
		if part then
			local left = s.share or 1
			local fights, guard, lv = Guards(part, left)
			if part.elite or (part.lv or 0) > S.level + C.ABOVE or guard > 0 and (lv or 0) > S.level + C.ABOVE then return false end
			local _, who = L.Quiet(s.places, part)
			mine[#mine + 1] = { s = s, all = PartRisk(part, left, q), guard = guard, fights = part.lv and 0 or fights, lv = lv or 0, who = who, met = L.Met(who),
				sec = S.kill * (ABOVE[math.max(0, (lv or 0) - S.level)] or 3) / S.group ^ 0.85 }
		end
	end
	if #mine == 0 then return false end
	-- You took it in company at this level and you're still out there: you finish it, whatever has become of the other one.
	if w.inLog and ns.char and ns.char.rode and ns.char.rode[q.id] == S.level and risk < C.HOLD * TOOMUCH then
		for _, b in ipairs(mine) do
			for _, at in ipairs(b.s.places) do if at.c == S.here.c and U.Distance(at.x, at.y, S.here.x, S.here.y) <= C.STAY then w.stays = true return true end end
		end
	end
	local best, least, cuts
	local seen = { [q.id] = true }
	local function Try(id)
		if seen[id] then return end
		seen[id] = true
		local a = ns.Quests.Get(id)
		local left, cut = nil, nil
		if a then left, cut = With(w, mine, a, assume) end
		if left and L.Say then L.Say(string.format("   in company? [%d] %s alone %.2f, with %s %.2f", q.level, q.name, risk, a.name, left)) end
		if left and left < TOOMUCH and (not least or left < least) then best, least, cuts = id, left, cut end
	end
	for _, id in ipairs(S.log) do Try(id) end
	for level = S.level - S.style.low, S.level + 3 do -- (what could be on a list at all: Candidates)
		for _, id in ipairs(ns.Quests.AtLevel(level)) do Try(id) end
		Breathe()
	end
	if not best then return false end
	w.rides, w.alone, w.company = best, risk, least
	for n, b in ipairs(mine) do
		b.s.sec = math.max(b.s.sec * 0.15, b.s.sec - cuts[n].sec)
		w.kills = math.max(0, w.kills - cuts[n].kills)
	end
	return true
end
-- Whatever rides on a quest that isn't on the list any more goes too, with what it opens. (After Trips: a whole trip can be dropped.)
function L.Unride(route, works, total)
	for _ = 1, 4 do
		local on, out, list = {}, {}, {}
		for _, w in ipairs(works) do on[w.q.id] = true end
		for _, w in ipairs(works) do if w.rides and not on[w.rides] then out[w] = true list[#list + 1] = w end end
		if #list == 0 then break end
		local n = 0
		while n < #list do
			n = n + 1
			for _, id in ipairs(ns.Quests.Follows(list[n].q.id)) do
				for _, o in ipairs(works) do if o.q.id == id and not out[o] then out[o] = true list[#list + 1] = o end end
			end
		end
		local left, rest = {}, {}
		for _, w in ipairs(works) do if not out[w] then left[#left + 1] = w end end
		for _, st in ipairs(route) do if not (st.work and out[st.work]) then rest[#rest + 1] = st end end
		route, works = rest, left
		total = L.Inner.Retime(route)
	end
	return route, works, total
end
end

-- A quest as work: { q, xp, kills, value, inner, first, zone, stops = { { kind = "get"|"do"|"hand", places, sec, part, text } }, inLog }
-- or nil and why not.
local function Work(id, assume)
	local w = S.works[id]
	if w == nil or assume and w.why == "after" then
		local why
		w, why = MakeWork(id, assume)
		if w and not (S.only and S.wanted[id]) then
			local risk = w.risk or 0
			for _, s in ipairs(w.stops) do
				if s.kind == "do" and s.part then risk = risk + PartRisk(s.part, s.share or (s.full and s.left and s.full > 0 and s.left / s.full) or 1, w.q) end
			end
			if risk >= (S.careful or TOOMUCH) then -- (S.careful: the main road's own limit, tools/roadgen.lua)
				-- The main road is worked out with the level you'll have by then (S.reach): too dangerous now and fine a level or two on, and it's
				-- on the list after the stop that brings that level (w.gate), the way a guide puts a zone's harder quests last.
				local level, later = S.level, nil
				for up = 1, S.reach or 0 do
					S.level = level + up
					local then_ = 0
					for _, s in ipairs(w.stops) do if s.kind == "do" and s.part then then_ = then_ + PartRisk(s.part, 1, w.q) end end
					if then_ < S.careful * 0.8 then later = S.level break end
				end
				S.level = level
				if later then w.gate = later
				elseif not L.Rides(w, risk, assume) then w, why = nil, "danger"
				elseif Buried(w) then w, why = nil, "died" end
			elseif Buried(w) then w, why = nil, "died" end
		end
		if w then
			w.fight = w.kills * MobXP(w.q.level) * (w.q.elite and 2 or 1) * SHARE[S.group]
			w.line, w.opens = Chain(id, 1)
			w.value = w.xp + w.fight * (S.rested > 2000 and 1.7 or 1) + 0.25 * w.line - (w.cost and CoinXP(w.cost) or 0)
			w.goal = S.wanted[id]
			if not w.inLog and not w.goal and ns.QuestPlan and ns.QuestPlan[id] and ns.QuestPlan[id].less then w.value = w.value * 0.4 end -- (only when you pass by)
			if w.goal then w.value = w.value + Needs(S.level) * (S.only and 0.5 or 0.05) end -- a goal is worth a detour of ten minutes or so
			if ns.Gear and ns.Gear.Quest(id, true) then w.value = w.value + Needs(S.level) * 0.03 end -- and so is better gear, asked for before you take the quest too
			if w.q.classes and not w.goal then w.value = w.value + Needs(S.level) * 0.04 end -- your class's own quests, when the way passes by
			w.first = w.stops[1].places[1]
			w.zone = w.first.m
			local sec, prev = 0, w.first
			for _, s in ipairs(w.stops) do
				local near, best = s.places[1], nil
				for _, p in ipairs(s.places) do
					local t = Travel(prev, p)
					if not best or t < best then near, best = p, t end
				end
				sec, prev = sec + (best or 0) + s.sec, near
			end
			w.inner = sec
			w.solo = w.value / (sec + 60)
		else
			w = { why = why }
		end
		S.works[id] = w
	end
	if w.why then return nil, w.why end
	return w
end

------------------------------------------------------------------------
-- The loop: cheapest place in the route for each quest's stops, best payer first
------------------------------------------------------------------------
local clock, SLICE = nil, 5 -- milliseconds a frame, so a long plan is spread out instead of one hitch
function Breathe()
	if not (clock and debugprofilestop and coroutine.running()) then return end
	if debugprofilestop() - clock > SLICE then
		coroutine.yield()
		clock = debugprofilestop()
	end
end

-- Where a quest's stops go in the route for the least extra time: seconds, { { index, place } } or nil.
-- from = first index allowed for its first stop (a quest that opens after another is handed in).
local function Insertion(route, work, from)
	local n = #route
	local extra, slots = 0, {}
	local at = from or 1
	local prevI, prevP, spent -- where its stop before this one went, and whether the hearthstone took you there
	for _, stop in ipairs(work.stops) do
		local best, bestI, bestP, bestSpent
		for _, p in ipairs(stop.places) do
			local before = Travel(prevI == at and prevP or route[at].at, p)
			for i = at, n do
				local b, home, inside = route[i + 1], route[i].home, prevI == i
				local after = b and b.at ~= p and Travel(p, b.at) or 0
				local direct = b and (inside and Travel(prevP, b.at) or b.travel) or 0
				local cost, used = before + after - direct, false
				if home and not (inside and spent) then
					-- the hearthstone is for this leg: go on foot first and hearth from there, or hearth here
					local stone = b and HEARTH + Travel(home, b.at) or 1e9
					if inside and stone < direct - KEEP then direct = stone end
					cost = before + (stone < after - KEEP and stone or after) - direct
					local here = not inside and HEARTH + Travel(home, p) + after - direct
					if here and here < cost - KEEP then cost, used = here, true end
				end
				if not best or cost < best - 0.5 then best, bestI, bestP, bestSpent = cost, i, p, used or inside and spent end
				before = after
			end
		end
		if not best then return nil end
		extra = extra + best + stop.sec
		slots[#slots + 1] = { bestI, bestP }
		at, prevI, prevP, spent = bestI, bestI, bestP, bestSpent
	end
	return extra, slots
end

-- The hearthstone goes where it saves the most time, which isn't always the first leg.
local function Hearthstone(route)
	local home
	for _, s in ipairs(route) do home = home or s.home s.home = nil end
	if not home then return end
	local best, most = 1, 0
	for i = 1, #route - 1 do
		local save = Travel(route[i].at, route[i + 1].at) - HEARTH - Travel(home, route[i + 1].at)
		if save > KEEP and save > most + (i > 1 and 20 or 0) then best, most = i, save end
	end
	route[best].home = home
end

local function Retime(route)
	Hearthstone(route)
	local total = 0
	for i = 2, #route do
		local s, leg = Leave(route[i - 1], route[i].at)
		route[i].travel, route[i].leg = s, leg
		total = total + s + route[i].sec
	end
	return total
end

local function Place(route, work, slots)
	for i = #work.stops, 1, -1 do
		local s = work.stops[i]
		table.insert(route, slots[i][1] + 1, { at = slots[i][2], kind = s.kind, sec = s.sec, part = s.part, text = s.text, left = s.left, q = s.q or work.q, work = work, goods = s.goods, who = s.who })
	end
	return Retime(route)
end

local function IndexOf(route, id, kind)
	for i, s in ipairs(route) do if s.q and s.q.id == id and s.kind == kind then return i end end
end

-- Take a quest out and put it back where it costs least; keep the change only if the loop gets shorter.
local function Improve(route, works, total, tied)
	for _ = 1, 2 do
		local better = false
		for _, w in ipairs(works) do
			if not tied[w] then
				local rest = {}
				for _, s in ipairs(route) do
					if s.work ~= w then rest[#rest + 1] = { at = s.at, home = s.home, kind = s.kind, sec = s.sec, part = s.part, text = s.text, left = s.left, q = s.q, work = s.work, goods = s.goods, who = s.who }
					elseif s.home then rest[#rest].home = s.home end
				end
				Retime(rest)
				local extra, slots = Insertion(rest, w)
				if extra then
					local t = Place(rest, w, slots)
					if t < total - 2 then route, total, better = rest, t, true end
				end
				Breathe()
			end
		end
		if not better then break end
	end
	return route, total
end

-- Somebody waiting a few steps away gets it now, not at the end when the loop happens to come by again: the XP counts sooner, what it
-- opens is there sooner, and the loop may never get that far.
-- spare: seconds it may cost.
local SOON = 40
local function Early(route, total)
	for j = 5, #route do
		local s = route[j]
		if s.kind == "hand" and not (s.who and next(s.who, next(s.who))) then
			local after = 1
			for i = 2, j - 1 do -- not before its own stops, or before what it has to wait for
				local o = route[i]
				if o.q and o.q.id == s.q.id or (o.kind == "buy" or o.kind == "run") and o.work == s.work then after = i end
				for _, part in ipairs(o.kind == "hand" and s.q.parts or {}) do if part.kind == "q" and o.q.id == part.work then after = i end end
			end
			if j - after > 3 then
				local nextOne = route[j + 1]
				local saved = s.travel + (nextOne and nextOne.travel or 0) - (nextOne and Travel(route[j - 1].at, nextOne.at) or 0)
				for i = after, j - 4 do
					local a, b = route[i], route[i + 1]
					if a.at.c == s.at.c and b.at.c == s.at.c and not a.home and U.Distance(a.at.x, a.at.y, s.at.x, s.at.y) < 400 then
						local extra = Travel(a.at, s.at) + Travel(s.at, b.at) - b.travel
						if extra <= SOON and extra - math.max(0, saved) <= SOON then
							table.insert(route, i + 1, table.remove(route, j))
							total = Retime(route)
							break
						end
					end
				end
			end
			Breathe()
		end
	end
	return route, total
end

-- Grabbed at once. The list
-- who gives it and was sent off without it. Whatever a town gives for this list is picked up the first time the list is there: a few steps
-- now, and it's in your log whatever becomes of the list later. Not what starts something the moment you take it (an escort), not before
-- what opens it is handed in, and not when your log would run over on the way. held, room: quests in your log, and how many it takes.
-- (ns.db.options.atonce = false: without.)
do
local TOWN, MOST = 200, 45 -- yards: one town; seconds it may cost
local function Starts(q)
	if ns.NoAutoAccept and ns.NoAutoAccept[q.id] then return true end
	for _, part in ipairs(q.parts or {}) do
		local k = part.kind
		if k ~= "k" and k ~= "i" and k ~= "o" and k ~= "v" and k ~= "x" and k ~= "q" and ESCORT[(part.name or ""):match("^%S+") or ""] then return true end
	end
	return false
end
function L.AtOnce(route, total, held, room)
	local on = not (ns.db and ns.db.options and ns.db.options.atonce == false)
	local function In(o, s) return o.at.c == s.at.c and U.Distance(o.at.x, o.at.y, s.at.x, s.at.y) <= TOWN end
	local function Fits(r)
		local n = held or 0
		for _, st in ipairs(r) do
			if st.kind == "get" then
				n = n + 1
				if room and n > room then return false end
			elseif st.kind == "hand" and not (st.work and st.work.runs) then n = n - 1 end
		end
		return true
	end
	local moved = 0
	for j = 3, on and #route or 0 do
		local s = route[j]
		if s.kind == "get" and s.q and s.q.id > 0 and not (s.work and s.work.runs) and not Starts(s.q) then
			local after = 1 -- not before what opens it is handed in
			for i = 2, j - 1 do
				local o = route[i]
				if o.kind == "hand" and o.q then for _, id in ipairs(ns.Quests.Follows(o.q.id)) do if id == s.q.id then after = i end end end
			end
			-- the first time the list is in that town after that, and the last of the talking there; `work`: something is done before this pick-up
			local to, work
			for i = after, j - 1 do
				local o = route[i]
				if not to then
					if In(o, s) then to = i end
				elseif o.kind ~= "get" and o.kind ~= "hand" then work = true
				elseif not work and In(o, s) then to = i end
			end
			if to and work then
				local trial = {}
				for i, st in ipairs(route) do trial[i] = st end
				table.insert(trial, to + 1, table.remove(trial, j))
				local t = Fits(trial) and Retime(trial)
				if t and t - total <= MOST then route, total, moved = trial, t, moved + 1
				elseif t then Retime(route) end -- (Retime writes the ways into the stops themselves: back to what they were)
				Breathe()
			end
		end
	end
	-- And the other way round: what starts the moment you take it is taken when you're ready for it, right before it's done. (The cheapest
	-- place for an escort's pick-up was now and then a stop or four before the escort itself.)
	for _ = 1, 4 do
		local did = false
		for j = 2, #route - 1 do
			local s = route[j]
			if s.kind == "get" and s.q and Starts(s.q) and not (route[j + 1].q and route[j + 1].q.id == s.q.id) then
				local k
				for i = j + 1, #route do
					if route[i].q and route[i].q.id == s.q.id then
						if route[i].kind == "do" then k = i end
						break
					end
				end
				if k then
					table.insert(route, k - 1, table.remove(route, j))
					total, did = Retime(route), true
					break
				end
			end
		end
		if not did then break end
	end
	return route, total, moved
end
end

-- Quests you said no to. Kept with the character, so a logout doesn't bring them back. They return by themselves two
-- levels later, when they're easier, or when you ask for them (the Quests page).
local skipped = {} -- [questID, or minus a dungeon's number] = true
local SKIP_LEVELS = 2
local function LoadSkips()
	for id in pairs(skipped) do skipped[id] = nil end
	for id, level in pairs(ns.char.loopSkips or {}) do
		if ns.PlayerLevel() < level + SKIP_LEVELS then skipped[id] = true else ns.char.loopSkips[id] = nil end
	end
end

-- Round a list of stops in a sensible order: each time the nearest one next.
local function Round(list, from)
	local out = {}
	while #list > 0 do
		local best, bestT
		for k, s in ipairs(list) do
			local t = Travel(from, s.places[1])
			if not bestT or t < bestT then best, bestT = k, t end
		end
		from = list[best].places[1]
		out[#out + 1] = table.remove(list, best)
	end
	return out
end

-- One trip to the auction house for every quest in your log that wants what's sold there, then all of them handed in. One
-- quest alone is seldom worth the way to the city; four of them, and the fifth that wants what those four pay (the pages of
-- The Green Hills of Stranglethorn: 7,800 XP for under a gold), are. Returns the work and { [quest] = true }, or nil and as
-- the third value the trip your bags have no room for.
local SHOPPING = -1000 -- its number, where a quest has its ID and a dungeon run minus the dungeon's
local function Shopping()
	if S.ahead or S.team or skipped[SHOPPING] then return nil, {} end -- (company doesn't have to come along to the auction house)
	local list, paid = {}, {}
	for _, id in ipairs(S.log) do
		local q = not S.done[id] and not skipped[id] and not ns.QuestReady(id) and ns.QuestGoods and ns.QuestGoods[id] and ns.Quests.Get(id)
		if q and q.taker and q.level <= S.level + 4 then
			local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, id)
			local _, left, share = Missing(q, ok and type(objectives) == "table" and objectives or {}, {}, true)
			local buy, cost, all = Buyable(q, left, share)
			if buy and all then list[#list + 1] = { q = q, buy = buy, cost = cost, xp = ns.Quests.XP(id) } paid[id] = true end
		end
	end
	if #list == 0 then return nil, {} end
	-- what those pay may be all another one needs
	local last = {}
	for _, id in ipairs(S.log) do
		local q = not paid[id] and not S.done[id] and not skipped[id] and not ns.QuestReady(id) and ns.Quests.Get(id)
		local ok = q and q.taker and #q.parts > 0
		for _, part in ipairs(ok and q.parts or {}) do
			if part.kind ~= "q" or not (paid[part.work] or ns.QuestDone(part.work)) then ok = false end
		end
		if ok then last[#last + 1] = { q = q, cost = 0, xp = ns.Quests.XP(id) } end
	end
	local w = { q = { id = SHOPPING, name = "Auction house", level = S.level, parts = {} }, xp = 0, kills = 0, fight = 0, stops = {}, runs = {}, line = 0, opens = 0, cost = 0, inLog = true, buys = true }
	local goods, hands, mine = {}, {}, {}
	for _, e in ipairs(list) do
		w.xp, w.cost = w.xp + e.xp, w.cost + e.cost
		for _, g in pairs(e.buy) do goods[#goods + 1] = g end
	end
	for _, e in ipairs(last) do w.xp = w.xp + e.xp end
	if w.cost > (S.purse or 0) or CoinXP(w.cost) > 0.8 * w.xp or #list + #last < 2 then return nil, {} end
	local shop = ShopStop(goods, w.cost)
	if not shop then return nil, {} end
	w.slots = #shop.goods
	w.stops[1] = shop
	for _, e in ipairs(list) do
		mine[e.q.id], w.runs[#w.runs + 1] = true, e.q
		w.goal = w.goal or S.wanted[e.q.id]
		local at = World(e.q.taker.m, e.q.taker.x, e.q.taker.y)
		if not at then return nil, {} end
		hands[#hands + 1] = { kind = "hand", places = { at }, sec = TALK, q = e.q }
	end
	for _, s in ipairs(Round(hands, shop.places[1])) do w.stops[#w.stops + 1] = s end
	for _, e in ipairs(last) do
		mine[e.q.id], w.runs[#w.runs + 1] = true, e.q
		local at = World(e.q.taker.m, e.q.taker.x, e.q.taker.y)
		if at then w.stops[#w.stops + 1] = { kind = "hand", places = { at }, sec = TALK, q = e.q } end
	end
	if S.room and S.room < w.slots + 2 then return nil, {}, w end -- (each of them takes a slot, and the way there drops things too)
	w.value = w.xp - CoinXP(w.cost)
	w.first, w.zone = w.stops[1].places[1], w.stops[2].places[1].m
	local sec, prev = 0, w.first
	for _, s in ipairs(w.stops) do sec, prev = sec + Travel(prev, s.places[1]) + s.sec, s.places[1] end
	w.inner, w.solo = sec, w.value / (sec + 60)
	return w, mine
end
L.SHOPPING = SHOPPING

-- A dungeon run as one piece of work: pick up its quests, go in once, hand them all in. nil when it isn't worth it.
local function Run(door, quests)
	local d = ns.Doors and ns.Doors[door]
	local range = d and ns.DungeonRange and ns.DungeonRange(d[1])
	if not d or not range or S.level < range[1] or S.level > range[2] + 1 then return nil end
	local at = World(d[2], d[3], d[4])
	if not at then return nil end
	local w = { q = { id = -door, name = d[1], level = S.level, parts = {}, door = door }, xp = 0, kills = 0, stops = {}, runs = {}, line = 0, opens = 0 }
	local hands, all = {}, nil
	if S.team then
		all = { [ns.Party.Me()] = true }
		for _, m in ipairs(S.team) do all[m.key] = true end
	end
	for _, q in ipairs(quests) do
		local ready = S.held[q.id] and Ready(q.id) and not Within(q)
		local giver = q.giver and World(q.giver.m, q.giver.x, q.giver.y)
		local taker = q.taker and World(q.taker.m, q.taker.x, q.taker.y) or nil -- (nobody: handed in while you're inside)
		if (taker or not q.taker) and (S.held[q.id] or giver) and not ready then
			if not S.held[q.id] then w.stops[#w.stops + 1] = { kind = "get", places = { giver }, sec = TALK, q = q, who = all } else w.inLog = true end
			if taker then hands[#hands + 1] = { kind = "hand", places = { taker }, sec = TALK, q = q, who = all } end
			w.xp = w.xp + ns.Quests.XP(q.id, not (S.mine or S.held)[q.id] and S.level or nil)
			w.runs[#w.runs + 1] = q
			w.goal = w.goal or S.wanted[q.id]
		end
	end
	if #w.runs < 2 and not w.goal then return nil end
	w.stops = Round(w.stops, S.here)
	local facts = ns.DungeonFacts and ns.DungeonFacts[d[1] == "Blackrock Spire" and "Lower Blackrock Spire" or d[1]] or {}
	local ins = { at }
	for _, e in ipairs(facts.doors or {}) do if e[4]:find("^From ") then ins[#ins + 1] = World(e[1], e[2], e[3]) end end -- (Blackrock Mountain has a way in on either side)
	w.stops[#w.stops + 1] = { kind = "run", places = ins, sec = facts.minutes and facts.minutes * 60 or RUN, q = w.q, who = all }
	w.who = all
	for _, s in ipairs(Round(hands, at)) do w.stops[#w.stops + 1] = s end
	w.fight = MOBS * MobXP(S.level) * 2 * SHARE[5] * INSIDE
	w.value = (w.xp + w.fight * (S.rested > 2000 and 1.7 or 1)) * 1.5 + (w.goal and Needs(S.level) * 0.05 or 0) -- the gear counts too
	w.first, w.zone = w.stops[1].places[1], w.stops[1].places[1].m
	local sec, prev = 0, w.first
	for _, s in ipairs(w.stops) do sec, prev = sec + Travel(prev, s.places[1]) + s.sec, s.places[1] end
	w.inner, w.solo = sec, w.value / (sec + 60)
	return w
end

-- Everything you could work on: what you hold, and what you could pick up now.
local function Candidates()
	local out, left, seen = {}, {}, {}
	S.waits = {} -- [quest] = the ones you hold that want what it pays
	local runs = {}
	local function Out(q, why) left[#left + 1] = { q = q, why = why } end
	local function Add(w) seen[w.q.id] = true out[#out + 1] = w end
	local shopping, bought, full = Shopping()
	if shopping then Add(shopping) end
	for _, q in ipairs(full and full.runs or {}) do
		bought[q.id] = true
		left[#left + 1] = { q = q, why = "room", cost = full.cost, slots = full.slots }
	end
	for _, id in ipairs(S.log) do
		if not S.done[id] and not skipped[id] and not bought[id] then
			local q = ns.Quests.Get(id)
			local ready = Ready(id) and not Within(q)
			if q and q.door and not ready and S.style.dungeons then
				runs[q.door] = runs[q.door] or {}
				table.insert(runs[q.door], q)
			else
				local w, why = Work(id)
				q = w and w.q or q or { id = id, name = ns.QuestTitle(id), level = 0 }
				if not w then
					Out(q, why)
					for _, part in ipairs(why == "after" and not S.team and q.parts or {}) do
						if part.kind == "q" then S.waits[part.work] = S.waits[part.work] or {} table.insert(S.waits[part.work], id) end
					end
				elseif q.level > S.level + 4 and not ready then Out(q, "high")
				elseif not ready and (q.elite and q.level > S.level - 1 or ns.QuestPlan and ns.QuestPlan[id]) and TooHard(q) then Out(q, "elite")
				elseif not ready and L.Unwanted(id) then Out(q, "skip")
				else Add(w) end
			end
		end
	end
	for level = S.level - S.style.low, S.level + 3 do
		for _, id in ipairs(ns.Quests.AtLevel(level)) do
			if not S.held[id] and not skipped[id] then
				local q = ns.Quests.Get(id)
				if S.style.dungeons and q.door and Open(id) then
					runs[q.door] = runs[q.door] or {}
					table.insert(runs[q.door], q)
				elseif not TooHard(q) and not L.Unwanted(id) and Open(id) then
					local w = Work(id)
					if w then Add(w) end
				end
			end
			Breathe()
		end
	end
	-- the next steps of your goals, whatever their level
	for id in pairs(S.wanted) do
		if not seen[id] and not S.held[id] and not skipped[id] then
			local q = ns.Quests.Get(id)
			if q and not TooHard(q) and q.level <= S.level + 5 and Open(id) then
				local w = Work(id)
				if w then Add(w) end
			end
		end
	end
	for door, quests in pairs(runs) do
		local w = not skipped[-door] and Run(door, quests)
		if w then Add(w) else
			for _, q in ipairs(quests) do if S.held[q.id] then Out(q, "dungeon") end end
		end
	end
	table.sort(out, function(a, b) if a.solo ~= b.solo then return a.solo > b.solo end return a.q.id < b.q.id end)
	return out, left
end

-- A long way off for little. Quest by quest each
-- one looked fine, because the others there had paid for the way already.
-- So every trip is looked at as a whole: what's done between one
-- long way and the next, way included, against killing whatever stands around here for as long. Poor ones go, the worst first.
local LONG_WAY, DETOUR = 240, 720 -- seconds that make it a trip; the longest detour for a goal of yours
local function Trips(route, works, total, least)
	least = least or S.style.trip or 0
	if least <= 0 or #works < 2 then return route, works, total end
	for _ = 1, 8 do
		local from, worst, worstPay, worstRoute, worstWorks = 2, nil, least * KillPay(), nil, nil
		for i = 2, #route + 1 do
			if i == #route + 1 or i > 2 and (route[i].travel or 0) >= LONG_WAY then
				if (route[from].travel or 0) >= LONG_WAY and (from > 2 or i <= #route) then
					local out, list, xp, goal = {}, {}, 0, false
					local function Drop(w) if w and not out[w] then out[w] = true list[#list + 1] = w end end
					for k = from, i - 1 do Drop(route[k].work) end
					local n = 0
					while n < #list do -- whatever they open goes with them
						n = n + 1
						for _, q in ipairs(list[n].runs or { list[n].q }) do
							for _, id in ipairs(ns.Quests.Follows(q.id)) do for _, o in ipairs(works) do if o.q.id == id then Drop(o) end end end
						end
					end
					local left, rest = {}, {}
					for _, w in ipairs(works) do if out[w] then xp, goal = xp + w.xp + w.fight, goal or w.goal else left[#left + 1] = w end end
					for _, s in ipairs(route) do if not (s.work and out[s.work]) then rest[#rest + 1] = s end end
					if #left > 0 and #rest > 1 then
						local saved = total - Retime(rest)
						Retime(route)
						if saved > 0 and xp / saved < worstPay and not (goal and saved <= DETOUR) then worst, worstPay, worstRoute, worstWorks = from, xp / saved, rest, left end
						Breathe()
					end
				end
				from = i
			end
		end
		if not worst then break end
		route, works = worstRoute, worstWorks
		total = Retime(route)
	end
	return route, works, total
end

-- The first stop of a route after which you're this level, by what its hand-ins and fights pay (nil: it doesn't get you there).
function L.Reached(route, level)
	local xp, at, parts = S.xp, S.level, {}
	for _, s in ipairs(route) do if s.work and s.kind == "do" then parts[s.work] = (parts[s.work] or 0) + 1 end end
	for i, s in ipairs(route) do
		if s.work and s.kind == "hand" then xp = xp + (s.work.xp or 0) elseif s.work and s.kind == "do" then xp = xp + (s.work.fight or 0) / parts[s.work] end
		while at < 60 and xp >= Needs(at) do xp, at = xp - Needs(at), at + 1 end
		if at >= level then return i end
	end
end

-- The best loop that starts with this zone's quests (or with `anchor`), for `horizon` seconds.
local function Assemble(zone, all, horizon, anchor)
	if not anchor then
		for _, w in ipairs(all) do
			if w.zone == zone and (not anchor or w.solo > anchor.solo) and not (S.reach and not w.inLog and (w.q.min or 1) > S.level) then anchor = w end
		end
	end
	if not anchor then return nil end
	local pool = {}
	for _, w in ipairs(all) do
		pool[#pool + 1] = { w = w, rank = w == anchor and 1e9 or w.value / (Travel(anchor.first, w.first) + w.inner + 45) * (w.inLog and 1.3 or 1) }
	end
	table.sort(pool, function(a, b) if a.rank ~= b.rank then return a.rank > b.rank end return a.w.q.id < b.w.q.id end)
	local spare, shopping = {}, nil -- what didn't make the short list; the trip to the auction house is looked at by itself
	for i = #pool, 1, -1 do
		if pool[i].w.buys and pool[i].w.runs and i > 1 then shopping = table.remove(pool, i).w end
	end
	for i = #pool, (S.style.cut == 0 and MOST * 2 or MOST) + 1, -1 do spare[#spare + 1] = pool[i].w pool[i] = nil end
	Breathe()

	local route = { { at = S.here, home = S.home, sec = 0, travel = 0 } }
	local works, tied, total, value = {}, {}, 0, 0
	local done = setmetatable({}, { __index = S.done })
	local seen = {}
	for _, e in ipairs(pool) do seen[e.w.q.id] = true end
	local killing = KILLING / 0.33 * KillPay() -- (of which `cut` takes its third)
	local round = 0
	-- Add quests, the best payer first, until the time is up. detour = only what's this close to the way (seconds). least = what a
	-- quest has to pay of what the loop makes so far.
	local function Grow(limit, detour, least)
		local function Score(e)
			local from = 1
			if e.after then from = IndexOf(route, e.after, "hand") or #route end
			for _, id in ipairs(e.afters or {}) do from = math.max(from, IndexOf(route, id, "hand") or 1) end
			local gate = S.reach and not e.w.inLog and (e.w.q.min or 1) > S.level and (L.Reached(route, e.w.q.min) or 0) or nil
			if gate == 0 then e.extra, e.slots = nil, nil else e.extra, e.slots = Insertion(route, e.w, math.max(from, gate or 1)) end
			e.score = e.extra and total + e.extra <= limit * 1.1 and e.w.value / math.max(8, e.extra) or -1
			if detour and e.score > 0 then
				local there = 0
				for _, s in ipairs(e.w.stops) do there = there + s.sec end
				if e.extra - there > detour then e.score = -1 end
			end
			e.round = round
			Breathe()
		end
		while #works < 60 and total < limit do
			round = round + 1
			local pick
			if round == 1 and pool[1] then
				pick = 1 -- the anchor first: this loop is about its zone
				Score(pool[1])
			else
				-- look at all of them now and then; in between only at the ones that looked best (and any near the last one)
				for _, e in ipairs(pool) do if not e.score or e.near or round % 4 == 2 then Score(e) e.near = nil end end
				for _ = 1, 12 do
					local best
					for i, e in ipairs(pool) do if not best or e.score > pool[best].score then best = i end end
					if not best then break end
					if pool[best].round == round then pick = best break end
					Score(pool[best])
				end
			end
			local e = pick and pool[pick]
			if not e or not e.slots or (e.score <= 0 and round > 1) then break end
			if total > 900 and e.score < math.max(value / total, killing) * (least or S.style.cut) and not (e.w.goal and e.extra <= DETOUR) then
				pick = nil
				for i, o in ipairs(pool) do
					if o.w.goal then
						Score(o)
						if o.score > 0 and o.extra <= DETOUR and (not pick or o.score > pool[pick].score) then pick = i end
					end
				end
				if not pick then break end
				e = pool[pick]
			end
			table.remove(pool, pick)
			total = Place(route, e.w, e.slots)
			works[#works + 1] = e.w
			value = value + e.w.value
			if S.reach and (e.w.q.min or 1) > S.level then tied[e.w] = true end
			for _, o in ipairs(pool) do
				if o.w.first.c == e.w.first.c and U.Distance(o.w.first.x, o.w.first.y, e.slots[#e.slots][2].x, e.slots[#e.slots][2].y) < 700 then o.near = true end
			end
			-- handing it in may open the next one: plan that too
			for _, from in ipairs(e.w.runs or { e.w.q }) do done[from.id] = e.w.who or true end
			for _, from in ipairs(e.w.runs or { e.w.q }) do
				-- one you hold may want just what this one pays, and what the others before it paid (The Green Hills of Stranglethorn)
				for _, id in ipairs(S.waits and S.waits[from.id] or {}) do
					local w = not seen[id] and Work(id, done)
					if w then
						local first = {}
						for _, part in ipairs(w.q.parts) do if part.kind == "q" then first[#first + 1] = part.work end end
						for _, o in ipairs(works) do for _, f in ipairs(first) do if o.q.id == f then tied[o] = true end end end
						seen[id], tied[w] = true, true
						pool[#pool + 1] = { w = w, afters = first }
					end
				end
				for _, nextID in ipairs(ns.Quests.Follows(from.id)) do
					if not seen[nextID] and not S.held[nextID] and not skipped[nextID] then
						local q = ns.Quests.Get(nextID)
						local goal = S.wanted[nextID]
						if q and not TooHard(q) and q.level <= S.level + (goal and 5 or 3) and q.level >= S.level - (goal and 60 or S.style.low) and Open(nextID, done) then
							local w = Work(nextID, done)
							if w then
								seen[nextID] = true
								tied[w], tied[e.w] = true, true
								pool[#pool + 1] = { w = w, after = from.id }
							end
						end
					end
				end
			end
		end
	end
	Grow(horizon)
	-- The trip to the auction house may run past the hour: it's there once, and worth it or not by what it costs. Whatever you
	-- have to do in that city comes along.
	if shopping then
		local extra, slots = Insertion(route, shopping)
		if extra and extra <= 1500 and shopping.value / math.max(8, extra) >= math.max(total > 0 and value / total or 0, killing) * S.style.cut then
			total = Place(route, shopping, slots)
			works[#works + 1], value = shopping, value + shopping.value
			local shop = slots[1][2]
			for _, w in ipairs(spare) do
				if w.first.c == shop.c and U.Distance(w.first.x, w.first.y, shop.x, shop.y) < 700 then pool[#pool + 1] = { w = w } end
			end
			for _, e in ipairs(pool) do e.score = nil end
			Grow(total + 600, 75)
		end
	end
	-- What didn't make the short list, but lies right on the way: a quest you only have to hand in where the loop passes anyway.
	--
	if #spare > 0 and not S.ahead then
		local had = {}
		for _, e in ipairs(pool) do had[e.w.q.id] = true end
		for _, w in ipairs(works) do had[w.q.id] = true end
		for _, w in ipairs(spare) do
			local close = false
			for _, s in ipairs(not had[w.q.id] and route or {}) do
				if s.at.c == w.first.c and U.Distance(s.at.x, s.at.y, w.first.x, w.first.y) < (w.inLog and 400 or 150) then close = true break end
			end
			if close then seen[w.q.id] = true pool[#pool + 1] = { w = w } end
		end
		for _, e in ipairs(pool) do e.score = nil end
		Grow(total + 900, 45, 1) -- (the time is up already: only what makes the hour better)
	end
	route, total = Improve(route, works, total, tied)
	if not S.only then route, works, total = Trips(route, works, total) end
	route, total = Early(route, total)
	local xp, fight, count = 0, 0, {}
	for _, w in ipairs(works) do xp, fight = xp + w.xp, fight + w.fight end
	for _, s in ipairs(route) do if s.q then count[s.at.m] = (count[s.at.m] or 0) + 1 end end
	-- named after the zone it was made for, unless most of it turned out to be somewhere else
	local home, most = zone, 0
	for m, n in pairs(count) do if n > most or (n == most and m < home) then home, most = m, n end end
	if (count[zone] or 0) >= 0.4 * (#route - 1) then home = zone end
	local rested = math.min(fight, S.rested)
	local plan = { zone = home, seed = zone, xp = math.floor(xp), kills = math.floor(fight + rested), seconds = total, quests = #works, works = works,
		travel = route[2] and route[2].travel or 0, leg = route[2] and route[2].leg, level = S.level }
	table.remove(route, 1)
	plan.stops, plan.total = route, #route
	plan.rate = total > 0 and (plan.xp + plan.kills) / total * 3600 or 0
	return plan
end

------------------------------------------------------------------------
-- Town by town
------------------------------------------------------------------------
-- A list used to be built quest by quest, each one weighed alone against plain killing. On Forever the two pay within a tenth of each other,
-- so a list was three quests and then a camp, and no zone was ever finished. A guide doesn't weigh: it stays in a zone that fits your level,
-- takes everything a town gives, does all of it out there in one round, hands it in and goes on to the next town. So does this. The unit is
-- the town: who gives quests within a few steps of each other, and all they give. Left out are only the real exceptions: what you can't
-- do alone (elites, dungeons), what's too dangerous or under water, what needs a skill or a standing you don't have, what those who did it
-- say to skip, and a quest whose own way is so long that it pays under half of plain killing even with everything else out there counted in.
-- A quest that leads out of the zone is done as far as the zone goes; the rest of it waits in your log until a list is over there.
do -- (in a block of its own: the file is at the 200 names Lua allows)
local CITY = { [1457] = 1438, [1453] = 1429, [1455] = 1426, [1454] = 1411, [1456] = 1412, [1458] = 1420 } -- a city is part of the zone around it
local function Area(m) return CITY[m] or m end
L.Area = Area
local HUB = 200 -- yards across: one town
local FLOOR, HELD = 0.5, 0.6 -- what a quest has to pay of plain killing for the way that's only its own; one you hold already, of that
local LOG, MANY = 20, 80 -- quests your log holds; quests on one list
local FOREVER = 2000 -- seconds at one thing: more than that is one of the exceptions (20 pirate hats at 70 minutes pay like killing, and nobody wants them)
local TOGETHER = 600 -- yards: what's done this close to each other shares its way
local LATER = { 0.85, 0.7, 0.5 } -- a town's quests one, two, three levels above you, when the next town is chosen
-- How zones are compared (tools/roadgen.lua tries other numbers; these made the Night Elf road with the fewest zone changes for its hours):
-- move = seconds going to another zone costs besides the way (the inn, the bags, finding your feet); sea = what a zone on another continent
-- counts for; many = quests a zone has to have for you to be worth going there, few = how many will do when no zone has that many (a road
-- worked out ahead kills for a level instead: its own number is `many`); soon = what a quest that opens a level or two on counts for;
-- line = of the XP a quest opens, on top of the quarter its worth has already, when it's asked whether it's worth its way; entry = how much
-- of the way into a zone its first quest is let off, share = how much of the way to a town inside the zone, by how many quests the town has.
-- (Both none: the first quest of a town has to be worth the way there by itself, or with what's done next to it. Let off, the Night Elf road
-- took 8 hours longer and changed zone 126 times instead of 105, and the audit named nine far trips for little. Only a zone you chose
-- yourself, and the next zone when you'd have no list at all, are entered whatever the way.)
L.TOWN = { move = 1500, sea = 0.6, many = 4, few = 1, soon = 0.6, line = 0.5, share = 0, entry = 0 }
local T = L.TOWN

-- Seconds from a quest's first stop to its last.
local function Inner(w)
	local sec, prev = 0, w.first
	for _, s in ipairs(w.stops) do
		local near, best = s.places[1], nil
		for _, p in ipairs(s.places) do
			local t = Travel(prev, p)
			if not best or t < best then near, best = p, t end
		end
		sec, prev = sec + (best or 0) + s.sec, near
	end
	return sec
end

-- What of a quest can be done in this zone: itself when that's all of it, a copy with only those stops (.of = the whole one, .open = it's
-- handed in somewhere else, later), or nil when nothing of it is here. A pick-up counts when it's in the zone, or where you stand now
-- (`here`: on your way out you take along what leads where you're going).
local function Part(w, zone, here)
	if w.runs then return Area(w.zone) == zone and w or nil end -- (a dungeon run, the auction house: all or nothing)
	local stops, same, whole, progress, dos, had = {}, true, true, false, 0, 0
	for _, s in ipairs(w.stops) do
		local inside
		for _, p in ipairs(s.places) do if Area(p.m) == zone then inside = inside or {} inside[#inside + 1] = p end end
		if s.kind == "do" then dos = dos + 1 end
		if s.kind == "get" then
			if not inside and Area(s.places[1].m) ~= here then return nil end
			stops[#stops + 1] = s
		elseif s.kind == "buy" then stops[#stops + 1] = s
		elseif inside and (s.kind == "do" or whole) then
			progress = true
			if s.kind == "do" then had = had + 1 end
			if #inside == #s.places then stops[#stops + 1] = s
			else
				local c = {}
				for k, v in pairs(s) do c[k] = v end
				c.places, same = inside, false
				stops[#stops + 1] = c
			end
		else whole = false end
	end
	if not progress then return nil end
	if whole and same then return w end
	local c = {}
	for k, v in pairs(w) do c[k] = v end
	local share = dos > 0 and had / dos or 1
	c.of, c.stops, c.open = w, stops, not whole or nil
	c.xp, c.fight, c.kills = whole and w.xp or 0, w.fight * share, w.kills * share
	c.value = w.value * (had + (whole and 1 or 0)) / (dos + 1)
	c.first = stops[1].places[1]
	c.zone = c.first.m
	c.inner = Inner(c)
	c.solo = c.value / (c.inner + 60)
	return c
end

-- What's left of a quest when part of it is on the list already (`w`, from Part), as far as it can be done in `zone`: the same kind of copy,
-- to come after that part (.behind). So a list that goes on to the next zone hands in there what it began here.
local function Rest(w, zone)
	local all = w.of
	local stops, whole, dos, had, progress = {}, true, 0, 0, false
	for _, s in ipairs(all.stops) do
		local done = false
		for _, o in ipairs(w.stops) do if o.kind == s.kind and o.part == s.part then done = true end end
		if s.kind == "do" then dos = dos + 1 end
		if not done then
			local inside
			for _, p in ipairs(s.places) do if Area(p.m) == zone then inside = inside or {} inside[#inside + 1] = p end end
			if inside and (s.kind == "do" or s.kind == "hand" and whole) then
				progress = true
				if s.kind == "do" then had = had + 1 end
				local c = {}
				for k, v in pairs(s) do c[k] = v end
				c.places = inside
				stops[#stops + 1] = c
			else whole = false end
		end
	end
	if not progress then return nil end
	local c = {}
	for k, v in pairs(all) do c[k] = v end
	local share = dos > 0 and had / dos or 0
	c.of, c.stops, c.open, c.behind = all, stops, not whole or nil, true
	c.xp, c.fight, c.kills = whole and all.xp or 0, all.fight * share, all.kills * share
	c.value = all.value * (had + (whole and 1 or 0)) / (dos + 1)
	c.first = stops[1].places[1]
	c.zone = c.first.m
	c.inner = Inner(c)
	c.solo = c.value / (c.inner + 60)
	return c
end

-- The towns of a zone: { at, works, value, inner }. Quests that start within a few steps of each other are one town (for one you hold, where
-- it goes on).
local function Towns(parts)
	local hubs = {}
	for _, w in ipairs(parts) do
		local hub
		for _, h in ipairs(hubs) do
			if h.at.c == w.first.c and U.Distance(h.at.x, h.at.y, w.first.x, w.first.y) <= HUB then hub = h break end
		end
		if not hub then
			hub = { at = w.first, works = {}, value = 0, inner = 0 }
			hubs[#hubs + 1] = hub
		end
		hub.works[#hub.works + 1] = w
		-- (what's above you counts for less: the towns at your level come first, and the harder ones find you a level up)
		hub.value, hub.inner = hub.value + w.value * (LATER[w.q.level - S.level] or w.q.level > S.level and 0.4 or 1), hub.inner + w.inner
	end
	return hubs
end

-- Would your log run over with this quest on the list? nil: there's room. Else the first place in the list from which there is (one past
-- its end: nowhere).
local function Full(route, w, slots, held, room)
	if w.inLog or w.runs or w.stops[1].kind ~= "get" then return nil end
	local count, n = {}, held
	for i, s in ipairs(route) do
		if s.kind == "get" then n = n + 1 elseif s.kind == "hand" and not (s.work and s.work.runs) then n = n - 1 end
		count[i] = n
	end
	local from, to = slots[1][1], w.open and #route or math.min(#route, slots[#slots][1])
	for j = to, from, -1 do if count[j] + 1 > room then return j + 1 end end
	return nil
end

-- A list in the making: { route, works, tied, total, value, done, seen, out = what was left out as not worth its way }.
local function Grower()
	local held = 0
	for _ in pairs(S.mine or S.held) do held = held + 1 end
	local QL = C_QuestLog
	local most = QL and QL.GetMaxNumQuestsCanAccept and Num(QL.GetMaxNumQuestsCanAccept())
	return { route = { { at = S.here, home = S.home, sec = 0, travel = 0 } }, works = {}, tied = {}, total = 0, value = 0, seen = {}, placed = {}, out = {},
		done = setmetatable({}, { __index = S.done }), held = held, room = most and most >= LOG and most or LOG }
end

-- One zone's quests onto the list, town after town, until the time is up (a town that's begun is finished). parts = what of each quest can
-- be done there (Part).
local function Settle(g, zone, parts, limit, errands)
	local here = Area(S.here.m)
	local floor = (S.style.floor or FLOOR) * KillPay()
	local fresh = {}
	for _, w in ipairs(parts) do if not g.placed[w.q.id] or w.behind then fresh[#fresh + 1] = w g.seen[w.q.id] = true end end
	local hubs = Towns(fresh)
	local round, waiting, away, lead = 0, {}, {}, 0
	local outs = {} -- what wasn't worth its own way, for a second look when the list stands (at the end)
	for _, w in ipairs(errands or {}) do if not g.seen[w.q.id] and (not g.leads or g.leads(w, zone)) then away[#away + 1] = { w = w } end end
	-- the first place in the list a quest may start at: after what opens it, after the level it wants, where the log has room. nil: not yet.
	local function From(e, route)
		if e.w.rides and not g.placed[e.w.rides] then return nil end -- (only in company: In company, above)
		local from = e.hold or 1
		if e.w.behind then for i, s in ipairs(route) do if s.q and s.q.id == e.w.q.id then from = math.max(from, i) end end end -- (after its first part)
		if e.after then from = math.max(from, IndexOf(route, e.after, "hand") or #route) end
		for _, id in ipairs(e.afters or {}) do from = math.max(from, IndexOf(route, id, "hand") or 1) end
		local level = math.max(e.w.gate or 1, not e.w.inLog and e.w.q.min or 1)
		if S.reach and level > S.level then
			local gate = L.Reached(route, level)
			if not gate then return nil end
			from = math.max(from, gate)
		end
		return math.min(from, #route)
	end
	local function Score(e)
		local from = From(e, g.route)
		if from then e.extra, e.slots = Insertion(g.route, e.w, from) else e.extra, e.slots = nil, nil end
		-- (what it opens counts for half here, not a quarter: the first step of a long line is a walk for little, and everything behind it
		-- is lost when it's left out. The Embalmer's whole line in Duskwood hung on a delivery worth 485 XP.)
		-- The way to a town isn't the first quest's alone: each of the town's quests carries its share of it, and the way into a zone is the
		-- zone's business (it was weighed when the zone was chosen), not a quest's.
		e.score = e.extra and (e.w.value + T.line * (e.w.line or 0) * (e.w.open and 0 or 1)) / math.max(8, e.extra - math.min(lead, math.max(0, e.extra - e.w.inner))) or -1
		e.round = round
		Breathe()
	end
	-- It's on the list: what it opens is looked at too.
	local function Placed(e, pool)
		local w, last = e.w, e.slots[#e.slots][2]
		g.works[#g.works + 1] = w
		g.value = g.value + w.value
		g.placed[w.q.id], g.seen[w.q.id] = true, true
		if S.reach and math.max(w.gate or 1, w.q.min or 1) > S.level then g.tied[w] = true end
		for _, o in ipairs(pool) do
			if o.w.first.c == last.c and U.Distance(o.w.first.x, o.w.first.y, last.x, last.y) < 700 then o.near = true end
			if o.w.rides == w.q.id then o.score = nil end -- (its company is here)
		end
		if w.open then return end
		for _, from in ipairs(w.runs or { w.q }) do g.done[from.id] = w.who or true end
		for _, from in ipairs(w.runs or { w.q }) do
			-- one you hold may want just what this one pays, and what the others before it paid (The Green Hills of Stranglethorn)
			for _, id in ipairs(S.waits and S.waits[from.id] or {}) do
				local all = not g.seen[id] and Work(id, g.done)
				local part = all and Part(all, zone, here)
				if part then
					local first = {}
					for _, p in ipairs(part.q.parts) do if p.kind == "q" then first[#first + 1] = p.work end end
					for _, o in ipairs(g.works) do for _, f in ipairs(first) do if o.q.id == f then g.tied[o] = true end end end
					g.seen[id], g.tied[part] = true, true
					pool[#pool + 1] = { w = part, afters = first }
				end
			end
			for _, nextID in ipairs(ns.Quests.Follows(from.id)) do
				if not g.seen[nextID] and not S.held[nextID] and not skipped[nextID] then
					local q = ns.Quests.Get(nextID)
					local goal = S.wanted[nextID]
					if q and not TooHard(q) and not L.Unwanted(nextID) and q.level <= S.level + (goal and 5 or 3) and q.level >= S.level - (goal and 60 or S.style.low) and Open(nextID, g.done) then
						local all = Work(nextID, g.done)
						local part = all and Part(all, zone, here)
						if part then
							g.seen[nextID] = true
							g.tied[part], g.tied[w] = true, true
							pool[#pool + 1] = { w = part, after = from.id }
						elseif all and all.stops[1].kind == "get" and Area(all.stops[1].places[1].m) == zone and (not g.leads or g.leads(all, zone)) then -- (it sends you out of the zone: with the errands)
							g.tied[all], g.tied[w] = true, true
							local into = pool == away and pool or away
							into[#into + 1] = { w = all, after = from.id }
						end
					end
				end
			end
		end
	end
	-- Alone it isn't worth its way. With everything else that's done out there it may be: the way counted once.
	local function Together(e, pool)
		local mates = {}
		for _, o in ipairs(pool) do
			local close = false
			for i, slot in ipairs(o ~= e and o.slots and o.score > 0 and e.slots or {}) do
				if e.w.stops[i].kind == "do" then
					for _, other in ipairs(o.slots) do
						if other[2].c == slot[2].c and U.Distance(other[2].x, other[2].y, slot[2].x, slot[2].y) <= TOGETHER then close = true end
					end
				end
			end
			if close then mates[#mates + 1] = o end
		end
		if #mates == 0 then return false end
		local trial = {}
		for i, s in ipairs(g.route) do
			local c = {}
			for k, v in pairs(s) do c[k] = v end
			trial[i] = c
		end
		local total, value, list = Place(trial, e.w, e.slots), e.w.value, { e }
		for _, o in ipairs(mates) do
			local from = From(o, trial)
			local extra, slots
			if from then extra, slots = Insertion(trial, o.w, from) end
			if extra and not Full(trial, o.w, slots, g.held, g.room) then
				total, value = Place(trial, o.w, slots), value + o.w.value
				o.slots, list[#list + 1] = slots, o
			end
			Breathe()
		end
		if #list < 2 or value / math.max(8, total - g.total) < floor then
			for _, o in ipairs(mates) do o.score = nil end -- (their places were tried in another list)
			return false
		end
		g.route, g.total = trial, total
		for _, o in ipairs(list) do
			for i = #pool, 1, -1 do if pool[i] == o then table.remove(pool, i) end end
		end
		for _, o in ipairs(list) do Placed(o, pool) end
		for _, o in ipairs(pool) do o.score = nil end
		return true
	end
	-- Everything of one town (or the errands) that's worth its way, the best first.
	local function Fill(pool, alone)
		while #pool > 0 and #g.works < MANY do
			round = round + 1
			-- look at all of them now and then; in between only at the ones that looked best (and any near the last one)
			for _, e in ipairs(pool) do if not e.score or e.near or round % 4 == 2 then Score(e) e.near = nil end end
			local pick
			for _ = 1, 12 do
				local top
				for i, e in ipairs(pool) do if not top or e.score > pool[top].score then top = i end end
				if pool[top].round == round then pick = top break end
				Score(pool[top])
			end
			if not pick then
				for i, e in ipairs(pool) do Score(e) if not pick or e.score > pool[pick].score then pick = i end end
			end
			local e = pool[pick]
			if not e.slots or e.score <= 0 then break end -- (the rest wants a level this list doesn't bring yet, or there's no way)
			local room = Full(g.route, e.w, e.slots, g.held, g.room)
			local forever = false
			for _, st in ipairs(not e.w.goal and not e.w.runs and e.w.stops or {}) do if st.kind == "do" and st.sec > FOREVER then forever = true end end
			if L.Say then L.Say(string.format("   %s [%d] %s: worth %d for %d s (%d s of it the way to town), %.2f against %.2f%s", alone and "errand" or "quest", e.w.q.level, e.w.q.name, e.w.value, e.extra, lead, e.score, floor * (e.w.inLog and HELD or 1), room and ", log full" or "")) end
			if room then -- the log is full there: later on the list, or on the next one
				if room > #g.route or e.hold then table.remove(pool, pick) else e.hold, e.score = room, nil end
			elseif forever then
				table.remove(pool, pick)
				g.out[#g.out + 1] = e.w
			elseif e.score >= floor * (e.w.inLog and HELD or 1) or (e.w.goal and e.extra <= DETOUR) then
				table.remove(pool, pick)
				g.total = Place(g.route, e.w, e.slots)
				Placed(e, pool)
				lead = 0 -- (the list comes by here now)
			elseif alone or not Together(e, pool) then
				table.remove(pool, pick)
				g.out[#g.out + 1] = e.w
				outs[#outs + 1] = e
			end
		end
	end
	while #hubs > 0 and #g.works < MANY and (g.total < limit or #g.works == 0) do
		-- the next town: the most to do for the way there
		local last, next_, best = g.route[#g.route].at, nil, nil
		for i, h in ipairs(hubs) do
			local score = h.value / (Travel(last, h.at) + h.inner + 60)
			if not best or score > best then next_, best = i, score end
		end
		local pool, hub = {}, table.remove(hubs, next_)
		if L.Say then L.Say(string.format("  town at %d %.0f, %.0f: %d quests, %d s into the list", hub.at.m, hub.at.mx * 100, hub.at.my * 100, #hub.works, g.total)) end
		for _, w in ipairs(hub.works) do pool[#pool + 1] = { w = w } end
		for _, e in ipairs(waiting) do e.score = nil pool[#pool + 1] = e end -- (what was a level short in the last town)
		waiting = {}
		lead = Travel(last, hub.at) * (Area(last.m) ~= zone and (g.entry or T.entry) or T.share * (1 - 1 / #hub.works))
		Fill(pool)
		lead = 0
		for _, e in ipairs(pool) do if not e.slots then waiting[#waiting + 1] = e end end
	end
	-- The errands: what a town gives that sends you out of the zone (a letter to the city, a look at the next zone, there and back for the
	-- next step of a long line). They come last, when the zone's own quests are on the list: each has to be worth its whole way, and the
	-- first one that is takes the list where it leads.
	if #hubs == 0 and g.total < limit then
		for _, e in ipairs(waiting) do e.score = nil away[#away + 1] = e end
		Fill(away, true)
	end
	-- A second look. None of these was worth
	-- its own way when its town's turn came. The list has grown since: the way out there may be on it by now for another town's quests,
	-- and then it's worth it after all. Same floor as ever, counted against the list as it stands. (ns.db.options.again = false: without.)
	if #outs > 0 and not (ns.db and ns.db.options and ns.db.options.again == false) then
		for _ = 1, 2 do
			local any = false
			for i = #outs, 1, -1 do
				local e = outs[i]
				if e and #g.works < MANY and not g.placed[e.w.q.id] then
					Score(e)
					if e.slots and (e.score >= floor * (e.w.inLog and HELD or 1) or (e.w.goal and e.extra <= DETOUR)) and not Full(g.route, e.w, e.slots, g.held, g.room) then
						if L.Say then L.Say(string.format("   second look: [%d] %s is worth it now: %d for %d s, %.2f against %.2f", e.w.q.level, e.w.q.name, e.w.value, e.extra, e.score, floor * (e.w.inLog and HELD or 1))) end
						table.remove(outs, i)
						for k = #g.out, 1, -1 do if g.out[k] == e.w then table.remove(g.out, k) end end
						g.total = Place(g.route, e.w, e.slots)
						e.w.again, any = true, true
						local more = {}
						Placed(e, more)
						if #more > 0 then Fill(more, true) end
					end
				end
			end
			if not any then break end
		end
	end
end

-- The list as a plan (what Assemble hands back).
local function Listed(g, zone)
	if #g.works == 0 then return nil end
	local route, total = Improve(g.route, g.works, g.total, g.tied)
	-- what's between one long way and the next is looked at once more as a whole, the way it came out in the end: under the floor, and it goes
	local works = g.works
	if not S.only then route, works, total = Trips(route, works, total, S.style.floor or FLOOR) end
	route, works, total = L.Unride(route, works, total)
	g.works = works
	if #g.works == 0 then return nil end
	route, total = Early(route, total)
	local early
	route, total, early = L.AtOnce(route, total, g.held, g.room)
	local xp, fight, count = 0, 0, {}
	for _, w in ipairs(g.works) do xp, fight = xp + w.xp, fight + (w.fight or 0) end
	for _, s in ipairs(route) do
		local a = s.q and Area(s.at.m)
		if a then count[a] = (count[a] or 0) + 1 end
	end
	local home, most = zone, 0
	for m, n in pairs(count) do if n > most or (n == most and m < home) then home, most = m, n end end
	if (count[zone] or 0) >= 0.4 * (#route - 1) then home = zone end
	local rested = math.min(fight, S.rested)
	local quests = 0
	for _, w in ipairs(g.works) do if not w.behind then quests = quests + 1 end end
	local plan = { zone = home, seed = zone, xp = math.floor(xp), kills = math.floor(fight + rested), seconds = total, quests = quests, works = g.works,
		travel = route[2] and route[2].travel or 0, leg = route[2] and route[2].leg, level = S.level, towns = true, early = early }
	table.remove(route, 1)
	plan.stops, plan.total = route, #route
	plan.rate = total > 0 and (plan.xp + plan.kills) / total * 3600 or 0
	plan.score = total > 0 and (plan.xp + plan.kills) / total or 0
	return plan
end

-- Where to: you stay in the zone you're in while it has anything for you. When it's done, the zone that has the most for your level for the
-- time it takes, the way there and back counted and something on top for moving at all, so three quests next door don't beat a whole
-- zone a boat away. A list is filled up to its time: the last of this zone, then the first towns of the next one.
function L.ByTown(horizon, fixed)
	local all, left = Candidates()
	local here = Area(S.here.m)
	local areas, zones = {}, {}
	local function Zone(a)
		local z = areas[a]
		if not z then
			z = { zone = a, n = 0, value = 0, time = 0, later = 0, laterTime = 0, parts = {}, errands = {} }
			areas[a], zones[#zones + 1] = z, z
		end
		return z
	end
	for _, w in ipairs(all) do
		local had = {}
		local function In(a)
			if had[a] then return end
			had[a] = true
			local part = Part(w, a, here)
			if not part then return end
			local z = Zone(a)
			z.parts[#z.parts + 1] = part
			if not part.gate and (part.inLog or (part.q.min or 1) <= S.level) then z.n, z.value, z.time = z.n + 1, z.value + part.value, z.time + part.inner
			else z.later, z.laterTime = z.later + part.value, z.laterTime + part.inner end
		end
		if w.runs then In(Area(w.zone)) else
			for _, s in ipairs(w.stops) do
				if s.kind ~= "get" and s.kind ~= "buy" then for _, p in ipairs(s.places) do In(Area(p.m)) end end
			end
			-- what a town gives that's all done somewhere else: one of its zone's errands
			local first = w.stops[1]
			local home = first.kind == "get" and Area(first.places[1].m)
			if home and not had[home] then
				local z = Zone(home)
				z.errands[#z.errands + 1] = w
			end
		end
		Breathe()
	end
	-- Where you are: the zone you stand in, when it has a handful for you; else the zone your list is about, while that has (you went to
	-- town, you're on a boat); else where you stand.
	local cur, stay = fixed and Area(fixed) or here, S.stay and Area(S.stay)
	if not fixed and stay and stay ~= here and areas[stay] and areas[stay].n >= T.many - 1 and not (areas[here] and areas[here].n >= T.many) then cur = stay end
	local g, first = Grower(), nil
	-- An errand is worth a thought when it comes back to the zone, or leads to a zone that's worth going to anyway.
	g.leads = function(w, zone)
		local to = Area(w.stops[#w.stops].places[1].m)
		return to == zone or (areas[to] and areas[to].n >= T.many - 1) or false
	end
	if areas[cur] then
		g.entry = fixed and 1 or nil -- (your own choice of zone: the way there isn't held against it)
		Settle(g, cur, areas[cur].parts, horizon, areas[cur].errands)
		g.entry = nil
		if #g.works > 0 then first = cur end
	end
	-- the other zones, from where the list is by now
	local from = #g.route > 1 and { at = g.route[#g.route].at } or { at = S.here, home = S.home }
	for _, z in ipairs(zones) do
		local at, most
		for _, h in ipairs(Towns(z.parts)) do if not most or h.value > most then at, most = h.at, h.value end end
		z.trip = at and Area(from.at.m) ~= z.zone and (Leave(from, at)) or 0
		z.far = at and at.c ~= from.at.c or nil
		z.score = z.n > 0 and (z.value + T.soon * z.later) / (2 * z.trip + z.time + T.soon * z.laterTime + T.move) * (at.c ~= from.at.c and T.sea or 1) or 0
	end
	table.sort(zones, function(a, b)
		if (a.zone == cur) ~= (b.zone == cur) then return a.zone == cur end
		if a.score ~= b.score then return a.score > b.score end
		return a.zone < b.zone
	end)
	local out = {}
	local nextOne
	if not fixed and g.total < horizon * 0.5 then
		-- (a zone with a handful: only when no zone has more; a road worked out ahead kills for a level instead)
		for _, least in ipairs({ T.many, S.ahead and T.many or T.few }) do
			for _, z in ipairs(zones) do
				-- (in a starting zone nobody crosses a sea or the sky for a second zone: a level 1 Skyborne of the Horde had Camp Narache,
				-- 15 minutes by skyship, as stop 6. What the zone opens next is on the list after this one.)
				if z.zone ~= cur and z.n >= least and not nextOne and not (z.far and S.level < 10 and #g.works > 0) then
					local before = #g.works
					for i = 1, before do -- (what was begun here and ends there)
						local w = g.works[i]
						local rest = w.open and w.of and not w.behind and Rest(w, z.zone)
						if rest then z.parts[#z.parts + 1] = rest end
					end
					Settle(g, z.zone, z.parts, horizon, z.errands)
					if #g.works > before then nextOne, first = z.zone, first or z.zone end
				end
			end
		end
		-- Nothing at all, anywhere, that's worth its way: in the game you still get a list, the best zone there is, whatever the way.
		-- (A road worked out ahead kills for a level instead.)
		if #g.works == 0 and not S.ahead then
			g.entry = 1
			for _, z in ipairs(zones) do
				if z.zone ~= cur and z.n >= T.few and not nextOne then
					Settle(g, z.zone, z.parts, horizon, z.errands)
					if #g.works > 0 then nextOne, first = z.zone, z.zone end
				end
			end
			g.entry = nil
		end
	end
	local p = Listed(g, first)
	if p then
		if fixed then p.zone = Area(fixed) end
		p.left_ = g.out
		out[1] = p
	end
	-- the zones next best, to choose from (Switch it up). Not when a road is worked out ahead.
	for _, z in ipairs(not fixed and not S.ahead and p and zones or {}) do
		if #out >= 3 then break end
		if z.zone ~= cur and z.zone ~= nextOne and z.zone ~= p.zone and z.n > 0 then
			local o = Grower()
			o.entry = 1
			Settle(o, z.zone, z.parts, horizon, z.errands)
			local q = Listed(o, z.zone)
			if q then
				q.zone, q.score = z.zone, math.min(q.score, p.score * 0.99)
				out[#out + 1] = q
			end
		end
	end
	return out, left, all, zones
end
end

-- Every zone worth a look, best loop each, best first. fixed: only this zone.
local function Compare(horizon, fixed)
	if S.style.hubs and not S.only then return L.ByTown(horizon, fixed) end
	local all, left = Candidates()
	local worth, zones = {}, {}
	if S.only then -- straight for a goal: its next step first, and whatever is on the way
		local anchor
		for _, w in ipairs(all) do if w.goal and (not anchor or Travel(S.here, w.first) < Travel(S.here, anchor.first)) then anchor = w end end
		local p = anchor and Assemble(anchor.zone, all, horizon, anchor)
		if p then p.score, p.goal = 1, S.only end
		return p and { p } or {}, left, all
	end
	local pick = all
	if fixed then -- a zone you chose: its own quests, and what you carry that ends there
		pick = {}
		for _, w in ipairs(all) do
			local last = w.stops[#w.stops].places[1]
			if w.zone == fixed or (w.inLog and last.m == fixed) then pick[#pick + 1] = w end
		end
	end
	S.carry = {}
	for _, w in ipairs(pick) do
		if w.inLog then S.carry[w.zone] = (S.carry[w.zone] or 0) + 1 end
		local z = worth[w.zone] or { zone = w.zone, n = 0, value = 0 }
		if not worth[w.zone] then worth[w.zone] = z zones[#zones + 1] = z end
		z.n = z.n + 1
		if z.n <= 14 then z.value = z.value + w.value * (w.inLog and 1.5 or 1) end
	end
	-- a zone far away has to be worth the trip
	for _, z in ipairs(zones) do
		for _, w in ipairs(all) do
			if w.zone == z.zone then
				z.value = z.value * horizon / (horizon + (Leave({ at = S.here, home = S.home }, w.first)))
				break
			end
		end
	end
	table.sort(zones, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.zone < b.zone end)
	local usual = math.max((L.Usual() or 0) / 3600 * 0.6, KILLING * KillPay())
	local out, had = {}, {}
	for i, z in ipairs(zones) do
		if (fixed and z.zone == fixed) or (not fixed and i <= ZONES) then
			local p = Assemble(z.zone, pick, horizon)
			if p and #p.stops > 0 then
				if fixed then p.zone = fixed end
				-- a short loop leaves time over: count that as killing on the side, so five good minutes don't beat two good hours
				-- (and a goal on the way counts here as it did while the loop was built)
				local goals = 0
				for _, w in ipairs(p.works) do if w.goal then goals = goals + Needs(S.level) * 0.05 end end
				p.score = (p.xp + p.kills + goals + math.max(0, horizon - p.seconds) * usual) / math.max(horizon, p.seconds)
				-- no hopping back and forth over a few percent, and not away from quests you're in the middle of
				if S.stay == p.zone then p.score = p.score * (S.ahead and 1.3 or 1.12 + 0.04 * math.min(5, S.carry[p.zone] or 0)) end
				if not had[p.zone] or p.score > had[p.zone].score then had[p.zone] = p end
			end
		end
	end
	for _, p in pairs(had) do out[#out + 1] = p end
	table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.zone < b.zone end)
	return out, left, all, zones
end

local function Begin()
	local pMap, px, py = ns.GetPlayerMapPos()
	masters, worldOf, boats = nil, {}, nil
	local here = pMap and px and World(pMap, px, py)
	if not here then return nil end
	local loop = ns.char.loop or {}
	S = { style = L.Style(), wanted = {}, level = ns.PlayerLevel(), xp = Num(UnitXP and UnitXP("player")) or 0, rested = Num(GetXPExhaustion and GetXPExhaustion()) or 0,
		group = L.Group(), done = {}, here = here, log = LogIDs(), held = {}, works = {}, speed = L.Speed(), kill = L.KillTime(), stay = loop.on and loop.zone or nil }
	for _, id in ipairs(S.log) do S.held[id] = true end
	S.home, S.homeName = Home()
	if S.home and not ns.Party.OneHome(S.homeName) then S.home = nil end -- (one of you hearthing away is no loop for two)
	S.room = ns.Shop and ns.Shop.Room() -- in your bags
	-- what quests may cost at the auction house, all in all
	local money = Num(GetMoney and GetMoney()) or 0
	S.purse = money * (S.level >= 34 and S.level < 42 and money < 1000000 and 0.08 or 0.15)
	LoadSkips()
	return S
end

-- A plan for all of you: what any of you holds, and a level in between (the lowest one has to survive there).
local function WithTeam()
	local team = ns.Party.Team()
	if #team == 0 then return end
	S.team, S.mine, S.own = team, S.held, S.level
	local held, log, low, sum, more = {}, {}, S.level, S.level, {}
	for _, id in ipairs(S.log) do held[id] = true log[#log + 1] = id end
	for _, m in ipairs(team) do
		low, sum = math.min(low, m.level), sum + m.level
		for id in pairs(m.log) do if not held[id] then held[id] = true more[#more + 1] = id end end
	end
	table.sort(more)
	for _, id in ipairs(more) do log[#log + 1] = id end
	S.held, S.log, S.level = held, log, math.min(math.floor(sum / (#team + 1)), low + 3)
end

-- The quests a list of stops is about: { work }, each once.
local function Works(p)
	local out, seen = {}, {}
	for _, s in ipairs(p.stops) do
		if s.work and not s.work.errand and not seen[s.work] then seen[s.work] = true out[#out + 1] = s.work end
	end
	return out
end

-- Seconds a quest takes `people` of you, once you're there: the fighting and gathering of everything it still needs.
function L.Estimate(q, people)
	local before = S
	S = { level = ns.PlayerLevel(), group = people, kill = L.KillTime(), done = {}, held = {}, works = {}, wanted = {} }
	local sum = 0
	local how = Missing(q, ns.OnQuest(q.id) and Objectives(q.id) or {}, {}, ns.OnQuest(q.id))
	for i, part in ipairs(q.parts) do
		local p = how[i]
		if not (p and p.done) then sum = sum + Seconds(part, p and p.left or 1, q) + 40 end
	end
	local slack = L.Slack()
	S = before
	return sum > 0 and sum * slack or nil
end

-- Plan from where you stand: the best zone, the zone `fixed`, or straight for the goal `only`. Returns { zone, stops, xp,
-- kills, seconds, rate, quests, others = { plan }, zones = { { zone, n } }, left = { { q, why } } } or nil and why.
-- keep: the list you're on and staying on; `left` is then what your log holds that isn't in that one.
function L.Build(minutes, fixed, only, keep)
	clock = debugprofilestop and debugprofilestop()
	if not ns.QuestLines then return nil, "There's no quest data for your side yet." end
	if not Begin() then return nil, "The game can't say where you are right now." end
	WithTeam()
	minutes = minutes or math.min(S.style.ahead, 20 + 13 * S.level)
	S.wanted, S.only = ns.Goals.Wanted(only), only
	S.ways = ns.Ways and ns.Ways.Load(S.here.c, coroutine.running() and coroutine.yield or nil) and true or nil
	local slack = L.Slack()
	local plans, left, all, zones = Compare(minutes * 60 / slack, fixed)
	local plan = plans[1]
	if not plan then
		if only then return nil, "goal" end
		return nil, fixed and "Nothing left for you in this zone." or "No quest data fits your level here. Kill your way up a level, or pick up quests by hand."
	end
	for _, p in ipairs(plans) do p.seconds, p.rate, p.slack = p.seconds * slack, p.rate / slack, slack end
	if S.team then -- (what only the others hold isn't left out of yours)
		local own, keys = {}, {}
		for _, l in ipairs(left) do if S.mine[l.q.id] then own[#own + 1] = l end end
		left = own
		plan.team = { ns.Party.Me() }
		for i, m in ipairs(S.team) do plan.team[i + 1], keys[i] = m.key, m.key end
		table.sort(keys)
		plan.teamKeys = table.concat(keys, ",")
	end
	plan.others, plan.left, plan.at, plan.minutes, plan.fixed, plan.group, plan.zones, plan.style = {}, left, time(), minutes, fixed, S.group, zones, S.style.key
	plan.here = { c = S.here.c, x = S.here.x, y = S.here.y, level = ns.PlayerLevel(), log = #S.log }
	for i = 2, #plans do plan.others[#plan.others + 1] = plans[i] end
	-- what you hold that isn't part of it: where it's waiting
	local used = {}
	for _, w in ipairs(keep and Works(keep) or plan.works) do
		used[w.q.id] = true
		for _, q in ipairs(w.runs or {}) do used[q.id] = true end
	end
	for i = #left, 1, -1 do if left[i].why == "after" and used[left[i].q.id] then table.remove(left, i) end end
	for _, w in ipairs(all) do
		if w.inLog and not used[w.q.id] and (w.runs or (S.mine or S.held)[w.q.id]) then
			for _, q in ipairs(w.runs and w.buys and w.runs or { w.q }) do
				if not used[q.id] then left[#left + 1] = { q = q, why = w.buys and "buy" or "later", zone = w.zone, sec = w.inner, cost = w.cost } end
			end
		end
	end
	-- For the record (Core/Recorder.lua, the record of lists): what the people around you give that isn't on it, and why. { { quest, why } }
	if ns.ListLog and ns.ListLog.On() then
		plan.near = {}
		for level = S.level - math.max(7, S.style.low), S.level + 5 do -- (a little below what the list looks at, too: "level" says why)
			for _, id in ipairs(ns.Quests.AtLevel(level)) do
				local q = not used[id] and not S.held[id] and #plan.near < 40 and ns.Quests.Get(id)
				local at = q and q.giver and q.giver.m == S.here.m and World(q.giver.m, q.giver.x, q.giver.y)
				if at and at.c == S.here.c and U.Distance(at.x, at.y, S.here.x, S.here.y) <= 400 and Open(id) then
					local w = S.works[id]
					plan.near[#plan.near + 1] = { id, L.IsSkipped(id) and "skipped" or TooHard(q) and "elite" or w == nil and "level" or w.why or w.rides and "company" or "walk" }
				end
			end
		end
	end
	return plan
end

------------------------------------------------------------------------
-- The road to 60: the same choice over and over, each time from where the last loop ends
------------------------------------------------------------------------
-- until the next level brings new ones: the ones on the Gold page, so it pays in coin too.
-- The town trip (Core/Trip.lua): stops with an order between some of them and a choice of places for most, and the quickest way
-- through all of them, looked for exactly (there are never many).
function L.BuildTrip(list)
	clock = debugprofilestop and debugprofilestop()
	if not Begin() then return nil, "The game can't say where you are right now." end
	S.ways = ns.Ways and ns.Ways.Load(S.here.c, coroutine.running() and coroutine.yield or nil) and true or nil
	local nodes, number, later, anchors = {}, {}, {}, { S.here }
	for _, e in ipairs(list) do
		if e.follow then later[#later + 1] = e
		else
			local places = {}
			for _, a in ipairs(e.at) do
				local w = World(a.m, a.x, a.y)
				if w then w.who = a.name places[#places + 1] = w end
			end
			if #places > 0 and #nodes < 11 then
				nodes[#nodes + 1] = { e = e, places = places }
				number[e.key] = #nodes
				if #places <= 2 then for _, w in ipairs(places) do anchors[#anchors + 1] = w end end
			end
		end
	end
	-- of many places only the ones next to somewhere you have to be anyway
	for _, n in ipairs(nodes) do
		if #n.places > 3 then
			local keep, had = {}, {}
			for _, a in ipairs(anchors) do
				local best, bestD
				for _, w in ipairs(n.places) do
					if w.c == a.c then
						local d = U.Distance(w.x, w.y, a.x, a.y)
						if not bestD or d < bestD then best, bestD = w, d end
					end
				end
				if best and not had[best] then had[best] = true keep[#keep + 1] = best end
			end
			if #keep > 0 then n.places = keep end
		end
		n.first = 0
		for _, k in ipairs(n.e.needs or {}) do if number[k] then n.first = n.first + 2 ^ (number[k] - 1) end end
	end
	-- best[set of stops behind you][the one you're at] = { seconds, place before it }
	local start = { at = S.here, home = S.home }
	local function Within_(set, bits) -- every bit of `bits` in `set`?
		while bits > 0 do
			if bits % 2 == 1 and set % 2 == 0 then return false end
			bits, set = math.floor(bits / 2), math.floor(set / 2)
		end
		return true
	end
	local full = 2 ^ #nodes - 1
	local best = { [0] = { { t = 0 } } }
	for set = 0, full - 1 do
		for _, from_ in ipairs(best[set] or {}) do
			for i, n in ipairs(nodes) do
				local bit = 2 ^ (i - 1)
				if math.floor(set / bit) % 2 == 0 and Within_(set, n.first) then
					local into = best[set + bit] or {}
					best[set + bit] = into
					for _, w in ipairs(n.places) do
						local t = from_.t + (from_.at and Travel(from_.at, w) or not from_.at and (Leave(start, w)) or 0) + n.e.sec
						local old
						for _, o in ipairs(into) do if o.at == w and o.i == i then old = o end end
						if not old then into[#into + 1] = { t = t, at = w, i = i, was = from_ }
						elseif t < old.t then old.t, old.was = t, from_ end
					end
					Breathe()
				end
			end
		end
	end
	local last
	for _, o in ipairs(best[full] or {}) do if not last or o.t < last.t then last = o end end
	local route = {}
	while last and last.i do table.insert(route, 1, { at = last.at, e = nodes[last.i].e }) last = last.was end
	table.insert(route, 1, { at = S.here, home = S.home, sec = 0, travel = 0 })
	-- what you do right where you are: after the stop it hangs on, or as soon as you have everything for it
	for _, e in ipairs(later) do
		local after = 1
		for i, r in ipairs(route) do
			if r.e then
				if r.e.key == e.follow or r.e.follow == e.follow and e.follow ~= "" then after = math.max(after, i) end
				for _, k in ipairs(e.needs or {}) do if r.e.key == k then after = math.max(after, i) end end
			end
		end
		local a = route[after].at
		table.insert(route, after + 1, { at = { c = a.c, x = a.x, y = a.y, m = a.m, mx = a.mx, my = a.my }, e = e })
	end
	for i = 2, #route do
		local e, r = route[i].e, route[i]
		r.kind, r.sec, r.travel, r.e = "town", e.sec, 0, nil
		r.q, r.work = { id = ns.Errands.Number(e.key), name = e.title, level = S.level, parts = {} }, { xp = 0, fight = 0, errand = e }
	end
	local total = Retime(route)
	table.remove(route, 1)
	if #route == 0 then return nil, "Nothing to do in town right now." end
	return { trip = true, zone = route[1].at.m, seed = route[1].at.m, xp = 0, kills = 0, quests = 0, rate = 0, seconds = total, total = #route, stops = route, works = {}, others = {}, left = {}, zones = {},
		travel = route[1].travel, leg = route[1].leg, level = S.level, at = time(), group = S.group, style = S.style.key, slack = 1, here = { c = S.here.c, x = S.here.x, y = S.here.y, level = ns.PlayerLevel(), log = #S.log } }
end

local function Camp()
	local side, best, bestScore = UnitFactionGroup and UnitFactionGroup("player")
	for _, s in ipairs(ns.GoldSpots or {}) do
		if s[4] >= S.level - 4 and s[5] <= S.level + 1 and s[5] >= S.level - 2 and (not s.side or s.side == side) then
			local at = World(s[1], s[2] / 100, s[3] / 100)
			local t = at and Travel(S.here, at)
			if t then
				local score = t + math.max(0, 18 - s[6]) * 40 + math.abs((s[4] + s[5]) / 2 - S.level) * 90
				if not best or score < bestScore then best, bestScore = { spot = s, at = at, travel = t }, score end
			end
		end
	end
	return best
end

-- { { zone, from, to, seconds, quests, xp, camp } }, planned ahead. Slow: run it in the background (L.MakeRoad).
function L.BuildRoad(legMinutes)
	clock = debugprofilestop and debugprofilestop()
	if not (ns.QuestLines and Begin()) then return nil end
	local out, slack = {}, L.Slack()
	local horizon = (legMinutes or 200) * 60
	S.home, S.group, S.style = nil, 1, L.STYLES[1]
	for _ = 1, 80 do
		if S.level >= 60 then break end
		local plans = Compare(horizon)
		local p = plans[1]
		local pay = p and p.seconds >= 60 and (p.xp + p.kills) / p.seconds or 0
		local camp = pay < KillPay() and Camp()
		if camp then -- a level at the camp, then look again
			local xp = math.floor(Needs(S.level) - S.xp)
			local seconds = (camp.travel + xp / KillPay()) * slack
			local last = out[#out]
			if last and last.camp and last.zone == camp.spot[1] then
				last.to, last.seconds, last.xp = S.level + 1, last.seconds + seconds, last.xp + xp
			else
				out[#out + 1] = { zone = camp.spot[1], from = S.level, to = S.level + 1, seconds = seconds, quests = 0, xp = xp, camp = (camp.spot[8]:match("^[^,]+")), x = camp.spot[2], y = camp.spot[3] }
			end
			S.level, S.xp, S.here, S.works, S.rested, S.ahead = S.level + 1, 0, camp.at, {}, 0, true
			Breathe()
		elseif not p or p.seconds < 60 then break
		else
		local before = S.level
		S.xp = S.xp + p.xp + p.kills
		while S.level < 60 and S.xp >= Needs(S.level) do S.xp, S.level = S.xp - Needs(S.level), S.level + 1 end
		for _, w in ipairs(p.works) do S.done[w.q.id] = true end
		S.wanted = {}
		S.here = p.stops[#p.stops].at
		S.rested, S.stay, S.works, S.ahead = 0, p.zone, {}, true
		local last = out[#out]
		if last and last.zone == p.zone and not last.camp then
			last.to, last.seconds, last.quests, last.xp = S.level, last.seconds + p.seconds * slack, last.quests + p.quests, last.xp + p.xp + p.kills
		else
			out[#out + 1] = { zone = p.zone, from = before, to = S.level, seconds = p.seconds * slack, quests = p.quests, xp = p.xp + p.kills }
		end
		if #plans[1].stops == 0 then break end
		end
	end
	ns.Quests.Free()
	return out
end

-- The planner's own sums, for the main road: tools/roadgen.lua works it out offline with them (Data/Roads.lua), Core/Road.lua turns its steps
-- back into stops. State(s) puts another picture of you in the planner's place; Paths() asks again who the nearest flight master is.
L.Inner = {
	Begin = Begin, Compare = Compare, Work = Work, Travel = Travel, Leave = Leave, World = World, Retime = Retime, KillPay = KillPay, MobXP = MobXP,
	Needs = Needs, PartRisk = PartRisk, TooHard = TooHard, Camp = Camp, Candidates = Candidates, Insertion = Insertion, Place = Place, Area = L.Area,
	State = function(s) if s ~= nil then S = s end return S end,
	Paths = function() masters = nil for _, w in pairs(worldOf) do if w then w.fm, w.fd = nil, nil end end end,
}

------------------------------------------------------------------------
-- Following it
------------------------------------------------------------------------
local plan, why, building
local Check, Errands, Changed
function L.Plan() return plan, why, building end
function L.On() return ns.char and ns.char.loop and ns.char.loop.on and true or false end
function L.Style()
	for _, s in ipairs(L.STYLES) do if ns.char and ns.char.guide == s.key then return s end end
	return L.STYLES[1]
end

------------------------------------------------------------------------
-- Staying on track. The list is kept with the character as you
-- go, so after a logout or a reload you're on the same stop, with the same ones after it.
------------------------------------------------------------------------
local loaded, readyAt = false, 0 -- the quest log is in, and when you logged in
-- Right after you log in the quest log is empty for a moment: that isn't you dropping everything. And so it is behind a loading screen
--


local LogLoaded
do
	local SETTLE, STUCK = 5, 120 -- seconds after a loading screen before the log counts; and how long one is believed to be up
	local awayAt, backAt = nil, -1000
	function LogLoaded()
		if not loaded then
			local r = ns.char.loopList
			loaded = not (r and (r.held or 0) > 0) or #LogIDs() > 0 or GetTime() - readyAt > 30
		end
		if awayAt and GetTime() - awayAt < STUCK then return false end
		return loaded and GetTime() - backAt >= SETTLE
	end
	L.LogLoaded = LogLoaded
	local function Away() awayAt = GetTime() end
	local function Back() if awayAt then awayAt, backAt = nil, GetTime() end end
	ns:On("LOADING_SCREEN_ENABLED", Away)
	ns:On("PLAYER_LEAVING_WORLD", Away)
	ns:On("LOADING_SCREEN_DISABLED", Back)
	ns:On("PLAYER_ENTERING_WORLD", Back)
	function L.LogReset() awayAt, backAt = nil, -1000 end -- tests
end
local FORMAT = 2 -- (2: lists from before v0.54.1 flew where you have no path, or began in the air)
L.FORMAT = FORMAT
local KEPT = { "zone", "seed", "xp", "kills", "seconds", "quests", "total", "rate", "level", "at", "minutes", "fixed", "goal", "style", "group", "slack", "team", "teamKeys", "host" }

-- A list as plain numbers and words: for the saved file, and for the others in the party.
function L.ListOut(p)
	local r = { format = FORMAT, version = ns.version, held = #LogIDs(), stops = {}, works = {} }
	for _, k in ipairs(KEPT) do r[k] = p[k] end
	local number = {}
	for _, w in ipairs(Works(p)) do
		local runs
		for _, q in ipairs(w.runs or {}) do runs = runs or {} runs[#runs + 1] = q.id end
		r.works[#r.works + 1] = { q = w.q.id, name = w.q.name, xp = w.xp, fight = w.fight and math.floor(w.fight) or nil, opens = w.opens, goal = w.goal and w.goal.key or nil, runs = runs, cost = w.cost }
		number[w] = #r.works
	end
	-- (town stops are looked up again: what you need by then may be something else)
	local function Goods(s)
		local list
		for _, g in ipairs(s.goods or {}) do list = list or {} list[#list + 1] = { g.id, g.count, math.floor(g.each), g.quest } end
		return list
	end
	for _, s in ipairs(p.stops) do if s.kind ~= "town" then
		local part
		for i, o in ipairs(s.q.parts or {}) do if o == s.part then part = i end end
		r.stops[#r.stops + 1] = { k = s.kind, q = s.q.id, n = s.q.name, m = s.at.m, x = s.at.mx, y = s.at.my, s = math.floor(s.sec or 0), t = math.floor(s.travel or 0), p = part, w = number[s.work],
			text = s.text, left = s.left, f = s.full, leg = s.leg and { kind = s.leg.kind, from = s.leg.from, to = s.leg.to, by = s.leg.by, stay = s.leg.stay } or nil, g = Goods(s), who = s.who }
	end end
	return r
end
local function Save()
	if ns.char then ns.char.loopList = L.On() and plan and plan.stops[1] and L.ListOut(plan) or nil end
end

-- Time to each stop, counted from where you stand now.
local function FromHere(p)
	if not Begin() then return end
	local route = { { at = S.here, home = S.home, sec = 0, travel = 0 } }
	for _, s in ipairs(p.stops) do s.home = nil route[#route + 1] = s end
	p.seconds = Retime(route) * (p.slack or 1)
	p.travel, p.leg = p.stops[1].travel, p.stops[1].leg
end

-- And back into a plan, or nil when there's nothing in it.
local function ListIn(r)
	if not (type(r) == "table" and r.format == FORMAT and type(r.stops) == "table" and type(r.works) == "table") then return nil end
	local function Quest(id, name)
		if id <= SHOPPING then return { id = id, name = name or "Auction house", level = r.level, parts = {} } end
		if id < 0 then
			local d = ns.Doors and ns.Doors[-id]
			return { id = id, name = d and d[1] or name or "Dungeon", level = r.level, parts = {}, door = -id }
		end
		return ns.Quests.Get(id) or { id = id, name = name or ns.QuestTitle(id), level = r.level or ns.PlayerLevel(), parts = {}, xp = 0 }
	end
	local works, stops = {}, {}
	for i, w in ipairs(r.works) do
		local runs
		for _, id in ipairs(w.runs or {}) do runs = runs or {} runs[#runs + 1] = Quest(id) end
		works[i] = { q = Quest(w.q, w.name), xp = w.xp or 0, fight = w.fight or 0, opens = w.opens or 0, goal = w.goal and ns.Goals.ByKey(w.goal) or nil, runs = runs, cost = w.cost, buys = w.cost and true or nil }
	end
	for _, s in ipairs(r.stops) do
		local at, w = World(s.m, s.x, s.y), works[s.w]
		if at and w then
			local q = s.q == w.q.id and w.q or Quest(s.q, s.n)
			local goods
			for _, g in ipairs(s.g or {}) do goods = goods or {} goods[#goods + 1] = { id = g[1], count = g[2], each = g[3], quest = g[4] } end
			-- (a list from before v0.50.1 may still hand one in to its giver that's really handed in inside a dungeon)
			local wrong = not w.runs and (s.k == "get" or s.k == "hand") and q.giver and not q.taker
			if not wrong then stops[#stops + 1] = { at = at, kind = s.k, sec = s.s or 0, travel = s.t or 0, leg = s.leg, part = s.p and q.parts[s.p] or nil, text = s.text, left = s.left, full = s.f, q = q, work = w, goods = goods, who = s.who } end
		end
	end
	if #stops == 0 then return nil end
	local p = { stops = stops, works = works, others = {}, left = {}, zones = {} }
	for _, k in ipairs(KEPT) do p[k] = r[k] end
	p.rate, p.xp, p.kills, p.quests, p.seconds = p.rate or 0, p.xp or 0, p.kills or 0, p.quests or #works, p.seconds or 0
	return p
end

local stray = {} -- the stop you're on, and how close to it you've been (L.Astray)

-- The list you were on when you logged out. true when there was one.
function L.Restore()
	local p = ListIn(ns.char.loopList)
	if not p then return false end
	-- After an update the new rules count at once.

	if ns.char.loopList.version ~= ns.version and Begin() then
		local out, keep = {}, {}
		for _, s in ipairs(p.stops) do
			local id = s.q.id
			if id > 0 and out[id] == nil then
				local _, no = nil, nil
				if not s.work.runs then _, no = Work(id) end
				out[id] = no == "danger" or no == "water" or no == "died"
			end
			if not out[id] then keep[#keep + 1] = s end
		end
		if #keep == 0 then return false end
		p.stops = keep
	end
	loaded, readyAt = false, GetTime()
	stray.stop, stray.saved = nil, p.stops[1].travel -- (how far off it was when you were sent there)
	FromHere(p)
	plan, why = p, nil
	ns.After(9, function() if L.On() and plan == p and Errands(p) then Changed() end end)
	return true
end

-- A new list never pulls you off what you're doing: the stop you were on stays first.
local function Hold(p, was)
	local first = was and was.stops[1]
	if not (first and p and p.stops[1]) or p.goal ~= was.goal or p.fixed ~= was.fixed then return end
	local hubs, behind = L.Hubs(nil, p), {}
	for n, h in ipairs(hubs) do
		for _, s in ipairs(h.acts) do
			if s.kind == first.kind and s.q.id == first.q.id and (s.part and s.part.name) == (first.part and first.part.name) then
				if (n == 1 and h.acts[1] == s) or behind[s.q.id] then return end -- (or something has to come before it now)
				local stops, here = { s }, { [s] = true }
				for _, o in ipairs(h.acts) do if o ~= s and not behind[o.q.id] then stops[#stops + 1] = o here[o] = true end end
				for _, o in ipairs(p.stops) do if not here[o] then stops[#stops + 1] = o end end
				local fresh = p.stops
				FromHere(p)
				local near, free = p.stops[1].travel or 0, p.seconds or 0
				p.stops = stops
				FromHere(p)
				-- Unless you've gone somewhere else meanwhile, and the new list starts right where you are. Or you haven't really set off yet, and
				-- the new order is quicker.
				local togo, was = p.stops[1].travel or 0, first.travel or 0
				local off = togo < was * 0.6 or togo < 30
				if togo > math.max(240, near * 2 + 60) or (p.seconds or 0) - free > (off and 300 or 90) then p.stops = fresh FromHere(p) end
				return
			end
		end
		for _, s in ipairs(h.acts) do behind[s.q.id] = true end
	end
end

-- You went your own way: the stop you're on is minutes further off than it was, and others of the loop are close by. Then it goes
-- on from where you are.

function L.Astray()
	local s = L.On() and plan and plan.stops[1]
	if not s or building or ns.Party.Follows() or ns.Party.Shared() or (ns.Gold and ns.Gold.On()) or (InCombatLockdown and InCombatLockdown())
		or (UnitOnTaxi and UnitOnTaxi("player")) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return false end
	if not Begin() then return false end
	local t = Leave({ at = S.here, home = S.home }, s.at)
	if stray.stop ~= s then stray.stop, stray.best = s, math.min(t, stray.saved or t) stray.saved = nil end
	stray.best = math.min(stray.best, t)
	if t < math.max(240, stray.best + 150) then return false end
	local before = {}
	for i, o in ipairs(plan.stops) do
		if i > 1 and o.kind ~= "town" and not before[o.q.id] and Travel(S.here, o.at) < t * 0.5 then
			stray.stop = nil
			L.because = "went another way"
			L.Make(function(p)
				if p and p.stops[1] then ns.Notify("Your loop goes on from here", "You went another way, so what's close by comes first now.", "Interface\\Icons\\INV_Misc_Map_01", "quests") end
			end)
			return true
		end
		before[o.q.id] = true
	end
	return false
end

-- How much of a stop is still in front of you: 2 of 10 to go is a fifth of its time and of its kills.
local function Share(s) return s.full and s.left and s.full > 0 and math.min(1, math.max(0, s.left / s.full)) or 1 end
-- The stops a work's kills are spread over.
local function Parts(p)
	local parts = {}
	for _, s in ipairs(p.stops) do if s.work and (s.kind == "do" or s.kind == "run") then parts[s.work] = (parts[s.work] or 0) + 1 end end
	return parts
end

-- What's still ahead: quests, their XP, kill XP (rested counted) and seconds.
function L.Ahead(p)
	p = p or plan
	if not p then return nil end
	local a = { quests = 0, xp = 0, kills = 0, seconds = 0 }
	for _, w in ipairs(Works(p)) do a.quests, a.xp = a.quests + (w.runs and #w.runs or 1), a.xp + (w.xp or 0) end
	local parts = Parts(p)
	for _, s in ipairs(p.stops) do
		a.seconds = a.seconds + (s.travel or 0) + (s.sec or 0) * Share(s)
		if (s.kind == "do" or s.kind == "run") and parts[s.work] then a.kills = a.kills + (s.work.fight or 0) / parts[s.work] * Share(s) end
	end
	a.kills = math.floor(a.kills + math.min(a.kills, Num(GetXPExhaustion and GetXPExhaustion()) or 0))
	a.seconds = a.seconds * (p.slack or 1)
	return a
end

-- A list that's new for everybody, not just a stop shorter: the others get it too (Core/Party.lua).
local serial = 0
local function New(p)
	serial = serial + 1
	p.serial = serial
	local rode, level = nil, ns.PlayerLevel()
	for id, at in pairs(ns.char.rode or {}) do if at == level then rode = rode or {} rode[id] = at end end
	for _, w in ipairs(p.works or {}) do if w.rides then rode = rode or {} rode[w.q.id] = level end end
	ns.char.rode = rode -- (In company: what you took that way at this level)
	if ns.ListLog then ns.Safe(ns.ListLog.Made, p) end -- (for the review: Core/Recorder.lua, the record of lists)
end

function Changed()
	Save()
	ns:Fire("MarchingOrders_Loop")
	ns.Waypoint.UpdateMapPin()
	ns:Fire("MarchingOrders_TargetChanged")
end

-- Is your part of this stop behind you?
local function Mine(s)
	local id = s.q.id
	if s.kind == "town" then return s.work.errand.seen or s.work.errand.done() and true or false end
	if s.kind == "buy" then -- it's all in your bags, or in the quest log already
		local count = (C_Item and C_Item.GetItemCount) or GetItemCount
		for _, g in ipairs(s.goods or {}) do
			local ok, n = pcall(count or error, g.id)
			if not (ns.QuestDone(g.quest) or ns.QuestReady(g.quest) or (ok and Num(n) or 0) >= g.count) then return false end
		end
		return true
	end
	if s.kind == "run" then -- a dungeon is behind you when every quest you took in is done
		for _, q in ipairs(s.work.runs or {}) do
			if not ns.QuestDone(q.id) and (not ns.QuestReady(q.id) or Within(q)) then return false end
		end
		return true
	end
	if s.kind == "get" then return ns.OnQuest(id) or ns.QuestDone(id) end
	if ns.QuestDone(id) then return true end
	if s.kind == "do" then
		if ns.QuestReady(id) then return true end
		if not ns.OnQuest(id) then return false end
		if s.part then
			local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
			local p = Progress(s.q, s.part, ok and type(list) == "table" and list or {}, {})
			if p then
				local left = p.need and (p.need - p.have) or nil
				if left then s.full = math.max(s.full or s.left or 0, left) end -- (what its time was worked out for)
				s.text, s.left = p.text, left
				return p.done
			end
		end
	end
	return false
end

L.Recount = Mine -- (it reads the count along the way)

-- And the whole stop? In company it's done when the ones close by are done too. What was only for the others is off your
-- list when they aren't with you any more.
local function Passed(s)
	if not s.who then return Mine(s) end
	if not ns.Party.Shared() then return not s.who[ns.Party.Me()] or Mine(s) end
	return (not s.who[ns.Party.Me()] or Mine(s)) and not ns.Party.WaitFor(s) and (s.who[ns.Party.Me()] or s.go or ns.Party.AllDone(s)) and true or false
end
-- For the box and the list: is there something here for you, is that done, and who's it waiting for?
function L.Standing(s)
	if not s.who or not ns.Party.Shared() then return true, false, nil end
	local mine = s.who[ns.Party.Me()] or false
	return mine, mine and Mine(s) or false, ns.Party.WaitFor(s)
end

-- Is its quest one you pick up on the way?
local function Coming(s, list)
	for _, o in ipairs(list) do if o.kind == "get" and o.q.id == s.q.id then return true end end
	return false
end

-- A stop whose quest you dropped, or never got: gone.
local function Dead(s, list)
	if s.kind == "get" or s.kind == "run" or s.kind == "town" then return false end
	if s.who and not s.who[ns.Party.Me()] then return not ns.Party.Shared() end
	if s.who and ns.Party.Shared() and ns.Party.Offered(s.q.id) then return false end -- (one of you still has to hand it over)
	if s.kind == "buy" then
		for _, g in ipairs(s.goods or {}) do if ns.OnQuest(g.quest) then return false end end
		return #(s.goods or {}) == 0 or s.q.id == SHOPPING or not Coming(s, list)
	end
	if ns.OnQuest(s.q.id) or ns.QuestDone(s.q.id) then return false end
	return not Coming(s, list)
end

-- After 40 minutes' worth of stops: how much longer than the sums did they take you?
local function Learn(did)
	local l = ns.char.loop
	if did <= 0 or not (l and l.on) then return end
	l.did = (l.did or 0) + did
	local took = (l.played or 0) - (l.mark or 0)
	if l.did >= 2400 and took > 600 then
		ns.char.loopSlack = U.Round(math.max(1.1, math.min(2.5, L.Slack() * 0.5 + took / l.did * 0.5)), 2)
		l.did, l.mark = 0, l.played
	end
end

-- Is this quest one to pick up ("get") or hand in ("hand") for the loop? For accepting and handing in at the quest giver.
function L.Wants(kind, id)
	if not (L.On() and plan and Num(id)) then return false end
	local me = ns.Party.Me()
	for _, s in ipairs(plan.stops) do
		if s.q.id == id then
			if s.kind == kind and (not s.who or s.who[me]) then return true end
			if kind == "get" and s.who and s.who[me] and not ns.OnQuest(id) then return true end -- (one of you hands it over)
		end
	end
	-- done, and you're standing in front of the one who takes it: also when it wasn't worth the trip (but not when it's one of two)
	local q = kind == "hand" and ns.QuestReady(id) and ns.Quests.Get(id)
	return q and not q.excl and true or false
end

local function Log(what, id, planned)
	local l = ns.char.loop
	if not (l and l.on) then return end
	local log = ns.char.loopLog or {}
	ns.char.loopLog = log
	local played, gained = l.played or 0, l.gained or 0
	log[#log + 1] = table.concat({ time(), what, id or 0, math.floor(planned or 0), played - (l.logAt or 0), gained - (l.logXP or 0) }, "|")
	l.logAt, l.logXP = played, gained
	while #log > 250 do table.remove(log, 1) end
end
L.Log = Log

-- Can the quest log be believed right now? Not behind a loading screen or right after one, and not while every quest the list counts on
-- you holding is missing at the same moment: one quest dropped is you, all of them at once is the game still filling the log. (Somebody
do
	local GONE, goneAt = 20, nil
	function L.Readable()
		if not plan or not LogLoaded() then return false end
		local held, there, seen = 0, 0, {}
		for _, s in ipairs(plan.stops) do
			local id = s.q.id
			if (s.kind == "do" or s.kind == "hand") and not seen[id] and (not s.who or s.who[ns.Party.Me()]) and not Coming(s, plan.stops) then
				seen[id], held = true, held + 1
				if ns.OnQuest(id) or ns.QuestDone(id) then there = there + 1 end
			end
		end
		if held >= 2 and there == 0 then
			goneAt = goneAt or GetTime()
			return GetTime() - goneAt >= GONE
		end
		goneAt = nil
		return true
	end
	function L.ReadReset() goneAt = nil end -- tests
end

-- Drop finished stops. Returns true when something changed.
function L.Trim()
	if not L.Readable() then return false end
	local keep, changed = {}, false
	local did = 0
	for _, s in ipairs(plan.stops) do
		if Passed(s) then
			changed, did = true, did + (s.travel or 0) + (s.sec or 0)
			Log(s.work and s.work.errand and s.work.errand.key or s.kind, s.q.id, (s.travel or 0) + (s.sec or 0))
			if s.kind == "get" and ns.OnQuest(s.q.id) then -- (the clean-up doesn't offer what a list made you take: Core/Cleanup.lua)
				ns.char.loopGot = ns.char.loopGot or {}
				ns.char.loopGot[s.q.id] = ns.PlayerLevel()
			end
		else keep[#keep + 1] = s end
	end
	Learn(did)
	local out = {}
	for _, s in ipairs(keep) do
		if Dead(s, keep) then
			changed = true
			Log("dropped", s.q.id)
			if ns.ListLog then ns.ListLog.Gone(s.kind, s.q.id, "dropped") end
		else out[#out + 1] = s end
	end
	plan.stops = out
	return changed
end

-- The stops ahead, with what happens at one place put together: { at, sec, travel, leg, acts = { stop } }.
function L.Hubs(most, p)
	local out = {}
	p = p or plan
	for _, s in ipairs(p and p.stops or {}) do
		local last = out[#out]
		local close = last and last.at.c == s.at.c and U.Distance(last.at.x, last.at.y, s.at.x, s.at.y) or 1e9
		local talk = s.kind == "get" or s.kind == "hand"
		local town = s.kind == "town" or nil
		if last and (town or last.town) then close = town and last.town and close <= NEAR and close or 1e9 end -- (a trainer is a stop of its own)
		if last and s.kind ~= "run" and not last.run and s.kind ~= "buy" and not last.buy and ((talk and last.talk and close <= NEAR) or (not talk and not last.talk and close <= 60)) then
			last.acts[#last.acts + 1] = s
			last.sec = last.sec + s.sec
		else
			if most and #out >= most then break end
			out[#out + 1] = { at = s.at, sec = s.sec, travel = s.travel or 0, leg = s.leg, acts = { s }, talk = talk, town = town, run = s.kind == "run" or nil, buy = s.kind == "buy" or nil }
		end
	end
	return out
end

local VERB = { get = "Pick up", hand = "Hand in" }
-- short: for a single line in a list, which has room for about forty letters.
-- A long name in few letters: "Lotwil's Shackles of Elemental Binding" is "Lotwil's Shackles", and what has no "of" ends at a whole word.
function L.Brief(name, most)
	if #name <= most then return name end
	local head = name:match("^(.-) of ")
	if head and #head >= 8 and #head <= most then return head end
	local cut = name:sub(1, most - 2):match("^(.*%S)%s+%S*$") or name:sub(1, most - 2)
	return cut .. ".."
end

function L.Describe(s, short)
	if s.kind == "run" then return "Run " .. s.q.name end
	if s.kind == "town" then return s.work.errand.title end
	if s.kind == "buy" then
		local n, cost = #(s.goods or {}), 0
		for _, g in ipairs(s.goods or {}) do cost = cost + g.count * g.each end
		return string.format("Buy %d thing%s, about %s", n, n == 1 and "" or "s", ns.Shop.About(cost))
	end
	if s.kind == "do" then
		if s.part then
			local what = s.part.name
			if s.part.deep and #what <= 24 then what = what .. " (underwater)" end
			if s.part.kind == "k" then return string.format("Kill %s%s", s.left and (s.left .. " ") or (s.part.work > 1 and (s.part.work .. " ") or ""), what) end
			if s.part.kind == "i" then
				local get = string.format("Get %s%s", s.left and s.left > 1 and (s.left .. " ") or "", what)
				local from = s.part.mob and s.part.mob ~= what and (" from " .. s.part.mob) or ""
				-- The thing's full name is on the line under it and in the game's own quest text.)
				if short and #get > 33 then get = "Get " .. L.Brief(what, 29) end
				-- (and with who drops it only when there's room to spare: "Get Ghostmaw's Fang from Ghostmaw" is 33 letters, wide ones, and
				return short and #get + #from > 30 and get or get .. from
			end
			if s.part.kind == "v" then return "Buy " .. what end
			return short and #what > 38 and #s.q.name < #what and s.q.name or what -- ("Sealed Company Request delivered to Hillsbrad council")
		end
		return s.text and not (short and #s.text > 38) and s.text or s.q.name
	end
	return VERB[s.kind] .. " " .. s.q.name
end

-- Who a hub is about, for the arrow and the list.
function L.HubTitle(h, short)
	local s = h.acts[1]
	if s.kind == "do" or s.kind == "run" then return L.Describe(s, short) end
	if s.kind == "buy" then return "Auction house" end
	if s.kind == "town" then
		if #h.acts == 1 then return L.Describe(s, short) end
		return string.format("%s: %d things", s.at.who or "In town", #h.acts)
	end
	local who = (s.kind == "hand" and s.q.taker or s.q.giver or {}).name
	if #h.acts > 1 then
		local long = string.format("%s: %d quests", who or "Quest givers", #h.acts)
		return short and who and #long > 31 and who or long -- (the line under it says how many)
	end
	return who or s.q.name
end

-- Where a list takes you, in the order you get there: "Stranglethorn Vale, then Riverglades".
function L.Where(p)
	local count, order, all = {}, {}, 0
	for _, h in ipairs(p and L.Hubs(nil, p) or {}) do
		if not h.town and not h.buy then
			if not count[h.at.m] then order[#order + 1] = h.at.m end
			count[h.at.m], all = (count[h.at.m] or 0) + 1, all + 1
		end
	end
	local out = {}
	for _, m in ipairs(order) do if #out < 2 and (count[m] >= 4 or count[m] >= all * 0.3) then out[#out + 1] = ns.MapName(m) end end
	return #out > 0 and table.concat(out, ", then ") or p and ns.MapName(p.zone) or "?"
end

-- "Fly to Booty Bay", "Take the boat to Theramore", "Hearth to Southshore", or nil.
function L.LegLine(leg)
	if not leg then return nil end
	if leg.kind == "fly" then return "Fly to " .. leg.to end
	if leg.kind == "boat" then return string.format("%s from %s to %s%s", leg.by or "Boat", leg.from, leg.to, leg.stay and ", stay on at " .. leg.stay or "") end
	return "Hearth to " .. (leg.to or "your inn")
end

-- For the arrow: the next stop, or the dock when it's on the other continent. nil when the planner is off.
-- (The arrow asks 25 times a second: worked out four times a second.)
local aim = {}
function L.Target()
	if not L.On() or not plan or not plan.stops[1] then return nil end
	local now = GetTime()
	if aim.stop == plan.stops[1] and now - aim.t < 0.25 and now >= aim.t then return aim.target end
	aim.stop, aim.t = plan.stops[1], now
	aim.target = L.Aim()
	return aim.target
end

------------------------------------------------------------------------
-- Where they all stand
-- . The plan counts with the middle of a camp; the arrow goes to the closest place one of them was
-- ever seen at, and stays with the camp the plan picked: a few of them the other way would undo the order of the stops. Among them
-- it rests. When nothing is left around, it leads on to the next place, those you've been to last.
------------------------------------------------------------------------
local AMONG, BEEN, AGAIN, QUIET = 45, 28, 240, 8 -- yards: among them, seen that place; seconds: it counts as new again, nothing around
local hunt = {} -- { key, pts = { { x, y (world), m, mx, my, n = how many close to it, at = when you were there } }, things, names, hold, since, left }

local function Grounds(h) -- what this stop is after, and every place on its map for it
	local parts, key, left = {}, tostring(h.at.m), 0
	for _, s in ipairs(h.acts) do
		if s.kind == "do" and s.part and (s.part.kind == "k" or s.part.kind == "i" or s.part.kind == "o") and (not L.Standing(s) or not Mine(s)) then
			parts[#parts + 1] = s.part
			key, left = key .. ":" .. s.q.id .. s.part.name, left + (s.left or 0)
		end
	end
	if key ~= hunt.key then
		local pts, names, things = {}, {}, #parts > 0
		for _, part in ipairs(parts) do
			for _, p in ipairs(ns.Quests.Places(part)) do
				local w = p.m == h.at.m and World(p.m, p.x, p.y)
				if w and w.c == h.at.c then pts[#pts + 1] = { x = w.x, y = w.y, m = p.m, mx = p.x, my = p.y, n = 0 } end
			end
			for _, m in ipairs(part.mobs or {}) do names[m[1]] = true end
			if part.kind ~= "o" then things = false end
		end
		if ns.Peril then
			local level, mine = ns.PlayerLevel(), {}
			for _, part in ipairs(parts) do
				mine[part.name] = true
				for _, m in ipairs(part.mobs or {}) do mine[m[1]] = true if m[2] then mine[m[2]] = true end end
			end
			for _, p in ipairs(pts) do
				p.bad = ns.Peril.At(h.at.c, p.x, p.y, level, mine) ~= nil
				p.camp = things and ns.Peril.Camp(h.at.c, p.x, p.y, level) ~= nil or nil -- (a flower at the edge before one among them)
			end
		end
		for i, a in ipairs(pts) do
			for j = i + 1, #pts do
				local b = pts[j]
				if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < 2025 then a.n, b.n = a.n + 1, b.n + 1 end
			end
		end
		local crowd = 0
		for _, p in ipairs(pts) do if p.n >= 2 then crowd = crowd + 1 end end
		hunt = { key = key, c = h.at.c, pts = pts, names = names, things = things, since = GetTime(), left = left, crowd = crowd >= 8 }
	end
	if left ~= hunt.left then hunt.left, hunt.since = left, GetTime() end -- (one more: there's something here)
	hunt.read, hunt.at = GetTime(), h.at
	return hunt
end

-- What a place costs from here, in yards: close is good, several of them together too, far from the plan's camp isn't. (Every
-- plan 10 times in 100, this one 5 times, and it's no slower.)
local function Price(g, p, x, y)
	return U.Distance(x, y, p.x, p.y) - 10 * math.min(6, p.n) + (p.n == 0 and g.crowd and 150 or 0) + (p.bad and 400 or 0) + (p.camp and 200 or 0) -- (one all by itself: somebody dragged it there once)
		+ 0.5 * math.max(0, U.Distance(p.x, p.y, g.at.x, g.at.y) - 100)
end

-- The next place from here. Never one you're standing on.
local function Closest(g, x, y, now)
	local best, score, old, oldest
	for _, p in ipairs(g.pts) do
		if U.Distance(x, y, p.x, p.y) > BEEN + 4 then
			local v = Price(g, p, x, y)
			if (not p.at or now - p.at > AGAIN) and (not score or v < score) then best, score = p, v end
			if p.at and (not oldest or p.at < oldest) then old, oldest = p, p.at end
		end
	end
	return best or old, score
end

-- Where in the camp to point right now. Returns the place, and true when you're among them and it can rest; nil: it's just a spot.
local function Hunt(h)
	local g = Grounds(h)
	if #g.pts == 0 then return nil end
	local c, x, y = ns.MapToWorld(ns.GetPlayerMapPos())
	if c ~= h.at.c or not x then return nil end
	local now, near, nearD = GetTime(), nil, nil
	for _, p in ipairs(g.pts) do
		local d = U.Distance(x, y, p.x, p.y)
		if d < (g.things and 12 or BEEN) then p.at = now end
		if not nearD or d < nearD then near, nearD = p, d end
	end
	local among = nearD <= (g.things and 12 or AMONG)
	if g.hold and U.Distance(x, y, g.hold.x, g.hold.y) < (g.things and 10 or BEEN) then g.hold, g.since = nil, now end
	if (InCombatLockdown and InCombatLockdown()) or ns.Tracker.InSight(g.names) then
		g.since = now
		if among then g.hold = nil end
	end
	if not g.hold then
		if among and now - g.since < (g.things and 3 or QUIET) then return near, true end
		g.hold, g.looked = Closest(g, x, y, now), now
		if not g.hold then return near, true end -- (there's only this one place)
	elseif not among and now - (g.looked or now) > 10 then -- you came another way, and others are much closer now
		g.looked = now
		local p, score = Closest(g, x, y, now)
		if score and score < Price(g, g.hold, x, y) * 0.5 - 40 then g.hold = p end
	end
	return g.hold, false
end

-- For the maps: every place of the camp you're at or on the way to, or nil.
function L.Field()
	if not L.On() or (ns.Gold and ns.Gold.On()) then return nil end
	local g = hunt.read and GetTime() - hunt.read < 1 and GetTime() >= hunt.read and hunt -- (the arrow asks four times a second)
	local h = not g and L.Hubs(1)[1]
	g = g or h and Grounds(h)
	return g and #g.pts > 0 and g or nil
end

function L.Aim()
	local h = L.Hubs(1)[1]
	local t = { mapID = h.at.m, x = h.at.mx, y = h.at.my, label = L.HubTitle(h) .. (h.town and #h.acts == 1 and h.at.who and (": " .. h.at.who) or ""), short = L.HubTitle(h, true), loop = true }
	-- a camp, not a spot
	local s = h.acts[1]
	if s.kind == "do" and s.part and not h.leg then
		local p, rest = Hunt(h)
		if p then
			t.mapID, t.x, t.y, t.rest = p.m, p.mx, p.my, rest
			t.count = type(s.text) == "string" and s.text or nil
		elseif (s.part.kind == "k" or s.part.kind == "i" or s.part.kind == "o") and s.part.work >= 3 then
			t.area, t.count = 70, type(s.text) == "string" and s.text or nil
		end
	end
	t.fly = h.leg and h.leg.kind == "fly" or nil -- (the arrow goes to the flight master when the list says so)
	if h.leg and h.leg.kind ~= "fly" and h.leg.kind ~= "boat" then t.say, t.label = "Use your hearthstone", "to " .. (h.leg.to or "your inn") return t end
	local dock = L.Crossing(h.at.m, h.at.mx, h.at.my)
	if dock then dock.loop = true return dock end
	return t
end

-- A ship can stay away for good (players since November; the bell rings, nothing comes): then only logging out and in helps.
do
local since, said
function L.NoShip()
	local t = L.On() and not (UnitOnTaxi and UnitOnTaxi("player")) and ns.Waypoint.Target() or nil
	local c, x, y
	if t and t.boat then c, x, y = ns.MapToWorld(ns.GetPlayerMapPos()) end
	local dc, dx, dy
	if c then dc, dx, dy = ns.MapToWorld(t.mapID, t.x, t.y) end
	if not dc or dc ~= c or U.Distance(x, y, dx, dy) > 60 or not (t.label or ""):find("^Boat") then since = nil return end
	since = since or GetTime()
	if GetTime() - since > 420 and not said then
		said = true
		ns.Notify("No ship?", "They come every few minutes. When none does, log out and in again: a known fault of the game.", "Interface\\Icons\\INV_Misc_PocketWatch_01")
		return true
	end
end
end

-- For a place on the other continent, the dock (or zeppelin tower) to go to first: { mapID, x, y, label, boat = true }. Else nil.
do
local cross = {}
function L.Crossing(mapID, x, y)
	local pMap, px, py = ns.GetPlayerMapPos()
	local c, wx, wy = ns.MapToWorld(pMap, px, py)
	local tc = ns.MapToWorld(mapID, x, y)
	if not c or not tc then return nil end
	local now, key = GetTime(), mapID .. ":" .. x .. ":" .. y
	-- (worked out again every 20 seconds, or when you've come 60 yards)
	if not (cross.key == key and cross.c == c and now - cross.t < 20 and now >= cross.t and U.Distance(cross.x, cross.y, wx, wy) < 60) then
		cross = { key = key, c = c, x = wx, y = wy, t = now }
		local there = World(mapID, x, y)
		if not S or S.loose then S = { speed = L.Speed(), wanted = {}, loose = true } end
		local _, leg
		if there then _, leg = Travel({ c = c, x = wx, y = wy, m = pMap, mx = px, my = py }, there) end
		local d = leg and leg.kind == "boat" and leg.dock
		cross.to = d and { mapID = d.m, x = d.mx, y = d.my, label = string.format("%s to %s%s", leg.by or "Boat", leg.to, leg.stay and " (stay on at " .. leg.stay .. ")" or ""), boat = true } or nil
	end
	return cross.to
end
end

------------------------------------------------------------------------
-- Town stops. Core/Errands.lua says what
-- you need and how long a way it's worth; here each one goes where it costs the least, and only if it's worth that. Things
-- that aren't worth a trip on their own may be worth one together: a city has your trainer, a vendor and a better weapon.
------------------------------------------------------------------------
local MOST_TOWN, CLOSEST, TOWN = 6, 6, 450 -- stops in one loop, places looked at for each, yards across a town

-- The best moment for one more stop: how many seconds it costs, after which stop, where. soon = better early than late.
local function Moment(route, places, soon)
	local best, after, where, score
	local run = 0
	local fought = false
	for i, s in ipairs(route) do
		fought = fought or s.kind == "do" or s.kind == "run"
		run = run + (fought and (s.travel or 0) + (s.sec or 0) or 0)
		local b = route[i + 1]
		for _, p in ipairs(places) do
			local cost = Leave(s, p) + (b and Travel(p, b.at) - b.travel or 0)
			if s.home and b then -- (hearth from there instead)
				local stone = HEARTH + Travel(s.home, b.at)
				if stone < Travel(p, b.at) - KEEP then cost = math.min(cost, Travel(s.at, p) + stone - b.travel) end
			end
			local v = cost + (soon or 0) * run
			if not score or v < score - 0.5 then best, after, where, score = cost, i, p, v end
		end
	end
	return best, after, where
end

-- An errand's places, the ones closest to the route first.
local function Along(route, at)
	local list = {}
	for _, a in ipairs(at) do
		local w, d = World(a.m, a.x, a.y), nil
		if w then
			w.who = a.name
			for _, s in ipairs(route) do
				if s.at.c == w.c then
					local e = U.Distance(s.at.x, s.at.y, w.x, w.y)
					if not d or e < d then d = e end
				end
			end
			if d then list[#list + 1] = { w = w, d = d } end
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	local out = {}
	for i, e in ipairs(list) do out[i] = e.w end
	return out
end

local function First(list, n)
	local out = {}
	for i = 1, math.min(n, #list) do out[i] = list[i] end
	return out
end

-- Put what you need in town into a list of stops. true when something changed.
function Errands(p)
	if not (p and p.stops and p.stops[1]) or not ns.Errands.On() or not Begin() then return false end
	local route = { { at = S.here, home = S.home, sec = 0, travel = 0 } }
	local have, n, maps = {}, 0, {}
	for _, s in ipairs(p.stops) do
		s.home = nil
		route[#route + 1] = s
		maps[s.at.m] = true
		if s.kind == "town" then have[s.work.errand.key], n = true, n + 1 end
	end
	Retime(route)
	local bound = Bound()
	local open = {}
	for _, e in ipairs(ns.Errands.List({
		maps = maps, road = p.road, -- (the main road sets the inn itself)
		near = function(m, x, y) -- how many quest givers of this loop are around there
			local w, count = World(m, x, y), 0
			for _, s in ipairs(w and p.stops or {}) do
				if (s.kind == "get" or s.kind == "hand") and s.at.c == w.c and U.Distance(s.at.x, s.at.y, w.x, w.y) <= 160 then count = count + 1 end
			end
			return count
		end,
		far = function(m, x, y) -- your hearthstone leads somewhere else
			local w = World(m, x, y)
			return w and bound and (bound.c ~= w.c or U.Distance(bound.x, bound.y, w.x, w.y) > 900) or false
		end,
	})) do
		local places = not have[e.key] and not (p.trip and not ns.Trip.Allows(e.key)) and Along(route, e.at) or {}
		if places[1] then open[#open + 1] = { e = e, places = places, close = First(places, CLOSEST) } end
	end
	local changed = false
	local function Put(o, after, where)
		local e = o.e
		table.insert(route, after + 1, { at = where, kind = "town", sec = e.sec, travel = 0, q = { id = ns.Errands.Number(e.key), name = e.title, level = S.level, parts = {} }, work = { xp = 0, fight = 0, errand = e } })
		for i, x in ipairs(open) do if x == o then table.remove(open, i) break end end
		Retime(route)
		-- the way goes past other places now

		for _, x in ipairs(open) do x.places = Along(route, x.e.at) x.close = First(x.places, CLOSEST) end
		changed, n = true, n + 1
	end
	-- one at a time, the best bargain first: a trainer in a town you pass costs next to nothing
	while n < MOST_TOWN do
		local pick, after, where, gain
		for _, o in ipairs(open) do
			local cost, i, at = Moment(route, o.close, o.e.soon)
			if cost and cost <= o.e.allow and (not gain or o.e.allow - cost > gain) then pick, after, where, gain = o, i, at, o.e.allow - cost end
		end
		if not pick then break end
		Put(pick, after, where)
	end
	-- what's left, together: a trip to one town for several things
	while n < MOST_TOWN - 1 and #open >= 2 do
		local pick, gain
		for _, o in ipairs(open) do
			for _, anchor in ipairs(o.e.key ~= "sell" and First(o.places, 4) or {}) do
				local group, allow, around, soon = {}, 0, 0, 0
				for _, x in ipairs(open) do
					local at, d
					for _, w in ipairs(x.places) do
						local e = w.c == anchor.c and U.Distance(w.x, w.y, anchor.x, anchor.y) or 1e9
						if e <= TOWN and (not d or e < d) then at, d = w, e end
					end
					if at then
						group[#group + 1] = { o = x, at = at }
						allow, around, soon = allow + x.e.allow, around + Travel(anchor, at), math.max(soon, x.e.soon or 0)
					end
				end
				if #group >= 2 then
					local cost, after = Moment(route, { anchor }, soon)
					cost = cost and cost + around
					if cost and cost <= allow and (not gain or allow - cost > gain) then pick, gain = { group = group, after = after, anchor = anchor, first = o }, allow - cost end
				end
			end
		end
		if not pick then break end
		Put(pick.first, pick.after, pick.anchor)
		for _, g in ipairs(pick.group) do
			if g.o ~= pick.first and n < MOST_TOWN then
				local _, after, where = Moment(route, { g.at }, 0)
				Put(g.o, after, where)
			end
		end
	end
	if not changed then return false end
	-- Now that the whole way is known: is there a better moment for one, or the same thing in a town you come through anyway?
	for _, s in ipairs({ unpack(route) }) do
		local e = s.kind == "town" and not p.trip and s.work.errand
		if e and #e.at > 1 then
			local i
			for k, o in ipairs(route) do if o == s then i = k end end
			local was, total = s.at, Retime(route)
			table.remove(route, i)
			Retime(route)
			local _, after, where = Moment(route, First(Along(route, e.at), CLOSEST), e.soon)
			if after then
				s.at = where
				table.insert(route, after + 1, s)
				if Retime(route) > total - 5 then -- (no better: back where it was)
					table.remove(route, after + 1)
					s.at = was
					table.insert(route, i, s)
				end
			else table.insert(route, i, s) end
			Retime(route)
		end
	end
	table.remove(route, 1)
	p.total = math.max(p.total or 0, #p.stops) + #route - #p.stops
	p.stops = route
	FromHere(p)
	return true
end
L.Errands = function(p) return Errands(p or plan) end -- tests

-- The errands of the stop you're at, when you're there.
function L.TownStop()
	local h = L.On() and L.Hubs(1)[1]
	if not (h and h.town) then return {} end
	local c, x, y = ns.MapToWorld(ns.GetPlayerMapPos())
	if c ~= h.at.c or not x or U.Distance(x, y, h.at.x, h.at.y) > 60 then return {} end
	local out = {}
	for _, s in ipairs(h.acts) do if s.kind == "town" then out[#out + 1] = s.work.errand end end
	return out
end

-- What the loop wants from the auction house and you don't have yet.
function L.ShoppingList()
	if not L.On() then return nil end
	local count, out = (C_Item and C_Item.GetItemCount) or GetItemCount, nil
	for _, s in ipairs(plan and plan.stops or {}) do
		for _, g in ipairs(s.kind == "buy" and s.goods or {}) do
			local ok, n = pcall(count or error, g.id)
			if ns.OnQuest(g.quest) and not ns.QuestReady(g.quest) and (ok and Num(n) or 0) < g.count then out = out or {} out[#out + 1] = g end
		end
	end
	return out
end
function L.Recheck() Check() end

-- Is this errand in the loop already? (The scout's cards don't say it twice.)
function L.HasTown(key)
	for _, s in ipairs(L.On() and plan and plan.stops or {}) do if s.kind == "town" and s.work.errand.key == key then return true end end
	return false
end

-- What you need changes while you play: new spells, full bags. Looked at every half a minute out of a fight, and worked
-- into the loop when there's something new.
local wanted, wantedAt
local sizes = 0
local function Around()
	-- somebody joined you on the way, or went off: planned for the wrong number of you for a minute
	if L.On() and plan and plan.group and plan.group ~= L.Group() and not building and not ns.Party.Shared() and not (InCombatLockdown and InCombatLockdown()) then
		sizes = sizes + 1
		if sizes >= 2 then
			sizes = 0
			L.because = "party changed"
			return L.Make(nil, "hold")
		end
	else sizes = 0 end
	if not (L.On() and plan and plan.stops[1]) or building or (ns.Gold and ns.Gold.On()) or (InCombatLockdown and InCombatLockdown()) or (UnitOnTaxi and UnitOnTaxi("player")) then return end
	if not L.Readable() then return end -- (what you need is read off the same quest log)
	local maps, keys = {}, {}
	for _, s in ipairs(plan.stops) do maps[s.at.m] = true end
	for _, e in ipairs(ns.Errands.List({ maps = maps, near = function() return 0 end, far = function() return false end })) do keys[#keys + 1] = e.key end
	table.sort(keys)
	local now = table.concat(keys, " ")
	if now == wanted and wantedAt and GetTime() - wantedAt < 300 and GetTime() >= wantedAt then return end
	wanted, wantedAt = now, GetTime()
	L.Trim()
	if Errands(plan) then Changed() end
end
L.LookAround = Around

-- Run a long job a few milliseconds a frame.
local function Background(job, slice, finish)
	local co = coroutine.create(job)
	local mine
	local function Step()
		clock, SLICE = debugprofilestop and debugprofilestop(), slice
		local before = S
		S = mine
		local ok, a, b = coroutine.resume(co)
		mine, S = S, before
		if not ok then
			ns.Safe(function() error(a, 0) end)
			finish(nil, "Something went wrong planning. It's saved for the next review.")
		elseif coroutine.status(co) == "dead" then
			finish(a, b)
		else
			ns.After(0, Step)
		end
	end
	Step()
end

function L.PlanTrip(done) Background(function() return L.BuildTrip(ns.Trip.List()) end, 4, done) end -- (only a look at it)

-- Plan in the background, for what you chose: a goal, a zone of your own, or the best one. done(plan) when finished.
-- how: nil = a new list; "hold" = a new list that starts with the stop you're on; "look" = stay on the list you have and
-- only see how it compares with the other zones.
local again
local epoch = 0
-- In the air there's nothing to plan from: it waits until you're down.

local waiting
local function Flying() return UnitOnTaxi and UnitOnTaxi("player") and true or false end

-- Hearthed, or the stone is cooling down:
-- the way goes on from where you are now.
function L.Homed()
	local s = L.On() and plan and plan.stops[1]
	if not (s and s.leg and s.leg.kind == "hearth") or building or Flying() or not Begin() then return false end
	local _, leg = Leave({ at = S.here, home = S.home }, s.at)
	if leg and leg.kind == "hearth" then return false end
	FromHere(plan)
	Changed()
	return true
end
local function Down()
	if not waiting or Flying() then return end
	local w = waiting
	waiting = nil
	L.Make(w[1], w[2])
end
function L.Make(done, how)
	if Flying() then
		waiting = { done or waiting and waiting[1], how and (not waiting or waiting[2]) and how or nil } -- (a whole new list beats a second look)
		if not plan then why = "You're in the air. Your next loop is planned when you land." end
		return ns:Fire("MarchingOrders_Loop")
	end
	local trip = ns.Trip.On()
	local host = not trip and ns.Party.Follows()
	if host then -- one of the others plans for all of you
		if not (plan and plan.stops[1]) then why = host.name .. "'s Marching Orders is working out the next loop for all of you." end
		ns.Party.Ask()
		return ns:Fire("MarchingOrders_Loop")
	end
	if building then
		if not again or how ~= "look" then again = { done, how } end
		return
	end
	building = true
	local zone, goal = ns.char.loopZone, ns.char.loopGoal
	local was = how and plan and plan.stops[1] and plan or nil
	local mine = epoch
	Background(function()
		if trip then return L.BuildTrip(ns.Trip.List()) end
		-- the main road, when it's on and has something for you (Core/Road.lua); else the planner as ever
		local p, near
		if not zone and not goal and how ~= "look" and ns.Road.Follow then p, near = ns.Road.Follow() end
		if p then
			-- Its town stops here, a few milliseconds a frame (after the planner's own lists they're worked in all at once: with the road's
			-- flight masters two zones on that was a second's hitch). In a job of its own, so a mistake in there costs the town stops, not the list.
			local co = coroutine.create(Errands)
			local ok, err = coroutine.resume(co, p)
			while ok and coroutine.status(co) ~= "dead" do coroutine.yield() ok, err = coroutine.resume(co) end
			if not ok then ns.Safe(function() error(err, 0) end) end
			p.towned = true
			return p
		end
		if near then p = L.Build(nil, near) p = p and p.quests >= 2 and p or nil end -- (short of a level for its next step: catch up where the road goes on)
		if p then return p end
		return L.Build(nil, zone, goal, how == "look" and was or nil)
	end, 6, function(p, reason)
		if mine ~= epoch then return end -- everything was put back while it was at it
		building = nil
		if again then
			local n = again
			again = nil
			return L.Make(n[1], n[2])
		end
		if trip then
			if not (p and p.stops[1]) then return ns.Trip.Finish() end
			p.how = "trip"
			New(p)
			plan, why = p, reason
			if done then ns.Safe(done, p) end
			return Changed()
		end
		if how == "look" and was and plan == was then
			if p then
				was.others, was.left, was.zones = {}, p.left, p.zones
				if p.zone ~= was.zone then was.others[1] = p end
				for _, o in ipairs(p.others) do if o.zone ~= was.zone then was.others[#was.others + 1] = o end end
			end
			ns:Fire("MarchingOrders_Loop")
			return
		end
		if goal and not p then -- the goal is done, or its next step has to wait: back to leveling
			local g = ns.Goals.ByKey(goal)
			ns.char.loopGoal = nil
			if g then
				local state = ns.Goals.State(g)
				ns.Notify(state.finished and (g.name .. ": done") or (g.name .. " has to wait"), ns.Goals.Blocked(g, state) or "Back to leveling.", "Interface\\Icons\\" .. g.icon, "goals")
			end
			return L.Make(done)
		elseif zone and (not p or p.quests < 2) and not goal then -- your own pick has run dry
			ns.char.loopZone = nil
			ns.Notify(ns.MapName(zone) .. " is done", "There's nothing left worth doing there at your level. Back to the recommended zone.", "Interface\\Icons\\INV_Misc_Map_01", "quests")
			return L.Make(done)
		end
		if how == "hold" and was then
			if not p and was.stops[1] then return ns:Fire("MarchingOrders_Loop") end -- nothing better: carry on
		end
		if p and not p.towned then ns.Safe(Errands, p) end
		if how == "hold" and was then Hold(p, was) end
		if p then
			p.how, p.because, L.because = how, L.because, nil
			New(p)
		end
		plan, why = p, reason
		if p and ns.char.loop then ns.char.loop.zone = p.zone end
		if done then ns.Safe(done, p) end
		Changed()
	end)
	if building then ns:Fire("MarchingOrders_Loop") end
end

-- Every quest in your log by itself, for the clean-up (Core/Cleanup.lua): done({ [id] = { why, zone, sec, xp, pay } }). why = what's in the
-- way right now, or nil. sec = the work and its share of the way there from your loop; pay = the XP it brings in that time next to
-- what plain killing would (1 = the same). What waits in the same zone shares the way.
function L.Judge(done)
	Background(function()
		if not Begin() then return nil end
		S.wanted = ns.Goals.Wanted()
		S.ways = ns.Ways and ns.Ways.Load(S.here.c, coroutine.yield) and true or nil
		local out, zones, from_ = {}, {}, { S.here }
		for _, s in ipairs(L.On() and plan and plan.stops or {}) do from_[#from_ + 1] = s.at end
		for _, id in ipairs(S.log) do
			local w, why_ = Work(id)
			local q = w and w.q or ns.Quests.Get(id)
			local e = { why = why_, xp = ns.Quests.XP(id) }
			if w and not ns.QuestReady(id) then
				if q.level > S.level + 4 then e.why = "high" elseif (q.elite and q.level > S.level - 1 or ns.QuestPlan and ns.QuestPlan[id]) and TooHard(q) then e.why = "elite" elseif L.Unwanted(id) then e.why = "skip" end
			end
			if w then
				e.zone, e.sec, e.value = w.zone, w.inner + 45, w.value
				-- Wings: 2,350 XP for about 18 min in Stormwind City", a Badlands quest, read on the way into Ironforge)
				for _, st in ipairs(w.stops) do
					if st.kind ~= "buy" and st.places and st.places[1] then e.where = st.places[1].m break end
				end
				local z = zones[w.zone] or { n = 0 }
				zones[w.zone], z.n = z, z.n + 1
				for _, at in ipairs(from_) do
					local t = at.c == w.first.c and Travel(at, w.first)
					if t and t < (z.way or 1e9) then z.way = t end
				end
				local stone = S.home and HEARTH + Travel(S.home, w.first)
				if not z.way or stone and stone < z.way then z.way = math.min(stone or 1e9, z.way or Travel(S.here, w.first)) end
				Breathe()
			end
			out[id] = e
		end
		for _, e in pairs(out) do
			if e.sec then
				e.sec = e.sec + zones[e.zone].way / zones[e.zone].n
				e.pay = e.value / e.sec / KillPay()
				e.sec = e.sec * L.Slack()
			end
		end
		return out
	end, 5, done)
end

-- A list another Marching Orders made for all of you.
function L.Adopt(r)
	local p = ListIn(r)
	if not p or not L.On() then return false end
	local was = plan
	local over = was and #was.stops == 0
	FromHere(p)
	plan, why, building, epoch = p, nil, nil, epoch + 1
	p.at = time()
	L.Trim()
	-- what's in your log and not on it
	local used = {}
	for _, w in ipairs(p.works) do
		used[w.q.id] = true
		for _, q in ipairs(w.runs or {}) do used[q.id] = true end
	end
	for _, id in ipairs(LogIDs()) do
		local q = not used[id] and ns.Quests.Get(id)
		if q then p.left[#p.left + 1] = { q = q, why = q.dungeon and "dungeon" or q.elite and "elite" or "later", zone = (q.taker or q.giver or {}).m or p.zone, sec = 0 } end
	end
	ns.Safe(Errands, p)
	p.how = "shared"
	if ns.ListLog then ns.Safe(ns.ListLog.Made, p) end
	if ns.char.loop then ns.char.loop.zone = p.zone end
	if over and p.stops[1] then ns.Notify("Next loop: " .. L.Where(p), string.format("%d quests for all of you. The arrow is on the first stop.", p.quests), "Interface\\Icons\\INV_Misc_Map_01", "quests") end
	Changed()
	return true
end

-- Is the plan from another place, level or quest log than you have now?

local function Old()
	local pMap, px, py = ns.GetPlayerMapPos()
	local c, x, y = ns.MapToWorld(pMap, px, py)
	local h = plan.here
	if not (c and h and plan.at) or (UnitOnTaxi and UnitOnTaxi("player")) or not LogLoaded() then return false end
	local age, far = time() - plan.at, c ~= h.c and 1e9 or U.Distance(x, y, h.x, h.y)
	return age > 1800 or far > 700 or age > 300 and far > 250 or h.level ~= ns.PlayerLevel() or (h.log or 0) ~= #LogIDs()
end

-- While it's off, the pages only suggest: a suggestion from hours ago or from another place is made again when you look at it.
--
function L.Fresh()
	if L.On() or building or not (plan and plan.stops[1] and plan.at and plan.here) or ns.Party.Follows() then return end
	if Old() then L.Make() end
end

-- Your own zone (nil: the recommended one), your style, or one goal first. (On a shared list: then yours is the Marching Orders that plans.)
function L.Choose(zone)
	ns.char.loopZone, ns.char.loopGoal = zone, nil
	ns.Party.TakeLead()
	L.Make()
end
function L.SetStyle(key)
	ns.char.guide = key
	ns.Party.TakeLead()
	L.Make()
end
function L.RunGoal(key)
	ns.char.loopGoal = key
	ns.Party.TakeLead()
	L.Start(true)
end
function L.ZonePick() return ns.char and ns.char.loopZone end
function L.GoalPick() return ns.char and ns.char.loopGoal end

-- The road to 60, once a level, a little at a time.
local roading
function L.Road()
	local r = ns.char.road60 -- (an older version's sums don't count: one was made with a "kill" of 70 seconds and said 194 hours)
	return r and r.level == ns.PlayerLevel() and r.version == ns.version and r.legs or nil, roading
end
function L.MakeRoad()
	if roading or building or not ns.QuestLines or L.Road() then return end
	roading = true
	Background(function() return L.BuildRoad() end, 2.5, function(legs)
		roading = nil
		ns.char.road60 = { level = ns.PlayerLevel(), version = ns.version, legs = legs or {}, at = time() }
		ns:Fire("MarchingOrders_Loop")
	end)
end

function L.Start(fresh)
	ns.Waypoint.ClearManual()
	if not L.On() then ns.char.loop = { on = true, began = time(), since = Num(GetServerTime and GetServerTime()) or time(), xp = 0, quests = 0, usual = L.Usual() } end
	if not ns.Party.Follows() and plan and #plan.stops > 0 and time() - plan.at < 300 and not fresh and not Old() then
		ns.char.loop.zone = plan.zone
		Changed()
	else
		if plan and not ns.Party.Follows() and Old() then plan = nil end -- (nothing to run after while the new one is made)
		L.Make()
	end
end

function L.Stop(quiet)
	local loop = L.On() and ns.char.loop
	if loop then loop.on = false end
	Changed()
	if not loop or quiet or not ns.Notify then return end
	--
	ns.Notify("Your quest loop is off", "Didn't mean to? Click here and it goes on where it was.", "Interface\\Icons\\INV_Misc_Map_01", nil, function()
		if L.On() then return end
		loop.on, ns.char.loop = true, loop
		if plan and plan.stops[1] then FromHere(plan) Changed() else L.Make() end
	end)
end

-- What can't be had any more once these quests are off the list: the ones that only open when one of them is handed in, and what those
-- open in turn.
-- gone: { [quest] = true }, grows.
function L.Orphans(stops, gone)
	for _ = 1, 20 do
		local hands, more = {}, false
		for _, s in ipairs(stops) do if s.kind == "hand" then hands[s.q.id] = true end end
		local function Open(p) return ns.QuestDone(p) or hands[p] and not gone[p] end
		for _, s in ipairs(stops) do
			local q = s.kind == "get" and not gone[s.q.id] and not ns.OnQuest(s.q.id) and ns.Quests.Get(s.q.id)
			if q then
				local out = false
				for _, p in ipairs(q.all or {}) do out = out or gone[p] and not ns.QuestDone(p) end
				for _, p in ipairs(q.parent or {}) do out = out or gone[p] and not ns.OnQuest(p) end
				for _, part in ipairs(q.parts or {}) do out = out or part.kind == "q" and gone[part.work] and not ns.QuestDone(part.work) end
				if not out and q.any and #q.any > 0 then
					local open, lost = false, false
					for _, p in ipairs(q.any) do open, lost = open or Open(p), lost or gone[p] end
					out = lost and not open
				end
				if out then gone[q.id], more = true, true end
			end
		end
		if not more then break end
	end
	local keep = {}
	for _, s in ipairs(stops) do if not gone[s.q.id] then keep[#keep + 1] = s end end
	return keep
end

-- Leave a stop's quest out, the one you're on unless you say which (back in two levels, or when you ask).
function L.Skip(which)
	local s = which or plan and plan.stops[1]
	if not (s and plan) then return end
	local gone = L.goneWhy or "click"
	L.goneWhy = nil
	if s.kind == "town" then -- not today
		Log("skipped " .. s.work.errand.key, s.q.id, (s.travel or 0) + (s.sec or 0))
		if ns.ListLog then ns.ListLog.Gone("t:" .. s.work.errand.key, 0, gone) end
		ns.Errands.Wave(s.work.errand.key)
		for i, o in ipairs(plan.stops) do if o == s then table.remove(plan.stops, i) break end end
		if plan.stops[1] then FromHere(plan) end
		Changed()
		return Check()
	end
	if s.who and not s.go and ns.Party.WaitFor(s) and (not s.who[ns.Party.Me()] or Mine(s)) then -- you're done here: don't wait for the others
		for _, o in ipairs(L.Hubs(1)[1].acts) do o.go = true end
		return Check()
	end
	Log("skipped", s.q.id, (s.travel or 0) + (s.sec or 0))
	if ns.ListLog then ns.ListLog.Gone(s.kind, s.q.id, gone) end
	ns.Party.Skipped(s.q.id)
	local keep = {}
	local run = s.work and s.work.runs and s.work
	for _, o in ipairs(plan.stops) do if o.q.id ~= s.q.id and not (run and o.work == run) then keep[#keep + 1] = o end end
	local id = run and run.q.id or s.q.id
	skipped[id] = true
	ns.char.loopSkips = ns.char.loopSkips or {}
	ns.char.loopSkips[id] = ns.PlayerLevel()
	plan.stops = run and keep or L.Orphans(keep, { [s.q.id] = true })
	Changed()
	Check()
end
-- One of the others left a quest out: off your list too.
function L.Drop(id, who)
	if not (plan and Num(id)) then return end
	local keep, name = {}, nil
	for _, o in ipairs(plan.stops) do if o.q.id ~= id then keep[#keep + 1] = o else name = o.q.name end end
	skipped[id] = true
	if not name then return end
	if ns.ListLog then ns.ListLog.Gone("quest", id, "mate") end
	plan.stops = L.Orphans(keep, { [id] = true })
	ns.Notify(who .. " skipped " .. name, "It's off the list for all of you. Quests page > Bring them back, if you want it after all.", "Interface\\Icons\\Ability_Rogue_Sprint", "quests")
	Changed()
	Check()
end

-- What you skipped: { { id, name, gone = dropped from your log } }, and all of it back on the table.
function L.Skipped()
	LoadSkips()
	local out = {}
	for id in pairs(skipped) do
		local d = id < 0 and ns.Doors and ns.Doors[-id]
		local q = id > 0 and ns.Quests.Get(id)
		if not (id > 0 and ns.QuestDone(id)) then out[#out + 1] = { id = id, name = id == SHOPPING and "Shopping for quests" or d and d[1] or q and q.name or ns.QuestTitle(id) or "A quest",
			gone = (ns.char.loopSkips and ns.char.loopSkips[id] or 0) >= ns.Cleanup.GONE or nil } end
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end
local did -- what L.Did last came up with: { list, #log, last line, minute }
function L.Unskip(id, quiet) -- one of them, or all. quiet: without a new plan
	did = nil
	if id then
		skipped[id] = nil
		if ns.char.loopSkips then ns.char.loopSkips[id] = nil end
	else ns.char.loopSkips = nil end
	if not quiet then L.because = "brought back" L.Make(nil, "hold") end
end
-- Dropped from your log (the clean-up page, or by hand): off the list, and not offered again. level: since when; the clean-up's own
-- number means until you ask for them.
function L.LeaveOut(ids, level)
	LoadSkips()
	ns.char.loopSkips = ns.char.loopSkips or {}
	local out, keep = {}, {}
	for _, id in ipairs(ids) do skipped[id], ns.char.loopSkips[id], out[id], did = true, level or ns.Cleanup.GONE, true, nil end
	if not plan then return end
	for _, s in ipairs(plan.stops) do if not out[s.q.id] then keep[#keep + 1] = s end end
	for i = #(plan.left or {}), 1, -1 do if out[plan.left[i].q.id] then table.remove(plan.left, i) end end
	keep = L.Orphans(keep, out)
	local cut = #keep < #plan.stops
	plan.stops = keep
	if cut and keep[1] then FromHere(plan) end
	Changed()
	if cut then Check() end
end
function L.IsSkipped(id)
	LoadSkips()
	return skipped[id] == true and not ns.QuestDone(id)
end

-- "This one next": a stop further down
-- comes first, with what has to happen before it: its pick-up, its kills, the quest that opens it. h: one of L.Hubs().
function L.Jump(h)
	local host = ns.Party.Follows()
	if host then return ns.Notify(host.name .. " plans for all of you", "Only they can change the order.", "Interface\\Icons\\INV_Misc_GroupLooking", "quests") end
	if not (plan and h and h.acts[1]) then return false end
	local want, ids, last = {}, {}, nil
	for _, s in ipairs(h.acts) do
		want[s] = true
		if s.kind ~= "town" and s.kind ~= "buy" then ids[s.q.id] = true end
	end
	for _ = 1, 8 do -- a chain: what has to be handed in before that one is offered at all
		local more = false
		for id in pairs(ids) do
			local ok, why_, first = ns.Quests.Can(id)
			if not ok and why_ == "first" and first and not ids[first] and not ns.OnQuest(id) then ids[first], more = true, true break end
		end
		if not more then break end
	end
	for i, s in ipairs(plan.stops) do if want[s] then last = i end end
	if not last then return false end
	local front, rest = {}, {}
	for i, s in ipairs(plan.stops) do
		local before = i < last and ids[s.q.id] and s.kind ~= "town" and s.kind ~= "buy"
		if want[s] or before then front[#front + 1] = s else rest[#rest + 1] = s end
	end
	for _, s in ipairs(rest) do front[#front + 1] = s end
	plan.stops = front
	FromHere(plan)
	plan.how = "this one next"
	New(plan)
	Changed()
	return true
end

-- What you've done on this loop, the latest first: { { text, xp, when, id, icon, skipped = true } }.
local DID = { get = "Picked up", hand = "Handed in", ["do"] = "Done:", run = "Ran", dropped = "Dropped", extra = "Added", skipped = "Skipped" }
local ERRAND = { sell = "Sold and repaired", bank = "Went to the bank", auction = "Went to the auction house", mount = "Learned to ride", saber = "Picked a mount", craft = "Did your crafting", vendor = "Bought supplies", ammo = "Bought ammo", train = "Learned new spells", rank = "Learned a new rank",
	learn = "Learned a profession", path = "Got a flight path", home = "Made an inn your home", buy = "Went shopping" }
function L.Did(most)
	local log = ns.char.loopLog or {}
	local minute = math.floor(time() / 60)
	if did and did[2] == #log and did[3] == log[#log] and did[4] == minute then return did[1] end
	local out, since = {}, time() - 6 * 3600
	for i = #log, 1, -1 do
		local when, what, id, _, _, xp = log[i]:match("^(%d+)|([^|]*)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)")
		when, id, xp = tonumber(when), tonumber(id), tonumber(xp)
		if #out >= (most or 40) then break end
		local text
		if not when or when < since then -- (another evening)
		elseif DID[what] and id > 0 then
			local q = ns.Quests.Get(id)
			text = DID[what] .. " " .. (q and q.name or ns.QuestTitle(id) or "a quest")
		else
			local town = what:match("^%a+")
			if town ~= "skipped" then text = ERRAND[town] end
		end
		local last = out[#out]
		if text and last and last.text == text then last.xp = last.xp + xp
		elseif text then out[#out + 1] = { text = text, xp = xp, when = when, id = id, kind = what } end
	end
	for _, d in ipairs(out) do d.skipped = d.kind == "skipped" and L.IsSkipped(d.id) or nil end
	did = { out, #log, log[#log], minute }
	return out
end

-- How long until you level, going by the list you're on: its stops until their XP adds up, the rest at its pace. Seconds, or nil
-- when the planner is off.
local eta = {}
function L.LevelIn()
	if not L.On() or not plan or not plan.stops[1] or ns.Gold.On() or ns.PlayerLevel() >= 60 then return nil end
	local most, xp = Num(UnitXPMax("player")), Num(UnitXP("player"))
	if not (most and xp) or most <= 0 then return nil end
	--
	if eta.stop == plan.stops[1] and eta.most == most and GetTime() - eta.t < 5 and GetTime() >= eta.t then return eta.sec end
	local need, rest, sec, parts, me = most - xp, Num(GetXPExhaustion and GetXPExhaustion()) or 0, 0, Parts(plan), ns.Party.Me()
	for _, s in ipairs(plan.stops) do
		local there, work = s.travel or 0, (s.sec or 0) * Share(s)
		if s.kind == "hand" and (not s.who or s.who[me]) then need = need - ns.Quests.XP(s.q.id)
		elseif parts[s.work] and (s.kind == "do" or s.kind == "run") then
			local kills = (s.work.fight or 0) / parts[s.work] * Share(s)
			local extra = math.min(kills, rest)
			if kills > 0 and need <= kills + extra then work = work * need / (kills + extra) end -- it comes in the middle of this one
			need, rest = need - kills - extra, rest - extra
		end
		sec = sec + (there + work) * (plan.slack or 1)
		if need <= 0 then break end
	end
	local pace = need > 0 and math.max(plan.rate or 0, L.Score() or L.Usual() or 0)
	if pace then sec = pace > 1000 and sec + need / pace * 3600 or nil end
	eta.stop, eta.most, eta.t, eta.sec = plan.stops[1], most, GetTime(), sec
	return sec
end

-- How the planner is doing: the XP an hour of your last hour with it (or since you started, as long as that's less), and what you usually
-- make. nil in the first minutes.
function L.Score(least)
	local l = ns.char and ns.char.loop
	--
	if not (l and l.on and l.played and l.played >= (least or 1200) and (l.gained or 0) > 0) then return nil end
	local xp, sec, first = l.gained or 0, l.played, l.marks and l.marks[1]
	if first and sec - first[1] >= (least or 1200) and xp >= first[2] then xp, sec = xp - first[2], sec - first[1] end
	if xp <= 0 then return nil end -- (Dec 25: "0 XP an hour (-100%)" after an evening at the workbench)
	return xp / sec * 3600, l.usual or L.Usual()
end

-- You picked up something that isn't on the list: work it in, a few seconds after the last one, out of a fight.
local extraAt, lastExtra
local function Extra(id)
	if not (L.On() and plan and Num(id)) or ns.Party.Follows() then return end
	for _, s in ipairs(plan.stops) do if s.q.id == id then return end end
	for _, w in ipairs(Works(plan)) do for _, q in ipairs(w.runs or {}) do if q.id == id then return end end end
	extraAt = GetTime()
	local mine = extraAt
	local function Go()
		if extraAt ~= mine or not L.On() then return end
		if (InCombatLockdown and InCombatLockdown()) or (lastExtra and GetTime() - lastExtra < 60) then return ns.After(10, Go) end
		extraAt, lastExtra = nil, GetTime()
		Log("extra", id)
		L.because = "took " .. id
		L.Make(nil, "hold")
	end
	ns.After(6, Go)
end

L.Extra = Extra

local soon = false
-- What's left is a few things a long way off: no reason to go there before everything else has been looked at again.

-- In company too, for the one who plans; the others get the new list from there.


local function Leftovers()
	local first = plan.stops[1]
	if not first or plan.trip or plan.goal or ns.char.loopGoal or ns.Party.Follows() then return false end
	if (first.travel or 0) < 180 and not first.leg then return false end
	local sum = 0
	for _, s in ipairs(plan.stops) do sum = sum + (s.travel or 0) + (s.sec or 0) end
	return sum * (plan.slack or L.Slack()) < 1800
end
function Check()
	if soon or not plan then return end
	soon = true
	ns.After(0.6, function()
		soon = false
		if not plan or not LogLoaded() then return end
		local changed = L.Trim()
		if plan.trip and ns.Trip.On() then
			if ns.Trip.again then ns.Trip.again = nil ns.Trip.Changed() -- (it came up short: the rest has to be bought first)
			elseif #plan.stops == 0 and not building then ns.Trip.Finish() elseif changed then FromHere(plan) Changed() end
		elseif L.On() and not building and (#plan.stops == 0 or changed and Leftovers()) then
			L.because = #plan.stops == 0 and "list done" or "leftovers far off"
			L.Make(function(p)
				if p and #p.stops > 0 then
					ns.Notify("Next loop: " .. L.Where(p), string.format("%d quests, about %s, %s XP. The arrow is on the first stop.", p.quests, U.FormatDuration(p.seconds), U.Commas(p.xp + p.kills)), "Interface\\Icons\\INV_Misc_Map_01", "quests")
				end
			end)
		elseif changed then
			Changed()
		end
	end)
end

ns:On("QUEST_LOG_UPDATE", Check)
-- (the event gives the quest's ID, on some versions after its line in the log)
ns:On("QUEST_ACCEPTED", function(a, b)
	local id = Num(b) and b > 0 and b or a
	if Num(id) and ns.char and ns.char.loopSkips and ns.char.loopSkips[id] then L.Unskip(id, true) end -- (you picked it up after all)
	Check()
	Extra(id)
end)
ns:On("QUEST_REMOVED", Check)
-- You dropped it yourself: then it isn't for you now. (It used to come back as a pick-up on the next list.)
ns:On("MarchingOrders_Abandoned", function(id) if Num(id) and ns.char and not L.IsSkipped(id) then L.LeaveOut({ id }, ns.PlayerLevel()) end end)
ns:On("QUEST_TURNED_IN", function(_, xp)
	local l = ns.char and ns.char.loop
	if l and l.on and U.AreNumbers(xp) then l.xp, l.quests = (l.xp or 0) + xp, (l.quests or 0) + 1 end
	Check()
end)
-- A new home for your hearthstone, a flight path learned: that town stop is behind you there and then.



ns:On("HEARTHSTONE_BOUND", function() Check() end)
ns:On("MarchingOrders_Bind", function() Check() end)
ns:On("TAXIMAP_OPENED", function() ns.After(1.2, Check) end) -- (a moment after the flight map has been read: Core/Flight.lua)
-- You died twice where the list wants you: a new one without it, right away.

function L.Fell()
	local s = L.On() and not ns.Party.Shared() and plan and plan.stops[1]
	if not (s and s.kind == "do" and s.at) then return false end
	local n, level = 0, ns.PlayerLevel()
	for _, d in ipairs(ns.char.deaths or {}) do
		local at = d.l == level and d.t and time() - d.t < AGO and d.m and World(d.m, d.x, d.y)
		if at and at.c == s.at.c and U.Distance(at.x, at.y, s.at.x, s.at.y) <= CLOSE then n = n + 1 end
	end
	if n < 2 then return false end
	ns.Notify("Leaving that for later", string.format("You died there %d times. %s comes back when you're a level up.", n, s.q.name or "It"), "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01")
	L.because = "died twice"
	L.Make(nil, "hold")
	return true
end
ns:On("PLAYER_DEAD", function() ns.After(3, L.Fell) end)

-- A new level opens quests and makes others too easy: a new list, from the stop you're on.
ns:On("PLAYER_LEVEL_UP", function() if L.On() then ns.After(8, function() L.because = "level up" L.Make(nil, "hold") end) end end)

-- Time and XP while the planner is on, for the score.
local lastXP, lastMax, lastLevel
-- Standing around for more than a minute and a half isn't questing: that time counts for nothing.

local spot, still = nil, 0
local function Idle(xp)
	local m, x, y = ns.GetPlayerMapPos()
	local now = m and x and string.format("%s:%.4f:%.4f", m, x, y) or nil
	if not now or now ~= spot or xp ~= lastXP or UnitAffectingCombat and UnitAffectingCombat("player") or UnitOnTaxi and UnitOnTaxi("player") then still = 0 else still = still + 3 end
	spot = now
	return still > 90
end
local function Clock()
	local l = ns.char and ns.char.loop
	local xp, max = Num(UnitXP and UnitXP("player")), Num(UnitXPMax and UnitXPMax("player"))
	if not (l and l.on and xp and max) or (ns.Gold and ns.Gold.On()) or ns.Trip.On() then lastXP = nil return end -- (a gold run or a trip to town isn't the planner's doing)
	-- A loading screen says 0 for a moment, sometimes 0 of 0: that's no level gained
-- . Only a higher level is one; if the numbers come before it does, they wait for it.
	local level = ns.PlayerLevel()
	local up = lastXP and level > (lastLevel or level)
	if max <= 0 or lastXP and not up and (xp < lastXP or max ~= lastMax) then return end
	if lastXP and not Idle(xp) then
		l.played = (l.played or 0) + 3
		local got = up and (lastMax or 0) - lastXP + xp or xp - lastXP
		if got > 0 then l.gained = (l.gained or 0) + got end
	end
	lastXP, lastMax, lastLevel = xp, max, level
	-- every five minutes a mark, for what the last hour made
	local marks = l.marks or {}
	l.marks = marks
	local last = marks[#marks]
	if not last or (l.played or 0) - last[1] >= 300 then
		marks[#marks + 1] = { l.played or 0, l.gained or 0 }
		while marks[2] and (l.played or 0) - marks[2][1] >= 3600 do table.remove(marks, 1) end
	end
end
L.Clock = Clock

-- The quest giver isn't there. You've been
-- takes the list on to the next. Without an answer it goes on by itself after three minutes of looking.
do -- (in a block of its own, and its state in one table: this file is at the 200 names Lua gives one piece of code)
local A = { ASK = 30, GIVE_UP = 180, met = {}, sec = 0 } -- seconds of looking; who was seen when; and: name, at, asked
local function Met(unit) local ok, name = pcall(UnitName, unit) name = ok and U.SafeString(name) if name then A.met[name] = GetTime() end end
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }) do ns:On(e, function() Met("npc") end) end
ns:On("NAME_PLATE_UNIT_ADDED", function(unit) if type(unit) == "string" then Met(unit) end end)
ns:On("PLAYER_TARGET_CHANGED", function() Met("target") end)
ns:On("UPDATE_MOUSEOVER_UNIT", function() Met("mouseover") end)
local function Seen(name) local at = A.met[name] return at and GetTime() - at < 120 and GetTime() >= at or false end
-- The list goes on without what this one gives: the quests it was, or nil when there's nothing of theirs to pick up any more.
local function Without(name)
	local gone, ids = {}, {}
	for _, o in ipairs(L.On() and plan and not building and plan.stops or {}) do
		if o.kind == "get" and o.q.giver and o.q.giver.name == name then gone[#gone + 1] = o ids[#ids + 1] = o.q.id end
	end
	if #gone == 0 then return nil end
	if A.name == name then A.name, A.sec, A.asked = nil, 0, nil end
	ns.db.absent = ns.db.absent or {}
	for _, o in ipairs(gone) do ns.db.absent[o.q.id] = ns.PlayerLevel() L.goneWhy = "absent" L.Skip(o) end
	return ids
end
function L.Absent()
	local s = L.On() and plan and not building and plan.stops[1]
	local who = s and s.kind == "get" and s.q.giver
	local m, x, y = ns.GetPlayerMapPos()
	local here = who and who.name and m and x and World(m, x, y)
	if not here or here.c ~= s.at.c or U.Distance(here.x, here.y, s.at.x, s.at.y) > 25 or UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
		or UnitAffectingCombat and UnitAffectingCombat("player") or UnitOnTaxi and UnitOnTaxi("player") then A.at = nil return end
	if A.name ~= who.name then A.name, A.sec, A.at, A.asked = who.name, 0, nil, nil end
	if Seen(A.name) then A.sec, A.asked = 0, nil return end
	if A.at and U.Distance(here.x, here.y, A.at.x, A.at.y) > 1 then A.sec = A.sec + 3 end
	A.at = here
	if A.sec < A.ASK then return end
	local name = A.name
	if A.sec < A.GIVE_UP then
		if A.asked ~= name then
			A.asked = name
			ns.Notify("Can't find " .. name .. "?", "Could be upstairs, downstairs or indoors. Nobody there? Click here and your list goes on without this one.", nil, nil,
				function() if not Seen(name) then Without(name) end end, 20)
		end
		return
	end
	local ids = Without(name)
	A.name, A.sec, A.asked = nil, 0, nil
	if not ids then return end
	ns.Notify(name .. " isn't here", "Maybe later, after some other quest. Your list goes on without " .. (#ids == 1 and "it" or "them") .. ". Click: bring it back.", nil, "quests", function()
		for _, id in ipairs(ids) do ns.db.absent[id] = nil L.Unskip(id) end
	end)
end
end

ns:On("MarchingOrders_Ready", function()
	if not ns.char.idleFixed then -- what it learned while time away from the keyboard still counted
		ns.char.idleFixed = true
		if (ns.char.loopSlack or 0) > 1.45 then ns.char.loopSlack = 1.4 end
	end
	if not ns.char.slack67 then -- learned from named creatures that counted as one quick kill
		ns.char.slack67 = true
		if (ns.char.loopSlack or 0) > 1.6 then ns.char.loopSlack = 1.4 end
	end
	C_Timer.NewTicker(3, ns.Protect(L.Absent))
	C_Timer.NewTicker(3, ns.Protect(function() Sample() Clock() Down() L.Homed() end))
	C_Timer.NewTicker(30, ns.Protect(Around))
	C_Timer.NewTicker(30, ns.Protect(L.NoShip))
	C_Timer.NewTicker(7, ns.Protect(function() if LogLoaded() and GetTime() - readyAt > 10 then L.Astray() end end))
	readyAt = GetTime()
	do -- (and what it counted too much before v0.63 goes, once)
		local l, most = ns.char.loop, Num(UnitXPMax and UnitXPMax("player"))
		if l and not l.marks and most and l.usual and (l.played or 0) > 3600 and (l.gained or 0) > most and l.gained / l.played * 3600 > l.usual * 1.6 then l.gained = l.gained - most end
	end
	if not ns.QuestLines or ns.PlayerLevel() >= 60 then return end
	if not ns.char.loopGot then -- (v0.70.2: what the lists of the last day made you pick up counts as that from the start. Core/Cleanup.lua)
		ns.char.loopGot = {}
		for _, line in ipairs(ns.char.loopLog or {}) do
			local t, id = tostring(line):match("^(%d+)|get|(%d+)|")
			if t and time() - tonumber(t) < 86400 then ns.char.loopGot[tonumber(id)] = ns.PlayerLevel() end
		end
	end
	local version = ns.char.loopList and ns.char.loopList.version
	local back = L.On() and L.Restore()
	if back then
		-- same list, same stop; then drop what got done meanwhile, and see how the other zones compare
		-- (after an update of Marching Orders: plan again with what it learned, from the stop you're on)
		ns.After(1, Changed)
		ns.After(7, Check)
		ns.After(32, Check)
		-- list of the version before began 2,400 yards off in another zone.)
		if version ~= ns.version and ns.char.loop then ns.char.loop.zone = nil end
		-- (the main road's flight masters, inns and camps aren't saved with a list: it's read again. And never from a quest log that isn't in yet.)
		local function Again(tries)
			if not (L.On() and plan) then return end
			if not LogLoaded() and tries < 8 then return ns.After(3, function() Again(tries + 1) end) end
			L.because = "login"
			L.Make(nil, version == ns.version and (not ns.Road.On() and "look" or "hold") or nil)
		end
		ns.After(version == ns.version and 20 or 9, function() Again(0) end)
	else
		-- (also while it's off: the Quests and Today pages say which zone suits you best right now)
		ns.After(L.On() and 5 or 12, function() if not plan then L.Make() end end)
	end
end)
ns:On("PLAYER_LOGOUT", function() if L.On() and plan and plan.stops[1] then Save() end end)

function L.Reset() -- tests
	epoch = epoch + 1
	waiting = nil
	plan, why, building, again, roading, soon, S, loaded, readyAt, extraAt, lastExtra = nil, nil, nil, nil, nil, false, nil, false, 0, nil, nil
	masters, worldOf, from, boats = nil, {}, nil, nil
	for id in pairs(skipped) do skipped[id] = nil end
	L.LogReset() L.ReadReset()
end
function L.SetPlan(p) plan = p end -- tests
