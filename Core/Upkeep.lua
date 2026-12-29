-- Marching Orders: everyday upkeep a leveling guide doesn't do.
--  * Quest log: warns before the 40-quest log fills, and names gray quests worth dropping.
--  * Ammo: learns how many arrows a fight costs you and forecasts fights left; warns when your
--    ammo doesn't fit your weapon (arrows for bows and crossbows, bullets for guns).
--  * Rest: what logging out here would give you by tomorrow, and whether the Camp Tent is ready.
-- Nothing here runs in combat.
local _, ns = ...
local U = ns.Util

local Upkeep = {}
ns.Upkeep = Upkeep

local function Num(v)
	return U.AreNumbers(v) and v or nil
end

------------------------------------------------------------------------
-- Quest log
------------------------------------------------------------------------
local LOG_MAX, LOG_WARN = 40, 36

-- Highest quest level that's gray at your level, the way the game colors quests. (On Forever those still pay half: Quests.Share.)
function Upkeep.GrayAt(level)
	local QL = C_QuestLog
	if QL and QL.GetTrivialRange then
		local ok, range = pcall(QL.GetTrivialRange)
		if ok and Num(range) then return level - range - 1 end
	end
	if GetQuestGreenRange then
		local ok, range = pcall(GetQuestGreenRange)
		if ok and Num(range) then return level - range - 1 end
	end
	if level <= 5 then return 0 end
	if level < 40 then return level - math.floor(level / 10) - 5 end
	return level - math.floor(level / 5) - 1
end

-- Quests in the log: { count, gray = { {id, title, level} }, elite = n }.
function Upkeep.QuestLog()
	local QL = C_QuestLog
	local out = { count = 0, gray = {}, elite = 0 }
	if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return out end
	local ok, n = pcall(QL.GetNumQuestLogEntries)
	local grayAt = Upkeep.GrayAt(ns.PlayerLevel())
	for i = 1, (ok and Num(n)) or 0 do
		local okI, info = pcall(QL.GetInfo, i)
		if okI and info and not info.isHeader and not info.isHidden and info.questID then
			out.count = out.count + 1
			local level = Num(info.level)
			local done = ns.QuestReady(info.questID)
			if level and level > 0 and level <= grayAt and not done then
				out.gray[#out.gray + 1] = { id = info.questID, title = U.SafeString(info.title) or ns.QuestTitle(info.questID), level = level }
			end
			if QL.IsEliteQuest then
				local okE, elite = pcall(QL.IsEliteQuest, info.questID)
				if okE and elite == true then out.elite = out.elite + 1 end
			end
		end
	end
	table.sort(out.gray, function(a, b) return a.level < b.level end)
	return out
end

function Upkeep.QuestLine()
	local log = Upkeep.QuestLog()
	if log.count < LOG_WARN then return nil, log end
	local line = string.format("Quest log %d/%d.", log.count, LOG_MAX)
	if #log.gray > 0 then
		local names = {}
		for i = 1, math.min(3, #log.gray) do
			names[#names + 1] = string.format("%s (%d)", log.gray[i].title, log.gray[i].level)
		end
		line = line .. " The lowest, first to drop: " .. table.concat(names, ", ") .. (#log.gray > 3 and ", ..." or "") .. "."
	else
		line = line .. " Hand some in before you pick up more."
	end
	return line, log
end

local questWarnedAt = -600
ns:On("QUEST_ACCEPTED", function()
	ns.After(1, function()
		if not ns.db.options.upkeep then return end
		local line, log = Upkeep.QuestLine()
		if line and (log.count >= LOG_MAX - 1 or GetTime() - questWarnedAt > 600) then
			questWarnedAt = GetTime()
			ns.Notify(string.format("Quest log %d of %d", log.count, LOG_MAX), line:gsub("^Quest log %d+/%d+%. ", "") .. " Click: which ones can go.", "Interface\\Icons\\INV_Misc_Note_01", "cleanup")
		end
	end)
end)

------------------------------------------------------------------------
-- Ammo
------------------------------------------------------------------------
-- Weapon subclasses (item class 2): 2 bow, 3 gun, 18 crossbow. Ammo (class 6): 2 arrow, 3 bullet.
local AMMO_FOR = { [2] = 2, [18] = 2, [3] = 3 }
local AMMO_NAME = { [2] = "arrows", [3] = "bullets" }
local WEAPON_NAME = { [2] = "bow", [3] = "gun", [18] = "crossbow" }

local function Instant(id)
	local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if not (f and id) then return nil end
	local ok, _, _, _, _, _, classID, subID = pcall(f, id)
	if ok then return classID, subID end
end

-- The ammo kind your ranged weapon needs (2 arrows, 3 bullets) and the weapon's subclass.
function Upkeep.AmmoKind()
	local slot = INVSLOT_RANGED or 18
	local id = GetInventoryItemID and Num(GetInventoryItemID("player", slot))
	local classID, sub = Instant(id)
	if classID == 2 and AMMO_FOR[sub] then return AMMO_FOR[sub], sub end
	return nil
end

-- Ammo you carry that fits your weapon, and ammo that doesn't.
function Upkeep.AmmoFit()
	local need = Upkeep.AmmoKind()
	if not need then return nil end
	local fits, wrong = 0, 0
	for id, count in pairs(ns.Helpers.BagCounts()) do
		local classID, sub = Instant(id)
		if classID == 6 then
			if sub == need then fits = fits + count else wrong = wrong + count end
		end
	end
	return fits, wrong, need
end

function Upkeep.MismatchLine()
	local fits, wrong, need = Upkeep.AmmoFit()
	if not fits or fits > 0 or wrong == 0 then return nil end
	local _, sub = Upkeep.AmmoKind()
	return string.format("Your %s needs %s, and you only carry the other kind. Buy %s before you leave town.",
		WEAPON_NAME[sub] or "weapon", AMMO_NAME[need], AMMO_NAME[need])
end

-- Arrows a fight costs you, learned as you play (a slow moving average).
local fightStartAmmo
ns:On("PLAYER_REGEN_DISABLED", function()
	fightStartAmmo = ns.char.usesAmmo and ns.Helpers.AmmoCount() or nil
end)
ns:On("PLAYER_REGEN_ENABLED", function()
	if not fightStartAmmo then return end
	local used = fightStartAmmo - ns.Helpers.AmmoCount()
	fightStartAmmo = nil
	if used <= 0 or used > 200 then return end -- nothing shot, or bought/swapped mid-fight
	local avg = ns.char.ammoPerFight
	ns.char.ammoPerFight = avg and (avg * 0.9 + used * 0.1) or used
end)

-- About how many fights your ammo lasts, or nil before Marching Orders has learned your rate.
function Upkeep.FightsLeft()
	local per = ns.char.ammoPerFight
	if not (per and per > 0) then return nil end
	return math.floor(ns.Helpers.AmmoCount() / per)
end

------------------------------------------------------------------------
-- Rest
------------------------------------------------------------------------
-- "Log out here: about 46% of a level rested by tomorrow" (8 hours away).
function Upkeep.RestLine(hours)
	hours = hours or 8
	local resting = IsResting and IsResting()
	local after, maxXP = ns.Session.RestedAfter(hours, resting)
	if not after then return nil end
	local pct = math.floor(after / maxXP * 100)
	local where = resting and "Log out here (inn or city)" or "Log out here (outdoors, a quarter of the inn rate)"
	return string.format("%s: about %d%% of a level rested after %d hours.", where, pct, hours)
end

function Upkeep.TentLine()
	if not (ns.Boosts and ns.Boosts.FindItem and ns.Boosts.FindItem("Camp Tent")) then return nil end
	if ns.Boosts.TentWorthIt() then
		return "Camp Tent is ready: set it up at a campfire for 5% of a level rested."
	end
	return nil
end
