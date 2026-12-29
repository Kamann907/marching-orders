-- The town trip (Core/Trip.lua): parts, materials, the order of the stops, buying and taking out, and the end of it.
local check, ns, G, _, runTimers = unpack(TRIP)
local T, L = ns.Trip, ns.Loop
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
local bags, bank, prof = {}, {}, {}
local function N(id, all) return (bags[id] or 0) + (all and bank[id] or 0) end
Swap(_G, "GetItemCount", N)
_G.C_Item = _G.C_Item or {} Swap(C_Item, "GetItemCount", N) Swap(C_Item, "GetItemNameByID", nil)
Swap(ns.Professions, "List", function() return prof end)
Swap(_G, "UnitRace", function() return "Night Elf", "NightElf" end)
Swap(_G, "UnitClass", function() return "Hunter", "HUNTER", 3 end)
Swap(_G, "UnitFactionGroup", function() return "Alliance", "Alliance" end)
local money = 1635172
Swap(_G, "GetMoney", function() return money end)
Swap(G, "quests", {}) Swap(G, "level", 41) Swap(G, "mapID", 1457) Swap(G, "px", 0.40) Swap(G, "py", 0.42)
local price = { [4304] = 459, [4234] = 284, [5504] = 39, [2692] = 45, [8365] = 110, [13758] = 65, [12208] = 220, [3713] = 160, [12184] = 350, [3685] = 144, [4291] = 500, [2321] = 100, [4236] = 1100 }
Swap(ns.Crafts, "Cost", function(id) return price[id] or 100, false end)
Swap(MarchingOrdersCharDB, "crafts", nil) Swap(MarchingOrdersCharDB, "rides", nil) Swap(MarchingOrdersCharDB, "trip", nil) Swap(MarchingOrdersCharDB, "loop", nil)
local said = {}
Swap(ns, "Notify", function(title, text, _, _, click) said[#said + 1] = { title, text, click } end)

local function By(list, field, v) for _, e in ipairs(list) do if e[field] == v then return e end end end
local function Fresh() G.now = G.now + 5 T.Reset() ns.Errands.Reset() end
local function Go() for i = 1, 2500 do runTimers() G.now = G.now + 0.02 if i > 60 and L.Plan() and L.Plan().trip and not select(3, L.Plan()) then break end end return L.Plan() end

prof = { { name = "Leatherworking", rank = 150, max = 150 }, { name = "Skinning", rank = 249, max = 300 }, { name = "Cooking", rank = 150, max = 225 }, { name = "First Aid", rank = 215, max = 225 } }
bags = { [4234] = 88, [4236] = 25, [2321] = 10, [4304] = 28, [5527] = 28, [8364] = 55, [8932] = 20 }
bank = { [4234] = 72, [4304] = 112, [2692] = 28, [13758] = 141, [12207] = 12, [7974] = 11, [5504] = 3 }
Fresh()
local parts = T.Parts()
local lw, cook, aid = By(parts, "key", "Leatherworking"), By(parts, "key", "Cooking"), By(parts, "key", "First Aid")
check("trip: the mount is on it once you can pay for it", By(parts, "key", "mount") and By(parts, "key", "mount").on)
check("trip: a profession at its cap goes by itself, to where the next rank is due", lw and lw.on and lw.target == 205, lw and lw.target)
check("trip: cooking too, when you've been buying for it, up to your cap", cook and cook.on and cook.target == 225, cook and cook.target)
prof[3].rank = 225 Fresh()
check("trip: and once you're there, on through the quest", By(T.Parts(), "key", "Cooking").target == 300)
prof[3].rank = 150 Fresh() T.SetTarget("Cooking", 300)
cook = By(T.Parts(), "key", "Cooking")
check("trip: first aid waits until you ask", aid and not aid.on)
check("trip: no gathering on it", By(parts, "key", "Skinning") == nil)
local names = {}
for _, leg in ipairs(cook.road) do for _, s in ipairs(leg.craft or {}) do names[#names + 1] = s.recipe .. s.n end if leg.rank then names[#names + 1] = leg.rank.name end end
check("trip: the recipes you have the most for", table.concat(names, ",") == "Goblin Deviled Clams28,Mithril Head Trout55,Artisan,Filet of Redgill141", table.concat(names, ","))
local function Need(id) return By(T.Need(), "id", id) or {} end
check("trip: heavy leather all there, some in the bank", Need(4234).need == 160 and Need(4234).missing == 0 and Need(4234).bank == 72)
check("trip: 20 thick leather short", Need(4304).missing == 20, Need(4304).missing)
check("trip: thread from the vendor", Need(4291).missing == 64 and Need(4291).from == "t")
check("trip: what the cooking quest wants", Need(12207).missing == 0 and Need(8932).bag == 20)
check("trip: the recipe counts as a thing to buy", Need(17062).missing == 1 and Need(13941).missing == 1)
check("trip: cooked isn't raw", #T.Mixed() == 2 and T.Mixed()[1].raw == "Tangy Clam Meat", #T.Mixed())
check("trip: worth going for", T.Due() and T.Line():find("your mount", 1, true) ~= nil, T.Line())

T.Start()
local p = Go()
check("trip: a plan of its own", p and p.trip and T.On())
local at = {}
for i, s in ipairs(p and p.stops or {}) do at[s.work.errand.key] = i end
local function Before(a, b) return at[a] and at[b] and at[a] < at[b] end
check("trip: materials before anything that needs them", Before("bank:trip", "craft:Leatherworking:205") and Before("auction:trip", "craft:Cooking:225") and Before("vendor:t", "craft:Leatherworking:205"))
check("trip: rank, then crafting", Before("rank:Leatherworking150", "craft:Leatherworking:205"))
check("trip: riding, then the mount, then the long way", Before("mount", "saber") and Before("mount", "rank:Cooking225"))
check("trip: cooking to 225, the quest, and on to 300", Before("craft:Cooking:225", "rank:Cooking225") and Before("rank:Cooking225", "craft:Cooking:300"))
local ah = p and p.stops[at["auction:trip"] or 1]
check("trip: your own auction house, not the neutral one", ah and ah.at.m ~= 1446 and ah.at.m ~= 1434, ah and ah.at.m)
check("trip: nothing else on it", #(p and p.works or { 1 }) == 0 and p.quests == 0)
local lines = p and p.stops[at["craft:Leatherworking:205"] or 1].work.errand
check("trip: says what you'll make", lines and lines.text and lines.text:find("15 Barbaric Shoulders", 1, true) ~= nil, lines and lines.text)
check("trip: goods for the auction house by item", #T.Goods() == 5, #(T.Goods() or {}))

-- a click at the bank: a stack at a time
local C = _G.C_Container or {} _G.C_Container = C
local stacks = { { 4304, 20 }, { 2692, 20 }, { 99999, 5 } }
Swap(C, "GetContainerNumSlots", function(b) return b == -1 and 3 or 0 end)
Swap(C, "GetContainerItemID", function(_, s) return stacks[s] and stacks[s][1] end)
Swap(C, "GetContainerItemInfo", function(_, s) return stacks[s] and { stackCount = stacks[s][2] } end)
local used = {}
Swap(C, "UseContainerItem", function(_, s) used[#used + 1] = s end)
check("trip: takes out what it needs, and leaves the rest", T.TakeOut() == 2 and used[1] == 1 and used[2] == 2, #used)

local shop = { { 4291, 500, 1 }, { 2321, 100, 1 }, { 1234, 5, 1 } }
local bought = {}
Swap(_G, "GetMerchantNumItems", function() return #shop end) Swap(_G, "GetMerchantItemID", function(i) return shop[i][1] end)
Swap(_G, "C_MerchantFrame", { GetItemInfo = function(i) return { price = shop[i][2], stackCount = shop[i][3] } end })
Swap(_G, "GetMerchantItemMaxStack", function() return 20 end)
Swap(_G, "BuyMerchantItem", function(i, n) bought[shop[i][1]] = (bought[shop[i][1]] or 0) + (n or 1) end)
Fresh()
local offer, cost = T.Offer()
check("trip: the vendor's part of it", #offer == 2 and cost == 64 * 500 + 20 * 100, cost)
T.BuyHere()
check("trip: all 64 threads", bought[4291] == 64 and bought[2321] == 20 and bought[1234] == nil, bought[4291])
money = 100
check("trip: not when you can't pay", T.BuyHere() == false)
money = 1635172

-- done with one, and the list moves on; done with all, and you're back to leveling
bags, bank = { [4234] = 160, [4236] = 25, [2321] = 30, [4291] = 64, [4304] = 160 }, {}
prof[3].rank, prof[3].max = 300, 300
MarchingOrdersCharDB.rides = 40 G.quests[95511] = { done = true }
Fresh() L.Make() p = Go()
check("trip: only Leatherworking left", p and #p.stops == 2 and p.stops[1].work.errand.key == "rank:Leatherworking150", p and #p.stops)
prof[1].max = 225
L.Trim()
check("trip: learned, on to the crafting", #L.Plan().stops == 1 and L.Plan().stops[1].work.errand.key == "craft:Leatherworking:205")
G.now = G.now + 5
local c = T.Craft("Leatherworking", 205)
check("trip: what to make now", c and c.recipe == "Barbaric Shoulders" and c.can == 15, c and c.can)
prof[1].rank = 205
L.Trim() L.Recheck()
for _ = 1, 60 do runTimers() G.now = G.now + 0.05 end
check("trip: over, by itself", not T.On())
local done
for _, s in ipairs(said) do if s[1] == "Town trip done" then done = true end end
check("trip: and says so", done)

-- spells on the way to somewhere else: the trainer next to the mount, and only what those spells cost
do
	Swap(ns.Helpers, "TrainableSplit", function(l) return l >= 41 and { 14310, 1510 } or {}, { 19882 } end)
	Swap(ns.Helpers, "TrainFirst", function() return { "a", "b", "c" }, 79000, { { name = "s14310", cost = 30000 }, { name = "s1510", cost = 18000 }, { name = "s19882", cost = 31000 } }, {} end)
	_G.C_Spell = _G.C_Spell or {} Swap(C_Spell, "GetSpellName", function(id) return "s" .. id end)
	MarchingOrdersCharDB.rides = nil G.level = 41 G.quests[95511] = nil
	G.mapID, G.px, G.py = 1437, 0.09, 0.59
	Fresh()
	local e
	for _, x in ipairs(ns.Errands.List(nil, true)) do if x.key == "train:41" then e = x end end
	check("spells: only what they cost, not the ones that can wait", e and e.text:find(ns.Shop.About(48000), 1, true) ~= nil, e and e.text)
	Swap(MarchingOrdersDB.options, "errands", true)
	local c, x, y = ns.MapToWorld(1439, 0.37, 0.44)
	local far = { stops = { { at = { c = c, x = x, y = y, m = 1439, mx = 0.37, my = 0.44 }, kind = "do", sec = 600, travel = 0, q = { id = 1, name = "x", parts = {} }, work = {} } }, works = {}, slack = 1 }
	L.Errands(far)
	local where, mount
	for i, s in ipairs(far.stops) do if s.kind == "town" and s.work.errand.key == "train:41" then where = s.at.m elseif s.kind == "town" and s.work.errand.key == "mount" then mount = i end end
	if mount then check("spells: where you're going anyway", where == 1457, where) else check("spells: the mount is worth the trip", false) end
	Swap(MarchingOrdersDB.options, "errands", false)
	MarchingOrdersCharDB.rides = 40 G.level = 41
end

-- out of fish three points early: the rest is bought first, and nobody is sent to Gadgetzan for a quest that isn't offered yet
do
	prof[1].rank, prof[1].max, prof[3].rank, prof[3].max = 205, 225, 175, 225
	bags, bank = { [8365] = 55, [17062] = 1, [13941] = 1, [13758] = 141, [12207] = 12, [7974] = 11, [8932] = 20 }, {}
	Fresh() T.Switch("Leatherworking", false) T.SetTarget("Cooking", 300) T.Start() Go()
	local first = L.Plan().stops[1]
	prof[3].rank, bags[8365], bags[17062] = 222, nil, nil
	Swap(ns.ProfGuide, "Knows", ns.ProfGuide.Knows)
	G.now = G.now + 5
	L.Recheck()
	for _ = 1, 60 do runTimers() G.now = G.now + 0.05 end
	Go()
	local spot = {}
	for i, s in ipairs(L.Plan().stops) do if s.work.errand then spot[s.work.errand.key] = i end end
	check("trip: short of points, back for more fish before the quest", first and spot["auction:trip"] and spot["craft:Cooking:225"] and spot["rank:Cooking225"]
		and spot["auction:trip"] < spot["craft:Cooking:225"] and spot["craft:Cooking:225"] < spot["rank:Cooking225"], (first and first.work.errand.key or "") .. " " .. tostring(spot["auction:trip"]) .. tostring(spot["craft:Cooking:225"]) .. tostring(spot["rank:Cooking225"]))
	ns.Errands.Finish("craft:Cooking:225")
	local far
	for _, e in ipairs(T.List()) do if e.key == "rank:Cooking225" or e.key == "craft:Cooking:300" then far = e.key end end
	check("trip: cooking waved off, and the quest behind it goes too", far == nil, far)
	T.Stop(true) prof[3].rank, prof[3].max = 300, 300
end

-- how far is up to you, and a part can stay home
prof[1].rank, prof[1].max = 150, 150
Fresh() T.SetTarget("Leatherworking", 165)
check("trip: only to 165", By(T.Parts(), "key", "Leatherworking").target == 165)
T.Switch("Leatherworking", false)
check("trip: left out", not By(T.Parts(), "key", "Leatherworking").on)
T.Switch("Leatherworking", true) T.SetTarget("Leatherworking", 300)
local road = By(T.Parts(), "key", "Leatherworking").road
local ranks = 0
for _, leg in ipairs(road) do if leg.rank then ranks = ranks + 1 end end
check("trip: all the way takes two more ranks", ranks == 2, ranks)
G.level = 30
Fresh()
check("trip: and says when you're too young for one", (By(T.Parts(), "key", "Leatherworking").blocked or ""):find("level 35", 1, true) ~= nil, By(T.Parts(), "key", "Leatherworking").blocked)

for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
T.Reset() ns.Errands.Reset() L.Reset()
