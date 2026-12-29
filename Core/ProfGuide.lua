-- Profession guide

-- . For each profession you have:
--   * Skinning: how high a beast you can skin, whether the ones around you are too high, and the
--     zones where your skill goes up, your own continent first.
--   * Crafting, Cooking, First Aid: the next recipe on the plan, what it takes, how many you can
--     make from your bags, and the trainer for the next rank by name.
--   * In your profession window: the recipe to make, read from the window's own colors, since
--     Forever greys some recipes earlier than the written guides say.
--   * Camp objects, gold for your mount, and gear your professions make for you.
-- The plan is in Data/ProfGuide.lua. Everything is in Menu > Check > Profession guide.
local _, ns = ...
local U = ns.Util
local G = {}
ns.ProfGuide = G

local RANK_NAME = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local RANK_OF_CAP = { [75] = 1, [150] = 2, [225] = 3, [300] = 4 }
-- Skill needed to learn a rank (Icy Veins, all professions): Journeyman 50, Expert 125, Artisan 200.
local LEARN_AT = { [2] = 50, [3] = 125, [4] = 200 }
local CRAFTING = { Leatherworking = true, Tailoring = true, Enchanting = true, Alchemy = true, Blacksmithing = true,
	Engineering = true, Jewelcrafting = true }
local GATHERING = { Herbalism = true, Mining = true, Skinning = true }
local SECONDARY = { Cooking = true, ["First Aid"] = true, Fishing = true }
local CLOTH = { MAGE = true, PRIEST = true, WARLOCK = true }
-- Data/Trainers.lua's kinds, for professions Data/ProfGuide.lua has no trainer list for.
local TRAINER_KIND = { ["First Aid"] = "FIRSTAID", Fishing = "FISHING", Herbalism = "HERBALISM", Mining = "MINING",
	Cooking = "COOKING", Skinning = "SKINNING", Leatherworking = "LEATHERWORKING" }

local function Faction()
	return (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
end

local function KalimdorMap(m)
	return m and ((m >= 1411 and m <= 1414) or (m >= 1438 and m <= 1452) or m == 1454 or m == 1456 or m == 1457) or false
end

local function Pos(x, y)
	return string.format("(%.1f, %.1f)", x * 100, y * 100)
end

local function ZoneName(mapID)
	local name = ns.MapName(mapID)
	return name ~= "Unknown" and name or ("map " .. tostring(mapID))
end

------------------------------------------------------------------------
-- The plan
------------------------------------------------------------------------

-- The sellers of the other side are no use to you (Data/ProfGuide.lua, ns.ProfHorde).
local forSide = "Alliance"
function G.ForSide(side)
	if side == forSide or side ~= "Horde" and side ~= "Alliance" then return end
	local swap = {}
	for a, h in pairs(ns.ProfHorde or {}) do if side == "Horde" then swap[a] = h end end
	forSide = side
	for _, lists in ipairs({ ns.ProfRoutes or {}, ns.ProfAlts or {} }) do
		for _, list in pairs(lists) do
			for _, s in ipairs(list) do
				s.alliance = s.alliance or s[5]
				s[5] = side == "Horde" and s.horde or swap[s.alliance] or s.alliance
			end
		end
	end
end
ns:On("MarchingOrders_Ready", function() G.ForSide(UnitFactionGroup and UnitFactionGroup("player")) end)

-- The step for this skill: { from, to, recipe, mats, source, note = }, or nil past the end.
function G.Step(name, skill)
	local route = ns.ProfRoutes and ns.ProfRoutes[name]
	if not (route and U.AreNumbers(skill)) then return nil end
	for i, step in ipairs(route) do
		if skill >= step[1] and skill < step[2] then return step, i end
	end
	return nil
end

-- The step after this one, when the recipe changes.
function G.After(name, index)
	local route = ns.ProfRoutes and ns.ProfRoutes[name]
	if not (route and index) then return nil end
	local here = route[index]
	for i = index + 1, #route do
		if route[i][3] ~= here[3] then return route[i] end
	end
	return nil
end

-- What's in your bags, by item name.
function G.BagByName()
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local out = {}
	if not (info and ns.Helpers and ns.Helpers.BagCounts) then return out end
	for id, count in pairs(ns.Helpers.BagCounts()) do
		local ok, name = pcall(info, id)
		name = ok and U.SafeString(name) or nil
		if name then out[name] = (out[name] or 0) + count end
	end
	return out
end

-- The item ID behind a material or recipe name (Data/ItemIDs.lua, plus what your own profession windows
-- showed). An ID whose name turns out different in game is dropped: Forever may have moved it.
local badID = {}
function G.ItemID(name)
	local id = (ns.db and ns.db.itemIDs and ns.db.itemIDs[name]) or (ns.ItemIDs and ns.ItemIDs[name])
	if not id or badID[id] then return nil end
	if C_Item and C_Item.GetItemNameByID then
		local ok, real = pcall(C_Item.GetItemNameByID, id)
		real = ok and U.SafeString(real)
		if real and real ~= name then
			badID[id] = true
			return nil
		elseif not real and C_Item.RequestLoadItemDataByID then
			pcall(C_Item.RequestLoadItemDataByID, id)
		end
	end
	return id
end

-- "1 Light Hide and 1 Salt"
function G.MatsText(mats)
	if not mats then return nil end
	local parts = {}
	for _, m in ipairs(mats) do parts[#parts + 1] = string.format("%d %s", m[2], m[1]) end
	if #parts <= 1 then return parts[1] end
	return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- How many you can make from your bags, and the first material you're out of (vendor items told
-- apart: "Salt (a trade supplies vendor sells it)").
function G.CanMake(step, bag)
	local mats = step and step[4]
	if not mats then return nil end
	local n, short = math.huge, nil
	for _, m in ipairs(mats) do
		local can = math.floor((bag[m[1]] or 0) / m[2])
		if can < n then n = can end
		if can == 0 and not short then short = m[1] end
	end
	return n == math.huge and 0 or n, short
end

local function ShortText(item)
	if ns.ProfVendorMats and ns.ProfVendorMats[item] then return item .. " (a vendor sells it)" end
	return item
end

------------------------------------------------------------------------
-- Trainers
------------------------------------------------------------------------

-- The trainer for a rank (1-4) you're at first, the flights you know counted in, your continent before the other:
-- { npc, place, mapID, x, y, rank }.
-- Who teaches this rank to your side: Data/ProfTrainers.lua (the Alliance's) and Data/ProfTrainersMore.lua (the Horde's, and the new maps').
-- Not one in a zone that's far too high for you (Shen'dralas starts at 35, Hyjal at 54) while there's another.
local mine, mineSide = {}, nil
function G.Trainers(name, rank)
	local side, level = Faction() == "Horde" and "H" or "A", ns.PlayerLevel()
	if side ~= mineSide then mine, mineSide = {}, side end
	local key = name .. rank .. ":" .. level
	if not mine[key] then
		local out, seen = {}, {}
		for _, t in ipairs(side == "A" and ns.ProfTrainers and ns.ProfTrainers[name] and ns.ProfTrainers[name][rank] or {}) do out[#out + 1], seen[t[1]] = t, true end
		for _, t in ipairs(ns.ProfTrainersMore or {}) do
			if t[1] == name and not seen[t[2]] and t[7]:find(side, 1, true) and t[8]:find(tostring(rank), 1, true) then out[#out + 1] = { t[2], t[3], t[4], t[5], t[6] } end
		end
		local safe = {}
		for _, t in ipairs(out) do
			local z = ns.ZoneLevels and ns.ZoneLevels[t[3]]
			if not z or z[1] <= level + 4 then safe[#safe + 1] = t end
		end
		mine[key] = #safe > 0 and safe or out
	end
	return mine[key]
end

local asked = {} -- (every page asks for all of them: the answer keeps while you're about where you were)
function G.TrainerFor(name, rank)
	local list = G.Trainers(name, rank)
	if not (list and list[1]) then return nil end
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy = ns.MapToWorld(pMap, px, py)
	if pc and pwx and #list > 1 and ns.Helpers.Quickest then
		local key, now = name .. rank, GetTime()
		local was = asked[key]
		if not (was and was.list == list and was.c == pc and now >= was.at and now - was.at < 25 and U.Distance(pwx, pwy, was.x, was.y) < 60) then
			local near = {}
			for _, t in ipairs(list) do
				local c, wx, wy = ns.MapToWorld(t[3], t[4], t[5])
				if c == pc then near[#near + 1] = { t = t, mapID = t[3], x = t[4], y = t[5], yards = U.Distance(pwx, pwy, wx, wy) } end
			end
			local best = near[1] and ns.Helpers.Quickest(near)
			was = { list = list, c = pc, x = pwx, y = pwy, at = now, t = best and best.t }
			asked[key] = was
		end
		local t = was.t
		if t then return { npc = t[1], place = t[2], mapID = t[3], x = t[4], y = t[5], rank = rank, count = #list } end
	end
	local kal = KalimdorMap(pMap)
	local best, bestScore
	for _, t in ipairs(list) do
		local score
		local c, wx, wy
		if pc then c, wx, wy = ns.MapToWorld(t[3], t[4], t[5]) end -- (not `pc and ...`: that keeps one value)
		if pc and c == pc and wx and pwx then
			score = U.Distance(pwx, pwy, wx, wy)
		elseif pMap and t[3] == pMap then
			score = 5e5 -- your zone, distance unknown
		elseif pMap and KalimdorMap(t[3]) == kal then
			score = 1e6 -- your continent, distance unknown
		else
			score = 2e6
		end
		if not bestScore or score < bestScore then best, bestScore = t, score end
	end
	return { npc = best[1], place = best[2], mapID = best[3], x = best[4], y = best[5], rank = rank, count = #list }
end

-- "Aayndia Floralwind, Astranaar, Ashenvale (35.8, 52.0)"
function G.TrainerText(t)
	return string.format("%s, %s %s", t.npc, t.place, Pos(t.x, t.y))
end

-- "; the recipe is from Kendor Kabonka in Old Town, Stormwind" (nothing for trainer recipes).
local function FromText(src)
	if not src or src == "trainer" or src == "known" then return "" end
	if src == "?" then return "; no guide says yet where its pattern is sold" end
	return "; the recipe is from " .. src
end

-- The nearest trainer for the rank after this cap, when only one or two teach it (Expert and
-- Artisan Leatherworking, Tailoring and Enchanting). nil otherwise.
function G.Specialist(name, cap)
	local cur = RANK_OF_CAP[cap]
	local list = cur and cur < 4 and G.Trainers(name, cur + 1)
	if not (list and #list > 0 and #list <= 2) then return nil end
	return G.TrainerFor(name, cur + 1)
end

-- The next rank, if it's close enough to matter: { rank, name, learnAt, level, trainer }.
local function NextRank(p)
	local cur = RANK_OF_CAP[p.max]
	local nxt = cur and cur + 1
	if not (nxt and nxt <= 4) then return nil end
	local learnAt = LEARN_AT[nxt]
	if SECONDARY[p.name] and nxt == 4 then learnAt = 225 end -- Artisan Cooking, First Aid, Fishing: quests at 225
	local levels = ns.Professions and ns.Professions.NEXT and ns.Professions.NEXT[p.max]
	local level = levels and (GATHERING[p.name] and levels[3] or levels[2]) or 0
	local trainer = G.TrainerFor(p.name, nxt)
	if not trainer and nxt <= 2 and ns.Helpers and ns.Helpers.NearestTrainer and TRAINER_KIND[p.name] then
		local t = ns.Helpers.NearestTrainer(TRAINER_KIND[p.name])
		if t then trainer = { npc = t.name, place = ZoneName(t.mapID), mapID = t.mapID, x = t.x, y = t.y, rank = nxt, count = 1 } end
	end
	return { rank = nxt, name = RANK_NAME[nxt], learnAt = learnAt, level = level, trainer = trainer }
end
G.NextRank = NextRank

-- "Journeyman Leatherworking at 50: Aayndia Floralwind, Astranaar, Ashenvale (35.8, 52.0)." or nil.
-- Within 15 points, or past it. Books and quests (Cooking, First Aid, Fishing) say where too.
function G.RankLine(p)
	local r = NextRank(p)
	if not r or p.rank < r.learnAt - 15 then return nil end
	local lead = p.rank >= r.learnAt and string.format("Learn %s %s now", r.name, p.name)
		or string.format("%s %s at %d", r.name, p.name, r.learnAt)
	local where
	local src = ns.Professions and ns.Professions.Source(p.name, p.max)
	if src then
		where = src.how .. (src.npc and (", " .. (src.how:find("^the quest") and "from " or "sold by ") .. src.npc
			.. (src.place and (" in " .. src.place) or "") .. (src.x and (" " .. Pos(src.x, src.y)) or "")) or "")
	elseif r.trainer then
		where = G.TrainerText(r.trainer)
	end
	local level = ns.PlayerLevel()
	local need = src and src.level or r.level
	local gate = need and need > level and string.format(" (needs character level %d)", need) or ""
	return lead .. (where and (": " .. where) or "") .. gate .. "."
end

------------------------------------------------------------------------
-- Skinning
------------------------------------------------------------------------

-- Where your skill goes up fastest from here: { from, to, mapID, beasts, zone name, entry }. from-to: the skill at which most of them
-- are orange (Core/Gold.lua picks from every camp in the world by your exact skill, your level and the trip).
function G.SkinSpots(skill)
	local out, zones = {}, {}
	for _, e in ipairs(ns.Climb and ns.Climb.List("Skinning", skill, 300) or {}) do
		local from, to = ns.Climb.Range(e.spot)
		local new = not zones[e.spot[1]] -- (one a zone)
		zones[e.spot[1]] = true
		if new then out[#out + 1] = { from, to, e.spot[1], string.format("%s, level%s %s", ns.Climb.Names(e.spot, skill), e.spot[4] == e.spot[5] and "" or "s", ns.Climb.Levels(e.spot)), ZoneName(e.spot[1]), entry = e } end
	end
	return out
end

-- Are the beasts in this zone too high for your skill? true, false, or nil (no levels for it).
function G.SkinTooHigh(skill, mapID)
	local zl = ns.ZoneLevels and mapID and ns.ZoneLevels[mapID]
	if not zl then return nil end
	return zl[1] > ns.Professions.SkinUpTo(skill), zl
end

local function SpotName(spot)
	return spot[5] or ZoneName(spot[3])
end

-- "The Barrens: Ornery Plainstriders ... Or Darkshore: the bears and cats, levels 15-19."
local function SpotsText(spots, max)
	local parts = {}
	for i = 1, math.min(max or 2, #spots) do
		parts[#parts + 1] = string.format("%s%s: %s.", i > 1 and "Or " or "", SpotName(spots[i]), spots[i][4])
	end
	return table.concat(parts, " ")
end
G.SpotsText = SpotsText

function G.SkinLine(p)
	if p.rank >= 300 then return "Skinning 300: you can skin anything." end
	local upTo = ns.Professions.SkinUpTo(p.rank)
	local here = ns.GetPlayerMapPos()
	local high, zl = G.SkinTooHigh(p.rank, here)
	local text = string.format("Skinning %d/%d: you can skin beasts up to level %d, and the highest ones teach you most", p.rank, p.max, upTo)
	if high then text = text .. string.format("; the ones here (about level %d and up) need more skill", zl[1]) end
	text = text .. "."
	local spots = G.SkinSpots(p.rank)
	if #spots > 0 then text = text .. " Skin in " .. SpotsText(spots, 2) end
	return text
end

------------------------------------------------------------------------
-- Crafting, Cooking, First Aid, Fishing
------------------------------------------------------------------------

function G.CraftLine(p, bag)
	local step, index = G.Step(p.name, p.rank)
	if not step then return nil end
	local text = string.format("%s %d/%d: make %s until %d", p.name, p.rank, p.max, step[3], step[2])
	local mats = G.MatsText(step[4])
	if mats then text = text .. " (" .. mats .. " each)" end
	text = text .. FromText(step[5]) .. "."
	local can, short = G.CanMake(step, bag)
	if can and can > 0 then
		text = text .. string.format(" You have enough for %d.", can)
	elseif short then
		text = text .. " You're out of " .. ShortText(short) .. "."
	end
	if step.note then text = text .. " " .. step.note .. "." end
	local after = G.After(p.name, index)
	if after and after[1] - p.rank <= 10 then
		text = text .. string.format(" Next, at %d: %s%s.", after[1], after[3], FromText(after[5]))
	end
	return text
end

local function FishingLine(p)
	if p.rank >= 300 then return nil end
	return string.format("Fishing %d/%d: on Forever every water counts the same (Icy Veins), so fish wherever you stop.", p.rank, p.max)
end

-- The main line for one profession, then the rank line when one is due.
function G.Lines(p, bag)
	local out = {}
	local main
	if p.name == "Skinning" then
		main = G.SkinLine(p)
	elseif p.name == "Fishing" then
		main = FishingLine(p)
	elseif ns.ProfRoutes and ns.ProfRoutes[p.name] then
		main = G.CraftLine(p, bag)
	end
	if p.rank >= 300 then main = nil end
	local rank = G.RankLine(p)
	local now = rank and rank:find("^Learn ")
	if rank and now then out[#out + 1] = rank end
	if main then out[#out + 1] = main end
	if rank and not now then out[#out + 1] = rank end
	return out
end

------------------------------------------------------------------------
-- Switching professions

------------------------------------------------------------------------

function G.SwitchLine(list)
	local class = select(2, UnitClass("player"))
	if not CLOTH[class] or ns.PlayerLevel() < 5 then return nil end
	local gatherers, have, primaries = {}, {}, 0
	for _, p in ipairs(list) do
		if CRAFTING[p.name] or GATHERING[p.name] then primaries = primaries + 1 end
		if CRAFTING[p.name] and p.name ~= "Tailoring" and p.name ~= "Enchanting" then return nil end -- crafting already: their call
		if GATHERING[p.name] then gatherers[#gatherers + 1] = p end
		have[p.name] = true
	end
	local want = {}
	for _, name in ipairs({ "Tailoring", "Enchanting" }) do
		if not have[name] then want[#want + 1] = name end
	end
	if #want == 0 then return nil end
	-- Drop the gathering skills with the least in them first.
	table.sort(gatherers, function(a, b) return a.rank < b.rank end)
	local drop = math.max(0, #want - math.max(0, 2 - primaries))
	local text = string.format("Tailoring and Enchanting suit a %s: you make your own cloth gear, wands and enchants, "
		.. "and disenchant what you can't use.", (UnitClass("player") or "caster"):lower())
	if drop > 0 then
		local names = {}
		for i = 1, math.min(drop, #gatherers) do names[#names + 1] = gatherers[i].name end
		table.sort(names)
		text = text .. " To switch, unlearn " .. table.concat(names, " and ")
			.. " (the Unlearn button on your professions page; the skill points are lost)"
	end
	local where = {}
	for _, name in ipairs(want) do
		local t = G.TrainerFor(name, 1)
		if t then where[#where + 1] = name .. " from " .. G.TrainerText(t) end
	end
	if #where > 0 then
		text = text .. (drop > 0 and ", then learn " or " Learn ") .. table.concat(where, " and ")
	elseif drop > 0 then
		text = text .. ", then learn them from the trainers in your capital"
	end
	local dropping = {}
	for i = 1, math.min(drop, #gatherers) do dropping[gatherers[i].name] = true end
	return text .. ".", dropping, want
end

-- The professions the guide coaches: the ones you have, less the ones a switch would drop, plus
-- the ones it would add. { switch = text or nil, drop = { name = true }, want = { names }, keep = list }.
function G.Plan(list)
	list = list or ns.Professions.List()
	local switch, drop, want = G.SwitchLine(list)
	drop = drop or {}
	local keep = {}
	for _, p in ipairs(list) do
		if not drop[p.name] then keep[#keep + 1] = p end
	end
	return { switch = switch, drop = drop, want = want or {}, keep = keep, list = list }
end

-- Is this profession one Marching Orders has told you to drop? (Its reminders stay quiet.)
function G.Dropping(name)
	local plan = G.Plan()
	return plan.drop[name] == true
end

------------------------------------------------------------------------
-- Camp, gold, gear
------------------------------------------------------------------------

function G.CampLines(list, bag)
	local have = {}
	for _, p in ipairs(list) do have[p.name] = p.rank end
	local out = {}
	for _, c in ipairs(ns.CampObjects or {}) do
		local rank = have[c[1]]
		if rank and rank >= 20 then
			local line
			if c[4] then
				line = string.format("%s (%s): %s. Sitting at the camp gives %s.", c[2], c[1], c[3], c[4])
				if (bag[c[2]] or 0) > 0 then line = line .. " You have one in your bags." end
			else
				local missing = {}
				if (bag["Flint and Tinder"] or 0) == 0 then missing[#missing + 1] = "Flint and Tinder" end
				if (bag["Simple Wood"] or 0) == 0 then missing[#missing + 1] = "Simple Wood" end
				line = string.format("%s (%s): %s. It's the fire every camp starts with.", c[2], c[1], c[3])
					.. (#missing > 0 and (" You need " .. table.concat(missing, " and ") .. ": a trade supplies vendor sells them.") or " You have both.")
			end
			out[#out + 1] = line
		end
	end
	if #out > 0 then
		local tip = "Each player puts down one object an hour; sit at the fire for a minute and you get every object's buff for an hour."
		if have.Leatherworking and have.Leatherworking >= 20 and ns.PlayerLevel() < 60 then
			tip = tip .. " While you level, put down the Camp Tent: its rested XP is worth the most."
		end
		out[#out + 1] = tip
	end
	return out
end

function G.GoldLines(list)
	local out = {}
	local class = select(2, UnitClass("player"))
	local level = ns.PlayerLevel()
	local money = GetMoney and GetMoney() or 0
	if class == "WARLOCK" or class == "PALADIN" then
		if level < 40 then out[#out + 1] = string.format("Your mounts come from %s class quests, so riding costs you no gold.", class:lower()) end
	elseif level < 40 and U.AreNumbers(money) then
		local gold, cost = math.floor(money / 10000), math.floor(ns.Road.Price(ns.Road.Mount()) / 10000) -- (less when they like you)
		out[#out + 1] = string.format("Riding at 40 costs %dg and comes with your first mount. You have %dg%s.", cost, gold,
			gold < cost and string.format(", so %dg to go", cost - gold) or ": enough")
	end
	local has = {}
	for _, p in ipairs(list) do has[p.name] = true end
	if has.Skinning or has.Herbalism or has.Mining then
		out[#out + 1] = "Sell what your crafting doesn't use on the auction house (Check > What my trade goods are worth). The Legacy perk Bountiful Harvest adds rare Pristine materials."
	end
	if has.Enchanting then
		out[#out + 1] = "Disenchant the greens you won't wear: the dust and essences level Enchanting and sell."
	end
	if has.Tailoring then
		out[#out + 1] = "Bags sell well: Mageweave Bags at 215 are on the plan."
	end
	return out
end

function G.GearLines(list)
	local out = {}
	local class = select(2, UnitClass("player"))
	local has = {}
	for _, p in ipairs(list) do has[p.name] = p.rank end
	if has.Leatherworking and class == "HUNTER" then
		out[#out + 1] = "For you: a Heavy Quiver or Heavy Leather Ammo Pouch (12% faster ranged attacks, level 30) as soon as your trainer offers it."
		out[#out + 1] = "Forever's Stalker's patterns (leather and mail, levels 42-50) are bought with Merchant's Favor from Daniel Stitchsong "
			.. "at Three Corners, Redridge (10.0, 72.5). You earn Favor by handing in Waylaid Crates at the same camp."
	end
	if has.Tailoring and CLOTH[class] then
		out[#out + 1] = string.format("For you: Forever's new circlets (Tailoring 100, bind on pickup) cost 30 Merchant's Favor from Mivin Shadowweave "
			.. "in Redridge%s.", class == "WARLOCK" and "; the Shadow Circlet is the warlock's" or "")
	end
	if has.Enchanting and CLOTH[class] then
		out[#out + 1] = "Make your own wand: Lesser Magic Wand, then Greater Magic Wand, as your trainer offers them."
	end
	return out
end

------------------------------------------------------------------------
-- The report (Menu > Check > Profession guide)
------------------------------------------------------------------------

local ORDER = { Skinning = 1, Herbalism = 2, Mining = 3, Leatherworking = 4, Tailoring = 5, Enchanting = 6,
	Alchemy = 7, Blacksmithing = 8, Engineering = 9, Jewelcrafting = 10, Cooking = 11, ["First Aid"] = 12, Fishing = 13 }

local function Sort(list)
	table.sort(list, function(a, b) return (ORDER[a.name] or 99) < (ORDER[b.name] or 99) end)
	return list
end

-- Your professions in guide order, less any a switch would drop.
local function Sorted()
	return Sort(G.Plan().keep)
end
G.Sorted = Sorted

-- Every line of the guide, in sections: { { title, lines } }.
function G.Sections()
	local plan = G.Plan()
	local list = Sort(plan.keep)
	local bag = G.BagByName()
	local sections = {}
	local function Section(title, lines)
		if lines and #lines > 0 then sections[#sections + 1] = { title, lines } end
	end
	if plan.switch then Section("Switching", { plan.switch }) end
	local main = {}
	for _, p in ipairs(list) do
		for _, line in ipairs(G.Lines(p, bag)) do main[#main + 1] = line end
	end
	if #plan.list == 0 then main[1] = "You haven't learned a profession yet: every city has trainers for all of them." end
	Section(plan.switch and "Keep leveling" or "Your professions", main)
	-- What the camp, gold and gear lines count: what you keep, plus what the switch adds.
	local planned = {}
	for _, p in ipairs(list) do planned[#planned + 1] = p end
	for _, name in ipairs(plan.want) do planned[#planned + 1] = { name = name, rank = 0, max = 75, planned = true } end
	Section("Camp", G.CampLines(list, bag))
	Section("Gold", G.GoldLines(planned))
	Section("Gear", G.GearLines(planned))
	return sections
end

function G.Report()
	ns.Print("Profession guide (open a profession window and Marching Orders names the recipe to make, by its real color):")
	for _, s in ipairs(G.Sections()) do
		ns.Print("|cffffd100" .. s[1] .. "|r")
		for _, line in ipairs(s[2]) do ns.Line(line) end
	end
end

-- Short lines for the bar's tooltip: the next recipe or where to skin, two at most.
function G.TooltipLines()
	local out = {}
	local capped = {}
	for _, c in ipairs(ns.Professions.Capped()) do capped[c.name] = true end
	for _, p in ipairs(Sorted()) do
		if #out >= 2 then break end
		if not capped[p.name] and p.rank < 300 then
			if p.name == "Skinning" then
				local spots = G.SkinSpots(p.rank)
				local top = ns.Professions.SkinUpTo(p.rank)
				out[#out + 1] = string.format("Skinning %d: level %d-%d is orange%s.", p.rank, math.max(1, top - 4), top, spots[1] and (", best in " .. SpotName(spots[1])) or "")
			elseif p.name == "Mining" or p.name == "Herbalism" then
				local e = ns.Climb.List(p.name, p.rank, 300)[1]
				if e then out[#out + 1] = string.format("%s %d: %s, best in %s.", p.name, p.rank, ns.Climb.Names(e.spot, p.rank), ZoneName(e.spot[1])) end
			else
				local step = G.Step(p.name, p.rank)
				if step and (CRAFTING[p.name] or p.name == "Cooking" or p.name == "First Aid") then
					out[#out + 1] = string.format("%s %d: %s until %d.", p.name, p.rank, step[3], step[2])
				end
			end
		end
	end
	return out
end

-- The trainer worth pointing the arrow at: a rank you can learn now, or the first trainer of a
-- profession you're switching to. { npc, place, mapID, x, y, label } or nil.
function G.ArrowTarget()
	local plan = G.Plan()
	-- Switching comes first: it's what unlocks the rest.
	if plan.switch then
		for _, name in ipairs(plan.want) do
			local t = G.TrainerFor(name, 1)
			if t then
				t.label = name .. " trainer"
				return t
			end
		end
	end
	for _, p in ipairs(Sort(plan.keep)) do
		local r = NextRank(p)
		if r and r.trainer and p.rank >= r.learnAt and ns.PlayerLevel() >= (r.level or 0) then
			local t = r.trainer
			t.label = string.format("%s trainer (%s)", p.name, r.name)
			return t
		end
	end
	return nil
end

------------------------------------------------------------------------
-- In the profession window: which recipe, by the window's own colors
------------------------------------------------------------------------

local COLOR = { optimal = "orange", medium = "yellow", easy = "green", trivial = "grey",
	[0] = "orange", [1] = "yellow", [2] = "green", [3] = "grey" }

-- The open window: profession, rank, max, { { name, color, avail } }, which API. nil if unreadable.
function G.ReadWindow(kind)
	-- The old crafting window (Enchanting on the original clients)
	if kind == "craft" and GetNumCrafts and GetCraftInfo then
		local ok, name, rank, max = pcall(GetCraftDisplaySkillLine or function() return nil end)
		if not (ok and U.SafeString(name)) then return nil end
		local list = {}
		local okN, n = pcall(GetNumCrafts)
		for i = 1, (okN and U.AreNumbers(n)) and n or 0 do
			local okI, rname, _, ctype, avail = pcall(GetCraftInfo, i)
			rname = okI and U.SafeString(rname)
			if rname and ctype ~= "header" and COLOR[ctype] then
				list[#list + 1] = { name = rname, color = COLOR[ctype], avail = U.AreNumbers(avail) and avail or 0 }
			end
		end
		return name, rank, max, list, "craft"
	end
	-- The trade skill window, original-client calls
	if GetTradeSkillLine and GetNumTradeSkills and GetTradeSkillInfo then
		local ok, name, rank, max = pcall(GetTradeSkillLine)
		name = ok and U.SafeString(name)
		if name and name ~= "UNKNOWN" then
			local list = {}
			local okN, n = pcall(GetNumTradeSkills)
			for i = 1, (okN and U.AreNumbers(n)) and n or 0 do
				local okI, rname, ttype, avail = pcall(GetTradeSkillInfo, i)
				rname = okI and U.SafeString(rname)
				if rname and ttype ~= "header" and COLOR[ttype] then
					list[#list + 1] = { name = rname, color = COLOR[ttype], avail = U.AreNumbers(avail) and avail or 0 }
				end
			end
			return name, rank, max, list, "tradeskill"
		end
	end
	-- The newer calls, in case Forever uses them
	local TS = C_TradeSkillUI
	if TS and TS.GetAllRecipeIDs and TS.GetRecipeInfo then
		local info
		if TS.GetBaseProfessionInfo then
			local ok, v = pcall(TS.GetBaseProfessionInfo)
			info = ok and type(v) == "table" and v or nil
		end
		local name = info and U.SafeString(info.professionName)
		if not name then return nil end
		local list = {}
		local ok, ids = pcall(TS.GetAllRecipeIDs)
		for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
			local okR, r = pcall(TS.GetRecipeInfo, id)
			if okR and type(r) == "table" and r.learned and U.SafeString(r.name) then
				local color = COLOR[r.relativeDifficulty]
				if color then list[#list + 1] = { name = r.name, color = color, avail = U.AreNumbers(r.numAvailable) and r.numAvailable or 0 } end
			end
		end
		return name, info.skillLevel, info.maxSkillLevel, list, "C_TradeSkillUI"
	end
	return nil
end

-- The written plan's recipe can cost a fortune on the day
-- . Returns the cheapest recipe and the plan's, both with their price a point, when it's worth passing on the plan's.
function G.Cheaper(prof, rank, planned)
	local list = ns.Crafts and ns.Crafts.For(prof, rank)
	local best, plan = list and list[1], nil
	for _, r in ipairs(list or {}) do if r.name == planned then plan = r end end
	if not (best and plan) or best == plan or best.guess or best.color == "green" then return nil end
	if plan.per < best.per * 2.5 or plan.per - best.per < 1000 then return nil end
	return best, plan
end

-- What to make: { pick = row, planned = bool, step, plannedRow, grey = bool }.
function G.Suggest(prof, rank, list)
	local step = G.Step(prof, rank)
	local by = {}
	for _, r in ipairs(list) do by[r.name] = r end
	local planned = step and by[step[3]]
	if planned and planned.color ~= "grey" then
		return { pick = planned, planned = true, step = step, plannedRow = planned }
	end
	local best, bestScore
	for _, r in ipairs(list) do
		if r.color == "orange" or r.color == "yellow" then
			local score = (r.avail > 0 and 1000 or 0) + (r.color == "orange" and 100 or 0) + math.min(r.avail, 99)
			if not bestScore or score > bestScore then best, bestScore = r, score end
		end
	end
	return { pick = best, planned = false, step = step, plannedRow = planned, grey = planned ~= nil }
end

-- The chat line for it.
function G.SuggestLine(prof, rank, s)
	local stepName = s.step and s.step[3]
	local function Make(r)
		if r.avail > 0 then return string.format("Make %s (%s): you have enough for %d", r.name, r.color, r.avail) end
		return string.format("%s (%s) is next, but you're short of materials", r.name, r.color)
	end
	if s.planned then
		local text = string.format("%s %d: %s", prof, rank, Make(s.pick))
		if s.pick.avail == 0 then
			local _, short = G.CanMake(s.step, G.BagByName())
			if short then text = text .. ": " .. ShortText(short) end
		end
		return text .. "."
	end
	local lead
	if s.grey then
		lead = string.format("%s %d: %s has gone gray for you (Forever grays some recipes early)", prof, rank, stepName)
	elseif stepName then
		lead = string.format("%s %d: next on the plan is %s: %s", prof, rank, stepName,
			(s.step[5] == "trainer" or s.step[5] == "known") and "your trainer teaches it" or (FromText(s.step[5]):gsub("^; ", "")))
	else
		lead = string.format("%s %d", prof, rank)
	end
	if s.pick then return lead .. (lead:find(":") and ". " or ": ") .. (stepName and "Until then: " .. Make(s.pick):gsub("^Make", "make") or Make(s.pick)) .. "." end
	return lead .. (lead:find(":") and ". " or ": ") .. "Nothing you know gives skill now: learn new recipes from your trainer."
end

local lastKey, lastAt = nil, -1e9
local function OnWindow(kind, retried)
	if not (ns.char and ns.db and ns.db.options.profTips) then return end
	local name, rank, max, list, api = G.ReadWindow(kind)
	if not (name and U.AreNumbers(rank) and list) then return end
	-- The list can fill a moment after the window opens: look again once.
	if #list == 0 and not retried then
		ns.After(1.5, function() OnWindow(kind, true) end)
		return
	end
	G.lastWindow = string.format("%s %s/%s %d recipes via %s", name, tostring(rank), tostring(max), #list, api)
	-- Remember the colors of the plan's recipes, to check the plan against Forever.
	local route = ns.ProfRoutes and ns.ProfRoutes[name]
	if route then
		local wanted = {}
		for _, step in ipairs(route) do wanted[step[3]] = true end
		for _, c in ipairs(ns.CampObjects or {}) do wanted[c[2]] = true end
		ns.char.recipeColors = ns.char.recipeColors or {}
		local rc = ns.char.recipeColors[name] or {}
		ns.char.recipeColors[name] = rc
		for _, r in ipairs(list) do
			if wanted[r.name] then rc[r.name] = r.color .. "@" .. rank end
		end
	end
	if rank >= 300 or #list == 0 then return end
	local window = ProfessionsFrame or TradeSkillFrame or CraftFrame
	local function Strip(text, tip)
		return ns.Toast.Strip(window, { title = name .. " " .. rank, text = text, icon = ns.Journal.ProfIcon(name), onClick = function() ns.Journal.Open("professions") end, tip = tip })
	end
	-- Gathering skills open a window too (Forever: Skinning has its Camping tab), but they level in
	-- the world, not by crafting.
	if GATHERING[name] then
		if ns.Climb.PROFS[name] and rank < 300 then Strip(name == "Skinning" and "It goes up out there, fastest on orange beasts." or "It goes up out there, fastest on what's orange for you.", "Click: where to go for your exact skill.") end
		return
	end
	local s = G.Suggest(name, rank, list)
	local cheap = s.planned and s.pick.avail == 0 and G.Cheaper(name, rank, s.pick.name) or nil
	local said = cheap and string.format("Make %s (%s): %s a point, the cheapest way right now.", cheap.name, cheap.color, ns.Helpers.Money(math.floor(cheap.per + 0.5))) or (G.SuggestLine(name, rank, s):gsub("^" .. name:gsub("%p", "%%%0") .. " %d+[:;] ?", "")):gsub("^%l", string.upper)
	if Strip(said, "Click: the whole plan, with what it takes.") then return end -- (under the window it's about, not on top of your bank)
	local key = name .. rank .. tostring(s.pick and s.pick.name)
	if key == lastKey and GetTime() - lastAt < 600 then return end
	lastKey, lastAt = key, GetTime()
	ns.Notify(name .. " " .. rank, said, nil, "professions")
end
G.OnWindow = OnWindow

-- While you craft, the strip keeps up: the next recipe, or what you ran out of.
local due
ns:On("TRADE_SKILL_LIST_UPDATE", function()
	if due or not ns.Toast.StripShown() then return end
	due = true
	ns.After(0.9, function() due = false if ns.Toast.StripShown() then OnWindow("trade", true) end end)
end)

ns:On("TRADE_SKILL_SHOW", function() ns.After(0.3, function() OnWindow("trade") end) end)
ns:On("CRAFT_SHOW", function() ns.After(0.3, function() OnWindow("craft") end) end)

------------------------------------------------------------------------
-- Out in the world: say once when the beasts around you are too high to skin
------------------------------------------------------------------------

local function CheckZone()
	if not (ns.char and ns.db and ns.db.options.profTips) then return end
	-- Not from the air.
	if UnitOnTaxi and UnitOnTaxi("player") then return end
	local here = ns.GetPlayerMapPos()
	if not here then return end
	for _, p in ipairs(G.Plan().keep) do
		if p.name == "Skinning" and p.rank < 300 then
			local high, zl = G.SkinTooHigh(p.rank, here)
			if high then
				ns.char.skinTold = ns.char.skinTold or {}
				local key = here .. ":" .. math.floor(p.rank / 25)
				if not ns.char.skinTold[key] then
					ns.char.skinTold[key] = true
					local spots = G.SkinSpots(p.rank)
					ns.Notify("Skinning " .. p.rank, string.format("The beasts here (about level %d and up) are too high; you can skin up to level %d.%s",
						zl[1], ns.Professions.SkinUpTo(p.rank), #spots > 0 and (" Skin in " .. SpotsText(spots, 2)) or ""),
						"Interface\\Icons\\INV_Misc_Pelt_Wolf_01", "professions")
				end
			end
		end
	end
end
G.CheckZone = CheckZone

ns:On("ZONE_CHANGED_NEW_AREA", function() ns.After(4, CheckZone) end)
ns:On("PLAYER_ENTERING_WORLD", function() ns.After(12, CheckZone) end)

-- Once per character: the switch note, a little after login.
local function CheckSwitch()
	if not (ns.char and ns.db and ns.db.options.profTips) or ns.char.switchTold then return end
	local line = G.SwitchLine(ns.Professions.List())
	if line then
		ns.char.switchTold = true
		ns.Notify("Professions", line, "Interface\\Icons\\Trade_Tailoring", "professions")
	end
end
G.CheckSwitch = CheckSwitch
ns:On("PLAYER_ENTERING_WORLD", function() ns.After(20, CheckSwitch) end)

-- For the review.
function G.Diagnose(d)
	local apis = {}
	if GetTradeSkillLine then apis[#apis + 1] = "GetTradeSkillLine" end
	if GetCraftInfo then apis[#apis + 1] = "GetCraftInfo" end
	if C_TradeSkillUI then apis[#apis + 1] = "C_TradeSkillUI" end
	d.tradeApi = table.concat(apis, " ")
	d.profWindow = G.lastWindow
	local parts = {}
	for prof, rc in pairs(ns.char.recipeColors or {}) do
		local names = {}
		for r, c in pairs(rc) do names[#names + 1] = r .. "=" .. c end
		table.sort(names)
		parts[#parts + 1] = prof .. ": " .. table.concat(names, ", ")
	end
	table.sort(parts)
	d.recipeColors = table.concat(parts, "; ")
end
