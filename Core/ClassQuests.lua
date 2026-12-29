-- Marching Orders: class quests. Some class spells on WoW Forever come from a quest, not the trainer
-- (Voidwalker, Succubus, Felhunter; Cat Form; Tame Beast; Defensive Stance...). The trainer count
-- never shows these, so Marching Orders reminds you when one is open for your level and race.
-- Data: Data/QuestSpells.lua, generated from What's Training (MIT).
local _, ns = ...

local CQ = {}
ns.ClassQuests = CQ

-- Where the quests start, for clients that can't name an area ID themselves.
local AREAS = {
	[1] = "Dun Morogh", [4] = "Blasted Lands", [12] = "Elwynn Forest", [14] = "Durotar", [17] = "The Barrens",
	[46] = "Burning Steppes", [85] = "Tirisfal Glades", [141] = "Teldrassil", [215] = "Mulgore", [361] = "Felwood",
	[1497] = "Undercity", [1519] = "Stormwind City", [1537] = "Ironforge", [1637] = "Orgrimmar",
	[1638] = "Thunder Bluff", [1657] = "Darnassus",
}

-- Either one of these is enough (Succubus and Incubus have the same abilities).
local EITHER = { [712] = 713, [713] = 712 }
local EITHER_NAME = { [712] = "Summon Succubus or Incubus", [713] = "Summon Succubus or Incubus" }

function CQ.AreaName(id)
	if not id or id == 0 then return nil end
	if C_Map and C_Map.GetAreaInfo then
		local ok, name = pcall(C_Map.GetAreaInfo, id)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	return AREAS[id]
end

local function Known(id)
	return ns.Macros.KnownID(id)
end

-- The quest spells for your class and race, lowest level first.
function CQ.ForPlayer()
	local class = select(2, UnitClass("player"))
	local race = select(3, UnitRace("player"))
	local out = {}
	for _, e in ipairs((ns.QuestSpells or {})[class] or {}) do
		local fits = #(e.races or {}) == 0
		for _, r in ipairs(e.races or {}) do
			if r == race then fits = true end
		end
		if fits then out[#out + 1] = e end
	end
	return out
end

-- Quest spells open at your level that you haven't learned yet: { id, name, level, area, quests }.
-- `onlyAt` limits it to spells that open at exactly that level (for the level-up card).
function CQ.Waiting(level, onlyAt)
	level = level or ns.PlayerLevel()
	local out, seen = {}, {}
	for _, e in ipairs(CQ.ForPlayer()) do
		local id = e[1]
		local open = onlyAt and e[3] == onlyAt or (not onlyAt and e[3] <= level)
		if open and e[3] > 1 and not seen[id] and not seen[EITHER[id] or 0]
			and not Known(id) and not (EITHER[id] and Known(EITHER[id])) then
			seen[id] = true
			out[#out + 1] = e
		end
	end
	return out
end

-- Quests earlier in a chain, by title (the data only knows the quest that teaches the spell).
-- Seen on Forever: "Gakin's Summons" starts the human/gnome Voidwalker chain; "The Binding"
-- ends each demon chain; "Tome of the Cabal" is the Felhunter chain (Icy Veins).
local CHAIN = {
	[697] = { "Gakin's Summons", "Surena Caledon", "The Binding" },
	[712] = { "The Binding" }, [713] = { "The Binding" },
	[691] = { "Tome of the Cabal", "The Binding" },
}

-- Is the class quest (or an earlier quest in its chain) already in your quest log?
local function InLog(e)
	if not C_QuestLog then return false end
	if C_QuestLog.GetLogIndexForQuestID then
		for _, q in ipairs(e.quests or {}) do
			local ok, index = pcall(C_QuestLog.GetLogIndexForQuestID, q)
			if ok and index then return true end
		end
	end
	local titles = CHAIN[e[1]]
	if titles and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
		local okN, n = pcall(C_QuestLog.GetNumQuestLogEntries)
		for i = 1, (okN and type(n) == "number") and n or 0 do
			local ok, info = pcall(C_QuestLog.GetInfo, i)
			local title = ok and info and not info.isHeader and info.title
			if type(title) == "string" then
				for _, t in ipairs(titles) do
					if title:find(t, 1, true) then return true end
				end
			end
		end
	end
	return false
end

-- Who starts it, for your side, race and class: { quest, name, who, map, x, y }, the nearest on your continent first.
function CQ.Start(e)
	local c, x, y = ns.MapToWorld(ns.GetPlayerMapPos())
	local side = UnitFactionGroup and UnitFactionGroup("player") == "Horde" and "H" or "A"
	local list = {}
	for _, s in ipairs(ns.ClassQuestStarts and ns.ClassQuestStarts[e[1]] or {}) do
		local q = ns.Quests and ns.Quests.Get(s[1])
		if s[7] == side or not s[7] and q and ns.Quests.Fits(q) then list[#list + 1] = s end
	end
	for _, id in ipairs(#list == 0 and e.quests or {}) do -- (a chain of one: whoever teaches it)
		local q = ns.Quests and ns.Quests.Get(id)
		if q and ns.Quests.Fits(q) and q.giver and q.giver.m then list[1] = list[1] or { id, q.name, q.giver.name or q.name, q.giver.m, q.giver.x, q.giver.y } end
	end
	local best, bestD
	for _, s in ipairs(list) do
		local sc, sx, sy = ns.MapToWorld(s[4], s[5], s[6])
		local d = sc and sc == c and ns.Util.Distance(x, y, sx, sy) or 1e6
		if not best or d < bestD then best, bestD = s, d end
	end
	return best
end

function CQ.Describe(e)
	local name = EITHER_NAME[e[1]] or e[2]
	if InLog(e) then
		return string.format("%s: the class quest is in your log.", name)
	end
	local s = CQ.Start(e)
	if s then
		return string.format("%s comes from a class quest, not the trainer: \"%s\", from %s in %s (%.1f, %.1f).", name, s[2], s[3], ns.MapName(s[4]), s[5] * 100, s[6] * 100)
	end
	local where = CQ.AreaName(e.area)
	return string.format("%s comes from a class quest%s, not the trainer.", name,
		where and (", starting in " .. where) or "")
end

-- The class spells worth chasing while leveling, and why (the bar nags about these when you're
-- two or more levels past them; the rest stay a tooltip line).
local WHY = {
	[697] = "Your Voidwalker tanks for you: the biggest safety upgrade a leveling warlock gets.",
	[712] = "Seduction locks down a second mob, and she hits harder than the Voidwalker.",
	[691] = "The Felhunter eats enemy buffs and stops casters.",
	[1515] = "Taming your own pet is what the hunter is built around.",
	[5487] = "Bear Form gives you the armor and health to live through a bad pull.",
	[768] = "Cat Form is most of a leveling druid's damage.",
	[71] = "Defensive Stance takes the edge off big pulls.",
	[2842] = "Poisons add a lot of damage to every hit.",
	[3599] = "Searing Totem is free damage on every pull.",
}
local KALIMDOR_AREAS = { [14] = true, [17] = true, [141] = true, [215] = true, [361] = true, [1637] = true,
	[1638] = true, [1657] = true }

local function Short(e)
	local name = (EITHER_NAME[e[1]] and "Succubus") or e[2]
	return (name:gsub("^Summon ", ""):gsub(" Rank %d+$", ""))
end

-- A class spell you're 2+ levels late for that matters while leveling: entry, levels past, why.
function CQ.Overdue(level)
	level = level or ns.PlayerLevel()
	for _, e in ipairs(CQ.Waiting(level)) do
		if WHY[e[1]] and level - e[3] >= 2 then
			return e, level - e[3], WHY[e[1]]
		end
	end
	return nil
end

-- The bar piece for an overdue class spell: text, tip (or nil).
function CQ.Segment()
	local e, past, why = CQ.Overdue()
	if not e then return nil end
	local tip = CQ.Describe(e) .. " " .. why
	-- Quest starts on the other continent: say so, it's the reason people put it off.
	local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
	if here and e.area and AREAS[e.area] and ns.OnKalimdor then
		local there = KALIMDOR_AREAS[e.area] and "Kalimdor" or "the Eastern Kingdoms"
		if (KALIMDOR_AREAS[e.area] or false) ~= ns.OnKalimdor() and not InLog(e) then
			tip = tip .. " " .. AREAS[e.area] .. " is on " .. there .. ", so it's a boat ride: worth it."
		end
	end
	return "|cffffd100" .. Short(e) .. " quest|r", tip, past
end

-- Cards for the Class page: the class quests that wait for you, a mage's portals and library, a paladin's or warlock's free riding.
function CQ.Cards()
	local out, class, level = {}, select(2, UnitClass("player")), ns.PlayerLevel()
	local function Arrow(map, x, y, label) return { { label = "Arrow", fn = function() ns.Journal.PointAt(map, x, y, label) end } } end
	for _, e in ipairs(CQ.Waiting()) do
		local s = not InLog(e) and CQ.Start(e)
		local more = ""
		if e[1] == 1302508 then
			local side, books = UnitFactionGroup("player") == "Horde" and "H" or "A", {}
			for _, b in ipairs(ns.MageBooks or {}) do if b[2] == side then books[#books + 1] = string.format("%s (%s)", b[1], b[3]) end end
			more = " Hand in one library book: " .. table.concat(books, "; ") .. ". Study then takes a Light Feather in a library, about once an hour."
		end
		if #out < 4 then
			out[#out + 1] = { icon = "Interface\\Icons\\INV_Scroll_03", small = true, title = EITHER_NAME[e[1]] or e[2], badge = "level " .. e[3],
				body = CQ.Describe(e) .. more, buttons = s and Arrow(s[4], s[5], s[6], string.format("%s (%s)", s[3], s[2])) or nil }
		end
	end
	if class == "MAGE" and level >= 20 then
		local t = ns.Helpers.NearestTrainer("PORTAL")
		out[#out + 1] = { icon = "Interface\\Icons\\Spell_Arcane_PortalStormWind", small = true, title = "Teleports and portals",
			body = "From a portal trainer, not your mage trainer: one in each city teaches the way to that city. Teleports from 20 and 30 (20 silver each), portals from 40 and 50 (1 gold 50 each)."
				.. (t and string.format(" Nearest: %s, %s.", t.name, ns.MapName(t.mapID)) or ""), buttons = t and Arrow(t.mapID, t.x, t.y, t.name .. " (portals)") or nil }
	end
	local mounted = (class == "WARLOCK" and Known(5784)) or (class == "PALADIN" and (Known(13819) or Known(1279399)))
	if mounted and not Known(33388) and not Known(33391) then
		local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
		for _, r in ipairs(ns.FreeRiding or {}) do
			if r[2] == class and r[3] == side then
				out[#out + 1] = { icon = "Interface\\Icons\\Spell_Nature_Swiftness", small = true, title = "Your riding is free",
					body = string.format("You have the mount but not the skill: %s in %s teaches it for nothing.", r[1], ns.MapName(r[4])), buttons = Arrow(r[4], r[5], r[6], r[1] .. " (riding)") }
			end
		end
	end
	return out
end

-- One line for the bar's tooltip, or nil.
function CQ.Line()
	local list = CQ.Waiting()
	if #list == 0 then return nil end
	return "Class quest: " .. CQ.Describe(list[#list])
end
