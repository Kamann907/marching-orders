-- Marching Orders: what's worth your coin
-- . RestedXP names the same weapon to everybody at the same level. This looks at what you
-- hold, what your class can use, what vendors really sell (Data/Town.lua) and what's in your purse, and only speaks up
-- when it's clearly better. Prices from the auction house come from Auctionator's last scan, when you have it.
local _, ns = ...
local U = ns.Util

local Shop = {}
ns.Shop = Shop

local function Num(v) return U.AreNumbers(v) and v or nil end

local function Side() return (UnitFactionGroup("player") or ""):sub(1, 1) end
local function Class() return select(2, UnitClass("player")) or "" end

------------------------------------------------------------------------
-- Money
------------------------------------------------------------------------
-- A price as you'd say it: "about 2g 40s", "about 66s", "80c".
function Shop.About(copper)
	local whole = copper >= 100 and math.floor(copper / 100 + 0.5) * 100 or math.max(1, math.floor(copper))
	return ns.Helpers.Money(whole)
end

-- What you'd make farming, copper a second: about 5 gold an hour at 38, 12 at 60. Turns a price into time.
function Shop.Income(level) return math.max(0.4, 0.0097 * level * level) end

-- What you can spend on one thing without feeling it: a third of your purse early on, a fifth later, and hardly
-- anything on the way to your first mount.
function Shop.Budget()
	local money, level = Num(GetMoney and GetMoney()) or 0, ns.PlayerLevel()
	local mount = level >= 34 and level < 42 and money < 1000000
	return money * (level < 20 and 0.34 or mount and 0.08 or 0.2)
end

-- What the auction house asks for one, and how many days ago that was seen: copper, days. nil without a recent price.
function Shop.Auction(id)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and api.GetAuctionPriceByItemID) then return nil end
	local ok, price = pcall(api.GetAuctionPriceByItemID, "MarchingOrders", id)
	price = ok and Num(price) or nil
	if not price or price <= 0 then return nil end
	local fine, days = pcall(api.GetAuctionAgeByItemID or error, "MarchingOrders", id)
	days = fine and Num(days) or nil
	if days and days > 10 then return nil end
	return price, days
end

-- What a vendor asks: the game only says what they'd pay you. Gear costs five times that, the rest four times.
local function Info(id)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, name, link, quality, level, _, _, _, _, loc, icon, sell, class = pcall(info or error, id)
	if not ok or not U.SafeString(name) then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil
	end
	return { name = name, link = U.SafeString(link), quality = Num(quality) or 1, level = Num(level) or 0, loc = loc, icon = icon, sell = Num(sell) or 0, class = Num(class) }
end
Shop.Info = Info

local function VendorPrice(item, times) return item.sell > 0 and item.sell * times or nil end

------------------------------------------------------------------------
-- Who sells it
------------------------------------------------------------------------
Shop.AWAY = { Lhara = true } -- with the Darkmoon Faire: gone most of the month
-- "3,17,52" -> the ones who'd sell to you: { { m, x, y, name } }
local function Sellers(list)
	local out, side = {}, Side()
	for n in (list or ""):gmatch("%d+") do
		local s = ns.Shops and ns.Shops[tonumber(n)]
		if s and s[5]:find(side, 1, true) and not Shop.AWAY[s[4]] then out[#out + 1] = { m = s[1], x = s[2], y = s[3], name = s[4] } end
	end
	return out
end

------------------------------------------------------------------------
-- A weapon
------------------------------------------------------------------------
-- Weapon skill lines by item subclass, and which ones each class fights with. (A druid's weapon hardly matters in
-- form, and a caster's staff is about its stats, which vendors don't sell.)
local LINE = { [0] = 44, 172, 45, 46, 54, 160, 229, 43, 55, nil, 136, nil, nil, 162, nil, 173, nil, nil, 226, 228 }
local BOTH = { [172] = true, [160] = true, [229] = true, [55] = true, [136] = true } -- two hands
local FIGHTS = {
	HUNTER = { slot = 18, [45] = true, [46] = true, [226] = true },
	MAGE = { slot = 18, [228] = true }, PRIEST = { slot = 18, [228] = true }, WARLOCK = { slot = 18, [228] = true },
	WARRIOR = { slot = 16, [43] = true, [44] = true, [54] = true, [55] = true, [172] = true, [160] = true, [229] = true },
	PALADIN = { slot = 16, [43] = true, [44] = true, [54] = true, [55] = true, [172] = true, [160] = true },
	SHAMAN = { slot = 16, [44] = true, [54] = true, [172] = true, [160] = true },
	ROGUE = { slot = 16, [43] = true, [54] = true, [173] = true },
}

-- How far along you are with a kind of weapon: 0 to 1, or nil when you can't use it.
local function Skill(line)
	local get = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID
	local ok, s = pcall(get or error, line)
	local rank, max = ok and type(s) == "table" and Num(s.rank), ok and type(s) == "table" and Num(s.maxRank)
	if not rank or not max or max <= 0 or rank <= 0 then return nil end
	return rank / max
end
Shop.Skill = Skill

-- The kind of weapon you hold in a slot: its skill line, or nil.
local function Held(slot)
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local id = GetInventoryItemID and Num(GetInventoryItemID("player", slot))
	local ok, _, _, _, _, _, class, sub = pcall(instant or error, id)
	return id and ok and class == 2 and LINE[sub] or nil, id
end
Shop.Held = Held

-- The vendor weapon that beats yours by the most, for coin you have: { id, name, link, icon, cost, versus, text, share, at }.
local best, bestAt, bestKey
function Shop.Weapon()
	local mine = FIGHTS[Class()]
	if not mine or ns.PlayerLevel() < 4 then return nil end
	local level, money = ns.PlayerLevel(), Num(GetMoney and GetMoney()) or 0
	local hold, worn = Held(mine.slot)
	local other = Held(17) or (GetInventoryItemID and GetInventoryItemID("player", 17))
	local key = table.concat({ level, worn or 0, math.floor(money / 500) }, ":")
	if key == bestKey and GetTime() - bestAt < 120 and GetTime() >= bestAt then return best or nil end
	local whole, pick = true, nil
	for _, w in ipairs(ns.ShopWeapons or {}) do
		local id, line, needs = w[1], w[2], w[3]
		local fits = mine[line] and needs <= level and needs >= level - 16
		-- the kind you know: a new one starts at nothing and misses all day
		if fits and line ~= hold then fits = Class() ~= "ROGUE" and (Skill(line) or 0) >= 0.85 end
		-- one hand stays one hand, two hands stay two
		if fits and mine.slot == 16 and hold then fits = (BOTH[line] or false) == (BOTH[hold] or false) end
		if fits and mine.slot == 16 and other and BOTH[line] then fits = false end
		if fits then
			local at = Sellers(w[4])
			local item = #at > 0 and Info(id)
			if #at > 0 and not item then whole = false end
			local cost = item and VendorPrice(item, 5)
			if cost and item.link and cost <= Shop.Budget() then
				local c = ns.Gear.Compare(item.link)
				if c and ns.Gear.Better(c) and c.share >= 0.08 and (not pick or c.gain > pick.gain) then
					pick = { id = id, name = item.name, link = item.link, icon = item.icon, cost = cost, versus = c.versus, text = c.text, share = c.share, gain = c.gain, at = at, rare = item.quality >= 2 }
				end
			end
		end
	end
	if whole then best, bestAt, bestKey = pick or false, GetTime(), key end
	return pick
end

------------------------------------------------------------------------
-- A hunter's quiver, bags, arrows
------------------------------------------------------------------------
local function BagItem(bag)
	local C = C_Container or {}
	local slot = C.ContainerIDToInventoryID or ContainerIDToInventoryID
	local ok, inv = pcall(slot or error, bag)
	return ok and inv and GetInventoryItemID and Num(GetInventoryItemID("player", inv)) or nil
end

-- "15% faster" out of an item's own words.
local function Speed(link)
	local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
	local ok, data = pcall(get or error, link)
	for _, line in ipairs(ok and type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
		local text = U.SafeString(line.leftText)
		local pct = text and text:lower():find("speed", 1, true) and text:match("(%d+)%%")
		if pct then return tonumber(pct) end
	end
end

-- A better quiver for a bow or crossbow than the one you carry: { id, name, cost, text, at }. (Pouches for bullets: vendors
-- only sell the starter ones.)
function Shop.Quiver()
	if Class() ~= "HUNTER" then return nil end
	local line = Held(18)
	if line ~= 45 and line ~= 226 then return nil end
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local have
	for bag = 1, 4 do
		local id = BagItem(bag)
		local ok, _, _, _, _, _, class = pcall(instant or error, id)
		if id and ok and class == 11 then have = id end
	end
	local now = have and Info(have)
	if have and not now then return nil end
	local level, pick = ns.PlayerLevel(), nil
	for _, q in ipairs(ns.ShopQuivers or {}) do
		local at = q[2] <= level and Sellers(q[3]) or {}
		local item = #at > 0 and Info(q[1])
		local cost = item and VendorPrice(item, 4)
		if cost and cost <= Shop.Budget() and item.level > (now and now.level or 0) + 4 then pick = { id = q[1], name = item.name, link = item.link, icon = item.icon, cost = cost, at = at } end
	end
	if pick then
		local new, old = Speed(pick.link), now and Speed(now.link) or 0
		if new and old and new <= old then return nil end
		pick.text = new and (now and string.format("%d%% faster shots instead of %d%%", new, old) or string.format("%d%% faster shots", new)) or "Faster shots"
	end
	return pick
end

-- An empty bag slot, and a bag for it: { id, name, cost, slots, at }.
function Shop.Bag()
	local C = C_Container or {}
	local size = C.GetContainerNumSlots or GetContainerNumSlots
	local empty = false
	for bag = 1, 4 do
		local ok, n = pcall(size or error, bag)
		if ok and (Num(n) or 0) == 0 then empty = true end
	end
	if not empty then return nil end
	local pick
	for _, b in ipairs(ns.ShopBags or {}) do
		local at = Sellers(b[3])
		local item = #at > 0 and Info(b[1])
		local cost = item and VendorPrice(item, 4)
		if cost and cost <= Shop.Budget() then pick = { id = b[1], name = item.name, link = item.link, icon = item.icon, cost = cost, slots = b[2], at = at } end
	end
	return pick
end

-- Running low: the best arrows or bullets for your level and who has them: { id, name, left, at }.
function Shop.Ammo()
	if Class() ~= "HUNTER" or not ns.char.usesAmmo then return nil end
	local left, line = ns.Helpers.AmmoCount(), Held(18)
	if left >= 500 or not line then return nil end
	local kind, level, pick = line == 46 and "b" or "a", ns.PlayerLevel(), nil
	for _, a in ipairs(ns.ShopAmmo or {}) do
		if a[2] == kind and a[3] <= level then
			local at = Sellers(a[4])
			if #at > 0 then pick = { id = a[1], left = left, at = at } end
		end
	end
	if pick then
		local item = Info(pick.id)
		pick.name, pick.icon = item and item.name or (kind == "b" and "bullets" or "arrows"), item and item.icon
	end
	return pick
end

------------------------------------------------------------------------
-- Room: bags and bank
------------------------------------------------------------------------
local function EachSlot(fn)
	local C = C_Container or {}
	local size, info = C.GetContainerNumSlots or GetContainerNumSlots, C.GetContainerItemInfo
	for bag = 0, 4 do
		local ok, n = pcall(size or error, bag)
		for slot = 1, ok and Num(n) or 0 do
			local fine, i = pcall(info or error, bag, slot)
			if fine and type(i) == "table" and Num(i.itemID) then fn(i.itemID, Num(i.stackCount) or 1, Num(i.quality) or 1, U.SafeString(i.hyperlink), i.isBound == true, i.hasNoValue == true) end
		end
	end
end

-- The slots a vendor empties for you: gray things that are worth something.
function Shop.Junk()
	local junk = 0
	EachSlot(function(_, _, quality, _, _, worthless) if quality == 0 and not worthless then junk = junk + 1 end end)
	return junk
end

-- Free bag slots once the gray things are sold, which every vendor on the way takes: number, or nil when the game won't say.
function Shop.Room()
	local free, total = ns.Insight.FreeSlots()
	if not total or total == 0 then return nil end
	return free + Shop.Junk()
end

-- What you carry and won't need out here: { { id, name } }, one for each slot it would free. Leather, ore and herbs you
-- keep for later, and gear you can't wear for a while. (Cloth stays with somebody who makes bandages.)
local STAYS = { [4470] = true, [4471] = true } -- wood, flint and tinder: your campfire
function Shop.ForBank()
	local instant, level = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant, ns.PlayerLevel()
	local aid
	for _, p in ipairs(ns.Professions and (ns.Professions.List()) or {}) do if p.name == "First Aid" then aid = true end end
	local out = {}
	EachSlot(function(id, _, quality)
		if quality == 0 or STAYS[id] then return end
		local ok, _, _, _, _, _, class, sub = pcall(instant or error, id)
		if not ok then return end
		local keep = class == 7 and not (aid and sub == 5)
		if not keep and (class == 2 or class == 4) then
			local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
			local fine, name, _, _, _, needs = pcall(info or error, id)
			keep = fine and name and (Num(needs) or 0) > level + 1
		end
		if keep then out[#out + 1] = { id = id, name = Shop.Name(id) } end
	end)
	return out
end

-- What you carry that others pay for at the auction house: things to make something of, gems, recipes, and gear that isn't bound and
-- isn't better than yours. What your own crafts will take in their next 75 points stays with you (heavy leather is a long way off at
-- { { id, name, count, total } }, the dearest first, and what's left of it all after the house's cut.
local MINE = { Leatherworking = { [6] = true }, Tailoring = { [5] = true }, ["First Aid"] = { [5] = true }, Cooking = { [8] = true }, Alchemy = { [9] = true }, Enchanting = { [12] = true },
	Blacksmithing = { [7] = true }, Engineering = { [1] = true, [7] = true } } -- the kinds of trade goods each craft uses
local BOOK = { [1] = "Leatherworking", [2] = "Tailoring", [3] = "Engineering", [4] = "Blacksmithing", [5] = "Cooking", [6] = "Alchemy", [7] = "First Aid", [8] = "Enchanting", [9] = "Fishing" }
function Shop.ForAuction()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not api then return {}, 0 end
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local keep, named, have = {}, {}, {}
	for _, p in ipairs(ns.Professions and (ns.Professions.List()) or {}) do
		have[p.name] = true
		local rank, route = Num(p.rank) or 0, ns.ProfRoutes and ns.ProfRoutes[p.name]
		if rank < 300 then
			for kind in pairs(not route and MINE[p.name] or {}) do keep[kind] = true end -- (no written plan: all of the kind it uses)
			for _, step in ipairs(route or {}) do
				if step[2] > rank and step[1] <= rank + 75 then for _, m in ipairs(step[4] or {}) do named[m[1]] = true end end
			end
		end
	end
	local by, out, total = {}, {}, 0
	EachSlot(function(id, count, quality, link, bound)
		if quality == 0 or bound or STAYS[id] then return end
		local ok, _, _, _, _, _, class, sub = pcall(instant or error, id)
		local gear, item = class == 2 or class == 4, nil
		if ok and class == 7 then
			item = Info(id)
			if not item or named[item.name] or keep[sub] then return end
		end
		if not ok or not (class == 3 or class == 7 or class == 9 and not have[BOOK[sub] or ""] or gear and quality >= 2) or not Shop.Tradeable(id) then return end
		if gear and link and ns.Gear.Compare(link) then return end -- (yours, once you put it on)
		local each = Shop.Auction(id)
		if gear and each and link and api.GetAuctionPriceByItemLink then -- "of the Bear" and "of the Whale" aren't the same thing
			local fine, price = pcall(api.GetAuctionPriceByItemLink, "MarchingOrders", link)
			each = fine and Num(price) or each
		end
		item = item or Info(id)
		if not (each and item) or each < item.sell * 1.4 then return end
		local e = by[id]
		if not e then e = { id = id, name = item.name, count = 0, total = 0 } by[id] = e out[#out + 1] = e end
		e.count, e.total = e.count + count, e.total + each * count * 0.95
		total = total + each * count * 0.95
	end)
	table.sort(out, function(a, b) return a.total > b.total end)
	return out, math.floor(total)
end

-- How much room your bank had when you last had it open: free slots, or nil when Marching Orders hasn't seen it.
function Shop.BankRoom() return ns.char.bank and ns.char.bank.free end
ns:On("BANKFRAME_OPENED", function()
	ns.After(0.5, function()
		local C = C_Container or {}
		local free, all, size = C.GetContainerNumFreeSlots or GetContainerNumFreeSlots, 0, 0
		local bags = { -1 }
		local E = Enum and Enum.BagIndex
		for i = 1, 7 do bags[#bags + 1] = E and (E["BankBag_" .. i] or E["CharacterBankTab_" .. i]) or 4 + i end
		for _, bag in ipairs(bags) do
			local ok, n = pcall(free or error, bag)
			local fine, slots = pcall(C.GetContainerNumSlots or GetContainerNumSlots or error, bag)
			if ok and fine and (Num(slots) or 0) > 0 then all, size = all + (Num(n) or 0), size + slots end
		end
		if size > 0 then ns.char.bank = { free = all, size = size, at = time() } end
	end)
end)

------------------------------------------------------------------------
-- What a quest asks for, from the auction house
------------------------------------------------------------------------
-- May it change hands? (Nothing that's bound to whoever picked it up, and no quest items.)
local free = {}
local Tradeable
function Shop.Tradeable(id) return Tradeable(id) end
function Tradeable(id)
	if free[id] ~= nil then return free[id] end
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local got = { pcall(info or error, id) }
	if not (got[1] and U.SafeString(got[2])) then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil
	end
	local bind = Num(got[15])
	free[id] = bind == nil or bind == 0 or bind == 2 or bind == 3
	return free[id]
end

-- What a quest's parts cost at the auction house: { [part number] = { id, count, each, days } }. have = things of each part
-- you still need ({ [part] = n }), else what the quest asks for in all.
function Shop.Goods(questID, need)
	local line = ns.QuestGoods and ns.QuestGoods[questID]
	if not line then return nil end
	local out
	for id, count, part in line:gmatch("(%d+):(%d+):(%d+)") do
		id, count, part = tonumber(id), tonumber(count), tonumber(part)
		count = need and need[part] or count
		local each, days = Shop.Auction(id)
		if each and count > 0 and Tradeable(id) then
			out = out or {}
			out[part] = { id = id, count = count, each = each, days = days }
		end
	end
	return out
end

-- The names of what's on the shopping list, as the auction house spells them.
function Shop.Name(id)
	local f = (C_Item and C_Item.GetItemNameByID) or (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, name = pcall(f or error, id)
	return ok and U.SafeString(name) or nil
end

-- The auction house is open: look for all of it at once (Auctionator does the searching; buying stays with you).
function Shop.Search(goods)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	local names = {}
	for _, g in ipairs(goods or {}) do names[#names + 1] = Shop.Name(g.id) end
	if #names == 0 or not (api and api.MultiSearchExact) then return false end
	return (pcall(api.MultiSearchExact, "MarchingOrders", names))
end

-- The game loads an item the first time it's asked about: ask ahead, so the plan knows the prices when it's made.
function Shop.Warm()
	for _, id in ipairs(ns.Loop.LogIDs()) do
		for item in (ns.QuestGoods and ns.QuestGoods[id] or ""):gmatch("(%d+):%d+:%d+") do
			if Shop.Auction(tonumber(item)) then Tradeable(tonumber(item)) end
		end
	end
	Shop.Weapon()
	Shop.Quiver()
	Shop.Bag()
	Shop.Ammo()
end
ns:On("MarchingOrders_Ready", function() ns.After(2, Shop.Warm) end)
ns:On("QUEST_ACCEPTED", function() ns.After(1, Shop.Warm) end)

function Shop.Reset() best, bestAt, bestKey, free = nil, nil, nil, {} end -- tests
