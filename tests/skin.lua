-- Skinning (Core/Gold.lua, Data/GoldSpots.lua): orange for your exact skill, moving on as it goes up. Run by tests/run.lua, on the
-- real map: SKIN = { check, ns, G }.
local check, ns, G = SKIN[1], SKIN[2], SKIN[3]
local S, Gold = ns.Climb, ns.Gold
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
local me = { rank = 104, max = 150 }
Swap(_G, "GetProfessions", function() return 1 end)
Swap(_G, "GetProfessionInfo", function() return "Skinning", 134366, me.rank, me.max end)
Swap(_G, "UnitFactionGroup", function() return "Alliance", "Alliance" end)
Swap(G, "level", 38) Swap(G, "mapID", 1432) Swap(G, "px", 0.557) Swap(G, "py", 0.428) Swap(G, "now", G.now + 9000)
Swap(ns.Loop, "KillTime", function() return 28 end)
Swap(ns.Loop, "Speed", function() return 8 end)
Swap(MarchingOrdersCharDB, "skinOdds", nil)
Swap(MarchingOrdersCharDB, "gold", nil)
Swap(MarchingOrdersCharDB, "fights", {})
local cards = {}
Swap(ns, "Notify", function(title, text, _, _, click) cards[#cards + 1] = { title, text, click } end)
local function Fresh() S.Reset() Gold.Reset() G.now = G.now + 100 end
Fresh()

-- the colors
check("skinning: what a beast takes", S.Need(8) == 1 and S.Need(15) == 50 and S.Need(19) == 90 and S.Need(20) == 100 and S.Need(24) == 120)
check("skinning: his crocolisks at 104 were green", S.Color(15, 104) == "green" and S.Color(14, 104) == "green")
check("skinning: the colors in order", S.Color(25, 120) == "red" and S.Color(24, 120) == "orange" and S.Color(20, 124) == "orange" and S.Color(20, 125) == "yellow" and S.Color(20, 149) == "yellow"
	and S.Color(20, 150) == "green" and S.Color(20, 199) == "green" and S.Color(20, 200) == "gray")

-- the camps
local bad, side = {}, {}
for i, c in ipairs(ns.SkinCamps) do
	local n = 0
	for k = 1, #c[4], 4 do
		n = n + c[4][k + 3]
		if type(c[4][k]) ~= "string" or c[4][k + 1] < 1 or c[4][k + 2] > 63 or c[4][k + 1] > c[4][k + 2] then bad[#bad + 1] = i end
	end
	if not BOUNDS[c[1]] or c[2] <= 0 or c[2] >= 100 or c[3] <= 0 or c[3] >= 100 or #c[4] % 4 ~= 0 or n < 6 then bad[#bad + 1] = i end
	if c.side then side[c.side] = true end
end
check("skinning: every camp is on a map, with who stands there", #ns.SkinCamps > 250 and #bad == 0 and side.Alliance and side.Horde, #ns.SkinCamps .. " camps, wrong: " .. table.concat(bad, " "))

local first = S.List("Skinning", 104, 300)[1]
check("skinning: at 104 in Loch Modan it isn't the crocolisks anymore", first and S.SpotColor(first.spot, 104) == "orange" and first.spot[4] >= 18, first and first.spot[8])
local places = { { 1432, 0.557, 0.428 }, { 1439, 0.37, 0.44 }, { 1434, 0.27, 0.77 }, { 1446, 0.51, 0.28 } }
for _, who in ipairs({ "Alliance", "Horde" }) do
	UnitFactionGroup = function() return who, who end
	G.level = 60
	local none, dull = {}, {}
	for _, p in ipairs(places) do
		G.mapID, G.px, G.py = p[1], p[2], p[3]
		for skill = 1, 299, 3 do
			Fresh()
			local e = S.List("Skinning", skill, 300)[1]
			if not e then none[#none + 1] = skill
			elseif S.SpotColor(e.spot, skill) ~= "orange" then dull[#dull + 1] = skill .. ":" .. S.SpotColor(e.spot, skill) end
			if e and e.spot.side and e.spot.side ~= who then none[#none + 1] = "side " .. skill end
		end
	end
	check("skinning: somewhere to go at every skill, " .. who, #none == 0, table.concat(none, " "))
	check("skinning: and it's orange, " .. who, #dull <= 20, #dull .. " of 400: " .. table.concat(dull, " "))
end
UnitFactionGroup = function() return "Alliance", "Alliance" end
G.level, G.mapID, G.px, G.py = 38, 1432, 0.557, 0.428

-- the way up, on paper
me.rank = 120
Fresh()
local road = S.Road(S.Mine("Skinning"), 9)
local at, okay, learned, said = 120, true, nil, {}
for _, r in ipairs(road) do
	said[#said + 1] = r.entry and (r.from .. "-" .. r.to .. " " .. r.entry.spot[8]) or r.train and ("learn " .. r.train.name .. " at " .. r.from) or "wall at " .. r.from
	if r.entry then
		okay = okay and r.from == at and r.to > r.from and (S.SpotColor(r.entry.spot, r.from) == "orange" or r.from >= 215) and r.entry.spot[5] <= 39 -- (level 39 beasts are orange up to 219)
		at = r.to
	elseif r.train then learned = learned or r.from end
end
check("skinning: the way up from 120, each place orange when you get there", okay and at >= 190, table.concat(said, " | "))
check("skinning: Expert comes in at 150", learned == 150, tostring(learned))
G.level = 6
me.rank, me.max = 1, 75
Fresh()
road = S.Road(S.Mine("Skinning"))
check("skinning: at level 6 it ends where your own level does", road[1] and road[1].entry and road[#road].wall and road[#road].from <= 60, road[#road] and tostring(road[#road].from))
G.level, me.rank, me.max = 38, 120, 150

math.randomseed(23)
Fresh()
cards = {}
S.Start("Skinning")
local r = MarchingOrdersCharDB.gold
check("skinning: Start is a run with the arrow on the camp", Gold.On() and S.On() and r.climb.from == 120 and Gold.Target().mapID == r.spot[1])
local places, skins, orange, greens, trained, hops = {}, 0, 0, 0, nil, 0
local seen = r.key
for _ = 1, 900 do
	local t = Gold.Target()
	if not (t and Gold.On()) then break end
	if G.mapID ~= t.mapID or math.abs(G.px - t.x) > 0.001 or math.abs(G.py - t.y) > 0.001 then
		G.mapID, G.px, G.py, G.now = t.mapID, t.x, t.y, G.now + 200 -- the trip
		S.Check()
		if r.key ~= seen then seen, hops = r.key, hops + 1 end
	elseif r.climb.train then
		trained, me.max, G.now = trained or me.rank, me.max + 75, G.now + 20
		S.Check()
	else
		local who = r.spot.who
		local k = math.random(0, #who / 4 - 1) * 4
		local level = math.random(who[k + 2], who[k + 3])
		local c = S.Color(level, me.rank)
		if c ~= "red" and me.rank < me.max then
			if me.rank < 215 then skins, orange = skins + 1, orange + (c == "orange" and 1 or 0) end
			if c == "green" or c == "gray" then greens = greens + 1 end
			if math.random() < (c == "orange" and 1 or c == "yellow" and 0.7 or c == "green" and 0.25 or 0) then me.rank = me.rank + 1 end
		end
		G.now = G.now + 18
		S.Check()
		if r.key ~= seen then seen, hops = r.key, hops + 1 places[#places + 1] = me.rank .. " " .. r.spot[8] end
	end
end
check("skinning: the run moves on by itself", hops >= 4, hops .. ": " .. table.concat(places, " | "))
check("skinning: nearly all of it orange, no greens to speak of", orange / skins > 0.6 and greens / skins < 0.05, string.format("%d skins, %d orange, %d green", skins, orange, greens))
check("skinning: the trainer in between, at the limit or on the way", trained and trained >= 125 and trained <= 150, tostring(trained))
check("skinning: as far as level 38 goes", me.rank >= 215 and not Gold.On(), me.rank)
local move, limit
for _, c in ipairs(cards) do move = move or c[1]:find("time to move on") and c limit = limit or c[1]:find("is your limit") and c end
check("skinning: it says where to next", move and move[2]:find("Next: ") and move[2]:find("Orange until"), move and move[1] .. " " .. move[2])
check("skinning: and what you got out of it", cards[#cards] and cards[#cards][2]:find("as far as your level goes"), cards[#cards] and cards[#cards][1])

-- ore and herbs the same way
for _, prof in ipairs({ "Mining", "Herbalism" }) do
	GetProfessionInfo = function() return prof, 134366, me.rank, me.max end
	G.level = 60
	local none, gray = {}, {}
	for _, p in ipairs({ { 1432, 0.557, 0.428 }, { 1439, 0.37, 0.44 }, { 1434, 0.27, 0.77 } }) do
		G.mapID, G.px, G.py = p[1], p[2], p[3]
		for skill = 1, 299, 4 do
			Fresh()
			local e = S.List(prof, skill, 300)[1]
			if not e then none[#none + 1] = skill
			else
				-- never worse than need be: when some loop is mostly orange and close by, it isn't a green one
				local c = S.SpotColor(e.spot, skill)
				local _, can = S.Of(e.spot, skill, "orange")
				if c == "gray" or can < e.spot.all / 2 then gray[#gray + 1] = skill .. ":" .. c .. " " .. e.spot[8] end
			end
		end
	end
	check("climbing: " .. prof .. ": somewhere to go at every skill", #none == 0, table.concat(none, " "))
	check("climbing: " .. prof .. ": and it teaches something", #gray == 0, table.concat(gray, " | "))
	-- a run from 1 to 300 at 60
	me.rank, me.max, G.mapID, G.px, G.py = 1, 75, 1432, 0.557, 0.428
	Fresh()
	cards = {}
	S.Start(prof)
	local r = MarchingOrdersCharDB.gold
	local seen, hops, taught, takes, got = r.key, 0, 0, 0, {}
	for _ = 1, 4000 do
		local t = Gold.Target()
		if not (t and Gold.On()) then break end
		G.mapID, G.px, G.py = t.mapID, t.x, t.y
		if r.climb.train then taught, me.max = taught + 1, me.max + 75 G.now = G.now + 40 S.Check()
		else
			local node = r.spot.nodes[math.random(1, #r.spot.nodes)]
			local c = S.Tint(node[3], me.rank)
			takes = takes + 1
			if c ~= "red" and me.rank < me.max and math.random() < (c == "orange" and 1 or c == "yellow" and 0.7 or c == "green" and 0.25 or 0) then me.rank = me.rank + 1 end
			G.now = G.now + 16
			Gold.Follow()
			S.Check()
		end
		if r.key ~= seen then seen, hops = r.key, hops + 1 got[#got + 1] = me.rank .. " " .. r.spot[8] end
	end
	check("climbing: " .. prof .. ": from 1 to 300 in one run, three ranks on the way", me.rank == 300 and taught == 3 and hops >= 5 and not Gold.On(), me.rank .. ", " .. taught .. " ranks, " .. hops .. " moves, " .. takes .. " nodes: " .. table.concat(got, " | "))
	me.rank, me.max = 90, 150
	Fresh()
	S.Start(prof)
	ns.Tracker.Update() ns.Tracker.Refresh()
	ns.Journal.Open("professions") ns.Journal.Render()
	local out = {}
	for _, c in ipairs(ns.Journal.Page.cards) do out[#out + 1] = (c.title or c.header or "") .. " " .. (c.badge or "") .. " " .. (c.body or "") end
	check("climbing: " .. prof .. ": the page", table.concat(out, " | "):find("Best for your skill: ") and table.concat(out, " | "):find("90 to %d+"), table.concat(out, " | "):sub(1, 600))
	Gold.Stop(true)
	G.level = 38
end
GetProfessionInfo = function() return "Skinning", 134366, me.rank, me.max end
G.level = 38

-- "Next": another one, and not back to the first right away
me.rank, me.max, G.mapID, G.px, G.py = 120, 150, 1432, 0.557, 0.428
Fresh()
S.Start("Skinning")
r = MarchingOrdersCharDB.gold
local one = r.key
Gold.Next()
local two = r.key
Gold.Next()
check("skinning: Next is somewhere else each time", one ~= two and r.key ~= one and r.key ~= two and r.climb.from == 120, one .. " " .. two .. " " .. r.key)
-- at the limit: the trainer first
Gold.Stop(true)
me.rank = 150
Fresh()
S.Start("Skinning")
r = MarchingOrdersCharDB.gold
check("skinning: at the limit the arrow goes to a trainer", r.climb.train and Gold.Target().label:find("Skinning trainer"), Gold.Target().label)
me.max = 225
G.now = G.now + 40
S.Check()
check("skinning: then on to the beasts", not r.climb.train and Gold.Target().mapID == r.spot[1] and S.SpotColor(r.spot, 150) == "orange")
ns.Tracker.Update() ns.Tracker.Refresh()
Gold.Stop(true)
-- a fight, a flight: nothing changes under you
me.rank, me.max = 120, 150
Fresh()
S.Start("Skinning")
r = MarchingOrdersCharDB.gold
local was = r.key
me.rank = 149
G.now = G.now + 100
Swap(_G, "UnitOnTaxi", function() return true end)
S.Check()
check("skinning: not while you're flying", r.key == was)
UnitOnTaxi = function() return false end
Gold.Stop(true)

-- your own odds, and a word when you're skinning greens without a run
me.rank = 104
Fresh()
cards = {}
check("skinning: a green is one in four by the book", S.Odds("green") == 0.25)
for i = 1, 37 do S.Count(15, 104, i % 3 == 0) end
check("skinning: then by your own", S.Odds("green") > 0.28 and S.Odds("green") < 0.34, S.Odds("green"))
check("skinning: four greens in a row: it says so once, with a place to go", #cards == 1 and cards[1][1]:find("green for your Skinning") and cards[1][2]:find("Orange for you at 104") and cards[1][3], #cards .. " " .. tostring(cards[1] and cards[1][2]))
cards[1][3]()
check("skinning: a click starts the run there", S.On() and S.SpotColor(MarchingOrdersCharDB.gold.spot, 104) == "orange")
Gold.Stop(true)
Fresh()
cards = {}
for _ = 1, 6 do S.Count(20, 104, true) end
check("skinning: oranges: not a word", #cards == 0)

-- the real thing: the cast, the corpse under the mouse, the point
MarchingOrdersCharDB.skinOdds = nil
Swap(ns.Fights, "SpellName", function(id) return id == 8613 and "Skinning" or "Auto Shot" end)
Swap(_G, "UnitExists", function(u) return u == "mouseover" or u == "player" end)
Swap(_G, "UnitIsDead", function(u) return u == "mouseover" end)
Swap(_G, "UnitLevel", function(u) return u == "mouseover" and 19 or G.level end)
SKIN[4]("UNIT_SPELLCAST_SENT", "player", "Young Threshadon", "cast", 8613)
SKIN[4]("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8613)
me.rank = 105
SKIN[5]()
local o = MarchingOrdersCharDB.skinOdds
check("skinning: a skin counts, with its color and its point", o and o.orange and o.orange.n == 1 and o.orange.up == 1, o and next(o))

-- what nobody can skin
local wrong = {}
for _, c in ipairs(ns.SkinCamps) do
	for i = 1, #c[4], 4 do
		local n = c[4][i]
		if n:find("Creeper$") and not n:find("Silithid") or n:find("Spider") or n:find("Lurker") or n:find("Buzzard") or n:find("Vulture") or n:find("Slayer$") or n:find("Bonepicker") or n:find("Owl$") or n:find("Crawler") or n:find("Frenzy$") then wrong[#wrong + 1] = n end
	end
end
check("skinning: no spiders, vultures, crabs or fish on the list", #wrong == 0, table.concat(wrong, ", "))
Fresh()
me.rank, me.max = 188, 225
Swap(G, "mapID", 1417) Swap(G, "px", 0.575) Swap(G, "py", 0.658)
local at188 = S.List("Skinning", 188, 300)[1]
check("skinning: his 188 in Arathi: the raptors", at188 and at188.spot[8] == "Highland Fleshstalker" and S.SpotColor(at188.spot, 188) == "orange", at188 and at188.spot[8])

-- the corpses know best
Fresh()
Swap(MarchingOrdersDB, "skins", nil)
S.Start("Skinning", at188)
local corpse, sign, loot = { guid = "Creature-1", name = "Highland Fleshstalker" }, false, 0
Swap(_G, "UnitExists", function(u) return u == "target" end)
Swap(_G, "UnitIsDead", function(u) return u == "target" end)
Swap(_G, "UnitIsPlayer", function() return false end)
Swap(_G, "UnitGUID", function(u) return u == "target" and corpse.guid or nil end)
Swap(_G, "UnitName", function(u) return u == "target" and corpse.name or "Me" end)
Swap(_G, "UnitLevel", function(u) return u == "target" and 37 or G.level end)
Swap(_G, "C_TooltipInfo", { GetUnit = function() return { lines = { { leftText = corpse.name }, { leftText = "Level 37 Beast" }, sign and { leftText = "|cffffd100Skinnable|r" } or { leftText = "Corpse" } } } end })
Swap(_G, "GetNumLootItems", function() return loot end)
Swap(_G, "GetLootSourceInfo", function() return corpse.guid, 1 end)
Swap(_G, "SPELL_FAILED_TARGET_UNSKINNABLE", "Creature is not skinnable")
local fire = SKIN[4]
local function Empty(guid, name, left)
	corpse, loot = { guid = guid, name = name }, 2
	fire("LOOT_READY") fire("LOOT_OPENED")
	fire("LOOT_SLOT_CLEARED") if not left then fire("LOOT_SLOT_CLEARED") end
	fire("LOOT_CLOSED")
	loot = 0
	for _ = 1, 3 do G.now = G.now + 1 SKIN[5]() end
end
cards = {}
Empty("Creature-1", "Highland Fleshstalker", true)
Empty("Creature-2", "Highland Fleshstalker", true)
check("skinning: something left in it says nothing", not (MarchingOrdersDB.skins or {})["Highland Fleshstalker"])
Empty("Creature-3", "Highland Fleshstalker")
fire("UPDATE_MOUSEOVER_UNIT") SKIN[5]()
check("skinning: one empty corpse isn't proof", not S.Barred("Highland Fleshstalker") and MarchingOrdersDB.skins["Highland Fleshstalker"].no == 1 and #cards == 0)
local was188 = MarchingOrdersCharDB.gold.key
Empty("Creature-4", "Highland Fleshstalker")
check("skinning: two are: off the list, and it says so", S.Barred("Highland Fleshstalker") and #cards == 1 and cards[1][1] == "Highland Fleshstalkers can't be skinned", cards[1] and cards[1][1])
local still = {}
for _, e in ipairs(S.List("Skinning", 188, 300)) do if e.spot[8]:find("Fleshstalker") then still[#still + 1] = e.key end end
check("skinning: nowhere sends you to them anymore", #still == 0 and S.On() and not MarchingOrdersCharDB.gold.spot[8]:find("Fleshstalker") and MarchingOrdersCharDB.gold.key ~= was188, MarchingOrdersCharDB.gold.spot[8])
sign = true
corpse = { guid = "Creature-5", name = "Highland Fleshstalker" }
fire("UPDATE_MOUSEOVER_UNIT") SKIN[5]()
check("skinning: one that can be puts them back", not S.Barred("Highland Fleshstalker") and S.List("Skinning", 188, 300)[1].spot[8]:find("Fleshstalker"))
sign, cards = false, {}
corpse = { guid = "Creature-6", name = "Plains Creeper" }
fire("UI_ERROR_MESSAGE", 50, "Creature is not skinnable")
check("skinning: the game saying no is enough, and no card for a beast that isn't on the list", S.Barred("Plains Creeper") and #cards == 0)
Gold.Stop(true)
Swap(MarchingOrdersCharDB, "gold", nil)

-- the page and the zone map
Fresh()
G.mapID, G.px, G.py = 1432, 0.557, 0.428
me.rank, me.max = 120, 150
for _, who in ipairs({ "in a run", "without" }) do
	if who == "in a run" then S.Start("Skinning") else Gold.Stop(true) end
	ns.Journal.Open("professions") ns.Journal.Render()
	local out = {}
	for _, c in ipairs(ns.Journal.Page.cards) do out[#out + 1] = (c.title or c.header or "") .. " " .. (c.badge or "") .. " " .. (c.body or "") end
	local text = table.concat(out, " | ")
	check("skinning: the page has the way up, " .. who, text:find("orange for you") and text:find("120 to 1%d%d") and text:find("Learn Expert"), text:sub(1, 700))
end
local here = S.Here(1424, 120)
check("skinning: the zone map knows its camps", #here >= 3 and here[1].color == "orange", #here)
check("skinning: and says so", ns.ZoneGuide and #ns.ZoneGuide.Facts(1424) > 0)
for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
Gold.Reset()
