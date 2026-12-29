-- Marching Orders: gear before you have it. The game
-- only shows a reward once the quest is in your log. Data/GearPlan.lua knows which items a quest, a shop or a quartermaster has, by number;
-- the game itself is asked what they do, and Core/Gear.lua weighs them against what you wear. So it's right for any class and spec, and an item
-- nobody has written numbers down for counts as soon as the game has loaded it.
local _, ns = ...
local U = ns.Util

local A = {}
ns.GearAhead = A

local function Side() return (UnitFactionGroup("player") or ""):sub(1, 1) end
local function ClassKey() local id = select(3, UnitClass("player")) return id == 11 and "B" or tostring(id or "") end
local function Link(id) local item = ns.Shop.Info(id) return item and (item.link or "item:" .. id), item end

-- What an item is worth to you: Compare's table plus need (the level it asks for). false: nothing for you. nil: the game is still loading it.
local seen, seenKey = {}, nil
local function Worth(id)
	local key = table.concat({ ns.PlayerLevel(), A.dressed or 0 }, ":")
	if key ~= seenKey then seen, seenKey = {}, key end
	if seen[id] ~= nil then return seen[id] end
	local link = Link(id)
	if not link then return nil end
	local need = ns.Gear.Wearable(link)
	local c = need and ns.Gear.Compare(link)
	if c and ns.Gear.Better(c) then c.need = need seen[id] = c else seen[id] = false end
	return seen[id]
end
A.Worth = Worth
ns:On("PLAYER_EQUIPMENT_CHANGED", function() A.dressed = (A.dressed or 0) + 1 end)

-- "1480c,1566c,2" -> { { id, choice } }
local function Items(quest)
	local out = {}
	for id, c in (ns.QuestGear and ns.QuestGear[quest] or ""):gmatch("(%d+)(c?)") do out[#out + 1] = { tonumber(id), c == "c" } end
	return out
end
A.Items = Items

-- The best thing a quest you don't have yet pays you. false: nothing better. nil: not known (yet). Never asks the game to load anything: A.Warm does.
function A.Reward(quest)
	local list = Items(quest)
	if #list == 0 then return false end
	local up
	for _, i in ipairs(list) do
		if not ns.Gear.Loaded(i[1]) then return nil end
		local c = Worth(i[1])
		if c and c.need <= ns.PlayerLevel() + 1 and (not up or c.gain > up.gain) then up = c end
	end
	return up or false
end

-- Ask the game for what the quests around your level pay, a few at a time, so that the planner knows when it looks.
function A.Warm()
	local level, ask, had = ns.PlayerLevel(), {}, {}
	if ns.db.options.gearTips == false or level >= 60 then return 0 end
	for quest in pairs(ns.QuestGear or {}) do
		local q = ns.Quests.Get(quest)
		if q and q.min <= level + 1 and (q.level or 0) >= level - 6 and q.level <= level + 5 and not ns.QuestDone(quest) and ns.Quests.Fits(q) then
			for _, i in ipairs(Items(quest)) do if not had[i[1]] and not ns.Gear.Loaded(i[1]) then had[i[1]] = true ask[#ask + 1] = i[1] end end
		end
	end
	table.sort(ask)
	local at = 0
	local function Some()
		for _ = 1, 12 do
			at = at + 1
			if not ask[at] then return end
			ns.Shop.Info(ask[at])
		end
		ns.After(1.5, Some)
	end
	if #ask > 0 then Some() end
	return #ask
end
ns:On("MarchingOrders_Ready", function() ns.After(16, function() ns.Safe(A.Warm) end) end)
ns:On("PLAYER_LEVEL_UP", function() ns.After(20, function() ns.Safe(A.Warm) end) end)

------------------------------------------------------------------------
-- What's worth getting next
------------------------------------------------------------------------
local WEAPON = { [16] = true, [17] = true, [18] = true }
-- The quests that pay an item, the ones you can do: { quest }.
local pays
local function QuestsFor(id)
	if not pays then
		pays = {}
		for quest in pairs(ns.QuestGear or {}) do for _, i in ipairs(Items(quest)) do pays[i[1]] = pays[i[1]] or {} table.insert(pays[i[1]], quest) end end
	end
	local out = {}
	for _, quest in ipairs(pays[id] or {}) do
		local q = ns.Quests.Get(quest)
		if q and not ns.QuestDone(quest) and ns.Quests.Fits(q) then out[#out + 1] = q end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

-- Where a quest starts, in words, and its giver's spot.
local function QuestSource(q, flags)
	local g = q.giver
	local where = ns.OnQuest(q.id) and "it's in your log" or g and g.m and string.format("from %s in %s", g.name or "the quest giver", ns.MapName(g.m)) or nil
	return { how = "quest", text = string.format("The quest %s%s%s", q.name, where and ", " .. where or "", (flags or ""):find("d") and ". It ends in a dungeon" or (flags or ""):find("e") and ". Elites: bring somebody" or ""), quest = q.id,
		short = q.name, m = g and g.m, x = g and g.x, y = g and g.y, who = g and g.name, from = q.min, hard = (flags or "") ~= "" }
end

local function ShopSource(list, price, one, id)
	local at = {}
	for n in tostring(list):gmatch("%d+") do local s = ns.GearShops[tonumber(n)] if s and s[5]:find(Side(), 1, true) and not ns.Shop.AWAY[s[4]] then at[#at + 1] = { mapID = s[1], x = s[2], y = s[3], name = s[4] } end end
	if #at == 0 then return nil end
	local best = A.Nearest(at)
	return { how = "shop", price = price, text = string.format("%s in %s sells it%s%s", best.name, ns.MapName(best.mapID), price > 0 and " for about " .. ns.Shop.About(price) or "", one and ", one at a time, so it may be gone" or ""), short = "shop", m = best.mapID, x = best.x, y = best.y, who = best.name, id = id }
end

-- The one of these places that's quickest from here: { mapID, x, y, name, ... }.
function A.Nearest(list)
	if #list <= 1 then return list[1] end
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, wx, wy = ns.MapToWorld(pMap, px, py)
	local best, bestD
	for _, e in ipairs(list) do
		local c, x, y = ns.MapToWorld(e.mapID, e.x, e.y)
		local d = pc and c == pc and x and U.Distance(wx, wy, x, y) or 1e7
		if not best or d < bestD then best, bestD = e, d end
	end
	return best
end

-- Everything on file that beats what you wear, from `down` levels below you to `up` above: { Compare's table, need, src }. One entry an item,
-- the easiest way to it. weapons: true = only them, false = everything else, nil = all. Second value: how many the game is still loading.
function A.List(up, weapons)
	local level, side, me = ns.PlayerLevel(), Side(), ClassKey()
	local out, by, waiting = {}, {}, 0
	local function Put(id, src, need)
		if not src then return end
		local c = Worth(id)
		if c == nil then waiting = waiting + 1 return end
		if not c then return end
		need = math.max(need or 0, c.need or 0, src.from or 0)
		if need > level + up or weapons ~= nil and (WEAPON[c.slot] or false) ~= weapons then return end
		if by[id] then return end
		local e = setmetatable({ need = need, src = src }, { __index = c })
		by[id], out[#out + 1] = e, e
	end
	local late = {} -- dungeons, elites and reputation: only when there's no easier way to the same thing
	local function Offer(id, src, need) if src and src.hard then late[#late + 1] = { id, src, need } elseif not by[id] then Put(id, src, need) end end
	for quest, text in pairs(ns.GearPlan or {}) do
		local q
		for part in text:gmatch("[^;]+") do
			local id, lv, _, flags, a, h = part:match("^(%d+)%^(%d+)%^([^%^]*)%^([^%^]*)%^([^%^]*)%^([^%^]*)%^")
			lv = tonumber(lv)
			if lv and lv >= level - 8 and lv <= level + up and (side == "H" and h or a):find(me, 1, true) and not ns.QuestDone(quest) then
				q = q or ns.Quests.Get(quest)
				if q and ns.Quests.Fits(q) then Offer(tonumber(id), QuestSource(q, flags), lv) end
			end
		end
	end
	for _, w in ipairs(ns.PlanWeapons or {}) do
		if weapons ~= false and w[3]:find(me, 1, true) and (w[5] == "" or w[5] == side) and w[4] <= level + up and w[4] >= level - 14 then
			local src
			if w[7] == "craft" then
				local mine = 0
				for _, p in ipairs((ns.Professions.List())) do if p.name == "Enchanting" then mine = p.rank end end
				src = { how = "craft", text = (mine >= w[8] and "Make it yourself: " or "An enchanter makes it, or the auction house has it: ") .. w[10], short = mine >= w[8] and "make it" or "auction house" }
			elseif w[7] == "quest" then
				local q = QuestsFor(w[1])[1]
				src = q and QuestSource(q, w[10]:lower():find("dungeon") and "d" or w[10]:lower():find("elite") and "e" or "") or w[9] == 0 and { how = "quest", text = w[10], short = "quest", hard = true } or nil
			elseif w[7] == "rep" then src = { how = "rep", text = w[10], short = "reputation", hard = true } end -- (ordinary shops: below, with their sellers)
			if src then Offer(w[1], src, w[4]) end
		end
	end
	if weapons ~= false then
		for _, w in ipairs(ns.ShopWeapons or {}) do
			if w[3] <= level + up and w[3] >= level - 8 then
				local at = {}
				for n in w[4]:gmatch("%d+") do local s = ns.Shops[tonumber(n)] if s and s[5]:find(side, 1, true) and not ns.Shop.AWAY[s[4]] then at[#at + 1] = { mapID = s[1], x = s[2], y = s[3], name = s[4] } end end
				local item = #at > 0 and select(2, Link(w[1]))
				if item then
					local best, price = A.Nearest(at), item.sell * 5
					Offer(w[1], { how = "shop", price = price, text = string.format("%s in %s sells it for about %s", best.name, ns.MapName(best.mapID), ns.Shop.About(price)), short = "shop, " .. ns.Shop.About(price), m = best.mapID, x = best.x, y = best.y, who = best.name }, w[3])
				elseif #at > 0 then waiting = waiting + 1 end
			end
		end
	end
	for _, s in ipairs(ns.ShopGear or {}) do
		if s[2] <= level + up and s[2] >= level - 8 then Offer(s[1], ShopSource(s[5], s[3], s[4], s[1]), s[2]) end
	end
	for _, r in ipairs(ns.RepShops or {}) do
		if r[3]:find(side, 1, true) then
			for _, i in ipairs(r[7]) do
				if i[2] > 0 and i[2] <= level + up and i[2] >= level - 8 then
					Offer(i[1], { how = "rep", text = string.format("%s, %s, in %s, once they like you", r[1], r[2], ns.MapName(r[4])), short = "reputation", hard = true, m = r[4], x = r[5], y = r[6], who = r[1] }, i[2])
				end
			end
		end
	end
	local class = select(2, UnitClass("player")) or ""
	for name, list in pairs(ns.DungeonLoot or {}) do
		local z
		for _, d in ipairs(ns.Dungeons or {}) do if d[1] == name then z = d end end
		if z and z[2] and z[2] <= level + up and (z[3] or 60) >= level - 4 then
			for _, l in ipairs(list) do
				if l[5]:find(class, 1, true) then Offer(l[1], { how = "dungeon", text = string.format("%s in %s has it: %s", l[3], name, l[4]), short = name, hard = true, dungeon = name, from = z[2] }) end
			end
		end
	end
	for _, l in ipairs(late) do if not by[l[1]] then Put(l[1], l[2], l[3]) end end
	table.sort(out, function(a, b)
		local an, bn = a.need <= level, b.need <= level
		if an ~= bn then return an end
		if a.gain ~= b.gain then return a.gain > b.gain end
		return a.id < b.id
	end)
	return out, waiting
end

-- Your next weapon: the best one you could have now, the best one in the next levels, and more of each.
function A.Weapons()
	local list, waiting = A.List(7, true)
	local level, now, later = ns.PlayerLevel(), {}, {}
	for _, e in ipairs(list) do
		if e.need <= level then now[#now + 1] = e
		elseif not now[1] or e.gain > now[1].gain then later[#later + 1] = e end
	end
	-- easy before hard, when it's nearly as good: a sword in the shop today beats a slightly better one in a dungeon
	for i, e in ipairs(now) do if not e.src.hard and e.gain >= now[1].gain * 0.75 then table.insert(now, 1, table.remove(now, i)) break end end
	return now, later, waiting
end

-- "35.6 damage a second against 22.1. The quest ..., from ... in ..."
function A.Line(e) return ns.Gear.Line(e):gsub("%.$", "") .. ". " .. e.src.text .. "." end
function A.Button(e)
	if not e.src.m then return nil end
	return { label = "Arrow", tip = e.src.who, fn = function() ns.Journal.PointAt(e.src.m, e.src.x, e.src.y, e.src.who or e.name) end }
end
function A.Reset() seen, seenKey, pays, A.dressed = {}, nil, nil, 0 end -- tests
