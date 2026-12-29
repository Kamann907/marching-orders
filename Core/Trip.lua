-- Marching Orders: the town trip
-- . Your mount, your profession ranks, the spells waiting at your
-- trainer and everything you can craft on the way, as one list with nothing else on it, in the quickest order. This file says what's on
-- it and what it takes: what's in your bags, what's in the bank, what's still to buy and where. Core/Loop.lua (L.BuildTrip) finds the
-- order, and the arrow and the box treat it like any other list. When it's done you're back to leveling.
local _, ns = ...
local U = ns.Util

local T = {}
ns.Trip = T

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Icon(n) return "Interface\\Icons\\" .. n end
local function Count(id, bank)
	local ok, n = pcall((C_Item and C_Item.GetItemCount) or GetItemCount or error, id, bank or false)
	return ok and Num(n) or 0
end

-- What's worked out once and asked for by several places in the same moment.
local kept, keptAt, parts, partsAt
local function Dirty() kept, parts = nil, nil end

-- skip = the parts you switched off (on = the ones you switched on), to = how far you want each profession.
local function State()
	local s = ns.char.trip or {}
	ns.char.trip = s
	s.skip, s.want, s.to = s.skip or {}, s.want or {}, s.to or {}
	return s
end
function T.On() return ns.char and ns.char.trip and ns.char.trip.on and true or false end

------------------------------------------------------------------------
-- How to get a profession from here to there
------------------------------------------------------------------------
local LEARN = { [75] = 50, [150] = 125, [225] = 200 } -- the skill the next rank asks for, by the cap you have
local TOWN = { Cooking = true, ["First Aid"] = true, Fishing = true }

-- What you know how to make, as far as your own profession window has shown.
local function Knows(prof, recipe)
	local c = ns.char.crafts and ns.char.crafts[prof]
	for _, r in ipairs(c and c.list or {}) do if r.name == recipe then return r end end
	return nil
end

local function MatID(name) return ns.ProfGuide.ItemID(name) end
local function Vendor(name) return ns.ProfVendorMats and ns.ProfVendorMats[name] and (name:find("Spices", 1, true) and "c" or "t") or nil end

local function Each(id)
	local ok, cost = pcall(ns.Crafts.Cost, id)
	return ok and Num(cost) and cost > 20 and cost or 100 -- (no price on file isn't a present)
end

-- The recipes from one skill to another: { { recipe, from, to, n, mats, buy = the recipe you still need } }. Of the recipes that fit, the
-- one that costs you least from here: what's in your bags and bank is paid for already. pool = what's left of that.
function T.Steps(prof, from, to, pool)
	local out, rank = {}, from
	pool = pool or {}
	local function Have(id) if not pool[id] then pool[id] = Count(id, true) end return pool[id] end
	for _ = 1, 20 do
		if rank >= to then break end
		local best, bestCost
		for _, list in ipairs({ ns.ProfRoutes and ns.ProfRoutes[prof] or {}, ns.ProfAlts and ns.ProfAlts[prof] or {} }) do
			for _, s in ipairs(list) do
				if rank >= s[1] and rank < s[2] and s[4] then
					local points = math.min(s[2], to) - rank
					local n = math.max(1, math.ceil(points * (s.per or 1.15) - 0.001))
					local cost, ids = 0, true
					for _, m in ipairs(s[4]) do
						local id = MatID(m[1])
						if id then cost = cost + math.max(0, n * m[2] - Have(id)) * Each(id) else ids = false end
					end
					local buy = s.recipe and not Knows(prof, s[3]) and Count(s.recipe[1], true) == 0 and s.recipe or nil
					if buy then cost = cost + buy[2] + (buy.vendor and 20000 or 0) end -- (one that only somebody far off sells is a trip of its own)
					cost = cost / points
					if ids and (not best or cost < bestCost - 0.5) then best, bestCost = { step = s, n = n, to = math.min(s[2], to), buy = buy }, cost end
				end
			end
		end
		if not best then break end
		local mats = {}
		for _, m in ipairs(best.step[4]) do
			local id = MatID(m[1])
			mats[#mats + 1] = { id, best.n * m[2], m[1], m[2] }
			pool[id] = math.max(0, Have(id) - best.n * m[2])
		end
		local last = out[#out]
		if last and last.recipe == best.step[3] then
			last.to, last.n = best.to, last.n + best.n
			for i, m in ipairs(mats) do last.mats[i][2] = last.mats[i][2] + m[2] end
		else
			out[#out + 1] = { recipe = best.step[3], from = rank, to = best.to, n = best.n, mats = mats, buy = best.buy, source = best.step[5] }
		end
		rank = best.to
	end
	return out, rank
end

-- Quests that teach a rank instead of a trainer, and what they want from you.
T.QUESTS = { Cooking = { id = 6610, items = { { 12207, 12, "Giant Egg" }, { 7974, 10, "Zesty Clam Meat" }, { 8932, 20, "Alterac Swiss" } } },
	["First Aid"] = { id = 6624, horde = 6622, items = {} } }

-- The skills you can stop at: { 165, 175, 185, 205, 225, 300 }.
function T.Stops(p)
	local seen, out = {}, {}
	for _, s in ipairs(ns.ProfRoutes and ns.ProfRoutes[p.name] or {}) do if s[4] and s[2] > p.rank and not seen[s[2]] then seen[s[2]] = true out[#out + 1] = s[2] end end
	table.sort(out)
	while #out > 6 do table.remove(out, #out - 1) end
	return out
end

-- How far, unless you say: cooking and first aid up to the cap you have, and past it only once you're there (the quest for it is in
-- from there every point costs gold.
function T.Target(p)
	local own = State().to[p.name]
	if own and own > p.rank then return own end
	local stops = T.Stops(p)
	if #stops == 0 then return p.rank end
	local cap = p.rank >= (LEARN[p.max] or 999) and p.max + 75 or p.max
	if TOWN[p.name] then return math.min(p.rank < p.max and p.max or cap, stops[#stops]) end
	local least = LEARN[cap] or cap
	for _, s in ipairs(stops) do if s >= least then return s end end
	return stops[#stops]
end

-- What it takes, in order: { { craft = steps, from, to } or { rank = next rank } }, and what's in the way of going further.
function T.Road(p, target, pool)
	local out, rank, max, blocked = {}, p.rank, p.max, nil
	for _ = 1, 8 do
		if rank >= target then break end
		if rank >= max then
			local r = ns.ProfGuide.NextRank({ name = p.name, rank = rank, max = max, icon = p.icon })
			if not r or ns.PlayerLevel() < (r.level or 0) then
				blocked = r and string.format("%s %s needs level %d", r.name, p.name, r.level) or "no more ranks"
				break
			end
			r.cap = max
			out[#out + 1] = { rank = r }
			max = max + 75
		else
			local steps, got = T.Steps(p.name, rank, math.min(target, max), pool)
			if #steps == 0 then blocked = "no recipe on file from " .. rank break end
			out[#out + 1] = { craft = steps, from = rank, to = got }
			if got <= rank then break end
			rank = got
		end
	end
	return out, blocked
end

------------------------------------------------------------------------
-- The parts of the trip
------------------------------------------------------------------------
local function Quest(prof)
	local q = T.QUESTS[prof]
	if q and q.horde and UnitFactionGroup("player") == "Horde" then return { id = q.horde, items = q.items } end
	return q
end

-- The quest where a new rider picks the mount: "Your First Feline Friend" and the like. nil without one for your race near the trainer.
function T.MountQuest()
	local t = ns.RidingTrainers and ns.RidingTrainers[ns.Road.Race()]
	if not (t and ns.QuestLines) then return nil end
	for _, id in ipairs(ns.Quests.AtLevel(40)) do
		local q = ns.Quests.Get(id)
		if q and q.name:find("^Your First ") and q.giver and q.giver.m == t[1] and math.abs(q.giver.x - t[2]) < 0.05 and math.abs(q.giver.y - t[3]) < 0.05 then return q end
	end
	return nil
end

-- { { key, label, icon, on, road, target, p } }: everything a trip could be for right now.
function T.Parts()
	if parts and partsAt == GetTime() then return parts end
	local s, out = State(), {}
	local function Put(part, default)
		part.on = s.want[part.key] or default and not s.skip[part.key] or false
		out[#out + 1] = part
	end
	local by = {}
	for _, e in ipairs(ns.Errands.List(nil, true)) do by[e.key:match("^%a+")] = by[e.key:match("^%a+")] or e end
	if by.mount then Put({ key = "mount", label = by.mount.level == 60 and "Fast mount" or "Mount", icon = by.mount.icon, errand = by.mount }, true)
	elseif ns.Road.Rides(40) and T.MountQuest() and not ns.QuestDone(T.MountQuest().id) then Put({ key = "mount", label = "Pick your mount", icon = Icon("Ability_Mount_WhiteTiger") }, true) end
	if by.train then Put({ key = "train", label = "New spells", icon = by.train.icon, errand = by.train }, true) end
	local pool = {}
	for _, p in ipairs((ns.Professions.List())) do
		if ns.ProfRoutes and ns.ProfRoutes[p.name] and p.rank < 300 and p.max > 0 and not ns.ProfGuide.Dropping(p.name) then
			local target = T.Target(p)
			local road, blocked = T.Road(p, target, pool)
			if #road > 0 then
				-- by itself when it's stuck at its cap, or when you've been buying for it already
				local need, have = 0, 0
				local stops = T.Stops(p)
				for _, leg in ipairs(T.Road(p, stops[#stops] or target, {})) do -- (what you've put aside for later counts)
					for _, step in ipairs(leg.craft or {}) do for _, m in ipairs(step.mats) do need, have = need + m[2], have + math.min(m[2], Count(m[1], true)) end end
				end
				Put({ key = p.name, label = string.format("%s to %d", p.name, target), icon = p.icon or Icon("INV_Misc_Book_11"), p = p, target = target, road = road, blocked = blocked },
					p.rank >= p.max or need > 0 and have / need >= 0.6)
			end
		end
	end
	parts, partsAt = out, GetTime()
	return out
end
function T.Switch(key, on)
	local s = State()
	s.want[key], s.skip[key] = on or nil, not on or nil
	T.Changed()
end
function T.SetTarget(prof, rank)
	State().to[prof] = rank
	State().want[prof], State().skip[prof] = true, nil
	T.Changed()
end

-- Everything the crafting on your trip takes: { { id, name, need, bag, bank, missing, from = nil | "t" | "c", cost, why } }, in order.
function T.Need()
	if kept and keptAt == GetTime() then return kept end
	local out, by = {}, {}
	local function Put(id, n, name, why)
		local m = by[id]
		if not m then
			m = { id = id, name = name, need = 0, why = why }
			by[id] = m
			out[#out + 1] = m
		end
		m.need = m.need + n
	end
	for _, part in ipairs(T.Parts()) do
		if part.on and part.road then
			for _, leg in ipairs(part.road) do
				for _, step in ipairs(leg.craft or {}) do
					if step.buy then Put(step.buy[1], 1, step.buy[3], part.key) by[step.buy[1]].price = step.buy[2] end
					for _, m in ipairs(step.mats) do Put(m[1], m[2], m[3], part.key) end
				end
				local q = leg.rank and leg.rank.cap == 225 and Quest(part.key)
				for _, i in ipairs(q and not ns.QuestDone(q.id) and q.items or {}) do Put(i[1], i[2], i[3], part.key) end
			end
		end
	end
	for _, m in ipairs(out) do
		m.bag, m.bank = Count(m.id), 0
		m.bank = math.max(0, Count(m.id, true) - m.bag)
		m.missing = math.max(0, m.need - m.bag - m.bank)
		m.from = Vendor(m.name)
		m.cost = m.missing * (m.price or m.missing > 0 and Each(m.id) or 0)
	end
	kept, keptAt = out, GetTime()
	return out
end
-- The ones still to buy (kind: "a" the auction house, "t" thread and dye, "c" spices), and the ones to take out of the bank.
function T.ToBuy(kind)
	local out, cost = {}, 0
	for _, m in ipairs(T.Need()) do if m.missing > 0 and (not kind or (m.from or "a") == kind) then out[#out + 1] = m cost = cost + m.cost end end
	return out, cost
end
function T.InBank()
	local out = {}
	for _, m in ipairs(T.Need()) do if m.bank > 0 and m.bag < m.need then out[#out + 1] = { id = m.id, name = m.name, n = math.min(m.bank, m.need - m.bag) } end end
	return out
end
local function Names(list, field, most)
	local out = {}
	for i = 1, math.min(most, #list) do out[i] = list[i][field] == 1 and list[i].name or string.format("%d %s", list[i][field], list[i].name) end
	return table.concat(out, ", ") .. (#list > most and string.format(" and %s", #list - most == 1 and "one other thing" or (#list - most) .. " other things") or "")
end

------------------------------------------------------------------------
-- The stops
------------------------------------------------------------------------
-- What you make now, with what's in your bags: "Barbaric Shoulders until 165: you have enough for 15".
function T.Craft(prof, to)
	local p
	for _, o in ipairs((ns.Professions.List())) do if o.name == prof then p = o end end
	if not p or p.rank >= to then return nil end
	local step = T.Steps(prof, p.rank, math.min(to, p.max))[1]
	if not step then return nil end
	local can, short = 1e9, nil
	for _, m in ipairs(step.mats) do
		local n = math.floor(Count(m[1]) / m[4])
		if n < can then can, short = n, m[3] end
	end
	if step.buy and Count(step.buy[1]) == 0 then can, short = 0, step.buy[3] end
	return { recipe = step.recipe, to = step.to, n = math.min(step.n, can), need = step.n, short = can < step.n and short or nil, rank = p.rank, can = can, learn = step.buy and Count(step.buy[1]) > 0 and step.buy[3] or nil }
end

local FIRE = { Cooking = "at any cooking fire, or light your own" }
local function CraftText(e)
	local c = T.Craft(e.prof, e.to)
	if not c or c.rank < e.from then -- the rank comes first: what it's going to be
		local list = {}
		for i, s in ipairs(e.steps or {}) do list[i] = { name = s.recipe, n = s.n } end
		if #list > 0 then e.text, e.short = Names(list, "n", 5), Names(list, "n", 1) end
		return
	end
	e.text = c.learn and string.format("Learn the recipe first: it's in your bags. Then make %s until %d", c.recipe, c.to)
		or c.can > 0 and string.format("%s until %d%s. You have enough for %d", c.recipe, c.to, FIRE[e.prof] and ", " .. FIRE[e.prof] or "", c.can)
		or string.format("%s until %d: you're out of %s", c.recipe, c.to, c.short or "something")
	e.short = c.can > 0 and string.format("%d %s", c.n, c.recipe) or "out of " .. (c.short or "materials")
end

-- needs = the keys that have to come first; follow = done where that one is, "" = wherever you start.
function T.List()
	local out, at, side = {}, {}, (UnitFactionGroup("player") or ""):sub(1, 1)
	local E = ns.Errands
	local function Add(e) if not E.IsOver(e.key) then out[#out + 1] = e at[e.key] = e return true end end
	local function Places(list, kind, own) -- own: not the neutral ones (their auction house has other people's goods)
		local p = {}
		for _, v in ipairs(list or {}) do if (own and v[5] == side or not own and v[5]:find(side, 1, true)) and (not kind or v[6]:find(kind, 1, true)) then p[#p + 1] = { m = v[1], x = v[2], y = v[3], name = v[4] } end end
		return p
	end
	-- first what you need with you
	local ready = {}
	local function Gather(e) if Add(e) then ready[#ready + 1] = e.key end end
	local bank = T.InBank()
	if #bank > 0 then
		Gather({ key = "bank:trip", title = "Take your materials from the bank", text = Names(bank, "n", 4), short = Names(bank, "n", 1), icon = Icon("INV_Box_02"),
			at = Places(ns.Banks), role = "banker", sec = 40, done = function() return #T.InBank() == 0 end })
	end
	local buy, cost = T.ToBuy("a")
	if #buy > 0 then
		Gather({ key = "auction:trip", title = "Buy at the auction house", text = Names(buy, "missing", 4) .. ". Then empty your mailbox", short = "about " .. ns.Shop.About(cost), icon = Icon("INV_Misc_Coin_02"),
			at = Places(ns.Auctions, nil, true), role = "auctioneer", sec = 120, done = function() return #T.ToBuy("a") == 0 end })
	end
	for _, kind in ipairs({ "t", "c" }) do
		local list, sum = T.ToBuy(kind)
		if #list > 0 then
			Gather({ key = "vendor:" .. kind, kind = kind, title = kind == "t" and "Buy thread and supplies" or "Buy spices", text = Names(list, "missing", 4), short = "about " .. ns.Shop.About(sum),
				icon = Icon(kind == "t" and "INV_Fabric_Silk_03" or "INV_Misc_Dust_02"), at = Places(ns.Supplies, kind), role = kind == "t" and "trade supplies" or "cooking supplies", sec = 20, done = function() return #T.ToBuy(kind) == 0 end })
		end
	end
	for _, part in ipairs(T.Parts()) do
		if part.on and part.key == "mount" then
			if part.errand then Add(part.errand) end
			local q = T.MountQuest()
			if q and not ns.QuestDone(q.id) and not (part.errand and part.errand.level == 60) then
				Add({ key = "saber", title = "Pick your mount", text = string.format("\"%s\": look at the ones beside %s, then take the one you like", q.name, q.giver.name or "the quest giver"), icon = Icon("Ability_Mount_WhiteTiger"),
					at = { { m = q.giver.m, x = q.giver.x, y = q.giver.y, name = q.giver.name } }, role = "gives you the choice", sec = 40, needs = { "mount" }, done = function() return ns.QuestDone(q.id) end })
			end
		elseif part.on and part.errand then Add(part.errand)
		elseif part.on and part.road then
			local before = "" -- where the crafting happens: after the last rank, or wherever you are
			for _, leg in ipairs(part.road) do
				local needs = {}
				for i, k in ipairs(ready) do needs[i] = k end
				if at[before] then needs[#needs + 1] = before end
				if leg.craft then
					local key = string.format("craft:%s:%d", part.key, leg.to)
					local n = 0
					for _, s in ipairs(leg.craft) do n = n + s.n end
					local e = { key = key, prof = part.key, to = leg.to, from = leg.from, steps = leg.craft, title = string.format("%s to %d", part.key, leg.to), icon = part.icon, at = { { name = "Right where you are" } }, sec = math.min(600, n * 4), follow = before, needs = needs }
					e.done = function()
						for _, now in ipairs((ns.Professions.List())) do if now.name == part.key and now.rank >= leg.to then return true end end
						local c = T.Craft(part.key, leg.to)
						-- A few points short with nothing left to make them from: buy the rest before going on.

						if c and c.can == 0 and c.rank > leg.from then T.again = true return true end
						return false
					end
					CraftText(e)
					if not Add(e) then break end -- (waved off: what comes after it needs those points)
				else
					local r, q = leg.rank, leg.rank.cap == 225 and Quest(part.key)
					local key = "rank:" .. part.key .. r.cap
					local e = { key = key, title = "Learn " .. r.name .. " " .. part.key, icon = part.icon, sec = 20, needs = needs, done = function()
						for _, now in ipairs((ns.Professions.List())) do if now.name == part.key then return now.max > r.cap end end
						return false
					end }
					local src = ns.Professions.Source(part.key, r.cap)
					if q then
						local from = ns.Quests.Get(q.id)
						local list = {}
						for i, it in ipairs(q.items) do list[i] = { name = it[3], n = it[2] } end
						if from and from.giver then
							if at.mount then e.needs[#e.needs + 1] = "mount" end -- (they're far off: ride there)
							e.at, e.role = { { m = from.giver.m, x = from.giver.x, y = from.giver.y, name = from.giver.name } }, "has the quest"
							e.text = string.format("The quest %s%s", from.name, #list > 0 and ": bring " .. Names(list, "n", 3) or "")
							e.short = #list > 0 and "bring " .. Names(list, "n", 3) or nil
						end
					elseif src and src.x then e.at, e.role, e.text = { { m = src.mapID, x = src.x, y = src.y, name = src.npc } }, "sells the book", "Buy " .. src.how
					elseif r.trainer then
						local fee = ns.ProfRankCost and ns.ProfRankCost[r.rank]
						e.at, e.role = { { m = r.trainer.mapID, x = r.trainer.x, y = r.trainer.y, name = r.trainer.npc } }, "trainer"
						e.text = string.format("You're at %d: it takes you on to %d%s", r.cap, r.cap + 75, fee and ", " .. ns.Shop.About(fee) or "")
						e.short = fee and "bring " .. ns.Shop.About(fee) or nil
					end
					if not e.at then break end
					if not Add(e) then break end
					before = key
				end
			end
		end
	end
	return out
end

-- What else may join on the way: something to sell, a flight path. Not the parts you switched off.
function T.Allows(key) return key:find("^sell") or key:find("^path:") or key:find("^ammo") or key:find("^buy:") and true or false end

------------------------------------------------------------------------
-- On and off
------------------------------------------------------------------------
function T.Changed()
	Dirty()
	if T.On() then ns.Loop.Make() end
	T.preview = nil
	ns:Fire("MarchingOrders_Loop")
end
function T.Start()
	local s = State()
	ns.Errands.Forget() -- (you asked for it: what you waved off or looked at an hour ago counts again)
	s.on, s.was, s.began = true, ns.Loop.On(), time()
	if ns.Gold and ns.Gold.On() then ns.Gold.Stop() end
	ns.Loop.Start(true)
end
function T.Stop(quiet)
	local s = State()
	if not s.on then return end
	s.on = nil
	if s.was then ns.Loop.Make() else ns.Loop.Stop(true) end
	if not quiet then ns.Notify("Town trip off", s.was and "Back to your quests." or "It's on the Professions page when you want it again.", Icon("INV_Misc_Map_01"), "professions") end
	ns:Fire("MarchingOrders_Loop")
end
-- Every stop is behind you.
function T.Finish()
	local s = State()
	if not s.on then return end
	local took = s.began and time() - s.began or 0
	T.Stop(true)
	ns.Notify("Town trip done", (took > 300 and took < 6 * 3600 and "It took " .. U.FormatDuration(took) .. ". " or "") .. (s.was and "Back to leveling." or "Press Start when you want to go on questing."), Icon("INV_Misc_Map_01"), "quests")
end

-- A look at it before you go: { stops, seconds }, worked out in the background. Second value: true while it is.
function T.Preview()
	if T.On() then return ns.Loop.Plan(), false end
	if T.preview == nil then
		T.preview = false
		ns.Loop.PlanTrip(function(p) T.preview = p or { stops = {}, seconds = 0 } ns:Fire("MarchingOrders_Loop") end)
	end
	return T.preview or nil, T.preview == false
end
-- Is there something that's worth going for by itself? Your mount, or a profession that can't go up any more.
function T.Due()
	for _, part in ipairs(T.Parts()) do
		if part.on and (part.key == "mount" or part.p and part.p.rank >= part.p.max and part.road[1].rank) then return true end
	end
	return false
end
-- "your mount, 3 new spells, Leatherworking to 205", or nil when there's nothing to go for.
function T.Line()
	local out = {}
	for _, part in ipairs(T.Parts()) do
		if part.on then out[#out + 1] = part.key == "mount" and (part.errand and part.errand.level == 60 and "your fast mount" or "your mount") or part.key == "train" and part.errand.title:gsub("^Train ", "") or part.label end
	end
	if #out == 0 then return nil end
	return #out == 1 and out[1] or table.concat(out, ", ", 1, #out - 1) .. " and " .. out[#out]
end

------------------------------------------------------------------------
-- At the bank, the vendor and the auction house: one click
------------------------------------------------------------------------
local function BankBags()
	local bags, E = { -1 }, Enum and Enum.BagIndex
	for i = 1, 9 do bags[#bags + 1] = E and (E["CharacterBankTab_" .. i] or E["BankBag_" .. i]) or 4 + i end
	return bags
end
-- Take out what the trip needs, a stack at a time (the server only moves so many at once).
function T.TakeOut()
	local C = C_Container or {}
	local use, id, size = C.UseContainerItem or UseContainerItem, C.GetContainerItemID or GetContainerItemID, C.GetContainerNumSlots or GetContainerNumSlots
	if not (use and id and size) then return 0 end
	Dirty()
	local want, moved = {}, 0
	for _, m in ipairs(T.InBank()) do want[m.id] = m.n end
	for _, bag in ipairs(BankBags()) do
		local ok, n = pcall(size, bag)
		for slot = 1, ok and Num(n) or 0 do
			local fine, item = pcall(id, bag, slot)
			if fine and item and (want[item] or 0) > 0 and moved < 10 then
				local info = C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
				use(bag, slot)
				moved = moved + 1
				want[item] = want[item] - (type(info) == "table" and Num(info.stackCount) or 1)
			end
		end
	end
	if moved > 0 then
		ns.After(0.8, function()
			Dirty()
			if #T.InBank() > 0 and T.atBank then
				if (Num(ns.Insight.FreeSlots()) or 1) == 0 then return ns.Notify("Your bags are full", "Still in the bank: " .. Names(T.InBank(), "n", 4) .. ".", Icon("INV_Misc_Bag_08"), "professions") end
				T.TakeOut()
			end
		end)
	end
	return moved
end
ns:On("BANKFRAME_OPENED", function()
	T.atBank = true
	ns.After(0.6, function()
		if not (T.On() and T.atBank) then return end
		Dirty()
		local list = T.InBank()
		if #list > 0 then ns.Notify("Click to take out your materials", Names(list, "n", 5) .. ".", Icon("INV_Box_02"), nil, T.TakeOut) end
	end)
end)
ns:On("BANKFRAME_CLOSED", function() T.atBank = nil end)

-- What this vendor has of it: { { index, item, n, stack, cost } }, the sum, and what they are.
function T.Offer()
	local out, cost, names = {}, 0, {}
	Dirty()
	local want = {}
	for _, m in ipairs(T.Need()) do if m.missing > 0 and (m.from or m.price) then want[m.id] = m end end
	for i = 1, Num(GetMerchantNumItems and GetMerchantNumItems()) or 0 do
		local id, price, stack = ns.Helpers.MerchantItem(i)
		local m = id and want[id]
		if m and price then
			stack = stack and stack > 0 and stack or 1
			local n = math.ceil(m.missing / stack) * stack
			out[#out + 1] = { index = i, n = n, stack = stack }
			cost = cost + n / stack * price
			names[#names + 1] = { name = m.name, n = n }
			want[id] = nil
		end
	end
	return out, cost, names
end
function T.BuyHere()
	local list, cost = T.Offer()
	if #list == 0 or cost > (Num(GetMoney and GetMoney()) or 0) then return false end
	for _, o in ipairs(list) do
		if o.stack > 1 then
			for _ = 1, math.min(20, o.n / o.stack) do BuyMerchantItem(o.index) end
		else
			local most = Num(GetMerchantItemMaxStack and GetMerchantItemMaxStack(o.index)) or 1
			local left = o.n
			for _ = 1, 40 do
				if left <= 0 then break end
				BuyMerchantItem(o.index, math.min(left, math.max(1, most)))
				left = left - math.max(1, most)
			end
		end
	end
	return true
end
ns:On("MERCHANT_SHOW", function()
	ns.After(0.5, function()
		if not T.On() then return end
		local list, cost, names = T.Offer()
		if #list > 0 then ns.Notify("Click to buy what you need: " .. ns.Shop.About(cost), Names(names, "n", 5) .. ".", Icon("INV_Misc_Coin_01"), nil, T.BuyHere) end
	end)
end)

-- For the auction house: every material by its exact name.

function T.Goods()
	local out = {}
	for _, m in ipairs(T.ToBuy("a")) do out[#out + 1] = { id = m.id } end
	return #out > 0 and out or nil
end
-- Finished dishes in your bags where the raw material is what's missing: { { name, count, raw } }.
function T.Mixed()
	local out = {}
	for _, part in ipairs(T.Parts()) do
		for _, leg in ipairs(part.on and part.road or {}) do
			for _, step in ipairs(leg.craft or {}) do
				local made = MatID(step.recipe)
				local n, first = made and Count(made, true) or 0, step.mats[1]
				if n >= 5 and first and Count(first[1], true) < first[2] / 2 then out[#out + 1] = { name = step.recipe, count = n, raw = first[3] } end
			end
		end
	end
	return out
end
ns:On("AUCTION_HOUSE_CLOSED", function()
	if T.On() then
		Dirty()
		local left = T.ToBuy("a")
		if #left > 0 then ns.Notify("Now empty your mailbox", "What you bought is in there. Not in your bags yet: " .. Names(left, "missing", 4) .. ".", Icon("INV_Letter_15"), "professions") end
	end
end)

-- The crafting stop says what to make next, as your skill and your bags change.
local soon
local function Refresh()
	if soon or not T.On() then return end
	soon = true
	ns.After(1, function()
		soon = nil
		Dirty()
		local p = T.On() and ns.Loop.Plan()
		if not (p and p.trip) then return end
		for _, s in ipairs(p.stops) do if s.work.errand.prof then CraftText(s.work.errand) end end
		ns.Loop.Recheck()
		ns:Fire("MarchingOrders_Loop")
	end)
end
ns:On("BAG_UPDATE_DELAYED", Refresh)
ns:On("SKILL_LINES_CHANGED", Refresh)
function T.Reset() Dirty() soon, T.preview, T.atBank = nil, nil, nil end -- tests
