-- Marching Orders: town stops. RestedXP writes these
-- into its list by hand, the same for everybody. Here they come from what you need right now: spells waiting at your
-- trainer, a flight path you don't have, full bags and worn gear, a rank your profession has run into, a better weapon a
-- vendor has, arrows, a home for your hearthstone. This file says what you need and how much time it's worth;
-- Core/Loop.lua puts it into the loop where it costs the least, and leaves out what isn't worth the way.
local _, ns = ...
local U = ns.Util

local E = {}
ns.Errands = E

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Icon(n) return "Interface\\Icons\\" .. n end
local function Side() return (UnitFactionGroup("player") or ""):sub(1, 1) end
local function Coins(copper) return ns.Shop.About(copper) end

function E.On() return ns.db and ns.db.options.errands ~= false end

-- Done, or waved off: [key] = until when.
local over = {}
local function Over(key) return over[key] and GetTime() < over[key] or false end
E.IsOver = Over
function E.Forget() for k in pairs(over) do over[k] = nil end end
function E.Finish(key, seconds) over[key] = GetTime() + (seconds or 1e7) end
-- "Not now". For your hearthstone that means it stays where it is.
function E.Wave(key)
	E.Finish(key, 3 * 3600)
	if key:find("^home:") then ns.char.keepHome = true end
end

-- A number for each errand, where a quest has its ID.
local numbers, last = {}, -2000
function E.Number(key)
	if not numbers[key] then last = last - 1 numbers[key] = last end
	return numbers[key]
end

local function Trainers(kind)
	local out, side = {}, Side()
	for _, t in ipairs(ns.Trainers or {}) do
		if t[1] == kind and t[6]:find(side, 1, true) and not ns.Helpers.OnlyBeginners(t) then out[#out + 1] = { m = t[2], x = t[3], y = t[4], name = t[5] } end
	end
	return out
end

local function Has(id)
	local f = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, n = pcall(f or error, id)
	return ok and (Num(n) or 0) > 0 or false
end

-- "Aspect of the Hawk, Wing Clip and 2 more"
local function Names(list, most)
	local out = {}
	for i = 1, math.min(most, #list) do out[i] = list[i] end
	return table.concat(out, ", ") .. (#list > most and string.format(" and %d more", #list - most) or "")
end

------------------------------------------------------------------------
-- What you need: { { key, title, text, icon, at = { { m, x, y, name } }, sec, allow, soon, done } }
--   sec = seconds it takes there, allow = the way it's worth (seconds), soon = better early than late
------------------------------------------------------------------------
local function Spells(add)
	local class, level = select(2, UnitClass("player")), ns.PlayerLevel()
	local key = "train:" .. level
	if Over(key) then return end
	local due = ns.Helpers.TrainableSplit(level)
	if not due or #due == 0 then return end
	local money = Num(GetMoney and GetMoney()) or 0
	local mine, names, cost = {}, {}, 0
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	for _, id in ipairs(due) do local name = nameOf and U.SafeString((nameOf(id))) if name then mine[name] = true end end
	for _, it in ipairs((select(3, ns.Helpers.TrainFirst(money))) or {}) do if mine[it.name] then names[#names + 1], cost = it.name, cost + it.cost end end
	if #names == 0 and select(2, ns.Helpers.TrainableSpells(level)) > money then return end -- not a coin for any of them
	local old = #(ns.Helpers.TrainableSplit(math.max(1, level - 2)))
	add({ key = key, title = string.format("Train %d new spell%s", #due, #due == 1 and "" or "s"), text = #names > 0 and (Names(names, 3) .. (cost > 0 and (", " .. Coins(cost)) or "")) or nil,
		short = cost > 0 and ("bring " .. Coins(cost)) or nil, icon = Icon("INV_Misc_Book_09"), at = Trainers(class), role = "your trainer", sec = 25, allow = math.min(900, 150 * #due + 100 * old), soon = 0.06,
		done = function() return #(ns.Helpers.TrainableSplit(ns.PlayerLevel()) or {}) == 0 end })
end

-- Your mount, the moment you're old enough and have the gold: 60% faster on every way from here on, about a seventh of all the
-- time that's left to 60, so it's worth a long trip and better today than tomorrow. (Warlocks and paladins get theirs from a quest.)
local before -- your gold when the trainer's window opened
local function Ride(add)
	local m = ns.Road.Mount()
	local t = ns.RidingTrainers and ns.RidingTrainers[ns.Road.Race()]
	if m.free or m.quest or not t or Over("mount") or ns.PlayerLevel() < m.level then return end
	local cost = ns.Road.Price(m)
	if (Num(GetMoney and GetMoney()) or 0) < cost then return end
	add({ key = "mount", title = m.level == 40 and "Get your mount" or "Get your fast mount", text = string.format("%s, %s: %s faster on every way", m.skill, Coins(cost), m.level == 40 and "60%" or "100%"),
		short = "bring " .. Coins(cost), icon = m.icon, at = { { m = t[1], x = t[2], y = t[3], name = t[4] } }, role = "riding trainer", sec = 45, allow = 3000, soon = 0.14, cost = cost, level = m.level,
		done = function() return ns.Road.Rides(m.level) end })
end
ns:On("TRAINER_SHOW", function() before = Num(GetMoney and GetMoney()) end)

local function Paths(add, way)
	local horde = Side() == "H"
	for _, f in ipairs(ns.Flight.Missing(way and way.maps)) do
		local key = "path:" .. f.name
		if not Over(key) then
			add({ key = key, title = "Get the flight path: " .. f.name, text = "Talk to " .. f.npc .. " once and you can fly here", icon = Icon(horde and "Ability_Mount_Wyvern_01" or "Ability_Mount_Gryphon_01"),
				at = { { m = f.mapID, x = f.x, y = f.y, name = f.npc } }, role = "flight master", sec = 10, allow = 150, soon = 0, done = function() return ns.Flight.Knows(f.name) end })
		end
	end
end

local function Repairs(add)
	if Over("sell") then return end
	local free, total = ns.Insight.FreeSlots()
	local gear = ns.Ready.Durability()
	local full, worn = free and free <= math.max(3, math.min(8, (total or 40) * 0.2)), gear and gear <= 45 -- (a new character has one small bag)
	--
	if full and ns.Shop.Junk() < 2 then full = false end
	if not (full or worn) then return end
	local said = {}
	if full then said[1] = free == 0 and "your bags are full" or string.format("%d bag slot%s left", free, free == 1 and "" or "s") end
	if worn then said[#said + 1] = string.format("gear at %d%%", gear) end
	local at, side = {}, Side()
	for _, r in ipairs(ns.Repairers or {}) do if r[5]:find(side, 1, true) then at[#at + 1] = { m = r[1], x = r[2], y = r[3], name = r[4] } end end
	add({ key = "sell", title = "Sell and repair", text = (table.concat(said, ", "):gsub("^%l", string.upper)), short = said[1], icon = Icon("INV_Misc_Bag_08"), at = at, role = "repairs", sec = 25,
		allow = (free and free <= 3 or gear and gear <= 20) and 360 or 120, soon = 0.1,
		done = function()
			local n, g = ns.Insight.FreeSlots(), ns.Ready.Durability()
			return (not n or n > 10) and (not g or g > 80)
		end })
end

-- Tight bags, and things in them that could wait in the bank.
local function Bank(add)
	if Over("bank") then return end
	local free, total = ns.Insight.FreeSlots()
	local room = ns.Shop.BankRoom()
	if not free or free > math.min(10, (total or 40) * 0.25) or room and room < 2 then return end
	local list = ns.Shop.ForBank()
	if #list < 3 then return end
	local names, seen = {}, {}
	for _, i in ipairs(list) do if i.name and not seen[i.name] then seen[i.name] = true names[#names + 1] = i.name end end
	local at, side = {}, Side()
	for _, b in ipairs(ns.Banks or {}) do if b[5]:find(side, 1, true) then at[#at + 1] = { m = b[1], x = b[2], y = b[3], name = b[4] } end end
	add({ key = "bank", title = "Drop things off at the bank", text = string.format("%s: frees %d slots", Names(names, 2), room and math.min(room, #list) or #list), icon = Icon("INV_Box_02"), at = at, role = "banker", sec = 30,
		short = string.format("frees %d slots", room and math.min(room, #list) or #list), allow = free <= 4 and 180 or 75, soon = 0.03, list = names, done = function() return #ns.Shop.ForBank() < 3 end })
end

-- Things worth something to others: the auction house, when that beats the time it takes. Twice as good a reason while you're saving
-- up for your first mount.
local function Auction(add)
	if Over("auction") then return end
	local list, worth = ns.Shop.ForAuction()
	local level = ns.PlayerLevel()
	local seconds = worth / ns.Shop.Income(level) -- what it would take you to farm that much
	if #list == 0 or seconds < 240 or worth < level * 250 then return end
	local mount = ns.Road.Mount()
	local saving = level >= 30 and not mount.free and mount.level == 40 and (Num(GetMoney and GetMoney()) or 0) < ns.Road.Price(mount)
	local names, at, side = {}, {}, Side()
	for _, i in ipairs(list) do names[#names + 1] = i.count > 1 and string.format("%d %s", i.count, i.name) or i.name end
	for _, a in ipairs(ns.Auctions or {}) do if a[5] == side then at[#at + 1] = { m = a[1], x = a[2], y = a[3], name = a[4] } end end
	add({ key = "auction", title = "Sell at the auction house", text = string.format("%s: about %s%s", Names(names, 2), Coins(worth), saving and " for your mount" or ""), short = "about " .. Coins(worth), icon = Icon("INV_Misc_Coin_02"),
		at = at, role = "auctioneer", sec = math.min(120, 45 + 8 * #list), allow = math.min(180, seconds * 0.2), soon = 0.02, list = names,
		done = function() return (select(2, ns.Shop.ForAuction())) < worth * 0.4 end })
end

local KIND = { Skinning = "SKINNING", Leatherworking = "LEATHERWORKING", ["First Aid"] = "FIRSTAID", Cooking = "COOKING", Fishing = "FISHING", Herbalism = "HERBALISM", Mining = "MINING" }
local function Ranks(add)
	local P, G = ns.Professions, ns.ProfGuide
	if not (P and G) or ns.db.options.profTips == false then return end
	local have, level = {}, ns.PlayerLevel()
	for _, p in ipairs((P.List())) do
		have[p.name] = true
		local key = "rank:" .. p.name .. p.max
		if not Over(key) and not G.Dropping(p.name) then
			local r, src = G.NextRank(p), P.Source(p.name, p.max)
			local at, needs, text
			if src and src.x and not src.how:find("^the quest") then
				at, needs, text = { { m = src.mapID, x = src.x, y = src.y, name = src.npc } }, src.level, "Buy " .. src.how
			elseif r and r.trainer and not src then
				at, needs, text = { { m = r.trainer.mapID, x = r.trainer.x, y = r.trainer.y, name = r.trainer.npc } }, r.level, string.format("You're at %d: without it your skill stops at %d", p.rank, p.max)
			end
			if at and r and p.rank >= r.learnAt and level >= (needs or 0) then
				add({ key = key, title = "Learn " .. r.name .. " " .. p.name, text = text, icon = p.icon and p.icon or Icon("INV_Misc_Book_11"), at = at, role = src and "sells the book" or "trainer", sec = 20,
					allow = p.rank >= p.max - 5 and 240 or 90, soon = 0, done = function()
						for _, now in ipairs((P.List())) do if now.name == p.name then return now.max > p.max end end
						return false
					end })
			end
		end
	end
	for _, name in ipairs({ "First Aid", "Cooking" }) do
		local key = "learn:" .. name
		if not have[name] and next(have) and level >= 5 and not Over(key) then
			add({ key = key, title = "Learn " .. name, text = name == "Cooking" and "Food that lasts, from what you kill" or "Bandages between fights. It doesn't use up a profession slot",
				icon = Icon(name == "Cooking" and "INV_Misc_Food_15" or "Spell_Holy_SealOfSacrifice"), at = Trainers(KIND[name]), role = "trainer", sec = 15, allow = 60, soon = 0, done = function()
					for _, now in ipairs((P.List())) do if now.name == name then return true end end
					return false
				end })
		end
	end
end

local function Purchases(add)
	local S = ns.Shop
	if not S or ns.db.options.gearTips == false then return end
	local w = S.Weapon()
	if w and not Over("buy:" .. w.id) then
		add({ key = "buy:" .. w.id, title = "Buy " .. w.name, text = string.format("%s, about %s", w.text, Coins(w.cost)), note = w.rare and "A vendor has one of these at a time, so it may be gone." or nil, short = "about " .. Coins(w.cost), item = w.link, icon = w.icon, at = w.at,
			role = "sells it", sec = 20, allow = math.min(900, 3000 * w.share), soon = 0.06, done = function() return Has(w.id) end })
	end
	local q = S.Quiver()
	if q and not Over("buy:" .. q.id) then
		add({ key = "buy:" .. q.id, title = "Buy a " .. q.name, text = string.format("%s, about %s", q.text, Coins(q.cost)), short = "about " .. Coins(q.cost), item = q.link, icon = q.icon, at = q.at, role = "sells it", sec = 20, allow = 700, soon = 0.06,
			done = function() return Has(q.id) end })
	end
	local b = S.Bag()
	if b and not Over("buy:" .. b.id) then
		add({ key = "buy:" .. b.id, title = "Buy a bag: " .. b.name, text = string.format("%d more slots, about %s", b.slots, Coins(b.cost)), short = "about " .. Coins(b.cost), item = b.link, icon = b.icon, at = b.at, role = "sells bags", sec = 15, allow = 200, soon = 0.06,
			done = function() return S.Bag() == nil end })
	end
	local a = S.Ammo()
	if a and not Over("ammo") then
		add({ key = "ammo", title = "Buy " .. a.name:gsub("([^s])$", "%1s"), text = string.format("%d left", a.left), icon = a.icon or Icon("INV_Ammo_Arrow_02"), at = a.at, role = "sells ammo", sec = 15, allow = a.left < 200 and 420 or 150, soon = 0.1,
			done = function() return ns.Helpers.AmmoCount() >= 900 end })
	end
end

ns:On("GOSSIP_SHOW", function()
	local get = C_GossipInfo and C_GossipInfo.GetOptions
	local ok, options = pcall(get or error)
	for _, o in ipairs(ok and type(options) == "table" and options or {}) do
		local text = U.SafeString(o.name)
		if o.icon == 132052 or text and text:lower():find("make this inn your home", 1, true) then
			local m, x, y = ns.GetPlayerMapPos()
			local name = U.SafeString(UnitName("npc"))
			if m and x and name and ns.db then
				ns.db.inns = ns.db.inns or {}
				ns.db.inns[name] = { m, x, y, name, Side() }
				ns.AddInns()
			end
			return
		end
	end
end)
function ns.AddInns()
	for name, i in pairs(ns.db and ns.db.inns or {}) do
		local known
		for _, k in ipairs(ns.Inns or {}) do if k[4] == name or k[1] == i[1] and math.abs(k[2] - i[2]) < 0.02 and math.abs(k[3] - i[3]) < 0.03 then known = true end end
		if not known and ns.Inns then ns.Inns[#ns.Inns + 1] = i end
	end
end
ns:On("MarchingOrders_Ready", function() ns.Safe(ns.AddInns) end)

-- Where the loop keeps coming back to is the place for your hearthstone.
local function Home(add, way)
	if not way or way.road or ns.PlayerLevel() < 8 or ns.char.keepHome then return end -- (way.road: the main road has its own inns, ahead of time)
	local side, bind = Side(), GetBindLocation and U.SafeString(GetBindLocation())
	local best, most
	for _, i in ipairs(ns.Inns or {}) do
		if i[5]:find(side, 1, true) then
			local n = way.maps[i[1]] and way.near(i[1], i[2], i[3]) or 0
			if n >= 4 and (not most or n > most) then best, most = i, n end
		end
	end
	if not best or Over("home:" .. best[4]) or not way.far(best[1], best[2], best[3]) then return end
	add({ key = "home:" .. best[4], title = "Make this inn your home", text = "This loop comes back here: your hearthstone saves you the walk", icon = Icon("INV_Misc_Rune_01"), at = { { m = best[1], x = best[2], y = best[3], name = best[4] } },
		role = "innkeeper", sec = 12, allow = 45, soon = 0.05, done = function() return (GetBindLocation and U.SafeString(GetBindLocation())) ~= bind end })
end

-- way = the loop it's for (Core/Loop.lua): the maps it goes through, how many of its quest givers are around a place, and
-- whether your hearthstone leads somewhere else than there.
function E.List(way, anyway) -- anyway: you asked for them yourself
	local out = {}
	if not (E.On() or anyway) then return out end
	local function Add(e) if #e.at > 0 then out[#out + 1] = e end end
	for _, f in ipairs({ Ride, Spells, Purchases, Repairs, Bank, Auction, Paths, Ranks, Home }) do ns.Safe(f, Add, way) end
	return out
end

-- "Einris Brightspear, your trainer"
function E.Who(e, at) return (at and at.name or e.at[1].name) .. (e.role and (", " .. e.role) or "") end

------------------------------------------------------------------------
-- You did it, or looked and passed
------------------------------------------------------------------------
-- A trainer or vendor you opened while the loop had sent you there: whatever you left, you left on purpose.
local function Visited(...)
	for _, e in ipairs(ns.Loop.TownStop()) do
		for i = 1, select("#", ...) do
			if e.key:sub(1, #select(i, ...)) == select(i, ...) then
				e.seen = true
				E.Finish(e.key, 3600)
				ns.Loop.Recheck()
			end
		end
	end
end
ns:On("TRAINER_CLOSED", function()
	local now = Num(GetMoney and GetMoney())
	for _, e in ipairs(before and now and ns.Loop.TownStop() or {}) do -- that much gold at a riding trainer: you can ride
		if e.key == "mount" and before - now >= e.cost * 0.7 then ns.char.rides = e.level end
	end
	Visited("train:", "rank:", "learn:", "mount")
end)
ns:On("BANKFRAME_OPENED", function()
	for _, e in ipairs(ns.Loop.TownStop()) do
		if e.key == "bank" and e.list then ns.Notify("For the bank", table.concat(e.list, ", ") .. ".", e.icon, "quests") end
	end
end)
ns:On("BANKFRAME_CLOSED", function() Visited("bank") end)
ns:On("MERCHANT_CLOSED", function() Visited("sell", "buy:", "ammo", "rank:", "vendor:") end)

ns:On("AUCTION_HOUSE_CLOSED", function() Visited("auction") end)

-- The auction house is open and that's what you're here for: the search is already running.
ns:On("AUCTION_HOUSE_SHOW", function()
	for _, e in ipairs(ns.Loop.TownStop()) do
		if e.key == "auction" then ns.Notify("To sell here", Names(e.list, 6) .. ".", e.icon, "gold") end
	end
	ns.After(0.8, function()
		local trip = ns.Trip.On() and ns.Trip.Goods() or nil
		local goods = trip or ns.Loop.ShoppingList()
		if goods and ns.Shop.Search(goods) then
			ns.Notify("Searching for your shopping list", string.format("%d thing%s for your %s. Buy them, then pick them up from the mailbox.", #goods, #goods == 1 and "" or "s", trip and "trip" or "quests"), Icon("INV_Misc_Coin_02"), "quests")
		end
	end)
end)

function E.Reset() for k in pairs(over) do over[k] = nil end end -- tests
