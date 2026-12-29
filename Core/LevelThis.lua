-- Marching Orders: "Level this"
-- . One page for one profession, four answers, one main pick each:
--   1. do this now: what gives points at your exact skill, with a button that starts it;
--   2. what it takes: bought or gathered, whichever costs you less today, your time counted in; and who teaches the next thing;
--   3. what's best for you to make, by class and level, to wear or to use;
--   4. what sells above its materials, from your own auction prices. Without any it says so.
-- This file works it out, UI/PageLevel.lua shows it. Recipes: Data/Recipes.lua; what you know: your own profession window (Core/Crafts.lua).
local _, ns = ...
local U = ns.Util

local X = {}
ns.LevelThis = X

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Side() return (UnitFactionGroup("player") or ""):sub(1, 1) end
local function Class() return select(2, UnitClass("player")) or "" end
local function Coins(c) return ns.Shop.About(math.max(1, c)) end
X.GATHER = { Skinning = true, Mining = true, Herbalism = true }

function X.Mine(prof)
	for _, p in ipairs((ns.Professions.List())) do if p.name == prof then return p end end
end

------------------------------------------------------------------------
-- The recipes
------------------------------------------------------------------------
local FIELDS = { "skill", "out", "kind", "need", "how", "cost", "favor", "teach", "side", "sellers", "makes", "spec", "rep", "name" }
local NUMBER = { skill = true, out = true, need = true, cost = true, favor = true, teach = true, makes = true }
local books = {}
-- Every recipe of a profession, the lowest skill first: { { id = spell, skill, out, class, sub, need, how, cost, favor, teach, side, sellers, name } }.
function X.Book(prof)
	if books[prof] then return books[prof] end
	local list = {}
	for id, text in pairs(ns.RecipeBook and ns.RecipeBook[prof] or {}) do
		local r, i = { id = id }, 0
		for f in (text .. "^"):gmatch("([^%^]*)%^") do
			i = i + 1
			local k = FIELDS[i]
			if k then if NUMBER[k] then r[k] = tonumber(f) elseif f ~= "" then r[k] = f end end
		end
		r.how = r.how or ""
		if r.kind then r.class, r.sub = r.kind:match("^(%d+)%.(%d+)$") r.class, r.sub = tonumber(r.class), tonumber(r.sub) end
		list[#list + 1] = r
	end
	table.sort(list, function(a, b) if a.skill ~= b.skill then return a.skill < b.skill end return a.id < b.id end)
	books[prof] = list
	return list
end

function X.Name(r)
	if r.name then return r.name end
	local get = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ok, name = pcall(get or error, r.id)
	return ok and U.SafeString(name) or nil
end

-- What you know, by spell: { [id] = recipe with its materials }, or nil when the window was never open.
local function Known(prof)
	local list = ns.Crafts.Known(prof)
	if not list then return nil end
	local by = {}
	for _, r in ipairs(list) do by[r.id] = r end
	return by
end
X.Known = Known

-- Who sells a recipe to your side, the nearest one: { name, mapID, x, y, one = has one at a time }. nil: nobody, or nobody knows where.
function X.Seller(r)
	local at = {}
	for n, one in (r.sellers or ""):gmatch("(%d+)(l?)") do
		local s = ns.RecipeSellers[tonumber(n)]
		if s and s[1] > 0 and s[5]:find(Side(), 1, true) and not ns.Shop.AWAY[s[4]] then at[#at + 1] = { mapID = s[1], x = s[2], y = s[3], name = s[4], one = one == "l" } end
	end
	return ns.GearAhead.Nearest(at)
end

-- Somebody a written plan names ("Drakk Stonehand in Aerie Peak, ..."), when they're a trainer on file: { mapID, x, y, name }.
function X.Person(prof, text)
	for rank = 1, 4 do
		for _, t in ipairs(ns.ProfGuide.Trainers(prof, rank) or {}) do if text:sub(1, #t[1]) == t[1] then return { mapID = t[3], x = t[4], y = t[5], name = t[1] } end end
	end
end

-- How to learn it, in words, and where: text, { mapID, x, y, name } or nil.
function X.Source(prof, r)
	local s = X.Seller(r)
	if s then
		return string.format("%s in %s sells the recipe%s%s%s", s.name, ns.MapName(s.mapID), r.favor and string.format(" for %d Merchant's Favor", r.favor) or r.cost and " for about " .. Coins(r.cost) or "", s.one and ", one at a time" or "",
			r.rep and ", once they like you" or ""), s
	end
	if r.how:find("t") then
		local rank = r.skill >= 225 and 4 or r.skill >= 150 and 3 or r.skill >= 75 and 2 or 1
		local t = ns.ProfGuide.TrainerFor(prof, rank) or ns.ProfGuide.TrainerFor(prof, math.max(1, rank - 1))
		return "your trainer teaches it" .. (r.cost and " for " .. Coins(r.cost) or ""), t and { mapID = t.mapID, x = t.x, y = t.y, name = t.npc }
	end
	if r.how:find("q") then return "a quest teaches it" end
	if r.how:find("d") or r.how:find("f") then return "the recipe is a drop: look at the auction house" end
	return "you know it from the start"
end

------------------------------------------------------------------------
-- What a material costs: from a vendor, the auction house, made yourself, or gathered
------------------------------------------------------------------------
-- What a miner smelts: [bar] = { ore, how many, ore, how many, bars you get }.
local SMELT = { [2840] = { { 2770, 1 } }, [2841] = { { 2840, 1 }, { 3576, 1 }, n = 2 }, [3576] = { { 2771, 1 } }, [2842] = { { 2775, 1 } }, [3575] = { { 2772, 1 } }, [3577] = { { 2776, 1 } }, [3859] = { { 3575, 1 }, { 3857, 1 } },
	[3860] = { { 3858, 1 } }, [6037] = { { 7911, 1 } }, [12359] = { { 10620, 1 } } }
X.SMELT = SMELT
local LEATHER = { [2318] = { 1, 16 }, [2319] = { 14, 26 }, [4234] = { 24, 36 }, [4304] = { 34, 47 }, [8170] = { 45, 62 } } -- the levels of the beasts that carry it

-- Seconds for one, and where: { seconds, spot = a gold spot, key }. The best camp or loop you can do for this item. nil: nothing on file.
local farms, farmsKey = {}, nil
function X.Farm(id)
	local level = ns.PlayerLevel()
	local mine = { Mining = 0, Herbalism = 0, Skinning = 0 }
	for _, p in ipairs((ns.Professions.List())) do if mine[p.name] then mine[p.name] = p.rank end end
	local key = table.concat({ level, mine.Mining, mine.Herbalism, mine.Skinning }, ":")
	if key ~= farmsKey then farms, farmsKey = {}, key end
	if farms[id] ~= nil then return farms[id] or nil end
	local best
	local kill, side = ns.Loop.KillTime(), UnitFactionGroup("player")
	local function Take(spot, each) if each and (not best or each < best.seconds) then best = { seconds = each, spot = spot, key = ns.Gold.Key(spot) } end end
	for _, s in ipairs(ns.GoldSpots or {}) do
		if s[5] <= level + 1 and (not s.side or s.side == side) and (s[7] ~= "b" or mine.Skinning > 0 and mine.Skinning >= ns.Climb.Need(s[5])) then
			for i = 1, #s[9], 2 do
				if s[9][i] == id and s[9][i + 1] > 0 then
					Take(s, (kill * math.max(0.35, math.min(1.4, 1 + 0.06 * ((s[4] + s[5]) / 2 - level))) + 5) / (s[9][i + 1] / 100) * math.max(1, (18 / s[6]) ^ 0.5))
				end
			end
		end
	end
	if LEATHER[id] and mine.Skinning > 0 and not best then -- (low leather: no gold spot has it, the skinning camps do)
		local lv = LEATHER[id]
		for _, e in ipairs(ns.Climb.List("Skinning", mine.Skinning, 300)) do
			local mid = (e.spot[4] + e.spot[5]) / 2
			if mid >= lv[1] and mid <= lv[2] then Take(e.spot, kill * 0.8 + 8) end
		end
	end
	for _, prof in ipairs({ "Mining", "Herbalism" }) do
		for _, r in ipairs(mine[prof] > 0 and ns.Gold.Runs(prof, mine[prof]) or {}) do
			local s, found, own = r.spot, 0, 0
			for _, n in ipairs(s.nodes) do if n[3] <= mine[prof] then found = found + n[5] if n[2] == id then own = n[5] end end end
			if own > 0.5 then Take(s, (s.length * 1.25 / ns.Loop.Speed() + found * 12) / (own * ns.Gold.YIELD[prof])) end
		end
	end
	farms[id] = best or false
	return best
end

-- The cheapest way to one of these: { how = "vendor" | "auction" | "gather" | "make", each = copper with your time counted in, coin = copper out of your
-- purse, days = age of the price, farm, from = { materials } }, and all of the ways. deep: how far down it looks into things made from things.
function X.Way(id, name, deep)
	name = name or ns.Gold.ItemName(id)
	local all = {}
	if ns.ProfVendorMats and ns.ProfVendorMats[name] then
		local cost = ns.Crafts.Cost(id)
		all[1] = { how = "vendor", each = cost, coin = cost }
		return all[1], all
	end
	local price, days = ns.Shop.Auction(id)
	if price then all[#all + 1] = { how = "auction", each = price, coin = price, days = days } end
	local farm = X.Farm(id)
	if farm then all[#all + 1] = { how = "gather", each = farm.seconds * ns.Shop.Income(ns.PlayerLevel()), coin = 0, farm = farm } end
	deep = deep or 0
	if deep < 3 then
		local mats, n, by = nil, 1, nil
		if SMELT[id] and X.Mine("Mining") then
			for _, r in ipairs(X.Book("Mining")) do if r.out == id and X.Mine("Mining").rank >= r.skill then mats, n, by = SMELT[id], SMELT[id].n or 1, "smelt" end end
		else
			for _, p in ipairs((ns.Professions.List())) do
				for _, s in ipairs(ns.ProfRoutes and ns.ProfRoutes[p.name] or {}) do
					if s[3] == name and s[4] and p.rank >= s[1] and not mats then
						mats, by = {}, "make"
						for i, m in ipairs(s[4]) do mats[i] = { ns.ProfGuide.ItemID(m[1]) or 0, m[2], m[1] } end
					end
				end
			end
		end
		if mats then
			local each, coin, sure = 0, 0, true
			for _, m in ipairs(mats) do
				local w = m[1] > 0 and X.Way(m[1], m[3], deep + 1)
				if w then each, coin = each + w.each * m[2] / n, coin + w.coin * m[2] / n else sure = false end
			end
			if sure then all[#all + 1] = { how = by, each = each + 40, coin = coin, from = mats, n = n } end
		end
	end
	table.sort(all, function(a, b) return a.each < b.each end)
	return all[1], all
end

-- "about 12 min at Silk-something in Desolace" for a gathering way and a number of them.
function X.FarmText(farm, count)
	return string.format("about %s at %s in %s", U.FormatDuration(math.max(60, farm.seconds * count)), ns.Gold.Title(farm.spot), ns.MapName(farm.spot[1]))
end

------------------------------------------------------------------------
-- 1. Do this now
------------------------------------------------------------------------
-- What to make from here, with everything it takes: { recipe, to, n, mats = { { id, count for all, name, count for one } }, per = copper a point or nil,
-- can = how many your bags are good for, learn = why you can't yet, by = "window" | "plan" }, and the next best ways.
function X.Make(p)
	local ways, bag = {}, ns.Helpers.BagCounts()
	local cap = math.min(p.max, 300)
	if p.rank >= cap then return nil, ways end
	local step = ns.ProfGuide.Step(p.name, p.rank)
	local stop = step and step[2] > p.rank and step[2] or p.rank + 15
	for _, r in ipairs(ns.Crafts.For(p.name, p.rank) or {}) do
		local to = math.max(p.rank + 1, math.min(cap, r.untilRank or 999, step and step[3] == r.name and stop or p.rank + 15))
		local n = math.max(1, math.ceil((to - p.rank) / ns.Crafts.CHANCE[r.color] - 0.001))
		local w = { recipe = r.name, to = to, n = n, mats = {}, per = r.per, guess = r.guess, can = r.can, color = r.color, by = "window", out = r.out, icon = r.icon }
		for i, m in ipairs(r.mats) do w.mats[i] = { m[1], m[2] * n, ns.Gold.ItemName(m[1]), m[2] } end
		ways[#ways + 1] = w
	end
	local known = Known(p.name)
	local s = ns.Trip.Steps(p.name, p.rank, math.min(cap, stop), {})[1]
	if s then
		local w = { recipe = s.recipe, to = s.to, n = s.n, mats = {}, by = "plan", trip = true, note = step and step[3] == s.recipe and step.note or nil }
		local can = 1e9
		for i, m in ipairs(s.mats) do w.mats[i] = { m[1], m[2], m[3], m[4] } can = math.min(can, math.floor((bag[m[1]] or 0) / m[4])) end
		w.can = can < 1e9 and can or 0
		local have
		for _, r in pairs(known or {}) do if r.name == s.recipe then have = r end end
		for _, r in ipairs(X.Book(p.name)) do if X.Name(r) == s.recipe then w.book, w.out = r, r.out end end
		if known and not have then w.learn = true elseif not known and s.source ~= "trainer" and s.source ~= "known" then w.learn = true end
		w.source = s.source
		local twice
		for _, o in ipairs(ways) do if o.recipe == s.recipe then twice = true o.note, o.trip = w.note, true end end -- (trip: the town trip would make the same)
		if not twice then
			local cost, sure = 0, true
			for _, m in ipairs(s.mats) do local each, guess = ns.Crafts.Cost(m[1]) cost, sure = cost + each * m[4], sure and not guess end
			w.per, w.guess = cost * s.n / math.max(1, s.to - p.rank), not sure
			-- your own window is the truth: a written plan only goes first when nothing you know gives points, or it's clearly cheaper
			if #ways == 0 or not w.learn and not w.guess and not ways[1].guess and w.per < ways[1].per * 0.6 then table.insert(ways, 1, w) else ways[#ways + 1] = w end
		end
	end
	return table.remove(ways, 1), ways
end

-- What you'd put into it: { { id, name, need, have (bags and bank), missing, way, ways } } and what the missing ones cost: coin.
function X.Goods(make)
	local out, coin = {}, 0
	local count = (C_Item and C_Item.GetItemCount) or GetItemCount
	for _, m in ipairs(make and make.mats or {}) do
		local ok, n = pcall(count or error, m[1], true)
		local have = ok and Num(n) or ns.Helpers.BagCounts()[m[1]] or 0
		local g = { id = m[1], name = m[3], need = m[2], have = have, missing = math.max(0, m[2] - have) }
		if g.missing > 0 then
			g.way, g.ways = X.Way(m[1], m[3])
			if g.way then coin = coin + g.way.coin * g.missing end
		end
		out[#out + 1] = g
	end
	return out, coin
end

-- Water at your skill: { here = "good" | "some" | "no" | nil, need, spots = { maps where nothing gets away, close to your level first } }.
function X.Water(p)
	local here, level = ns.GetPlayerMapPos(), ns.PlayerLevel()
	local out, some = { spots = {} }, {}
	for _, w in ipairs(ns.Waters or {}) do
		for _, m in ipairs(w[3]) do
			if m == here then out.here, out.need = p.rank >= w[2] and "good" or p.rank >= w[1] and "some" or "no", p.rank >= w[1] and w[2] or w[1] end
			local z = ns.ZoneLevels and ns.ZoneLevels[m]
			if not z or z[1] <= level + 3 then
				if p.rank >= w[2] then out.spots[#out.spots + 1] = { m = m, lv = z and z[1] or 1 }
				elseif p.rank >= w[1] then some[#some + 1] = { m = m, lv = z and z[1] or 1 } end
			end
		end
	end
	if #out.spots == 0 then out.spots, out.some = some, #some > 0 end -- (a beginner loses some everywhere)
	local kal = ns.OnKalimdor and ns.OnKalimdor()
	local function Far(m) return ((m >= 1411 and m <= 1414) or (m >= 1438 and m <= 1452)) ~= (kal and true or false) end
	table.sort(out.spots, function(a, b) if Far(a.m) ~= Far(b.m) then return Far(b.m) end if a.lv ~= b.lv then return a.lv > b.lv end return a.m < b.m end)
	return out
end

-- The stretch of zones the guides name for a gathering skill: text, or nil. Only your own side's.
function X.Zones(prof, rank)
	for _, z in ipairs(ns.GatherZones and ns.GatherZones[prof] or {}) do
		if rank >= z[1] and rank < z[2] then
			local mine, other = Side() == "H" and "Horde" or "Alliance", Side() == "H" and "Alliance" or "Horde"
			local parts = {}
			for part in (z[3]:gsub("%s*%(" .. mine .. "%)", "") .. ", "):gmatch("(.-), ") do if not part:find("(" .. other .. ")", 1, true) then parts[#parts + 1] = part end end
			return (table.concat(parts, ", "):gsub("^%l", string.upper)), z[2]
		end
	end
end

-- Smelting gives points as well: what you can smelt right now from what's in your bags. { { bar, name, n } }
function X.Smelting(p)
	local out, bag = {}, ns.Helpers.BagCounts()
	for _, r in ipairs(X.Book("Mining")) do
		local s = r.out and SMELT[r.out]
		if s and p.rank >= r.skill and p.rank < r.skill + 50 then
			local n = 1e9
			for _, m in ipairs(s) do n = math.min(n, math.floor((bag[m[1]] or 0) / m[2])) end
			if n > 0 then out[#out + 1] = { id = r.out, name = X.Name(r) or "bars", n = n, spell = r.id } end
		end
	end
	table.sort(out, function(a, b) return a.id > b.id end)
	return out
end

------------------------------------------------------------------------
-- 3. The best things for you to make
------------------------------------------------------------------------
-- State of a recipe for you: "make" you know it, "learn" you could learn it now, "soon" within 15 points, "find" somebody has to drop it or a quest
-- teaches it, nil: out of reach.
local function State(p, r, known)
	if known and known[r.id] then return "make" end
	if r.side and not r.side:find(Side(), 1, true) or r.spec then return nil end
	if r.how:find("^k") and not known and p.rank >= r.skill then return "make" end
	if p.rank >= r.skill then return (r.how:find("[tv]") or r.how == "" or r.how == "k") and "learn" or "find" end
	if r.skill <= p.rank + 15 and r.how:find("[tv]") then return "soon" end
	return nil
end
local STATE = { make = 1, learn = 2, soon = 3, find = 4 }

-- Gear better than what you wear: { { r, state, c = Compare's table, need } }, what you can make and wear today first. Second value: how many items the
-- game is still loading.
function X.Wear(p)
	local out, waiting, level, known = {}, 0, ns.PlayerLevel(), Known(p.name)
	local by = {}
	for _, r in ipairs(X.Book(p.name)) do
		local state = r.out and (r.class == 2 or r.class == 4) and (r.need or 0) <= level + 3 and (r.need or 0) >= level - 14 and State(p, r, known)
		if state then
			local c = ns.GearAhead.Worth(r.out)
			if c == nil then waiting = waiting + 1
			elseif c then
				local e = { r = r, state = state, c = c, need = math.max(r.need or 0, c.need or 0) }
				local was = by[c.slot]
				-- one a slot: the best you can have now, or something clearly better a little later
				if not was or STATE[state] < STATE[was.state] and c.gain >= was.c.gain * 0.6 or STATE[state] <= STATE[was.state] and c.gain > was.c.gain or c.gain > was.c.gain * 1.6 then by[c.slot] = e end
			end
		end
	end
	for _, e in pairs(by) do if e.need <= level + 3 then out[#out + 1] = e end end
	table.sort(out, function(a, b)
		local aw, bw = a.need <= level, b.need <= level
		if aw ~= bw then return aw end
		if STATE[a.state] ~= STATE[b.state] then return STATE[a.state] < STATE[b.state] end
		if a.c.gain ~= b.c.gain then return a.c.gain > b.c.gain end
		return a.r.id < b.r.id
	end)
	return out, waiting
end

-- What helps whom: a word in the name, what kind of thing it is, and for which classes ("" everybody).
local MANA, HITS = "MAGE PRIEST WARLOCK DRUID SHAMAN PALADIN HUNTER", "WARRIOR ROGUE PALADIN SHAMAN DRUID"
local USES = {
	{ "Healing Potion", "healing potion", "" }, { "Healing Draught", "healing potion", "" }, { "Mana Potion", "mana potion", MANA }, { "Bandage", "bandage", "" },
	{ "Fortitude", "health elixir", "" }, { "Defense", "armor elixir", "" }, { "Troll's Blood", "healing elixir", "" },
	{ "Agility", "damage elixir", "HUNTER ROGUE WARRIOR DRUID SHAMAN" }, { "Mongoose", "damage elixir", "HUNTER ROGUE WARRIOR DRUID SHAMAN" }, { "Ogre's Strength", "damage elixir", HITS }, { "Giant", "damage elixir", HITS }, { "Lion's Strength", "damage elixir", HITS }, { "Force", "damage elixir", HITS },
	{ "Arcane Elixir", "spell elixir", "MAGE WARLOCK DRUID SHAMAN" }, { "Firepower", "spell elixir", "MAGE WARLOCK" }, { "Shadow Power", "spell elixir", "WARLOCK PRIEST" }, { "Cleric's", "spell elixir", "PRIEST PALADIN DRUID SHAMAN" },
	{ "Wisdom", "mind elixir", MANA }, { "Intellect", "mind elixir", MANA }, { "Mageblood", "mind elixir", "MAGE PRIEST WARLOCK DRUID SHAMAN PALADIN" },
	{ "Rage Potion", "rage potion", "WARRIOR" }, { "Swiftness Potion", "escape potion", "" }, { "Free Action", "escape potion", "" },
	{ "Sharpening Stone", "weapon stone", HITS }, { "Weightstone", "weapon stone", HITS }, { "Mana Oil", "wand oil", "MAGE PRIEST WARLOCK DRUID SHAMAN" }, { "Wizard Oil", "wand oil", "MAGE WARLOCK PRIEST" },
	{ "Armor Kit", "armor kit", "" }, { "Quiver", "quiver", "HUNTER" }, { "Ammo Pouch", "ammo pouch", "HUNTER" }, { "Scope", "scope", "HUNTER" }, { "Shells", "bullets", "HUNTER" }, { "Shot", "bullets", "HUNTER" },
	{ "Dynamite", "explosive", "" }, { "Bomb", "explosive", "" }, { "Target Dummy", "way out", "" }, { "Bag", "bag", "" }, { "Pack", "bag", "" }, { "Spellthread", "leg thread", "MAGE PRIEST WARLOCK" }, { "Skeleton Key", "key", "" },
}
-- Things to use: the best of each kind you can make or learn, for your class. { { r, state, kind } }
function X.Use(p)
	local out, by, level, known, class = {}, {}, ns.PlayerLevel(), Known(p.name), Class()
	for _, r in ipairs(X.Book(p.name)) do
		local name = r.out and r.class ~= 2 and r.class ~= 4 and X.Name(r)
		local state = name and (r.need or 0) <= level and State(p, r, known)
		if (state == "make" or state == "learn") and not name:find("^Enchant ") and not name:find("Reagent Bag") and not name:find("Herb Bag") and not name:find("Enchanting Bag") then
			local kind
			if p.name == "Cooking" then kind = r.class == 0 and (r.need or 0) >= level - 20 and "food" or nil
			else for _, u in ipairs(USES) do if not kind and name:find(u[1], 1, true) and (u[3] == "" or u[3]:find(class, 1, true)) then kind = u[2] end end end
			if kind then
				local was = by[kind]
				-- the strongest you can make; one you'd have to learn only when it's a good step further
				local better = not was or state == was.state and (r.need or 0) * 1000 + r.skill >= (was.r.need or 0) * 1000 + was.r.skill or state == "make" and was.state ~= "make" and r.skill >= was.r.skill - 40 or state == "learn" and was.state == "make" and r.skill >= was.r.skill + 40
				if better then by[kind] = { r = r, state = state, kind = kind, name = name } end
			end
		end
	end
	for _, e in pairs(by) do out[#out + 1] = e end
	table.sort(out, function(a, b) if a.state ~= b.state then return STATE[a.state] < STATE[b.state] end if a.r.skill ~= b.r.skill then return a.r.skill > b.r.skill end return a.kind < b.kind end)
	return out
end

-- Enchants for your own gear, the best for each slot by what your class wants: { { r, state, slot, name, what } }.
local WORDS = { Agility = "AGILITY", Strength = "STRENGTH", Stamina = "STAMINA", Intellect = "INTELLECT", Spirit = "SPIRIT", Health = "STAMINA", Mana = "INTELLECT", Stats = "ALL", Striking = "swing", Impact = "swing" }
local GRADE = { Inferior = 0.4, Minor = 0.6, Lesser = 0.8, Greater = 1.3, Superior = 1.6, Major = 1.8 }
function X.Enchants(p)
	local w = p.name == "Enchanting" and ns.Gear.Weights()
	if not w then return {} end
	local by, known, out = {}, Known(p.name), {}
	for _, r in ipairs(X.Book(p.name)) do
		local name = not r.class and X.Name(r)
		local slot, what = (name or ""):match("^Enchant (.-) %- (.+)$")
		local state = slot and State(p, r, known)
		if state == "make" or state == "learn" then
			local stat = WORDS[what:match("(%S+)$") or ""]
			local worth = stat == "ALL" and 1.5 or stat and (w[stat] or 0) / (stat == "swing" and 4 or 1) or 0
			local score = worth * (GRADE[what:match("^(%S+) ") or ""] or 1) * (1 + r.skill / 100)
			if worth >= 0.3 and (not by[slot] or score > by[slot].score) then by[slot] = { r = r, state = state, slot = slot, name = name, what = what, score = score } end
		end
	end
	for _, e in pairs(by) do out[#out + 1] = e end
	table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.slot < b.slot end)
	return out
end

-- What this profession puts down at a camp: the object you have, and the next bigger one. { name, what, gives }, { name, skill, who }
function X.Camp(p)
	local now, more
	for _, c in ipairs(ns.CampObjects or {}) do if c[1] == p.name then now = c end end
	for _, c in ipairs(ns.CampMore or {}) do if c[1] == p.name and not more and (p.rank < c[3] + 75 or c[3] == 300) then more = c end end
	return now, more
end

------------------------------------------------------------------------
-- 4. What sells
------------------------------------------------------------------------
-- Has the auction house been looked at lately? "none": no Auctionator. "old": no price from the last ten days for anything this profession touches.
function X.Prices(ids)
	if not (Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID) then return "none" end
	for _, id in ipairs(ids) do if ns.Shop.Auction(id) then return "yes" end end
	return "old"
end

-- { item, the skill it takes, ... }. Herbs: from the loops (Data/GatherRuns.lua).
local NODES = { Mining = { 2770, 1, 2835, 1, 2771, 65, 2836, 65, 2775, 75, 2772, 125, 2838, 125, 2776, 155, 3858, 175, 7912, 175, 7911, 230, 10620, 245, 12365, 245 },
	Skinning = { 2318, 1, 783, 1, 2319, 40, 4232, 40, 4234, 120, 4235, 120, 4304, 170, 8169, 170, 8170, 225, 8171, 225 },
	Fishing = { 6291, 1, 6289, 1, 6303, 1, 6361, 1, 6308, 51, 6362, 126, 8365, 126, 4603, 201, 13758, 201, 13893, 201, 13754, 201, 13759, 201, 13760, 201 }, Herbalism = {} }
local function Nodes(prof)
	local list = NODES[prof]
	if list and prof == "Herbalism" and #list == 0 then
		local had = {}
		for _, run in ipairs(ns.GatherRuns or {}) do if run[2] == prof then for _, n in ipairs(run[6]) do if not had[n[2]] then had[n[2]] = true list[#list + 1] = n[2] list[#list + 1] = n[3] end end end end
	end
	return list
end
-- { state = "none" | "old" | "yes" | "window" (what you know isn't known yet), list = { { name, id, price, cost, profit, can } } }, the biggest profit first.
-- For gatherers profit is the price of one.
function X.Sell(p)
	local out = { list = {} }
	local nodes = Nodes(p.name)
	if nodes then
		local ids = {}
		for i = 1, #nodes, 2 do if p.rank >= nodes[i + 1] then ids[#ids + 1] = nodes[i] end end
		out.state = X.Prices(ids)
		for _, id in ipairs(ids) do
			local price, days = ns.Shop.Auction(id)
			if price then out.list[#out.list + 1] = { id = id, name = ns.Gold.ItemName(id), price = price, profit = math.floor(price * 0.95), days = days } end
		end
	else
		local known = ns.Crafts.Known(p.name)
		if not known then out.state = X.Prices({ 2589, 2592, 4306, 2318, 2319, 4234, 2770, 765, 2447, 10940 }) == "none" and "none" or "window" return out end
		local ids, bag = {}, ns.Helpers.BagCounts()
		for _, r in ipairs(known) do if r.out then ids[#ids + 1] = r.out end for _, m in ipairs(r.mats) do ids[#ids + 1] = m[1] end end
		out.state = X.Prices(ids)
		for _, r in ipairs(out.state == "yes" and known or {}) do
			local price, days = nil, nil
			if r.out and #r.mats > 0 then price, days = ns.Shop.Auction(r.out) end
			if price and ns.Shop.Tradeable(r.out) then
				local cost, sure = 0, true
				for _, m in ipairs(r.mats) do local each, guess = ns.Crafts.Cost(m[1]) cost, sure = cost + each * m[2], sure and not guess end
				local gets = math.floor(price * 0.95 * (r.makes or 1))
				if sure and gets > cost * 1.05 and gets - cost >= 100 then out.list[#out.list + 1] = { id = r.out, name = r.name, price = price * (r.makes or 1), cost = math.floor(cost), profit = math.floor(gets - cost), days = days, can = ns.Crafts.CanMake(r, bag) } end
			end
		end
	end
	table.sort(out.list, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.id < b.id end)
	return out
end

-- Craftsman's Writs you could fill: the ones in your log first, then what you could make. { { id, item, who, m, x, y, pays, log = true, skill } }
function X.Writs(p)
	local out, level = {}, ns.PlayerLevel()
	for _, w in ipairs(ns.Writs or {}) do
		local rank = ns.WritRanks[w[5]]
		local log = ns.OnQuest(w[1])
		if w[3] == p.name and not ns.QuestDone(w[1]) and (log or level >= rank[1] and w[4] > 0 and p.rank >= w[4]) then
			out[#out + 1] = { id = w[1], item = w[2], skill = w[4], who = w[6], m = w[7], x = w[8], y = w[9], pays = rank[3], rep = rank[2], log = log or nil }
		end
	end
	table.sort(out, function(a, b) if a.log ~= b.log then return a.log == true end if a.pays ~= b.pays then return a.pays > b.pays end if a.skill ~= b.skill then return a.skill > b.skill end return a.id < b.id end)
	return out
end

-- Waylaid Crates this profession fills, each with the cheapest thing that does it: { { name, favor, what, n, cost, have } }, the most Favor first.
function X.Crates(p)
	local out, level = {}, ns.PlayerLevel()
	for _, c in ipairs(ns.Crates or {}) do
		if level >= c[3] and ("," .. c[5] .. ","):find("," .. p.name .. ",", 1, true) then
			local best
			for _, w in ipairs(c[6]) do
				local id = ns.ProfGuide.ItemID(w[1])
				if not id then for _, r in ipairs(X.Book(p.name)) do if r.name == w[1] then id = r.out end end end
				local have = id and ns.Helpers.BagCounts()[id] or 0
				local each = id and ns.Shop.Auction(id)
				local cost = have >= w[2] and 0 or each and each * (w[2] - have) or 1e9
				if not best or cost < best.cost then best = { name = c[2], favor = c[4], what = w[1], n = w[2], cost = cost, have = have, id = id } end
			end
			if best.cost == 1e9 then best.cost = nil end
			best.level = c[3]
			out[#out + 1] = best
		end
	end
	table.sort(out, function(a, b) if a.level ~= b.level then return a.level > b.level end if a.favor ~= b.favor then return a.favor > b.favor end return a.name < b.name end)
	return out
end

------------------------------------------------------------------------
-- Before you leave town
------------------------------------------------------------------------
-- What your bags make that you'd want out there: { { prof, name, n, have, id, fire } }.
function X.Pack()
	local out, bag, level = {}, ns.Helpers.BagCounts(), ns.PlayerLevel()
	for _, prof in ipairs({ "First Aid", "Cooking", "Alchemy" }) do
		local p = X.Mine(prof)
		local known = p and ns.Crafts.Known(prof)
		if p and not known and prof == "First Aid" then -- (never opened: the plan's bandages are the ones everybody knows)
			known = {}
			for _, s in ipairs(ns.ProfRoutes["First Aid"]) do
				local id, mat = ns.ProfGuide.ItemID(s[3]), ns.ProfGuide.ItemID(s[4][1][1])
				if p.rank >= s[2] and id and mat then known[#known + 1] = { id = 0, out = id, makes = 1, mats = { { mat, s[4][1][2] } }, name = s[3] } end
			end
		end
		local best
		for _, r in ipairs(known or {}) do
			local n = r.out and #r.mats > 0 and ns.Crafts.CanMake(r, bag) or 0
			local want, need = false, 0
			if n > 0 then
				for _, b in ipairs(X.Book(prof)) do if b.out == r.out then need = b.need or 0 end end
				if prof == "First Aid" then want = r.name:find("Bandage$") ~= nil or r.name:find("Potion") ~= nil
				elseif prof == "Cooking" then want = need <= level and need >= level - 15
				else want = need <= level and need >= level - 18 and (r.name:find("Healing Potion") ~= nil or r.name:find("Mana Potion") ~= nil and MANA:find(Class(), 1, true) ~= nil) end
			end
			if want then
				local e = { prof = prof, name = r.name, n = n * math.floor(r.makes or 1), have = bag[r.out] or 0, id = r.out, need = need, fire = prof == "Cooking" }
				if not best or e.need > best.need or e.need == best.need and e.id > best.id then best = e end
			end
		end
		if best and best.have < 10 and best.n >= 3 then best.n = math.min(best.n, 20) out[#out + 1] = best end
	end
	return out
end
function X.PackText(list)
	local parts = {}
	for i, e in ipairs(list) do parts[i] = string.format("%d %s%s", e.n, e.name, e.fire and " (at a fire)" or "") end
	return "Your bags have what it takes for " .. (#parts == 1 and parts[1] or table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]) .. "."
end
local packed = -1e5
function X.CheckPack()
	if not (ns.db and ns.db.options.packTips ~= false and IsResting and IsResting()) or InCombatLockdown and InCombatLockdown() or UnitOnTaxi and UnitOnTaxi("player") then return end
	if GetTime() - packed < 2700 and GetTime() >= packed then return end
	local list = X.Pack()
	if #list == 0 then return end
	packed = GetTime()
	ns.Notify("Before you leave town", X.PackText(list), ns.Gold.ItemIcon(list[1].id), "professions")
	return list
end
ns:On("PLAYER_UPDATE_RESTING", function() ns.After(8, function() ns.Safe(X.CheckPack) end) end)

function X.Reset() books, farms, farmsKey, packed = {}, {}, nil, -1e5 end -- tests
