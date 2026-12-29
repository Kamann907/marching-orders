-- Marching Orders: what the game itself says about its dungeons and raids, once per game version
-- . The group finder's list has names, levels and group sizes; the dungeon journal, if Forever has one, has the
-- bosses and their loot. The review checks Data/Dungeons.lua against it, and sees whether "loot for you" can come from the
-- game instead of a list of ours. Only for testers; kept with the account (MarchingOrdersDB.dungeonScan).
local _, ns = ...
local U = ns.Util

local Scan = {}
ns.DungeonScan = Scan

local function Text(v) return v == nil and "" or U.SafeString(v) or (U.AreNumbers(v) and tostring(v)) or type(v) == "boolean" and tostring(v) or "?" end

-- "id|category|name|min|max|min suggested|max suggested|players|map"
function Scan.Finder()
	local L = C_LFGList
	if not (L and L.GetAvailableCategories and L.GetAvailableActivities and L.GetActivityInfoTable) then return "no call" end
	local out = {}
	for _, category in ipairs(L.GetAvailableCategories() or {}) do
		for _, id in ipairs(L.GetAvailableActivities(category) or {}) do
			local a = L.GetActivityInfoTable(id)
			if type(a) == "table" and #out < 300 then
				out[#out + 1] = table.concat({ Text(id), Text(category), Text(a.fullName), Text(a.minLevel), Text(a.maxLevel), Text(a.minLevelSuggestion), Text(a.maxLevelSuggestion), Text(a.maxNumPlayers), Text(a.mapID) }, "|")
			end
		end
	end
	return out
end

-- The first tier in full ("id|raid|name|boss, boss, ..."), the others by name, and a taste of the loot.
function Scan.Journal()
	if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex and EJ_GetEncounterInfoByIndex) then return "no call" end
	if EncounterJournal and EncounterJournal.IsShown and EncounterJournal:IsShown() then return "open" end
	local out = { off = GameRulesUtil and GameRulesUtil.EJIsDisabled and tostring(GameRulesUtil.EJIsDisabled()) or "?", tiers = {} }
	local before = EJ_GetCurrentTier and EJ_GetCurrentTier()
	for t = 1, math.min(EJ_GetNumTiers() or 0, 16) do out.tiers[t] = Text((EJ_GetTierInfo and EJ_GetTierInfo(t))) end
	if out.tiers[1] then pcall(EJ_SelectTier, 1) end -- (Dec 23: Forever's journal says "Invalid index 1": it may have none)
	local first
	for _, raid in ipairs({ false, true }) do
		for i = 1, 60 do
			local id, name = EJ_GetInstanceByIndex(i, raid)
			if not id then break end
			first = first or id
			local bosses = {}
			for e = 1, 30 do
				local boss = EJ_GetEncounterInfoByIndex(e, id)
				if not boss then break end
				bosses[e] = Text(boss)
			end
			out[#out + 1] = table.concat({ Text(id), raid and "raid" or "dungeon", Text(name), table.concat(bosses, ", ") }, "|")
		end
	end
	if first and EJ_SelectInstance and EJ_GetNumLoot and C_EncounterJournal and C_EncounterJournal.GetLootInfoByIndex then
		EJ_SelectInstance(first)
		out.loot = { tostring(EJ_GetNumLoot()) }
		for i = 1, 6 do
			local item = C_EncounterJournal.GetLootInfoByIndex(i)
			if type(item) == "table" then out.loot[#out.loot + 1] = table.concat({ Text(item.itemID), Text(item.name), Text(item.slot), Text(item.encounterID) }, "|") end
		end
	end
	if before and before > 0 then pcall(EJ_SelectTier, before) end
	return out
end

function Scan.Run()
	if not (ns.Tour and ns.Tour.Tester()) then ns.db.dungeonScan = nil return end
	local ok, version, build = pcall(GetBuildInfo)
	build = ok and tostring(version) .. "." .. tostring(build) or "?"
	local saved = ns.db.dungeonScan
	if saved and saved.build == build and saved.level == ns.PlayerLevel() then return end
	if InCombatLockdown and InCombatLockdown() then return ns.After(20, Scan.Run) end
	saved = { build = build, level = ns.PlayerLevel() }
	ns.db.dungeonScan = saved
	for key, read in pairs({ finder = Scan.Finder, journal = Scan.Journal }) do
		local fine, got = pcall(read)
		saved[key] = fine and got or "error: " .. tostring(got)
	end
end

ns:On("MarchingOrders_Ready", function() ns.After(70, function() ns.Safe(Scan.Run) end) end)
