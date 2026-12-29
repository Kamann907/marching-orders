-- The main road (Data/Roads.lua, Core/Road.lua): finding your place on it at 1, 23 and 44 with whatever is in your log, and after a death,
-- a skip, a quest done early, a detour and a logout.
local check, ns, G, _, runTimers = unpack(ROADTEST)
local R, L, Q = ns.Road, ns.Loop, ns.Quests
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
Swap(_G, "UnitRace", function() return "Night Elf", "NightElf", 4 end)
Swap(_G, "UnitClass", function() return "Priest", "PRIEST", 5 end)
Swap(_G, "UnitFactionGroup", function() return "Alliance", "Alliance" end)
Swap(_G, "GetBindLocation", function() return nil end)
Swap(G, "quests", {}) Swap(G, "level", 1) Swap(G, "xp", 0) Swap(G, "mapID", 1438) Swap(G, "px", 0.587) Swap(G, "py", 0.443)
for _, k in ipairs({ "loop", "loopList", "loopSkips", "deaths", "paths", "pathsTold", "bindAt", "keepHome", "loopZone", "loopGoal", "trip" }) do Swap(MarchingOrdersCharDB, k, nil) end
MarchingOrdersCharDB.paths, MarchingOrdersCharDB.pathsTold, MarchingOrdersCharDB.deaths = {}, { [0] = true, [1] = true }, {}
Swap(ns.db.options, "road", true)
Swap(ns, "Notify", function() end)

local road = ns.Roads and ns.Roads.nightelf
check("road: there is one for the Night Elves", road ~= nil and road.side == "Alliance" and road.race == 4)
check("road: and it's yours", R.Mine() == road and R.On())

-- every word is one the follower reads, and every quest is in the data
do
	local w = R.Word("+456")
	check("road: a pick-up", w.kind == "get" and w.id == 456)
	w = R.Word("-456")
	check("road: a hand-in", w.kind == "hand" and w.id == 456)
	w = R.Word("456.2:3")
	check("road: an objective at its third place", w.kind == "do" and w.id == 456 and w.part == 2 and w.spot == 3)
	w = R.Word("456.1")
	check("road: an objective at its first place", w.kind == "do" and w.part == 1 and w.spot == 1)
	w = R.Word("9.1@1438,587,443")
	check("road: an objective at a spot of its own", w.kind == "do" and w.m == 1438 and math.abs(w.x - 0.587) < 1e-9 and math.abs(w.y - 0.443) < 1e-9)
	w = R.Word("F12")
	check("road: a flight path", w.kind == "path" and w.n == 12)
	w = R.Word("H27")
	check("road: an inn", w.kind == "home" and w.n == 27)
	w = R.Word("G14:88")
	check("road: a camp", w.kind == "camp" and w.level == 14 and w.n == 88)
	w = R.Word("G9")
	check("road: killing where you stand", w.kind == "camp" and w.level == 9 and w.n == nil)
	local words, bad, order = 0, {}, {}
	local got, done = {}, {}
	for level = 1, 59 do
		for i, s in ipairs(R.Steps(road, level)) do
			words = words + 1
			local q = s.id and Q.Get(s.id)
			if s.id and not q then bad[#bad + 1] = "no quest " .. s.id
			elseif s.kind == "get" then
				if q.min > level then bad[#bad + 1] = q.name .. " at " .. level .. " needs " .. q.min end
				if q.classes then bad[#bad + 1] = q.name .. " is a class's own" end
				got[s.id] = true
			elseif s.kind == "do" then
				if not got[s.id] then order[#order + 1] = s.id end
				if not q.parts[s.part] then bad[#bad + 1] = q.name .. " has no objective " .. s.part end
			elseif s.kind == "hand" then
				if not got[s.id] or done[s.id] then order[#order + 1] = s.id end
				done[s.id] = true
			elseif s.kind == "path" and not ns.FlightMasters[s.n] or s.kind == "home" and not ns.Inns[s.n] or s.kind == "camp" and s.n and not ns.GoldSpots[s.n] then bad[#bad + 1] = "no such place: " .. s.kind .. " " .. tostring(s.n)
			end
			if not s.kind then bad[#bad + 1] = "word " .. i .. " of level " .. level end
		end
	end
	check("road: a thousand steps and more", words > 1000, words)
	check("road: every step is in the data, and open at the level it stands under", #bad == 0, table.concat(bad, "; "):sub(1, 300))
	check("road: nothing is worked on or handed in before it's picked up", #order == 0, table.concat(order, ","):sub(1, 200))
	check("road: a level is read once", R.Steps(road, 7) == R.Steps(road, 7))
end

local function Hold(id, ready)
	local q, o = Q.Get(id), {}
	for i, p in ipairs(q.parts) do o[i] = { text = p.name, finished = ready or p.kind == "q", numRequired = p.work, numFulfilled = ready and p.work or 0 } end
	G.quests[id] = { onQuest = true, objectives = o, title = q.name }
end
local function Stand(level, m, x, y)
	G.level, G.mapID, G.px, G.py, G.now = level, m, x, y, G.now + 120
	ns.Flight.Forget() ns.Errands.Reset()
end
-- The road's own order: what's on the list comes in the order the road has it (your own quests aside).
local function InOrder(p, mine)
	local at, n = {}, 0
	for level = 1, 59 do
		for _, s in ipairs(R.Steps(road, level)) do
			n = n + 1
			if s.id then at[s.kind .. s.id .. (s.kind == "do" and "." .. s.part or "")] = at[s.kind .. s.id .. (s.kind == "do" and "." .. s.part or "")] or n end
		end
	end
	local last = 0
	for _, s in ipairs(p.stops) do
		if s.q.id > 0 and not (mine and mine[s.q.id]) then
			local part
			for i, o in ipairs(s.q.parts) do if o == s.part then part = i end end
			local k = at[s.kind .. s.q.id .. (s.kind == "do" and "." .. (part or 0) or "")]
			if not k or k < last then return false, s.q.name end
			last = k
		end
	end
	return true
end
-- Every pick-up on a list is open to you, after the hand-ins before it.
local function AllOpen(p)
	local handed = {}
	for _, s in ipairs(p.stops) do
		if s.kind == "hand" then handed[s.q.id] = true end
		if s.kind == "get" and s.q.id > 0 and not Q.Can(s.q.id, handed) then return false, s.q.name end
	end
	return true
end

-- a new character in Shadowglen
Stand(1, 1438, 0.587, 0.443)
local first = R.Steps(road, 1)[1]
local p = R.Follow()
check("road: at level 1 it starts with the road's first step", p and p.road and p.stops[1].kind == "get" and p.stops[1].q.id == first.id, p and p.stops[1] and p.stops[1].q.name)
check("road: at the one who gives it", p and p.stops[1].at.m == Q.Get(first.id).giver.m and math.abs(p.stops[1].at.mx - Q.Get(first.id).giver.x) < 1e-6)
check("road: in the road's order", p and InOrder(p), p and select(2, InOrder(p)))
check("road: nothing on it that isn't open yet", p and AllOpen(p), p and select(2, AllOpen(p)))
check("road: it stops at what has to wait for a level", p and #p.stops < 30, p and #p.stops)
check("road: with the sums a list has", p and p.seconds > 0 and p.xp > 0 and p.quests >= 2 and p.level == 1 and p.stops[2].travel ~= nil)

-- off unless you turn it on; and not for a party
ns.db.options.road = false
check("road: off, there's no such list", R.Follow() == nil and not R.On())
ns.db.options.road = true
Swap(L, "Group", function() return 2 end)
check("road: in a party the planner plans", R.Follow() == nil)
keep[#keep][1][keep[#keep][2]] = keep[#keep][3] keep[#keep] = nil

-- a quest done early is off it, and nothing else moves
local early
for _, s in ipairs(p.stops) do if s.kind == "get" and s.q.id ~= first.id and not early then early = s.q.id end end -- (not one that follows the first: that would close it)
G.quests[early] = { done = true }
local q2 = R.Follow()
local has = false
for _, s in ipairs(q2 and q2.stops or {}) do if s.q.id == early then has = true end end
check("road: a quest you did early isn't on the list", q2 and not has and q2.stops[1].q.id == first.id)
check("road: and the rest keeps its order", q2 and InOrder(q2))
G.quests[early] = nil

-- a detour: the same steps from somewhere else
Stand(1, 1438, 0.56, 0.60)
local far = R.Follow()
check("road: after a detour the same step is next", far and far.stops[1].q.id == first.id and far.stops[1].kind == "get")
check("road: and the way to it is counted from where you are", far and far.stops[1].travel > (p.stops[1].travel or 0) + 60, far and far.stops[1].travel)
Stand(1, 1438, 0.587, 0.443)

-- a death: twice where a quest wants you, and it's left for later
local grave
for _, s in ipairs(p.stops) do if s.kind == "do" and not grave then grave = s end end
for _, o in ipairs(grave.work.stops) do
	for _, at in ipairs(o.kind == "do" and o.places or {}) do
		for _ = 1, 2 do table.insert(MarchingOrdersCharDB.deaths, { l = 1, t = time(), m = at.m, x = at.mx, y = at.my }) end
	end
end
local after = R.Follow()
has = false
for _, s in ipairs(after and after.stops or {}) do if s.q.id == grave.q.id then has = true end end
check("road: where you died twice isn't on the list", not has, grave.q.name)
check("road: and what's left is still the road", after == nil or (after.road and InOrder(after)))
MarchingOrdersCharDB.deaths = {}

-- your own quest, one the road doesn't have: worked in, or named as left for later
local onRoad = {}
for level = 1, 59 do for _, s in ipairs(R.Steps(road, level)) do if s.id then onRoad[s.id] = true end end end
local own
for _, id in ipairs(Q.ByMap()[1438] or {}) do
	local q = Q.Get(id)
	if not own and not onRoad[id] and q.level <= 4 and not q.classes and not q.races and #q.parts > 0 and q.taker and Q.Can(id) then own = id end
end
if own then
	Hold(own)
	local mine = R.Follow()
	local inList, inLeft = false, false
	for _, s in ipairs(mine and mine.stops or {}) do if s.q.id == own then inList = true end end
	for _, l in ipairs(mine and mine.left or {}) do if l.q.id == own then inLeft = true end end
	check("road: a quest of your own is worked in or named", mine and (inList or inLeft), Q.Get(own).name)
	check("road: and the road's steps keep their order around it", mine and InOrder(mine, { [own] = true }))
	G.quests[own] = nil
end

-- through the game's own doors: Start, a skip, a logout
local function Go() for i = 1, 3000 do runTimers() G.now = G.now + 0.02 if i > 40 and L.Plan() and not select(3, L.Plan()) then break end end return L.Plan() end
L.Reset()
L.Start(true)
local live = Go()
check("road: Start gives the road's list", live and live.road and live.stops[1].q.id == first.id, live and live.stops[1] and live.stops[1].q.name)
local skip
for _, s in ipairs(live.stops) do if s.kind == "get" and s.q.id > 0 and s.q.id ~= first.id and not skip then skip = s end end
L.Skip(skip)
for _ = 1, 5 do runTimers() end
L.Make(nil, "hold")
live = Go()
has = false
for _, s in ipairs(live and live.stops or {}) do if s.q.id == skip.q.id then has = true end end
check("road: a quest you skipped stays off the next list", live and live.road and not has, skip.q.name)
check("road: which starts where it did", live and live.stops[1].q.id == first.id)
L.Unskip(skip.q.id, true)
-- pick up the first quest, log out, log in
Hold(first.id)
L.Make(nil, "hold")
live = Go()
local was = live and live.stops[1]
check("road: with its first quest in the log, the next step leads", was and not (was.kind == "get" and was.q.id == first.id))
local saved = MarchingOrdersCharDB.loopList
check("road: the list is kept with the character", saved ~= nil and #saved.stops > 0)
L.Reset()
MarchingOrdersCharDB.loopList = saved
check("road: after a logout the list is back", L.Restore() and L.Plan() ~= nil)
L.Make(nil, "hold")
live = Go()
check("road: and it's the road again, on the same step", live and live.road and live.stops[1].kind == was.kind and live.stops[1].q.id == was.q.id, live and live.stops[1] and live.stops[1].q.name)
L.Stop(true)
L.Reset()
G.quests = {}

do
	G.quests = {}
	Stand(13, 1439, 0.37, 0.44)
	for l = 1, 12 do for _, s in ipairs(R.Steps(road, l)) do if s.kind == "hand" then G.quests[s.id] = { done = true } end end end
	local on = R.Follow()
	check("road: whoever came by it is on it", on and on.road and #on.stops >= 3, on and #on.stops)
	G.quests = {}
	for l = 1, 12 do
		local n = 0
		for _, s in ipairs(R.Steps(road, l)) do if s.kind == "hand" then n = n + 1 if n % 3 == 0 then G.quests[s.id] = { done = true } end end end
	end
	check("road: whoever came another way gets the planner's list, town by town", R.Follow() == nil)
	L.Reset() L.Start(true)
	local own = Go()
	check("road: and that list is one", own and not own.road and own.towns and #own.stops > 0, own and #own.stops)
	L.Stop(true) L.Reset()
	G.quests = {}
end

-- joining late, with whatever is in the log: a third of the easy quests done, four random ones held
local function Join(level, m, x, y)
	G.quests = {}
	Stand(level, m, x, y)
	local held, n = {}, 0
	for l = 1, level - 6 do for _, id in ipairs(Q.AtLevel(l)) do if id % 3 == 0 then G.quests[id] = { done = true } end end end
	for l = level - 3, level do
		for _, id in ipairs(Q.AtLevel(l)) do
			local q = Q.Get(id)
			if n < 4 and id % 7 == 3 and not q.classes and not q.dungeon and q.taker and Q.Can(id) then Hold(id) held[id] = true n = n + 1 end
		end
	end
	return held, n
end
for _, at in ipairs({ { 23, 1440, 0.36, 0.50, "Astranaar" }, { 44, 1446, 0.52, 0.28, "Gadgetzan" } }) do
	local level = at[1]
	local held, n = Join(level, at[2], at[3], at[4])
	local j = R.Follow()
	local tag = "road: joining at " .. level .. ": "
	check(tag .. "four random quests in the log", n == 4, n)
	if j then
		local low, levels, gray = true, {}, true
		for l = math.max(1, level - 4), math.min(59, level + 2) do for _, s in ipairs(R.Steps(road, l)) do if s.id then levels[s.id] = true end end end
		for _, s in ipairs(j.stops) do
			if s.q.id > 0 and not held[s.q.id] then
				if not levels[s.q.id] then low = false end
				if s.q.level < level - 7 then gray = false end
				if s.kind == "get" and s.q.level < level - 3 then -- from further back than two levels only what still pays in full
					local back = true
					for l = level - 2, math.min(59, level + 2) do for _, o in ipairs(R.Steps(road, l)) do if o.id == s.q.id then back = false end end end
					if back then low = false end
				end
			end
		end
		check(tag .. "the list is the road around that level, not its beginning", j.road and low)
		check(tag .. "nothing gray on it", gray)
		check(tag .. "every pick-up is open to somebody who didn't do the road before", AllOpen(j), select(2, AllOpen(j)))
		check(tag .. "in the road's order", InOrder(j, held), select(2, InOrder(j, held)))
		local told = 0
		for id in pairs(held) do
			for _, s in ipairs(j.stops) do if s.q.id == id then told = told + 1 break end end
			for _, l in ipairs(j.left) do if l.q.id == id then told = told + 1 break end end
		end
		check(tag .. "each of the random quests is worked in or named", told >= n, told)
		check(tag .. "the first way is from where you stand", j.stops[1].travel ~= nil and j.stops[1].travel < 7200, j.stops[1].travel)
	else
		L.Reset()
		L.Start(true)
		local b = Go()
		check(tag .. "where the road has too little, the planner's own list comes", b and not b.road and #b.stops > 0)
		L.Stop(true)
		L.Reset()
	end
end

-- an inn the road left for another one isn't gone back to
do
	G.quests = {}
	local homes = {}
	for level = 1, 59 do for _, s in ipairs(R.Steps(road, level)) do if s.kind == "home" then homes[#homes + 1] = { s = s, level = level } end end end
	local a, b
	for i = 2, #homes do if not a and homes[i].level - homes[i - 1].level <= 1 and homes[i].s.n ~= homes[i - 1].s.n then a, b = homes[i - 1], homes[i] end end
	check("road: it sets an inn more than once on the way", #homes >= 3, #homes)
	if a then
		local inn = ns.Inns[b.s.n]
		MarchingOrdersCharDB.bindAt = { name = "there", m = inn[1], x = inn[2], y = inn[3] }
		Stand(b.level, inn[1], inn[2], inn[3])
		local list = R.Follow()
		local back = false
		for _, s in ipairs(list and list.stops or {}) do if s.kind == "town" and s.work.errand.key == "home:" .. ns.Inns[a.s.n][4] then back = true end end
		check("road: the inn before the one you're home at isn't on the list again", not back, ns.Inns[a.s.n][4])
		MarchingOrdersCharDB.bindAt = nil
	end
end

-- behind the road: its next step needs a level you don't have. Then it says where it goes on, and the planner fills in there.
do
	G.quests = {}
	local at, need
	for level = 5, 30 do
		for _, s in ipairs(R.Steps(road, level)) do
			local q = s.kind == "get" and Q.Get(s.id)
			if q and not at and q.min == level and not q.all and not q.any and not q.parent then at, need = s, level end
		end
	end
	if at then
		-- everything the road has before that step is done, and you're a level short
		local stop = false
		for level = 1, need do
			for _, s in ipairs(R.Steps(road, level)) do
				if s == at then stop = true end
				if not stop and s.id then G.quests[s.id] = { done = true } end
			end
		end
		local giver = Q.Get(at.id).giver
		Stand(need - 1, giver.m, giver.x, giver.y)
		MarchingOrdersCharDB.bindAt = nil
		for _, m in ipairs(ns.FlightMasters) do MarchingOrdersCharDB.paths[m[4]:lower()] = true end
		local list, near = R.Follow()
		local waits = true
		for _, s in ipairs(list and list.stops or {}) do if s.q.id == at.id then waits = false end end
		check("road: a step that needs a level you don't have isn't on the list", waits, Q.Get(at.id).name)
		check("road: and when that leaves too little, it says where the road goes on", list ~= nil or near == giver.m, near)
		MarchingOrdersCharDB.paths = {}
	end
	G.quests = {}
end

for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
ns.Errands.Reset() L.Reset() ns.Flight.Forget()
