-- Marching Orders: where your XP comes from, what's waiting in your quest log, whether a dungeon is worth it,
-- bag pressure, close calls and buff reminders. Everything reads out of combat.
local _, ns = ...
local U = ns.Util

local Insight = {}
ns.Insight = Insight

local function Num(v)
	return U.AreNumbers(v) and v or nil
end

------------------------------------------------------------------------
-- XP by source: quests (the turn-in event says how much), kills (XP gained in or right after a
-- fight), everything else (discovery, other).
------------------------------------------------------------------------
local src = { quest = 0, kill = 0, other = 0 }
local sessionStart
local lastXP, lastMax, lastLevel
local questXPPending, questAt, combatUntil = 0, -100, 0

ns:On("QUEST_TURNED_IN", function(_, xp)
	xp = Num(xp)
	if xp and xp > 0 then
		if GetTime() - questAt > 5 then questXPPending = 0 end -- an old turn-in that never showed as XP
		questXPPending, questAt = questXPPending + xp, GetTime()
	end
end)
ns:On("PLAYER_REGEN_DISABLED", function() combatUntil = math.huge end)
ns:On("PLAYER_REGEN_ENABLED", function() combatUntil = GetTime() + 3 end)

ns:On("PLAYER_XP_UPDATE", function(unit)
	if unit ~= "player" then return end
	local xp, maxXP = Num(UnitXP("player")), Num(UnitXPMax("player"))
	local level = ns.PlayerLevel()
	if not (xp and maxXP) then return end
	if lastXP then
		local gained = 0
		if level > lastLevel then gained = (lastMax - lastXP) + xp
		elseif xp > lastXP then gained = xp - lastXP end
		if gained > 0 then
			if GetTime() - questAt > 5 then questXPPending = 0 end
			local q = math.min(questXPPending, gained)
			src.quest, questXPPending = src.quest + q, questXPPending - q
			local rest = gained - q
			if rest > 0 then
				if GetTime() <= combatUntil then src.kill = src.kill + rest else src.other = src.other + rest end
			end
		end
	end
	lastXP, lastMax, lastLevel = xp, maxXP, level
end)

ns:On("MarchingOrders_Ready", function()
	sessionStart = GetTime()
	lastXP, lastMax, lastLevel = Num(UnitXP("player")), Num(UnitXPMax("player")), ns.PlayerLevel()
end)

-- This session's XP split: { quest, kill, other, total, perHour = {quest, kill, other} }.
function Insight.Sources()
	local total = src.quest + src.kill + src.other
	local hours = sessionStart and (GetTime() - sessionStart) / 3600 or 0
	local out = { quest = src.quest, kill = src.kill, other = src.other, total = total }
	if hours >= 1 / 30 and total > 0 then
		out.perHour = { quest = src.quest / hours, kill = src.kill / hours, other = src.other / hours, total = total / hours }
	end
	return out
end
function Insight.ResetSources() src.quest, src.kill, src.other, questXPPending = 0, 0, 0, 0 end

function Insight.SourcesLine()
	local s = Insight.Sources()
	if s.total <= 0 then return nil end
	local function Pct(v) return math.floor(v / s.total * 100 + 0.5) end
	local line = string.format("XP this session: %d%% quests, %d%% kills", Pct(s.quest), Pct(s.kill))
	if s.other > 0 then line = line .. string.format(", %d%% other", Pct(s.other)) end
	if s.perHour then line = line .. string.format(" (%s XP/hr)", U.FormatNumber(s.perHour.total)) end
	return line .. "."
end

------------------------------------------------------------------------
-- XP waiting in the quest log
------------------------------------------------------------------------
-- XP a quest gives at your level, from the game when it says, else Marching Orders' quest data
-- less for quests far below you.
function Insight.QuestXP(questID, questLevel)
	if GetQuestLogRewardXP then
		local ok, xp = pcall(GetQuestLogRewardXP, questID)
		if ok and Num(xp) and xp > 0 then return xp end
	end
	local info = ns.QuestXP and ns.QuestXP[questID]
	if not info then return nil end
	local base, qLevel = info[1], questLevel or info[2]
	return math.floor(base * ns.Quests.Share(ns.PlayerLevel() - (qLevel or ns.PlayerLevel())) / 5 + 0.5) * 5
end

-- { ready = xp in quests ready to hand in, open = xp in the rest, readyCount, dungeon = { {title, xp} } }
function Insight.QuestLogXP()
	local QL = C_QuestLog
	local out = { ready = 0, open = 0, readyCount = 0, dungeon = {} }
	if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return out end
	local ok, n = pcall(QL.GetNumQuestLogEntries)
	local header -- the quest log groups dungeon quests under the dungeon's name
	for i = 1, (ok and Num(n)) or 0 do
		local okI, info = pcall(QL.GetInfo, i)
		if okI and info and info.isHeader then
			header = U.SafeString(info.title)
		elseif okI and info and info.questID then
			local xp = Insight.QuestXP(info.questID, Num(info.level)) or 0
			if ns.QuestReady(info.questID) then
				out.ready, out.readyCount = out.ready + xp, out.readyCount + 1
			else
				out.open = out.open + xp
			end
			if QL.GetQuestTagInfo then
				local okT, tag = pcall(QL.GetQuestTagInfo, info.questID)
				if okT and type(tag) == "table" and (tag.tagID == 81 or tag.tagName == "Dungeon") then
					out.dungeon[#out.dungeon + 1] = { title = U.SafeString(info.title) or ns.QuestTitle(info.questID), xp = xp,
						dungeon = Insight.DungeonNamed(header) }
				end
			end
		end
	end
	return out
end

function Insight.QuestLogLine()
	local q = Insight.QuestLogXP()
	local maxXP = Num(UnitXPMax("player")) or 0
	if maxXP <= 0 or (q.ready + q.open) <= 0 then return nil end
	local function Pct(v) return math.floor(v / maxXP * 100 + 0.5) end
	if q.ready > 0 then
		return string.format("Quest log: %s XP ready to hand in (%d%% of a level, %d quest%s), %s more in open quests.",
			U.FormatNumber(q.ready), Pct(q.ready), q.readyCount, q.readyCount == 1 and "" or "s", U.FormatNumber(q.open))
	end
	return string.format("Quest log: about %s XP in open quests (%d%% of a level).", U.FormatNumber(q.open), Pct(q.open))
end

------------------------------------------------------------------------
-- Is a dungeon worth it right now?
------------------------------------------------------------------------
-- The dungeon a quest log header names ("Scarlet Monastery", "Gnomeregan"), or nil.
function Insight.DungeonNamed(header)
	if not header then return nil end
	for _, d in ipairs(ns.Dungeons or {}) do
		if header == d[1] or header:find(d[1], 1, true) then return d[1] end
	end
end

function Insight.DungeonLine()
	local list = ns.Deaths.Dungeons()
	if #list == 0 then return nil end
	local q = Insight.QuestLogXP()
	local maxXP = Num(UnitXPMax("player")) or 0
	local held, xp = #q.dungeon, 0
	for _, d in ipairs(q.dungeon) do xp = xp + d.xp end
	local names = {}
	for i = 1, math.min(2, #list) do names[#names + 1] = list[i][1] end
	if held == 0 then
		return string.format("Dungeons in range (%s). No dungeon quests in your log: pick them up first or it's mostly kill XP.",
			table.concat(names, ", "))
	end
	-- Name the dungeons the quests are for, most quests first; the in-range list fills in the rest.
	local count, order = {}, {}
	for _, d in ipairs(q.dungeon) do
		if d.dungeon then
			if not count[d.dungeon] then order[#order + 1] = d.dungeon end
			count[d.dungeon] = (count[d.dungeon] or 0) + 1
		end
	end
	table.sort(order, function(a, b) return count[a] > count[b] end)
	local pct = maxXP > 0 and math.floor(xp / maxXP * 100 + 0.5) or 0
	local line = string.format("Dungeon worth it: you hold %d dungeon quest%s worth about %d%% of a level, plus dungeon mobs give 50%% more XP.",
		held, held == 1 and "" or "s", pct)
	if #order > 0 then
		local parts = {}
		for _, name in ipairs(order) do parts[#parts + 1] = string.format("%s (%d)", name, count[name]) end
		local inRange = {}
		for _, d in ipairs(list) do inRange[d[1]] = true end
		local best = list[1][1]
		line = line .. " Quests for: " .. table.concat(parts, ", ") .. "."
		if not inRange[order[1]] then
			line = line .. " Best fit for your level: " .. best .. "."
		end
		return line
	end
	return line .. " In range: " .. table.concat(names, ", ") .. "."
end

------------------------------------------------------------------------
-- Bags
------------------------------------------------------------------------
function Insight.FreeSlots()
	local C = C_Container or {}
	local free, total = 0, 0
	local numFree = C.GetContainerNumFreeSlots or GetContainerNumFreeSlots
	local numSlots = C.GetContainerNumSlots or GetContainerNumSlots
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		if numFree then
			local ok, n = pcall(numFree, bag)
			free = free + ((ok and Num(n)) or 0)
		end
		if numSlots then
			local ok, n = pcall(numSlots, bag)
			total = total + ((ok and Num(n)) or 0)
		end
	end
	return free, total
end

-- Cheapest things to drop or sell when bags fill: gray items first, then the lowest vendor value.
-- Never quest items, never ammo, never food your pet eats, never bandages or potions.
function Insight.DropCandidates(limit)
	limit = limit or 3
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local keep = {}
	for _, e in ipairs(ns.Potions or {}) do keep[e[1]] = true end
	for _, id in ipairs(ns.Bandages or {}) do keep[id] = true end
	for id in pairs(ns.char.petEats or {}) do keep[id] = true end
	local list = {}
	if not info then return list end
	for id, count in pairs(ns.Helpers.BagCounts()) do
		local classID = instant and select(6, instant(id))
		if not keep[id] and classID ~= 12 and classID ~= 6 and classID ~= 5 then -- quest items, ammo, reagents
			local name, _, quality, _, _, _, _, _, _, _, price = info(id)
			-- Things a vendor won't buy (Hearthstone, Soul Shards, Healthstones, keys) are never "cheap to drop".
			if type(name) == "string" and (Num(price) or 0) > 0 then
				list[#list + 1] = { id = id, name = name, count = count, value = (Num(price) or 0) * count, gray = quality == 0 }
			end
		end
	end
	table.sort(list, function(a, b)
		if a.gray ~= b.gray then return a.gray end
		return a.value < b.value
	end)
	local out = {}
	for i = 1, math.min(limit, #list) do out[i] = list[i] end
	return out
end

function Insight.BagLine()
	local free, total = Insight.FreeSlots()
	if total == 0 or free > 5 then return nil, free end
	local names = {}
	for _, it in ipairs(Insight.DropCandidates(3)) do
		names[#names + 1] = string.format("%s%s (%s)", it.name, it.count > 1 and (" x" .. it.count) or "", ns.Helpers.Money(it.value))
	end
	local line = string.format("%d bag slot%s free.", free, free == 1 and "" or "s")
	if #names > 0 then line = line .. " Cheapest to sell or drop: " .. table.concat(names, ", ") .. "." end
	return line, free
end

------------------------------------------------------------------------
-- Close calls: a fight that nearly killed you. Forever hides your health, so the main
-- signal is what you did about it: a healing potion, a Healthstone, Death Coil, Lay on Hands, Divine Shield,
-- Frenzied Regeneration or Barkskin in
-- combat. Where health is readable, ending a fight under a quarter health counts too.
------------------------------------------------------------------------
local CLOSE = 0.25
local POTION_SPELLS = { [439] = true, [440] = true, [441] = true, [2024] = true, [4042] = true, [17534] = true }
local EMERGENCY = { ["Lay on Hands"] = true, ["Divine Shield"] = true, ["Divine Protection"] = true, ["Death Coil"] = true,
	["Frenzied Regeneration"] = true, ["Barkskin"] = true }
local flagged = false -- one close call per fight

local function Remember(why, pct)
	if flagged then return end
	flagged = true
	local mapID, x, y = ns.GetPlayerMapPos()
	ns.char.closeCalls = ns.char.closeCalls or {}
	local list = ns.char.closeCalls
	local foe = ns.Deaths.LastFoe and ns.Deaths.LastFoe()
	list[#list + 1] = { m = mapID, x = x, y = y, l = ns.PlayerLevel(), t = time(), hp = pct, why = why,
		by = foe and foe.name, bl = foe and foe.level }
	while #list > 40 do table.remove(list, 1) end
end
Insight.RememberCloseCall = Remember

function Insight.EmergencySpell(spellID)
	if not U.AreNumbers(spellID) then return nil end
	if POTION_SPELLS[spellID] then return "healing potion" end
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ok, name = pcall(nameOf, spellID)
	name = ok and U.SafeString(name) or nil
	if not name then return nil end
	if name:find("Healing Potion") then return "healing potion" end
	if name:find("Healthstone") and not name:find("Create") then return "Healthstone" end
	if EMERGENCY[name] then return name end
	return nil
end

ns:On("PLAYER_REGEN_DISABLED", function() flagged = false end)

ns:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
	if unit ~= "player" or not ns.char then return end
	-- Count what the game lets us read, so the next review can tell whether this signal works on Forever.
	local check = ns.char.castCheck or { seen = 0, readable = 0 }
	ns.char.castCheck = check
	check.seen = check.seen + 1
	if U.AreNumbers(spellID) then
		check.readable = check.readable + 1
		-- Which spells you actually press (for the review: do the macros and Drain Soul get used?).
		local by = check.by or {}
		check.by = by
		if by[spellID] then
			by[spellID] = by[spellID] + 1
		else
			local n = 0
			for _ in pairs(by) do n = n + 1 end
			if n < 150 then by[spellID] = 1 end
		end
	end
	local inCombat = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown())
	if not inCombat then return end
	local why = Insight.EmergencySpell(spellID)
	if why then Remember(why) end
end)

ns:On("PLAYER_REGEN_ENABLED", function()
	ns.After(0.5, function()
		if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
		if not (UnitHealth and UnitHealthMax) then return end
		if not U.AreNumbers(UnitHealth("player")) then return end -- Forever keeps health secret here
		local hp, maxHp = Num(UnitHealth("player")), Num(UnitHealthMax("player"))
		if not (hp and maxHp and maxHp > 0) or hp / maxHp >= CLOSE then return end
		Remember("low health", math.floor(hp / maxHp * 100))
	end)
end)

function Insight.CloseCallsNear(mapID, x, y, yards)
	local pc, px, py = ns.MapToWorld(mapID, x, y)
	if not pc then return 0 end
	local n, level = 0, ns.PlayerLevel()
	for _, c in ipairs(ns.char.closeCalls or {}) do
		if c.m == mapID and c.x and (c.l or 0) >= level - 2 then
			local cc, cx, cy = ns.MapToWorld(c.m, c.x, c.y)
			if cc == pc and U.Distance(px, py, cx, cy) <= (yards or 120) then n = n + 1 end
		end
	end
	return n
end

------------------------------------------------------------------------
-- Buff reminders (checked out of combat, before a pull)
------------------------------------------------------------------------
local function HasAuraLike(prefix)
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
		if ok and secret then return nil end
	end
	for i = 1, 40 do
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok then return nil end
		if not aura then return false end
		local name = U.SafeString(aura.name)
		if name then
			-- "*Aura" means any buff whose name ends in "Aura" (Devotion Aura, Retribution Aura...)
			if prefix:sub(1, 1) == "*" then
				local suffix = prefix:sub(2)
				if name:sub(-#suffix) == suffix then return true end
			elseif name:sub(1, #prefix) == prefix then
				return true
			end
		end
	end
	return false
end

Insight.HasAura = HasAuraLike

-- { aura name prefix (or "*suffix"), spell that must be known, what to say, spec = only for this plan }
local BUFFS = {
	WARLOCK = { { "Demon ", "Demon Skin", "no Demon Skin" } }, -- "Demon Skin" or "Demon Armor"
	HUNTER = { { "Aspect of", "Aspect of the Hawk", "no Aspect up" } },
	PALADIN = { { "Seal of", "Seal of Righteousness", "no Seal up" }, { "Blessing of", "Blessing of Might", "no Blessing up" },
		{ "*Aura", "Devotion Aura", "no Aura up" },
		{ "Righteous Fury", "Righteous Fury", "no Righteous Fury", spec = "Protection" } },
	DRUID = { { { "Mark of the Wild", "Gift of the Wild" }, "Mark of the Wild", "no Mark of the Wild" }, { "Thorns", "Thorns", "no Thorns" } },
	PRIEST = { { { "Power Word: Fortitude", "Prayer of Fortitude" }, "Power Word: Fortitude", "no Fortitude" }, { "Inner Fire", "Inner Fire", "no Inner Fire" } },
	MAGE = { { { "Arcane Intellect", "Arcane Brilliance" }, "Arcane Intellect", "no Arcane Intellect" }, { { "Frost Armor", "Ice Armor", "Mage Armor" }, "Frost Armor", "no Frost Armor" } },
	WARRIOR = { { "Battle Shout", "Battle Shout", "no Battle Shout" } },
	SHAMAN = { { { "Lightning Shield", "Water Shield" }, "Lightning Shield", "no shield up" } },
}
-- Weapon coatings: { spell that must be known, what to say }
local WEAPON = { SHAMAN = { "Rockbiter Weapon", "no weapon enchant" }, ROGUE = { "Poisons", "no poison on your weapon" } }

function Insight.MissingBuffs()
	local out = {}
	local plan = ns.Talents and ns.Talents.Plan()
	for _, b in ipairs(BUFFS[select(2, UnitClass("player"))] or {}) do
		if (not b.spec or (plan and (plan.base or plan.spec) == b.spec)) and ns.Macros.Knows(b[2]) then
			local has
			for _, name in ipairs(type(b[1]) == "table" and b[1] or { b[1] }) do
				local one = HasAuraLike(name)
				if one == nil then has = nil break end
				has = has or one
			end
			if has == false then out[#out + 1] = b[3] end
		end
	end
	local w = WEAPON[select(2, UnitClass("player"))]
	if w and GetWeaponEnchantInfo and ns.Macros.KnowsSure(w[1]) then
		local ok, main = pcall(GetWeaponEnchantInfo)
		if ok and not (issecretvalue and issecretvalue(main)) and not main then out[#out + 1] = w[2] end
	end
	return out
end
