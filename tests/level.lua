-- "Level this", gear before you have it, what to do with greens, before you leave town, past the herbs.
-- Run by tests/run.lua, on the real map and quests: LEVEL = { check, ns, G, fire, runTimers }.
local check, ns, G, fire, runTimers = unpack(LEVEL)
local X, A, V, J, K, W = ns.LevelThis, ns.GearAhead, ns.Greens, ns.Journal, ns.Kit, ns.Ways
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
local side, class, race = "Alliance", { "Hunter", "HUNTER", 3 }, { "Night Elf", "NightElf", 4 }
Swap(_G, "UnitFactionGroup", function() return side, side end)
Swap(_G, "UnitClass", function() return unpack(class) end)
Swap(_G, "UnitRace", function() return unpack(race) end)
Swap(_G, "InCombatLockdown", function() return false end) Swap(_G, "UnitOnTaxi", function() return false end) Swap(_G, "IsInInstance", function() return false end)
local resting = true
Swap(_G, "IsResting", function() return resting end)
Swap(_G, "GetMoney", function() return 500000 end)
Swap(_G, "C_EncodingUtil", dofile("tests/inflate.lua"))
Swap(G, "quests", {}) Swap(G, "now", G.now + 90000) Swap(G, "level", 42) Swap(G, "mapID", 1446) Swap(G, "px", 0.51) Swap(G, "py", 0.28)
for _, k in ipairs({ "crafts", "recipes", "trip", "loop", "loopList", "gold", "skinOdds", "errors" }) do Swap(MarchingOrdersCharDB, k, nil) end
Swap(MarchingOrdersDB, "options", ns.Util.CopyDefaults({}, MarchingOrdersDB.options))
MarchingOrdersDB.options.ways, MarchingOrdersDB.options.lure, MarchingOrdersDB.options.packTips = true, true, true
local prof, bag, price = {}, {}, {}
Swap(ns.Professions, "List", function() return prof end)
Swap(ns.Helpers, "BagCounts", function() return bag end)
-- a small world of items: { name, item level, level, class, subclass, place, stats, sells for, bind, quality }
local ITEMS = {
	[1] = { "Old Bow", 30, 30, 2, 2, "INVTYPE_RANGED", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 15 }, 900, 1, 1 },
	[2] = { "Green Belt", 33, 28, 4, 3, "INVTYPE_WAIST", { ITEM_MOD_STRENGTH_SHORT = 8 }, 2000, 2, 2 },
	[3] = { "Good Belt", 43, 40, 4, 3, "INVTYPE_WAIST", { ITEM_MOD_AGILITY_SHORT = 12 }, 3000, 2, 2 },
	[4] = { "Later Belt", 50, 45, 4, 3, "INVTYPE_WAIST", { ITEM_MOD_AGILITY_SHORT = 15 }, 4000, 2, 2 },
	[5] = { "Bound Belt", 33, 28, 4, 1, "INVTYPE_WAIST", { ITEM_MOD_STRENGTH_SHORT = 8 }, 2000, 1, 2 },
	[6] = { "Worn Belt", 25, 20, 4, 3, "INVTYPE_WAIST", { ITEM_MOD_AGILITY_SHORT = 4 }, 500, 1, 2 },
	[7] = { "White Shirt", 20, 1, 4, 0, "INVTYPE_WAIST", {}, 100, 0, 1 },
}
local function Id(v) return type(v) == "number" and v or tonumber(tostring(v):match("item:(%d+)") or "") end
local function Link(id) return "|Hitem:" .. id .. "|h[" .. ITEMS[id][1] .. "]|h" end
local asked = {}
Swap(_G, "C_Item", {
	GetItemInfo = function(v)
		local id = Id(v) local i = ITEMS[id]
		asked[id or 0] = true
		if not i then return nil end
		return i[1], Link(id), i[10], i[2], i[3], "", "", 1, i[6], 1, i[8], i[4], i[5], i[9]
	end,
	GetItemInfoInstant = function(v) local id = Id(v) local i = ITEMS[id] if not i then return nil end return id, "", "", i[6], 1, i[4], i[5] end,
	GetItemStats = function(v) local i = ITEMS[Id(v)] return i and i[7] or {} end, IsItemDataCachedByID = function(id) return ITEMS[id] ~= nil end,
	GetItemCount = function(id) return bag[id] or 0 end, GetItemNameByID = function() return nil end, GetItemIconByID = function() return 1 end, RequestLoadItemDataByID = function() end,
})
Swap(_G, "GetItemCount", function(id) return bag[id] or 0 end)
local worn = { [6] = 6, [18] = 1 }
Swap(_G, "GetInventoryItemLink", function(_, slot) return worn[slot] and Link(worn[slot]) end)
Swap(_G, "GetInventoryItemID", function(_, slot) return worn[slot] end)
Swap(_G, "Auctionator", nil)
local function House() _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return price[id] end, GetAuctionAgeByItemID = function() return 1 end } } } end
local function Fresh() G.now = G.now + 400 X.Reset() A.Reset() V.Reset() ns.Gear.Reset() ns.Trip.Reset() ns.Gold.Reset() ns.Shop.Reset() end
Fresh()

-- the data ------------------------------------------------------------------------------
do
	local n, bad = 0, {}
	for p in pairs(ns.RecipeBook) do
		for _, r in ipairs(X.Book(p)) do
			n = n + 1
			if not r.skill or r.skill > 310 or r.out and not r.name then bad[#bad + 1] = p .. r.id end
			for s in (r.sellers or ""):gmatch("%d+") do if not ns.RecipeSellers[tonumber(s)] then bad[#bad + 1] = p .. r.id .. " seller" end end
		end
	end
	check("level data: two thousand recipes, each with its skill and its name", n > 2000 and #bad == 0, n .. " " .. table.concat(bad, ","))
	bad = {}
	for p, route in pairs(ns.ProfRoutes) do
		local at = 1
		for _, s in ipairs(route) do
			if s[1] ~= at or s[2] <= s[1] then bad[#bad + 1] = p .. s[1] end
			at = s[2]
			for _, m in ipairs(s[4] or {}) do if not ns.ProfGuide.ItemID(m[1]) then bad[#bad + 1] = p .. ":" .. m[1] end end
		end
		if at ~= 300 then bad[#bad + 1] = p .. " ends at " .. at end
	end
	check("level data: every plan goes from 1 to 300 without a hole, every material has its number", #bad == 0, table.concat(bad, ", "))
	bad = {}
	for _, w in ipairs(ns.Writs) do if not ns.RecipeBook[w[3]] or not ns.WritRanks[w[5]] or w[8] <= 0 or w[8] >= 1 then bad[#bad + 1] = w[1] end end
	for _, c in ipairs(ns.Crates) do for p in c[5]:gmatch("[^,]+") do if not ns.RecipeBook[p] then bad[#bad + 1] = c[2] end end end
	for q, text in pairs(ns.GearPlan) do for part in text:gmatch("[^;]+") do if select(2, part:gsub("%^", "")) ~= 7 or not ns.QuestGear[q] then bad[#bad + 1] = q end end end
	check("level data: writs, crates and quest gear are sound", #ns.Writs == 147 and #ns.Crates == 30 and #bad == 0, table.concat(bad, ","))
	local mm = 0
	for _, w in ipairs(ns.PlanWeapons) do if w[3] == "" then mm = mm + 1 end end
	check("level data: every weapon is for somebody", mm == 0, mm)
end

-- something to do at every skill, both sides -----------------------------------------------
do
	local none = {}
	for _, s in ipairs({ "Alliance", "Horde" }) do
		side, race = s, s == "Horde" and { "Orc", "Orc", 2 } or { "Night Elf", "NightElf", 4 }
		ns.ProfGuide.ForSide(s)
		for _, p in ipairs({ "Leatherworking", "Tailoring", "Enchanting", "Alchemy", "Blacksmithing", "Engineering", "Cooking", "First Aid" }) do
			for rank = 1, 299, 7 do
				local max = rank < 75 and 75 or rank < 150 and 150 or rank < 225 and 225 or 300
				local make = X.Make({ name = p, rank = rank, max = max })
				if not make or make.to <= rank or make.n < 1 or #make.mats == 0 then none[#none + 1] = s:sub(1, 1) .. p .. rank end
			end
		end
	end
	side, race = "Alliance", { "Night Elf", "NightElf", 4 }
	ns.ProfGuide.ForSide(side)
	-- (three stretches whose materials the guides don't agree on)
	local gaps = 0
	for _, x in ipairs(none) do if not x:find("Tailoring2[4-9]%d") and not x:find("Enchanting2[39]%d") and not x:find("Enchanting24%d") then gaps = gaps + 1 end end
	check("do this now: something to make at every skill of every craft, both sides", gaps == 0, table.concat(none, " "))
	check("do this now: the Horde gets its recipe from its own people", (function()
		ns.ProfGuide.ForSide("Horde")
		local a
		for _, r in ipairs(ns.ProfRoutes.Engineering) do if r[3] == "Thorium Widget" then a = r[5] end end
		ns.ProfGuide.ForSide("Alliance")
		return a and a:find("Sovik") ~= nil
	end)())
end

-- how many to make, from what's in the bags ------------------------------------------------
prof = { { name = "Leatherworking", rank = 137, max = 150 }, { name = "Skinning", rank = 200, max = 225 } }
bag = { [4234] = 41, [2321] = 30 }
Fresh()
do
	local make = X.Make(prof[1])
	check("do this now: how many, until when, and how many you have the leather for", make and make.recipe == "Heavy Armor Kit" and make.to == 150 and make.n == 15 and make.can == 8, make and make.recipe .. " " .. make.to .. " " .. make.n .. " " .. make.can)
	local goods = X.Goods(make)
	check("what it takes: 75 leather, 34 short, the thread is there", goods[1].need == 75 and goods[1].missing == 34 and goods[2].missing == 0, goods[1].missing)
	check("buy or gather: without a price it's your own knife", goods[1].way and goods[1].way.how == "gather" and goods[1].way.coin == 0, goods[1].way and goods[1].way.how)
	House()
	price = { [4234] = 1 } Fresh()
	check("buy or gather: next to nothing at the auction house: buy", X.Goods(X.Make(prof[1]))[1].way.how == "auction")
	price = { [4234] = 90000 } Fresh()
	check("buy or gather: far too dear: gather, and both are named", X.Goods(X.Make(prof[1]))[1].way.how == "gather" and #X.Goods(X.Make(prof[1]))[1].ways >= 2)
	check("buy or gather: thread comes from a vendor whatever the house says", X.Way(2321, "Fine Thread").how == "vendor")
	-- things made from things
	prof = { { name = "Blacksmithing", rank = 84, max = 150 }, { name = "Mining", rank = 80, max = 150 } }
	price = { [2841] = 5000, [2770] = 50, [2771] = 60 } Fresh()
	local bronze = X.Way(2841, "Bronze Bar")
	check("buy or gather: a miner smelts his bronze when the bars are dear", bronze.how == "smelt" and #bronze.from == 2, bronze.how)
	prof = { { name = "Blacksmithing", rank = 84, max = 150 } } Fresh()
	check("buy or gather: nobody else does", X.Way(2841, "Bronze Bar").how == "auction")
end

-- your own window goes before the written plan ------------------------------------------------
do
	prof = { { name = "Alchemy", rank = 40, max = 75 } }
	MarchingOrdersCharDB.crafts = { Alchemy = { rank = 40, max = 75, at = time(), list = { { id = 2330, name = "Minor Healing Potion", color = "yellow", out = 118, mats = { { 2447, 1 }, { 765, 1 }, { 3371, 1 } }, untilRank = 95 } } } }
	price = { [2447] = 20, [765] = 20 } Fresh()
	local make, more = X.Make(prof[1])
	check("do this now: what your own window says goes first, the plan's way below it", make.recipe == "Minor Healing Potion" and make.by == "window" and more[1] and more[1].by == "plan", make.recipe)
	check("do this now: yellow ones take more tries", make.n > make.to - 40, make.n .. " for " .. make.to - 40)
	MarchingOrdersCharDB.crafts = nil
end

-- what sells ------------------------------------------------------------------------------------
do
	local p = { name = "Alchemy", rank = 60, max = 75 }
	prof = { p }
	MarchingOrdersCharDB.recipes = { Alchemy = { at = time(), rank = 60, list = { { 1, 118, 1, "2447:1,765:1", "Minor Healing Potion" }, { 2, 2454, 1, "2449:1,765:1", "Elixir of Lion's Strength" }, { 3, 2455, 2, "785:1,765:1", "Minor Mana Potion" } } } }
	local keepTrade = ns.Shop.Tradeable
	ns.Shop.Tradeable = function() return true end
	_G.Auctionator = nil Fresh()
	check("what sells: no Auctionator, and it says so", X.Sell(p).state == "none")
	House() price = {} Fresh()
	check("what sells: no price of late, and it says so", X.Sell(p).state == "old")
	price = { [2447] = 100, [765] = 100, [2449] = 100, [785] = 100, [118] = 900, [2454] = 150, [2455] = 1000 } Fresh()
	local s = X.Sell(p)
	check("what sells: only what brings more than it takes, the best first, two at a time counted", s.state == "yes" and #s.list == 2 and s.list[1].name == "Minor Mana Potion" and s.list[1].profit == 1700 and s.list[2].profit == 655, #s.list .. " " .. tostring(s.list[1] and s.list[1].profit))
	price[765] = nil Fresh()
	check("what sells: nothing is guessed", #X.Sell(p).list == 0)
	MarchingOrdersCharDB.recipes = nil
	check("what sells: a look into the window first", X.Sell(p).state == "window")
	price = { [2318] = 100, [4234] = 300, [8170] = 1300 }
	s = X.Sell({ name = "Skinning", rank = 130, max = 150 })
	check("what sells: a skinner only hears of leather he can take", s.state == "yes" and #s.list == 2 and s.list[1].id == 4234, #s.list)
	ns.Shop.Tradeable = keepTrade
end

-- writs and crates ---------------------------------------------------------------------------------
do
	local p = { name = "Leatherworking", rank = 126, max = 150 }
	prof = { p } G.level = 25 Fresh()
	local w = X.Writs(p)
	check("writs: only what you can make at your level", #w > 4 and w[1].pays == 10000 and w[1].skill <= 126, #w)
	G.quests[94243] = { title = "Craftsman's Writ", onQuest = true, objectives = {} }
	check("writs: the one in your log first, with who takes it", X.Writs(p)[1].id == 94243 and X.Writs(p)[1].log and X.Writs(p)[1].who == "Ziz Fizziks")
	G.quests = {}
	price = { [2996] = 10, [4231] = 5000 } Fresh()
	local c = X.Crates(p)
	local apprentice for _, e in ipairs(c) do if e.name == "Apprentice Fabrics" then apprentice = e end end
	check("crates: filled with what's cheapest", apprentice and apprentice.what == "Bolt of Linen Cloth" and apprentice.cost == 200, apprentice and apprentice.what)
	G.level = 42
end

-- water ----------------------------------------------------------------------------------------------
do
	check("fishing: a beginner in Tanaris is sent away", X.Water({ rank = 1, max = 75 }).here == "no" and X.Water({ rank = 1, max = 75 }).some)
	local w = X.Water({ rank = 230, max = 300 })
	check("fishing: at 230 some get away here, and there's water where nothing does", w.here == "some" and w.need == 300 and #w.spots > 5)
end

-- greens ------------------------------------------------------------------------------------------------
do
	class, prof, price = { "Hunter", "HUNTER", 3 }, {}, {} Fresh()
	check("greens: better: wear it", V.Judge(Link(3)).what == "wear")
	check("greens: better in three levels: keep it", V.Judge(Link(4)).what == "keep" and V.Judge(Link(4)).need == 45)
	check("greens: no price: the vendor", V.Judge(Link(2)).what == "vendor" and V.Judge(Link(2)).copper == 2000)
	price = { [2] = 9000 } Fresh()
	check("greens: a good price: the auction house", V.Judge(Link(2)).what == "auction" and V.Judge(Link(2)).copper == 8550)
	price = { [2] = 2300 } Fresh()
	check("greens: hardly more than the vendor: not worth the deposit", V.Judge(Link(2)).what == "vendor")
	price = { [5] = 9000 }
	check("greens: bound: nobody can buy it", V.Judge(Link(5)).what == "vendor")
	prof = { { name = "Enchanting", rank = 1, max = 75 } }
	price = { [11083] = 2000, [11134] = 3000, [11138] = 4000 } Fresh()
	local v = V.Judge(Link(5))
	check("greens: an enchanter breaks it when the dust is worth more", v.what == "disenchant" and v.copper == 6032, v.what .. " " .. tostring(v.copper))
	check("greens: white things are none of its business", V.Judge(Link(7)) == nil)
	do -- in the tooltip: only what's in your bags, by item and suffix
		local C = _G.C_Container or {} _G.C_Container = C
		local size, info = C.GetContainerNumSlots, C.GetContainerItemInfo
		local mine = "|cff1eff00|Hitem:5:0:0:0:0:0:77:1:42|h[Bound Belt]|h|r"
		C.GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end
		C.GetContainerItemInfo = function() return { itemID = 5, hyperlink = mine, quality = 2, isBound = true, iconFileID = 1 } end
		V.Reset()
		local a, b = V.Line("|Hitem:5:0:0:0:0:0:77:9:42|h[Bound Belt]|h"), V.Line("|Hitem:5:0:0:0:0:0:78:1:42|h[Bound Belt]|h")
		check("greens: the tooltip says it for the one in your bags, not for another kind of it", a and a:find("^Disenchant it") ~= nil and b == nil, tostring(a) .. " " .. tostring(b))
		check("greens: the list for the Gold page", #V.List() == 1 and V.List()[1].name == "Bound Belt")
		C.GetContainerNumSlots, C.GetContainerItemInfo = size, info
		V.Reset()
	end
	local b = V.Breaks(33, true)
	check("greens: weapons give essence, armor dust", b[1][2] < b[2][2] and V.Breaks(33, false)[1][2] > V.Breaks(33, false)[2][2])
	prof = {}
end

-- gear before you have it -----------------------------------------------------------------------------------
do
	Swap(ns, "QuestGear", { [7001] = "3c,2c", [7002] = "4", [7003] = "99" }) Swap(ns, "GearPlan", { [7001] = "3^40^waist^^3^^12 Agi^Good Belt", [7002] = "4^44^waist^d^3^^15 Agi^Later Belt" })
	Swap(ns, "PlanWeapons", {}) Swap(ns, "ShopWeapons", {}) Swap(ns, "ShopGear", {}) Swap(ns, "RepShops", {}) Swap(ns, "DungeonLoot", {})
	local get, fits, done = ns.Quests.Get, ns.Quests.Fits, ns.QuestDone
	local past = false
	ns.Quests.Get = function(id) return id > 7000 and id < 7010 and { id = id, name = "Quest " .. id, level = 42, min = 38, parts = {}, giver = { m = 1446, x = 0.5, y = 0.3, name = "Somebody" } } or get(id) end
	ns.Quests.Fits = function(q) return q.id > 7000 and q.id < 7010 or fits(q) end
	ns.QuestDone = function(id) return id == 7001 and past or done(id) end
	Fresh()
	check("gear ahead: the reward of a quest you don't have yet", A.Reward(7001) and A.Reward(7001).name == "Good Belt" and ns.Gear.Quest(7001, true).name == "Good Belt")
	check("gear ahead: not for something you can't wear for three levels", A.Reward(7002) == false)
	check("gear ahead: unknown to the game so far: no answer, no guess", A.Reward(7003) == nil and ns.Gear.Quest(7003, true) == nil)
	local list = A.List(3, false)
	check("gear ahead: today's before tomorrow's, with where it comes from", #list == 2 and list[1].name == "Good Belt" and list[1].src.text:find("Somebody") and list[2].name == "Later Belt" and list[2].need == 45 and list[2].src.text:find("dungeon"), #list)
	past = true Fresh()
	check("gear ahead: a quest behind you pays nothing any more", #A.List(3, false) == 1)
	ITEMS[20] = { "Shop Bow", 41, 40, 2, 2, "INVTYPE_RANGED", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 22 }, 4000, 0, 1 }
	ITEMS[21] = { "Raid Bow", 46, 44, 2, 2, "INVTYPE_RANGED", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 30 }, 4000, 0, 3 }
	ITEMS[22] = { "Big Sword", 41, 40, 2, 8, "INVTYPE_2HWEAPON", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 40 }, 4000, 0, 1 }
	ns.ShopWeapons = { { 20, 45, 40, "1,2,3,4,5,6,7,8,9,10,11,12" }, { 22, 55, 40, "1,2,3,4,5" } }
	ns.PlanWeapons = { { 21, "Raid Bow", "3", 44, "", 30, "quest", 0, 0, "Elite quest somewhere" } }
	Fresh()
	local now, later = A.Weapons()
	check("next weapon: the bow in the shop today, the better one at 44 next", now[1] and now[1].name == "Shop Bow" and now[1].src.how == "shop" and later[1] and later[1].name == "Raid Bow" and later[1].need == 44, (now[1] and now[1].name or "none") .. " " .. (later[1] and later[1].name or "none"))
	class = { "Mage", "MAGE", 8 } Fresh()
	now, later = A.Weapons()
	check("next weapon: a mage hears nothing of bows", #now == 0 and #later == 0)
	class = { "Hunter", "HUNTER", 3 }
	ns.Quests.Get, ns.Quests.Fits, ns.QuestDone = get, fits, done
	Fresh()
end
for i = #keep, 1, -1 do if keep[i][1] == ns then ns[keep[i][2]] = keep[i][3] end end

-- before you leave town ------------------------------------------------------------------------------------------
do
	prof = { { name = "First Aid", rank = 215, max = 225 } }
	bag = { [4306] = 40 } Fresh()
	local list = X.Pack()
	check("before you leave town: the best bandage your cloth makes", #list == 1 and list[1].name == "Heavy Silk Bandage" and list[1].n == 20, list[1] and list[1].name .. " " .. list[1].n)
	local said = {}
	Swap(ns, "Notify", function(title, text) said[#said + 1] = title .. ": " .. text end)
	X.CheckPack() X.CheckPack()
	check("before you leave town: said once", #said == 1 and said[1]:find("20 Heavy Silk Bandage") ~= nil, said[1])
	bag[6451] = 12
	check("before you leave town: nothing when you have ten", #X.Pack() == 0)
	resting, bag = false, { [4306] = 40 } Fresh() X.CheckPack()
	check("before you leave town: not out in the field", #said == 1)
	resting = true
end

-- whose land it is ---------------------------------------------------------------------------------------------------
do
	side, G.level = "Horde", 14
	check("gathering: a young Horde herbalist stays out of Westfall", ns.Gold.Foreign(1436) and not ns.Gold.Foreign(1411))
	G.level = 58
	check("gathering: at 58 nobody there minds", not ns.Gold.Foreign(1436))
	side, G.level = "Alliance", 42
end

-- the arrow past the herbs ----------------------------------------------------------------------------------------------
do
	prof = {} W.Forget() W.Load(0)
	local w = W.Ready(0)
	local plain, sum = {}, 0
	for r, v in ipairs(w.foot) do plain[r] = v end
	prof = { { name = "Herbalism", rank = 250, max = 300 } } W.Lure()
	local n, most = 0, 0
	for r, v in ipairs(w.foot) do if v ~= plain[r] then n = n + 1 most = math.max(most, 1 - v / plain[r]) end end
	check("past the herbs: some ways count a twentieth less, never more than that", n > 500 and n < #plain / 2 and most < 0.0501, n .. " " .. most)
	MarchingOrdersDB.options.lure = false W.Lure()
	for r, v in ipairs(w.foot) do sum = sum + math.abs(v - plain[r]) end
	check("past the herbs: switched off, everything is as it was", sum == 0, sum)
	MarchingOrdersDB.options.lure = true
	W.Forget()
end

-- the button and the pages: every profession, every class, both sides --------------------------------------------------------
do
	local all = { { "Alchemy" }, { "Blacksmithing" }, { "Cooking" }, { "Enchanting" }, { "Engineering" }, { "First Aid" }, { "Fishing" }, { "Herbalism" }, { "Leatherworking" }, { "Mining" }, { "Skinning" }, { "Tailoring" } }
	local buttons, heads, wrong = 0, {}, {}
	bag, price = { [2589] = 30, [2770] = 20, [2771] = 20 }, { [2589] = 50, [2318] = 80, [2770] = 40 }
	MarchingOrdersCharDB.errors = nil
	local classes = { { "Hunter", "HUNTER", 3 }, { "Warlock", "WARLOCK", 9 }, { "Warrior", "WARRIOR", 1 }, { "Priest", "PRIEST", 5 }, { "Rogue", "ROGUE", 4 }, { "Shaman", "SHAMAN", 7 }, { "Druid", "DRUID", 11 }, { "Mage", "MAGE", 8 }, { "Paladin", "PALADIN", 2 } }
	for i, c in ipairs(classes) do
		class, side = c, i % 2 == 0 and "Horde" or "Alliance"
		race = side == "Horde" and { "Orc", "Orc", 2 } or { "Night Elf", "NightElf", 4 }
		for k, rank in ipairs({ 1, 75, 131, 224, 300 }) do
			G.level = ({ 6, 14, 27, 43, 60 })[k]
			G.mapID, G.px, G.py = side == "Horde" and 1454 or 1453, 0.5, 0.5
			prof = {}
			for n, p in ipairs(all) do prof[n] = { name = p[1], rank = rank, max = ({ 75, 75, 150, 225, 300 })[k] } end
			Fresh()
			J.Open("professions") J.Render()
			for _, card in ipairs(J.Page.cards) do for _, b in ipairs(card.buttons or {}) do if b.label == "Level this" then buttons = buttons + 1 end end end
			for _, p in ipairs(all) do
				J.OpenLevel(p[1]) J.Render()
				local four = {}
				for _, card in ipairs(J.Page.cards) do
					if card.header then heads[card.header] = (heads[card.header] or 0) + 1 four[card.header:sub(1, 2)] = true end
					if card.title and card.title:find("went wrong") then wrong[#wrong + 1] = p[1] .. rank .. c[2] end
				end
				if not (four["1."] and four["3."] and four["4."]) or rank < 300 and not four["2."] then wrong[#wrong + 1] = "parts " .. p[1] .. rank end
			end
			J.Open("class") J.Open("goals") J.Open("gold") J.Open("road") J.Open("today")
		end
	end
	check("level this: a button on every profession of everybody", buttons == 12 * 5 * #classes, buttons)
	check("level this: all four parts, every profession, class and side", #wrong == 0, table.concat(wrong, " "))
	check("level this: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == 0, (MarchingOrdersCharDB.errors or {})[1] and MarchingOrdersCharDB.errors[1].msg)
	-- one click starts it
	class, side, race = { "Hunter", "HUNTER", 3 }, "Alliance", { "Night Elf", "NightElf", 4 }
	G.level, G.mapID, G.px, G.py = 42, 1446, 0.51, 0.28
	prof = { { name = "Skinning", rank = 200, max = 225 } } Fresh()
	J.OpenLevel("Skinning") J.Render()
	local start
	for _, card in ipairs(J.Page.cards) do for _, b in ipairs(card.buttons or {}) do if b.label == "Start skinning" then start = b end end end
	if start then start.fn() end
	check("level this: one click and the arrow goes there", start and ns.Climb.On() == "Skinning" and ns.Gold.Target() ~= nil)
	ns.Gold.Stop(true)
	J.Close()
end

for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
X.Reset() A.Reset() V.Reset() ns.Gear.Reset() ns.Trip.Reset() ns.Gold.Reset() ns.Shop.Reset() ns.Ways.Forget() ns.Quests.Reset() ns.Loop.Reset()
