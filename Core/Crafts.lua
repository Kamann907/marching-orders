-- Marching Orders: the cheapest way up in any craft. A written guide goes stale the
-- day a recipe changes color; your own profession window doesn't. When it opens, Marching Orders reads every recipe you know: its
-- color, what it takes and what it makes, prices that with your auction house, and works out what a skill point costs
-- with each. The answer stays on the Professions page after the window is closed.
local _, ns = ...
local U = ns.Util

local C = {}
ns.Crafts = C

local function Num(v) return U.AreNumbers(v) and v or nil end

-- How often a craft gives a point, by the window's color (Classic's odds: always, then less and less).
local CHANCE = { orange = 1, yellow = 0.6, green = 0.2 }
local COLOR = { optimal = "orange", medium = "yellow", easy = "green", trivial = "grey", [0] = "orange", [1] = "yellow", [2] = "green", [3] = "grey" }
C.CHANCE = CHANCE

-- What one of a material costs you: the auction price, or a vendor's when a trade supplier sells it. Second value: true
-- when there's no real price behind it.
function C.Cost(id)
	local name = ns.Gold.ItemName(id)
	local price, ah = ns.Gold.Price(id)
	local sold = ns.ProfVendorMats and ns.ProfVendorMats[name]
	if ah and not sold then return price / 0.95, false end
	if sold then
		local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		local ok, vendor = pcall(function() return (select(11, info(id))) end)
		vendor = ok and Num(vendor) and vendor * 5 or nil
		return vendor and ah and math.min(vendor, price / 0.95) or vendor or price * 5, false
	end
	return price * 4, true
end

-- The open window: name, rank, max, { { id, name, color, out, makes, mats = { { id, count } }, untilRank } }, how many you could still learn, and
-- everything you know, gray too (what you can make to wear, use and sell: Core/LevelThis.lua). nil when it can't be read.
function C.Read()
	local TS = C_TradeSkillUI
	if not (TS and TS.GetAllRecipeIDs and TS.GetRecipeInfo and TS.GetRecipeSchematic and TS.GetBaseProfessionInfo) then return nil end
	local okB, base = pcall(TS.GetBaseProfessionInfo)
	local name = okB and type(base) == "table" and U.SafeString(base.professionName)
	if not name or name == "" then return nil end
	local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
	local list, unknown, all = {}, 0, {}
	local ok, ids = pcall(TS.GetAllRecipeIDs)
	for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
		local okR, r = pcall(TS.GetRecipeInfo, id)
		if okR and type(r) == "table" and U.SafeString(r.name) then
			local color = COLOR[r.relativeDifficulty]
			if not r.learned then unknown = unknown + 1
			else
				local okS, s = pcall(TS.GetRecipeSchematic, id, false)
				if okS and type(s) == "table" then
					local mats = {}
					for _, slot in ipairs(s.reagentSlotSchematics or {}) do
						local first = slot.reagents and slot.reagents[1]
						if first and Num(first.itemID) and slot.required ~= false and (slot.reagentType == nil or slot.reagentType == basic) then
							mats[#mats + 1] = { first.itemID, Num(slot.quantityRequired) or 1 }
						end
					end
					local trivial = Num(r.maxTrivialLevel)
					local e = { id = id, name = r.name, color = color, out = Num(s.outputItemID), makes = ((Num(s.quantityMin) or 1) + (Num(s.quantityMax) or 1)) / 2, mats = mats,
						untilRank = trivial and trivial > 0 and trivial or nil, icon = Num(r.icon) }
					all[#all + 1] = e
					if color and color ~= "grey" then list[#list + 1] = e end
				end
			end
		end
	end
	return name, Num(base.skillLevel), Num(base.maxSkillLevel), list, unknown, all
end

-- What a point of skill costs with a recipe: copper, copper for one craft, true when a price is only a guess.
function C.PerPoint(r)
	local cost, guess = 0, false
	for _, m in ipairs(r.mats) do
		local each, unsure = C.Cost(m[1])
		cost, guess = cost + each * m[2], guess or unsure
	end
	-- what you get back: a vendor always buys it; the auction house maybe
	local back = 0
	if r.out then
		local price, ah = ns.Gold.Price(r.out)
		back = (ah and price * 0.5 or price) * (r.makes or 1)
	end
	return math.max(0, cost - back) / (CHANCE[r.color] or 0.01), cost, guess
end

-- How many you can make from your bags.
function C.CanMake(r, have)
	local n
	for _, m in ipairs(r.mats) do n = math.min(n or 1e9, math.floor((have[m[1]] or 0) / m[2])) end
	return n or 0
end

-- Cheapest first. What your bags already make counts as nearly free: you'd only be using what lies around.
function C.Rank(list, have)
	local out = {}
	for _, r in ipairs(list) do
		if CHANCE[r.color] and #r.mats > 0 then
			local per, cost, guess = C.PerPoint(r)
			out[#out + 1] = { id = r.id, name = r.name, color = r.color, out = r.out, mats = r.mats, untilRank = r.untilRank, icon = r.icon, per = per, cost = cost, guess = guess, can = C.CanMake(r, have) }
		end
	end
	table.sort(out, function(a, b)
		local pa, pb = a.per * (a.can >= 3 and 0.5 or 1), b.per * (b.can >= 3 and 0.5 or 1)
		if pa ~= pb then return pa < pb end
		return a.name < b.name
	end)
	return out
end

-- Read the window and keep the answer. Returns the list, or nil.
function C.Learn()
	local name, rank, max, list, unknown, all = C.Read()
	if name and all and #all > 0 then -- everything you know, in few words: { spell, item, how many it makes, "material:count,..." }
		ns.char.recipes = ns.char.recipes or {}
		local known = {}
		for i, r in ipairs(all) do
			local mats = {}
			for k, m in ipairs(r.mats) do mats[k] = m[1] .. ":" .. m[2] end
			known[i] = { r.id, r.out or 0, r.makes, table.concat(mats, ","), r.name }
		end
		ns.char.recipes[name] = { at = time(), rank = rank, list = known }
	end
	if not (name and rank and list) or #list == 0 then return nil end
	local ranked = C.Rank(list, ns.Helpers.BagCounts())
	ns.char.crafts = ns.char.crafts or {}
	local keep = {}
	for i = 1, math.min(8, #ranked) do keep[i] = ranked[i] end
	ns.char.crafts[name] = { rank = rank, max = max, at = time(), list = keep, unknown = unknown }
	return ranked, name, rank
end

-- What you know how to make, from the last look into the window: { { id, out, makes, mats = { { id, count } }, name } }, or nil.
function C.Known(prof)
	local k = ns.char.recipes and ns.char.recipes[prof]
	if not k then return nil end
	local out = {}
	for i, r in ipairs(k.list) do
		local mats = {}
		for id, n in r[4]:gmatch("(%d+):(%d+)") do mats[#mats + 1] = { tonumber(id), tonumber(n) } end
		out[i] = { id = r[1], out = r[2] > 0 and r[2] or nil, makes = r[3], mats = mats, name = r[5] }
	end
	return out, k.rank
end

-- The answer for a craft, priced and counted again from your bags now, while it's still about your skill. nil, and "stale"
-- when the window needs another look.
function C.For(name, rank)
	local c = ns.char.crafts and ns.char.crafts[name]
	if not c then return nil end
	if math.abs((rank or c.rank) - c.rank) > 7 then return nil, "stale" end
	local list = {}
	for _, r in ipairs(c.list) do if not (r.untilRank and rank and rank >= r.untilRank) then list[#list + 1] = r end end
	return C.Rank(list, ns.Helpers.BagCounts())
end

-- Opening the window: remember it (a moment later, when the list is in), and again after each point gained.
local last = -10
local function Look() if GetTime() - last > 1 then last = GetTime() ns.Safe(C.Learn) ns:Fire("MarchingOrders_Crafts") end end
ns:On("TRADE_SKILL_SHOW", function() ns.After(0.6, Look) ns.After(2.5, Look) end)
ns:On("TRADE_SKILL_LIST_UPDATE", function() ns.After(0.8, Look) end)
