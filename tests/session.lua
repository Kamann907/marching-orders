local check, ns, G, fire, runTimers = unpack(SESSION)
local L, Q, C, P = ns.Loop, ns.Quests, ns.Cleanup, ns.Peril
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
Swap(_G, "UnitRace", function() return "Night Elf", "NightElf", 4 end)
Swap(_G, "UnitClass", function() return "Hunter", "HUNTER", 3 end)
Swap(_G, "UnitFactionGroup", function() return "Alliance", "Alliance" end)
Swap(_G, "GetBindLocation", function() return nil end)
Swap(G, "quests", {}) Swap(G, "level", 43) Swap(G, "xp", 0) Swap(G, "mapID", 1418) Swap(G, "px", 0.45) Swap(G, "py", 0.43)
for _, k in ipairs({ "loop", "loopList", "loopSkips", "loopGot", "deaths", "paths", "pathsTold", "bindAt", "keepHome", "loopZone", "loopGoal", "trip" }) do Swap(MarchingOrdersCharDB, k, nil) end
MarchingOrdersCharDB.paths, MarchingOrdersCharDB.pathsTold, MarchingOrdersCharDB.deaths = {}, { [0] = true, [1] = true }, {}
Swap(ns.db.options, "road", false)
Swap(ns, "Notify", function() end)
Q.Reset() P.Reset() L.Reset()

-- everything the Badlands quests want done before them is done
local DONE = { 718, 707, 738, 739, 704, 720, 721, 722, 723, 724, 725, 726 }
local function Log(held)
	G.quests = {}
	for _, id in ipairs(DONE) do G.quests[id] = { title = "done", done = true, objectives = {} } end
	for _, id in ipairs(held) do
		G.quests[id] = { title = Q.Get(id).name, onQuest = true, objectives = { { text = "0/10", finished = false, numRequired = 10, numFulfilled = 0 } } }
	end
end
local function Stop(kind, id)
	local q = Q.Get(id)
	local who = kind == "hand" and q.taker or q.giver
	local c, x, y = ns.MapToWorld(who.m, who.x, who.y)
	return { kind = kind, q = q, at = { c = c, x = x, y = y, m = who.m, mx = who.x, my = who.y }, part = kind == "do" and q.parts[1] or nil, sec = 9, travel = 0, places = { { c = c, x = x, y = y, m = who.m, mx = who.x, my = who.y } } }
end
local function Plan(extra)
	local stops = {}
	for _, w in ipairs({ { "do", 710 }, { "hand", 710 }, { "get", 711 }, { "do", 711 }, { "hand", 711 }, { "get", 712 }, { "do", 712 }, { "hand", 712 }, { "get", 716 }, { "hand", 716 },
		{ "do", 732 }, { "hand", 732 }, { "do", 733 }, { "hand", 733 } }) do stops[#stops + 1] = Stop(w[1], w[2]) end
	for _, w in ipairs(extra or {}) do stops[#stops + 1] = Stop(w[1], w[2]) end
	MarchingOrdersCharDB.loop = { on = true, began = 1 }
	L.Reset()
	L.SetPlan({ stops = stops, works = {}, left = {}, at = time(), zone = 1418, rate = 1, quests = 6 })
	return #stops
end
local function Has(id, kind)
	local n = 0
	for _, s in ipairs(L.Plan().stops) do if s.q.id == id and (not kind or s.kind == kind) then n = n + 1 end end
	return n
end

check("session: the Badlands quests are in the data", Q.Get(710) and Q.Get(711) and Q.Get(712) and Q.Get(716) and Q.Get(734) and Q.Get(732) and Q.Get(733) and true)

-- a loading screen ----------------------------------------------------------------------------------------------------------------
do
	Log({ 710, 732, 733 })
	local n = Plan()
	G.now = G.now + 60
	L.Trim()
	check("hearth: nothing to drop while he holds his quests", #L.Plan().stops == n, #L.Plan().stops)
	-- the screen comes up and the quest log reads as empty
	local log = G.quests
	fire("LOADING_SCREEN_ENABLED")
	G.quests = {}
	L.Trim() L.LookAround() fire("QUEST_LOG_UPDATE") runTimers() runTimers()
	check("hearth: an empty quest log behind a loading screen drops nothing", #L.Plan().stops == n and not L.Readable(), #L.Plan().stops)
	-- the screen goes, the log still empty for a moment
	fire("LOADING_SCREEN_DISABLED")
	L.Trim() L.LookAround()
	check("hearth: nor in the first seconds after it", #L.Plan().stops == n, #L.Plan().stops)
	G.now = G.now + 6
	L.Trim() L.LookAround()
	check("hearth: nor while every quest he held is missing at once", #L.Plan().stops == n and not L.Readable(), #L.Plan().stops)
	G.quests = log
	L.Trim()
	check("hearth: the log is back, and the list is whole", #L.Plan().stops == n and L.Readable() and Has(710) == 2 and Has(732) == 2 and Has(733) == 2)
	-- another kind of screen (a ship, a dungeon door)
	fire("PLAYER_LEAVING_WORLD")
	G.quests = {}
	L.Trim() L.LookAround()
	check("hearth: the same on the way through a door", #L.Plan().stops == n, #L.Plan().stops)
	G.quests = log
	fire("PLAYER_ENTERING_WORLD", false, false)
	G.now = G.now + 6
	L.Trim()
	check("hearth: and through it", #L.Plan().stops == n and L.Readable())

	G.quests[733] = nil
	L.Trim()
	check("dropped: one quest out of the log is off the list at once", Has(733) == 0 and Has(710) == 2 and Has(732) == 2, Has(733))
	G.quests[710], G.quests[732] = nil, nil
	L.Trim()
	check("dropped: all of them at once isn't believed right away", Has(710) == 2 and Has(732) == 2)
	G.now = G.now + 21
	L.Trim()
	check("dropped: but it is after twenty seconds", Has(710) == 0 and Has(732) == 0, Has(710) + Has(732))
end

-- a skip takes the rest of the line with it -----------------------------------------------------------------------------------------
do
	Log({ 710, 732, 733 })
	Plan({ { "get", 734 }, { "hand", 734 } })
	G.now = G.now + 60
	local first
	for _, s in ipairs(L.Plan().stops) do if s.q.id == 711 and s.kind == "get" then first = s end end
	L.Skip(first)
	check("skip: the quest is off the list", Has(711) == 0, Has(711))
	check("skip: and so is what only it opens, and what that opens", Has(712) == 0 and Has(716) == 0, Has(712) .. " " .. Has(716))
	check("skip: and the quest that wants the third one done", Has(734) == 0, Has(734))
	check("skip: what he holds stays", Has(710) == 2 and Has(732) == 2 and Has(733) == 2)
	check("skip: only the one he skipped is written down as skipped", L.IsSkipped(711) and not L.IsSkipped(712) and not L.IsSkipped(716))

	-- dropped from the clean-up page: the same
	Log({ 713 })
	MarchingOrdersCharDB.loop = { on = true, began = 1 }
	L.Reset()
	L.SetPlan({ stops = { Stop("hand", 713), Stop("get", 714), Stop("hand", 714), Stop("get", 715), Stop("hand", 715), Stop("get", 733), Stop("hand", 733) }, works = {}, left = {}, at = time(), zone = 1418, rate = 1, quests = 4 })
	G.now = G.now + 60
	L.LeaveOut({ 713 })
	check("skip: a quest dropped from the log takes its line off the list too", Has(713) == 0 and Has(714) == 0 and Has(715) == 0 and Has(733) == 2, Has(714) .. " " .. Has(715))
	-- one of two ways in: the other still opens it
	local two = Q.Get(733)
	Swap(two, "any", { 713, 718 })
	L.Reset()
	L.SetPlan({ stops = { Stop("hand", 713), Stop("get", 733), Stop("hand", 733) }, works = {}, left = {}, at = time(), zone = 1418, rate = 1, quests = 2 })
	L.LeaveOut({ 713 })
	check("skip: a quest with another way in stays", Has(733) == 2, Has(733))
end

do
	Log({ 710 })
	MarchingOrdersCharDB.loop = { on = true, began = 1 }
	MarchingOrdersCharDB.loopGot = nil
	L.Reset()
	L.SetPlan({ stops = { Stop("get", 703), Stop("do", 703), Stop("hand", 703), Stop("do", 710), Stop("hand", 710) }, works = {}, left = {}, at = time(), zone = 1418, rate = 1, quests = 2 })
	G.now = G.now + 60
	G.quests[703] = { title = "Barbecued Buzzard Wings", onQuest = true, objectives = { { text = "0/4", finished = false, numRequired = 4, numFulfilled = 0 } } }
	L.Trim()
	check("clean-up: a quest picked up for a list is remembered as that", MarchingOrdersCharDB.loopGot and MarchingOrdersCharDB.loopGot[703] == 43, MarchingOrdersCharDB.loopGot and MarchingOrdersCharDB.loopGot[703])
	-- the list loses it (or moves on to another zone): the page still keeps it
	L.SetPlan({ stops = { Stop("do", 710), Stop("hand", 710) }, works = {}, left = {}, at = time(), zone = 1418, rate = 1, quests = 1 })
	local list
	C.Forget()
	for _ = 1, 400 do list = C.List() if list then break end runTimers() end
	local e
	for _, part in ipairs(list and { list.keep, list.drop } or {}) do for _, x in ipairs(part) do if x.id == 703 then e = x end end end
	check("clean-up: and isn't offered for dropping", e and not e.on and e.why == "your list had you take it: still to do", e and e.why)
	-- two levels on it's judged like any other
	G.level = 45
	C.Forget()
	list = nil
	for _ = 1, 400 do list = C.List() if list then break end runTimers() end
	e = nil
	for _, part in ipairs(list and { list.keep, list.drop } or {}) do for _, x in ipairs(part) do if x.id == 703 then e = x end end end
	check("clean-up: two levels later it's weighed like the rest", e and e.why ~= "your list had you take it: still to do", e and e.why)
	G.level = 43
	-- handed in: forgotten
	G.quests[703] = { title = "x", done = true, objectives = {} }
	C.Forget()
	for _ = 1, 400 do if C.List() then break end runTimers() end
	check("clean-up: forgotten once it's handed in", not (MarchingOrdersCharDB.loopGot and MarchingOrdersCharDB.loopGot[703]))

	-- a quest whose things can be bought is named by where it is, not by the auction house
	Log({ 703 })
	Swap(ns, "QuestGoods", setmetatable({ [703] = "3404:4:1" }, { __index = ns.QuestGoods }))
	Swap(ns.Shop, "Goods", function(id) if id == 703 then return { { id = 3404, count = 4, each = 50, days = 1 } } end end)
	Swap(ns.Shop, "Room", function() return 20 end)
	Swap(_G, "GetMoney", function() return 500000 end)
	L.Reset()
	local judged
	L.Judge(function(out) judged = out or false end)
	for _ = 1, 400 do if judged ~= nil then break end runTimers() end
	local j = judged and judged[703]
	check("clean-up: a quest with things to buy is said to be where it is", j and j.where == 1418, j and (tostring(j.where) .. " " .. tostring(j.zone)))
end

do
	P.Reset()
	local c, x, y = ns.MapToWorld(2548, 0.622, 0.859)
	check("perils: Farholde Keep's Donald Armstrong is no danger to the Alliance", c and P.Near(c, x, y, 43) == nil, c and P.Near(c, x, y, 43) and P.Near(c, x, y, 43).name)
	Swap(_G, "UnitFactionGroup", function() return "Horde", "Horde" end)
	P.Reset()
	local e = P.Near(c, x, y, 43)
	check("perils: he is one to the Horde", e ~= nil, e and e.name)
	local last = table.remove(keep)
	last[1][last[2]] = last[3]
	P.Reset()
end

-- words that fit a row ---------------------------------------------------------------------------------------------------------------
do
	check("words: a long thing is named by its first part", L.Brief("Lotwil's Shackles of Elemental Binding", 29) == "Lotwil's Shackles")
	check("words: a short one stays", L.Brief("Bracers of Rock Binding", 29) == "Bracers of Rock Binding")
	check("words: without an \"of\" it ends at a whole word", L.Brief("Sealed Company Request delivered to Hillsbrad council", 29) == "Sealed Company Request..")
	local s = Stop("do", 778)
	s.part = Q.Get(778).parts[1]
	check("words: the stop's line fits the box", #L.Describe(s, true) <= 33 and L.Describe(s, true):find("^Get Lotwil's Shackles"), L.Describe(s, true))
	check("words: and is whole where there's room", L.Describe(s):find("Lotwil's Shackles of Elemental Binding", 1, true), L.Describe(s))
end

for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
Q.Reset() P.Reset() L.Reset()
MarchingOrdersCharDB.loop = nil
