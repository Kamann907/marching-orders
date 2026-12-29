-- Run by tests/run.lua, on the real map and quests: RESEARCH = { check, ns, G, fire, runTimers }.
local check, ns, G, fire, runTimers = unpack(RESEARCH)
local L, J, Q, P = ns.Loop, ns.Journal, ns.Quests, ns.Peril
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
Swap(G, "quests", {}) Swap(G, "now", G.now + 9000) Swap(G, "mapID", 1434) Swap(G, "px", 0.27) Swap(G, "py", 0.77) Swap(G, "level", 40)
Swap(MarchingOrdersDB, "options", ns.Util.CopyDefaults({}, MarchingOrdersDB.options))
for _, k in ipairs({ "loop", "loopList", "loopZone", "loopGoal", "loopSkips", "manualWaypoint", "errors", "deaths", "spec", "legacy" }) do Swap(MarchingOrdersCharDB, k, nil) end
Swap(_G, "InCombatLockdown", function() return false end)
Swap(_G, "IsResting", function() return false end) Swap(_G, "IsInInstance", function() return false end) Swap(_G, "UnitOnTaxi", function() return false end)
Swap(_G, "UnitIsDeadOrGhost", function() return false end)
local side, race, class = "Alliance", { "Night Elf", "NightElf", 4 }, { "Hunter", "HUNTER", 3 }
Swap(_G, "UnitFactionGroup", function() return side, side end)
Swap(_G, "UnitRace", function() return unpack(race) end)
Swap(_G, "UnitClass", function() return unpack(class) end)
Swap(_G, "C_EncodingUtil", dofile("tests/inflate.lua")) Swap(_G, "IsIndoors", function() return false end)
MarchingOrdersDB.options.ways = true
Q.Reset() L.Reset() P.Reset() P.Forget() ns.Ways.Forget()

-- the data ----------------------------------------------------------------------
local n, odd, wordy = 0, {}, {}
for id, text in pairs(ns.QuestNotes) do
	n = n + 1
	if not text:find("^[gdha]") then odd[#odd + 1] = id end
	for part in text:gmatch("[^|]+") do if #part > 420 then wordy[#wordy + 1] = id end end
end
check("research: hundreds of quests have advice, each for a moment of it", n > 600 and #odd == 0 and #wordy == 0, n .. " " .. table.concat(odd, ",") .. " long " .. table.concat(wordy, ","))
local bad = {}
for map, list in pairs(ns.Perils) do for _, r in ipairs(list) do if not (r[1] >= 0 and r[1] <= 1 and r[2] >= 0 and r[2] <= 1 and r[4] > 0 and r[4] < 70 and r[5] >= 0 and r[5] <= 3 and type(r[7]) == "string") then bad[#bad + 1] = map end end end
check("research: every danger has a spot, a level and a name", #bad == 0, table.concat(bad, ","))
bad = {}
for _, plans in pairs(ns.PressGuide) do for spec, g in pairs(plans) do for _, l in ipairs(g) do if type(l[2]) ~= "table" or type(l[3]) ~= "string" then bad[#bad + 1] = spec end end end end
check("research: what to press is there for every spec it names", #bad == 0 and ns.PressGuide.WARRIOR.Protection and ns.PressGuide.WARLOCK.Demonology and ns.PressGuide.DRUID.Restoration and true, table.concat(bad, ","))

-- dangers -----------------------------------------------------------------------
Swap(ns, "Perils", { [1434] = { { 0.40, 0.40, 0, 45, 1, false, "King Test", 77 }, { 0.60, 0.60, 0, 41, 0, false, "Plain Test", 78 }, { 0.20, 0.20, 0, 50, 1, "A", "Friend Test", 79 } } })
Swap(ns, "GuardPosts", { { 1434, 0.80, 0.80, 100, 50, "H", "Horde Town" }, { 1434, 0.10, 0.80, 100, 55, "A", "Our Town" } })
P.Reset()
local function At(x, y) local c, wx, wy = ns.MapToWorld(1434, x, y) return P.At(c, wx, wy, 40) end
check("perils: an elite five levels up is too much", At(0.40, 0.40) and At(0.40, 0.40).name == "King Test")
check("perils: a plain one a level up isn't", At(0.60, 0.60) == nil)
check("perils: your own side's people aren't either", At(0.20, 0.20) == nil and At(0.10, 0.80) == nil)
check("perils: the other side's town is", At(0.80, 0.80) and At(0.80, 0.80).town)
do
	local c, wx, wy = ns.MapToWorld(1434, 0.40, 0.40)
	check("perils: what you came for doesn't count", P.At(c, wx, wy, 40, { [77] = true }) == nil and P.At(c, wx, wy, 60) == nil)
	local shouted = {}
	Swap(_G, "RaidWarningFrame", {}) Swap(_G, "RaidNotice_AddMessage", function(_, text) shouted[#shouted + 1] = text end)
	Swap(ns.Macros, "KnowsSure", function(s) return s == "Feign Death" end) Swap(ns.Deaths, "Ready", function() return true end)
	Swap(ns.Macros, "Key", function() return "SHIFT-4" end)
	G.px, G.py = 0.40, 0.4159
	P.Check()
	check("perils: the warning comes in the middle of the screen, with the key that gets you out", #shouted == 1 and shouted[1]:find("King Test, elite 45, is around here%. Feign Death is on SHIFT%-4%."), shouted[1])
	G.now = G.now + 30 P.Check()
	check("perils: once, not every two seconds", #shouted == 1, #shouted)
	Swap(_G, "InCombatLockdown", function() return true end)
	G.now = G.now + 30
	check("perils: nearly dead: the key, right then", P.Low() and shouted[2] == "Feign Death! Press SHIFT-4.", shouted[2])
	do -- a Healthstone goes before Fear, not before Feign Death
		local was, knows = class, ns.Macros.KnowsSure
		local stone, cool, ready = ns.Warlock.Healthstone, ns.Deaths.ItemReady, ns.Macros.BestInBags
		ns.Warlock.Healthstone, ns.Deaths.ItemReady, ns.Macros.BestInBags = function() return 5512 end, function() return true end, function() return nil end
		G.now = G.now + 30 P.Low()
		check("perils: a hunter still feigns", shouted[3] == "Feign Death! Press SHIFT-4.", shouted[3])
		class = { "Warlock", "WARLOCK", 9 }
		ns.Macros.KnowsSure = function(x) return x == "Fear" end
		G.now = G.now + 30 P.Low()
		check("perils: a warlock eats the Healthstone first", shouted[4] == "Your Healthstone! Press SHIFT-4.", shouted[4])
		ns.Deaths.ItemReady = function() return false end
		G.now = G.now + 30 P.Low()
		check("perils: and fears when it's gone", shouted[5] == "Fear! Press SHIFT-4.", shouted[5])
		class, ns.Macros.KnowsSure, ns.Warlock.Healthstone, ns.Deaths.ItemReady, ns.Macros.BestInBags = was, knows, stone, cool, ready
		shouted[3], shouted[4], shouted[5] = nil, nil, nil
	end
	_G.InCombatLockdown = function() return false end
	MarchingOrdersDB.options.deathSense = false
	P.Forget() G.now = G.now + 900
	check("perils: the switch turns it off", P.Check() == nil and #shouted == 2)
	MarchingOrdersDB.options.deathSense = true
end
for i = #keep, 1, -1 do if keep[i][1] == ns and (keep[i][2] == "Perils" or keep[i][2] == "GuardPosts") then ns[keep[i][2]] = keep[i][3] end end
P.Reset() P.Forget()
G.px, G.py = 0.27, 0.77
do -- the walking map goes around them
	local W = ns.Ways
	local a, b = W.Place(1429, 0.42, 0.65), W.Place(1429, 0.64, 0.69)
	Swap(ns, "Perils", {}) Swap(ns, "GuardPosts", {}) P.Reset() W.Forget() W.Load(0)
	local free, path = W.Cost(a, b), W.Path(a, b)
	local mid = math.floor(#path / 4) * 2 + 1
	local bb = BOUNDS[1429]
	ns.Perils = { [1429] = { { (path[mid + 1] - bb[2]) / (bb[3] - bb[2]), (path[mid] - bb[4]) / (bb[5] - bb[4]), 0, 60, 1, false, "Gatekeeper", 5 } } }
	P.Reset() W.Forget() W.Load(0)
	local around = W.Cost(a, b)
	check("perils: the way past one costs more", free and around and around > free + 50, tostring(free) .. " " .. tostring(around))
	for i = #keep, 1, -1 do if keep[i][1] == ns and (keep[i][2] == "Perils" or keep[i][2] == "GuardPosts") and keep[i][3] and next(keep[i][3]) then ns[keep[i][2]] = keep[i][3] end end
	P.Reset() W.Forget()
end

-- what you can take, and what the planner thinks of it -----------------------------
for id, l in pairs(ns.QuestLimits) do
	local q = l.max and Q.Get(id)
	if q then local can, why = Q.Can(id, nil, l.max + 1) check("limits: too high for quest " .. id, not can and why ~= nil, why) break end
end
G.level = 40
do
	local skip, two, solo
	for id, how in pairs(ns.QuestPlan) do
		local q = Q.Get(id)
		if q and not q.dungeon and #q.parts > 0 then
			if how.skip and q.level <= 40 and (not skip or id < skip) then skip = id end
			if how.group == 2 and not how.solo and q.level >= 38 and q.level <= 41 and (not two or id < two) then two = id end
			if how.solo and how.solo > 40 and q.level <= 43 and (not solo or id < solo) then solo = id end
		end
	end
	local held = {}
	for _, id in ipairs({ skip or 0, two or 0, solo or 0 }) do if id ~= 0 then held[#held + 1] = id G.quests[id] = { title = Q.Get(id).name, onQuest = true, objectives = { { text = "Do it", finished = false, numFulfilled = 0, numRequired = 1 } } } end end
	Swap(C_QuestLog, "GetNumQuestLogEntries", function() return #held end)
	Swap(C_QuestLog, "GetInfo", function(i) return held[i] and { questID = held[i], title = G.quests[held[i]].title, level = Q.Get(held[i]).level, isHeader = false } or nil end)
	fire("QUEST_LOG_UPDATE") for _ = 1, 4 do runTimers() end
	local got
	L.Judge(function(out) got = out end)
	for _ = 1, 400 do if got then break end G.now = G.now + 0.1 runTimers() end
	got = got or {}
	local function Why(id) return id and got[id] and tostring(got[id].why) end
	check("plan: a quest nobody thinks worth it says so", skip and Why(skip) == "skip", tostring(skip) .. " " .. tostring(Why(skip)))
	check("plan: one for two waits while you're alone", two and (Why(two) == "elite" or Why(two) == "danger"), tostring(two) .. " " .. tostring(Why(two)))
	check("plan: and one that takes a higher level alone", solo and (Why(solo) == "elite" or Why(solo) == "danger"), tostring(solo) .. " " .. tostring(Why(solo)))
	G.quests = {}
end

-- advice in the box ----------------------------------------------------------------
do
	local id, text
	for i, t in pairs(ns.QuestNotes) do if t:find("^d") and Q.Get(i) and (not id or i < id) then id, text = i, t end end
	local said = ns.Tips.Notes(id, "d")
	check("tips: the advice for doing it", #said >= 1 and text:find(said[1], 2, true) == 2, said[1])
	check("tips: and not when you hand it in", #ns.Tips.Notes(id, "h") == (text:find("|h", 1, true) and 1 or 0))
end

-- pages: every zone and every dungeon, both sides ------------------------------------
local pages, notes, start, loot, titles = 0, 0, 0, 0, {}
for _, s in ipairs({ "Alliance", "Horde" }) do
	side = s
	race = s == "Horde" and { "Orc", "Orc", 2 } or { "Night Elf", "NightElf", 4 }
	P.Reset()
	for _, z in ipairs(ns.ZoneGuide.Zones()) do
		J.OpenMap(z[1])
		pages = pages + 1
		notes = notes + #ns.ZoneGuide.Notes(z[1])
		for _, p in ipairs(ns.ZoneGuide.Pins(z[1])) do if p.kind == "start" then start = start + 1 end end
	end
	for _, d in ipairs(ns.Dungeons) do
		J.OpenDungeon(d[1])
		for _, c in ipairs(J.Page.cards) do
			titles[c.title or ""] = (titles[c.title or ""] or 0) + 1
			for _, e in ipairs(c.list or {}) do if (e.sub or ""):find(": ") and e.color == ns.Kit.body then loot = loot + 1 e.fn() end end
		end
	end
	J.Close()
end
check("pages: every zone opens, with what others learned there", pages > 60 and notes > 60 and start > 5, pages .. " " .. notes .. " " .. start)
check("pages: a dungeon's bosses, the way in, what it needs, the gear for you", (titles["Who's in there"] or 0) >= 20 and (titles["The way in"] or 0) >= 10 and (titles["Also starts in there"] or 0) >= 1 and loot >= 20,
	(titles["Who's in there"] or 0) .. " " .. (titles["The way in"] or 0) .. " " .. (titles["Also starts in there"] or 0) .. " " .. loot)
check("pages: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == 0, (MarchingOrdersCharDB.errors or {})[1] and MarchingOrdersCharDB.errors[1].msg)

-- the Horde has trainers now ------------------------------------------------------------
do
	side = "Horde" G.mapID, G.px, G.py = 1454, 0.5, 0.5
	local none = {}
	for prof in pairs(ns.ProfTrainers) do for rank = 1, 3 do if #ns.ProfGuide.Trainers(prof, rank) == 0 then none[#none + 1] = prof .. rank end end end
	table.sort(none)
	check("trainers: the Horde has one for every profession", #none == 0 or table.concat(none, " "):gsub("Cooking%d", ""):gsub("First Aid%d", ""):gsub("Fishing%d", ""):match("^%s*$") ~= nil, table.concat(none, " "))
	local t = ns.ProfGuide.TrainerFor("Leatherworking", 1)
	check("trainers: the nearest one is in Orgrimmar", t and t.mapID == 1454, t and (t.npc .. " " .. t.mapID))
	ns.ProfGuide.ForSide("Horde")
	local said
	for _, s in ipairs(ns.ProfRoutes.Cooking) do if s[3] == "Curiously Tasty Omelet" then said = s[5] end end
	check("trainers: and recipes from their own people", said and said:find("Grom'gol") ~= nil, said)
	ns.ProfGuide.ForSide("Alliance")
	for _, s in ipairs(ns.ProfRoutes.Cooking) do if s[3] == "Curiously Tasty Omelet" then said = s[5] end end
	check("trainers: back again for the Alliance", said and said:find("Stormwind") ~= nil, said)
end

-- class things -----------------------------------------------------------------------------
do
	side, race, class = "Alliance", { "Human", "Human", 1 }, { "Mage", "MAGE", 8 }
	G.level, G.mapID, G.px, G.py = 24, 1453, 0.5, 0.8
	ns.Helpers.ForgetNearest()
	local cards = ns.ClassQuests.Cards()
	local all = {}
	for _, c in ipairs(cards) do all[#all + 1] = c.title .. ": " .. c.body end
	all = table.concat(all, "\n")
	check("mage: portals come from a portal trainer, the nearest named", all:find("Larimaine Purdue") ~= nil and all:find("20 silver") ~= nil, all)
	check("mage: Study, with the library's books", all:find("Garion Wendell") ~= nil and all:find("Theocritus") ~= nil, all)
	class = { "Paladin", "PALADIN", 2 }
	check("paladin: riding is free", table.concat(ns.ProfGuide.GoldLines({}), " "):find("paladin class quests") ~= nil)
	race = { "Skyborne", "Whatever", 95 }
	check("skyborne: their own riding trainer", ns.RidingTrainers[ns.Road.Race()][4] == "Genn Fairweather")
end
do -- the Skyborne's portal, a druid's way home
	class = { "Druid", "DRUID", 11 } G.level = 40
	L.Reset()
	G.mapID, G.px, G.py = 1450, 0.45, 0.45
	local sec, leg = L.TravelBetween(1450, 0.4415, 0.4523, 1438, 0.584, 0.94)
	check("druid: from Moonglade home by gryphon", sec and sec < 900, tostring(sec) .. " " .. tostring(leg and leg.kind))
	race = { "Human", "Human", 1 }
end
-- a camp around what you pick up ----------
do
	side, race, class = "Alliance", { "Human", "Human", 1 }, { "Warlock", "WARLOCK", 9 }
	G.level, G.mapID, G.px, G.py = 20, 1440, 0.300, 0.270
	Q.Reset() L.Reset() P.Reset()
	local function At(x, y, lv) local c, wx, wy = ns.MapToWorld(1440, x, y) return P.Camp(c, wx, wy, lv) end
	check("camp: the middle of it is one", At(0.323, 0.227) ~= nil and At(0.323, 0.227).names:find("Forsaken") ~= nil)
	check("camp: the west side isn't", At(0.301, 0.247) == nil)
	check("camp: long outgrown, nothing to say", At(0.323, 0.227, 30) == nil)
	local q = Q.Get(1010)
	local part = q.parts[1]
	local tip = table.concat(ns.Tips.All({ acts = { { kind = "do", q = q, part = part, left = 5 } } }), " | ")
	check("camp: the line says who stands there", tip:find("Forsaken Seeker") ~= nil and tip:find("outside it first") ~= nil, tip)
	local plan = L.Build(60, 1440)
	local fight
	for _, w in ipairs(plan and plan.works or {}) do if w.q.id == 1010 then fight = w.fight end end
	check("camp: the fights count in the list", fight == nil or fight > 0, fight)
	G.level = 42
end
-- died twice at the stop: the list goes on without it, by itself --------------------------
do
	side, race, class = "Alliance", { "Human", "Human", 1 }, { "Warlock", "WARLOCK", 9 }
	G.level, G.mapID, G.px, G.py = 20, 1440, 0.262, 0.387
	Q.Reset() L.Reset()
	G.quests = { [970] = { title = "The Tower of Althalaxx", onQuest = true, objectives = { { text = "Glowing Soul Gem: 0/1", finished = false, numFulfilled = 0, numRequired = 1 } } } }
	MarchingOrdersCharDB.deaths, MarchingOrdersCharDB.loopList = {}, nil
	local party = { IsInGroup, GetNumGroupMembers, IsInRaid } -- (two of them, as on that day: alone it isn't worth the time)
	IsInGroup, GetNumGroupMembers, IsInRaid = function() return true end, function() return 2 end, function() return false end
	local info, count = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries
	C_QuestLog.GetNumQuestLogEntries = function() return 1 end
	C_QuestLog.GetInfo = function(i) return i == 1 and { questID = 970, title = "The Tower of Althalaxx", level = 21, isHeader = false } or nil end
	L.Start() for _ = 1, 40 do runTimers() end
	local p = L.Plan()
	local c, wx, wy = ns.MapToWorld(1440, 0.314, 0.307)
	local part = Q.Get(970).parts[1] -- (the stop he was on; whether it's worth its time is another question)
	table.insert(p.stops, 1, { kind = "do", q = Q.Get(970), part = part, sec = 2520, travel = 60, at = { c = c, x = wx, y = wy, m = 1440, mx = 0.314, my = 0.307 }, work = { q = Q.Get(970), xp = 1650, fight = 0 } })
	MarchingOrdersCharDB.deaths = { { m = 1440, x = 0.305, y = 0.317, l = 20, t = time() - 1800, by = "Voidwalker Minion" } }
	check("died twice: once is bad luck", L.Fell() == false)
	table.insert(MarchingOrdersCharDB.deaths, { m = 1440, x = 0.308, y = 0.311, l = 20, t = time() - 5, by = "Voidwalker Minion" })
	check("died twice: twice is enough", L.Fell() == true)
	for _ = 1, 40 do runTimers() end
	local still, why
	for _, s in ipairs(L.Plan().stops) do if s.q.id == 970 then still = true end end
	for _, l in ipairs(L.Plan().left or {}) do if l.q.id == 970 then why = l.why end end
	check("died twice: it's off the list, and the page says why", not still and why == "died", why)
	IsInGroup, GetNumGroupMembers, IsInRaid = party[1], party[2], party[3]
	C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = info, count
	L.Stop(true) MarchingOrdersCharDB.deaths, G.quests, G.level = nil, {}, 42
	L.Reset()
end
SlashCmdList.MARCHINGORDERS("mailbox")
check("the nearest mailbox, by arrow", MarchingOrdersCharDB.manualWaypoint ~= nil and MarchingOrdersCharDB.manualWaypoint ~= false)

for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
Q.Reset() L.Reset() P.Reset() P.Forget() ns.Ways.Forget() ns.Helpers.ForgetNearest()
