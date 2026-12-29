-- Marching Orders: Forever's Legacy trees, the second set of talents
-- . Legacy Points are earned account-wide from Legacy Challenges (your first character
-- of each class to reach level 25, 45 and 60, profession milestones, dungeons...) and each character
-- spends up to 16 of them in three trees: Adventure, Resourcefulness and Professions.
-- Marching Orders suggests a leveling build, says when a point is waiting, and counts Talented (class talent
-- points up to 5 levels early) in its talent hints. Nothing here spends points for you.
-- Perks and requirements: Icy Veins' Legacy guide and warcraft.wiki.gg's Legacy Tree page.
-- Leveling build: Method, "The Best Way to Spend Your Legacy Points".
local _, ns = ...
local U = ns.Util

local L = {}
ns.Legacy = L

L.CAP = 16 -- points one character can spend at launch
L.MILESTONES = { 25, 45, 60 } -- class challenges: your first character of each class to reach these

-- perk name -> tree
L.PERKS = {}
for tree, names in pairs({
	Adventure = { "Well Rested", "Thrill of Adventure", "High Alert", "Talented", "Field Guide", "Field Medicine",
		"Frequent Flier" },
	Resourcefulness = { "Gourmand", "The Quick and the Dead", "Reinforce", "For Great Honor", "Permanence", "Diplomat",
		"Reagent Economy" },
	Professions = { "Working Overtime", "Bountiful Harvest", "Bartering", "Performance Bonus", "Master Chef",
		"Dedicated Study", "Luremaster" },
}) do
	for _, n in ipairs(names) do L.PERKS[n] = tree end
end

-- Method's pure leveling build: 16 points. { perk, rank to reach, needs = { perk, rank }, tree = points in the tree }
L.PLAN = {
	source = "Method",
	what = "Thrill of Adventure 5, Well Rested 5, Talented 5, Field Medicine 1",
	order = {
		{ "Thrill of Adventure", 5, why = "health and mana back after each kill: less time eating and drinking" },
		{ "Well Rested", 5, why = "rested XP builds 20% faster and holds 20% more; it also opens Talented" },
		{ "Talented", 5, needs = { "Well Rested", 5 }, tree = 5, why = "class talent points start at level 5 instead of 10: five more talent points while you level" },
		{ "Field Medicine", 1, tree = 5, why = "shorter Recently Bandaged, so you bandage more often" },
	},
}

------------------------------------------------------------------------
-- Reading the trees. Forever's Legacy trees are trait trees like the class talents, each in a config
-- of its own. If the client's IDs for them ever go missing, Marching Orders looks through the trait configs
-- and keeps the ones whose nodes carry Legacy perk names.
------------------------------------------------------------------------
local found -- { { configID, treeID } }
local lookedAt = -100
local function NodeName(TR, configID, nodeID, spellName)
	local node = TR.GetNodeInfo(configID, nodeID)
	local entryID = node and ((node.activeEntry and node.activeEntry.entryID) or (node.entryIDs and node.entryIDs[1]))
	local entry = entryID and TR.GetEntryInfo(configID, entryID)
	local def = entry and entry.definitionID and TR.GetDefinitionInfo(entry.definitionID)
	local name = def and (U.SafeString(def.overrideName) or (def.spellID and U.SafeString((spellName(def.spellID)))))
	local rank = node and (node.currentRank or node.activeRank or node.ranksPurchased)
	return name, U.AreNumbers(rank) and rank or nil
end

-- Perk ranks in one tree, and how many nodes were Legacy perks.
local function ReadTree(TR, configID, treeID)
	local spellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ranks, hits = {}, 0
	local ok = pcall(function()
		for _, nodeID in ipairs(TR.GetTreeNodes(treeID) or {}) do
			local name, rank = NodeName(TR, configID, nodeID, spellName)
			if name and L.PERKS[name] then
				hits = hits + 1
				ranks[name] = math.max(ranks[name] or 0, rank or 0)
			end
		end
	end)
	return ok and ranks or {}, hits
end

local function Candidates(TR)
	local list, seen = {}, {}
	local function Put(id)
		if U.AreNumbers(id) and id > 0 and not seen[id] then seen[id] = true; list[#list + 1] = id end
	end
	if TR.GetConfigsByType then
		for kind = 0, 6 do
			local ok, ids = pcall(TR.GetConfigsByType, kind)
			if ok and type(ids) == "table" then for _, id in ipairs(ids) do Put(id) end end
		end
	end
	if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
		local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
		if ok then Put(id) end
	end
	if TR.GetConfigIDBySystemID then
		for sys = 1, 64 do
			local ok, id = pcall(TR.GetConfigIDBySystemID, sys)
			if ok then Put(id) end
		end
	end
	return list
end

-- The three trees' own IDs, from the client. Each
-- tree keeps its points in a config of its own.
local REAL = { { "LEGACY_TREE_ADVENTURE_ID", "UI-Legacy-Tree-Adventure" }, { "LEGACY_TREE_PROGRESSION_ID", "UI-Legacy-Tree-Progression" },
	{ "LEGACY_TREE_PROFESSIONS_ID", "UI-Legacy-Tree-Professions" } }
local function RealTrees(TR)
	local ids = Constants and Constants.LegacyConsts
	if not (ids and TR.GetConfigIDByTreeID) then return nil end
	local out = {}
	for _, t in ipairs(REAL) do
		local ok, configID = pcall(TR.GetConfigIDByTreeID, ids[t[1]])
		if ok and U.AreNumbers(configID) and configID > 0 then out[#out + 1] = { configID = configID, treeID = ids[t[1]], art = t[2] } end
	end
	return #out > 0 and out or nil
end

-- Where the trees are: { { configID, treeID } }. Looked for once a minute at most until they turn up.
local function Find(TR)
	if found then return found end
	if GetTime() - lookedAt < 60 then return nil end
	lookedAt = GetTime()
	found = RealTrees(TR)
	if found then return found end
	for _, configID in ipairs(Candidates(TR)) do
		local ok, cfg = pcall(TR.GetConfigInfo, configID)
		if ok and type(cfg) == "table" and type(cfg.treeIDs) == "table" then
			local trees = {}
			for _, treeID in ipairs(cfg.treeIDs) do
				-- three or more perk names, so a class talent that shares one name can't pass for it
				local _, hits = ReadTree(TR, configID, treeID)
				if hits >= 3 then trees[#trees + 1] = { configID = configID, treeID = treeID } end
			end
			if #trees > 0 then
				found = trees
				return found
			end
		end
	end
	return nil
end
function L.ResetFind() found, lookedAt = nil, -100 end -- tests

-- What this character has: { ranks = {perk -> rank}, spent, unspent (nil when the game won't say) },
-- or nil when the trees can't be read. Cached for 5 seconds; the ranks are remembered with the character.
local cache, cacheAt = nil, -10
function L.Read()
	if GetTime() - cacheAt < 5 then return cache end
	cacheAt, cache = GetTime(), nil
	local TR = C_Traits
	if not (TR and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo and TR.GetEntryInfo and TR.GetDefinitionInfo) then
		return nil
	end
	local f = Find(TR)
	if not f then return nil end
	local ranks, spent, unspent = {}, 0, nil
	for _, t in ipairs(f) do
		local r = ReadTree(TR, t.configID, t.treeID)
		for name, rank in pairs(r) do
			ranks[name] = math.max(ranks[name] or 0, rank)
		end
		if TR.GetTreeCurrencyInfo and unspent == nil then
			local ok, cur = pcall(TR.GetTreeCurrencyInfo, t.configID, t.treeID, false)
			local q = ok and type(cur) == "table" and cur[1] and cur[1].quantity
			if U.AreNumbers(q) then unspent = q end
		end
	end
	for _, r in pairs(ranks) do spent = spent + r end
	cache = { ranks = ranks, spent = spent, unspent = unspent }
	-- Remembered with the character only when something changed (not a new table every 5 seconds).
	if ns.char and not (ns.char.legacy and ns.char.legacy.spent == spent
		and (ns.char.legacyTalented or 0) == (ranks["Talented"] or 0)) then
		ns.char.legacy = { ranks = ranks, spent = spent, at = time() }
		ns.char.legacyTalented = ranks["Talented"] or 0
	end
	return cache
end
function L.ResetCache() cacheAt = -10 end -- tests

-- Ranks of Talented: class talent points start this many levels before 10.
function L.TalentedRank()
	local r = L.Read()
	if r then return r.ranks["Talented"] or 0 end
	return ns.char and ns.char.legacyTalented or 0
end

-- Frequent Flier: flights are a fifth faster (and half the price).
function L.Quick()
	local ranks = ns.char and ns.char.legacy and ns.char.legacy.ranks
	return ranks and (ranks["Frequent Flier"] or 0) > 0 or false
end

-- The next perk in the leveling build: name, rank to buy, goal, why; nil when the build is done.
function L.Next(ranks)
	ranks = ranks or (L.Read() or {}).ranks or (ns.char and ns.char.legacy and ns.char.legacy.ranks) or {}
	local inTree = {}
	for name, r in pairs(ranks) do
		local tree = L.PERKS[name]
		if tree then inTree[tree] = (inTree[tree] or 0) + r end
	end
	for _, e in ipairs(L.PLAN.order) do
		local have = ranks[e[1]] or 0
		local needOk = not e.needs or (ranks[e.needs[1]] or 0) >= e.needs[2]
		local treeOk = not e.tree or (inTree[L.PERKS[e[1]]] or 0) >= e.tree
		if have < e[2] and needOk and treeOk then
			return e[1], have + 1, e[2], e.why
		end
	end
end

-- Bar piece when a Legacy point is waiting: text, tip; nil otherwise (or when the game won't say).
function L.Segment()
	local r = L.Read()
	if not (r and r.unspent and r.unspent > 0) then return nil end
	local name, rank, goal, why = L.Next(r.ranks)
	local tip = string.format("%d Legacy point%s to spend on this character (Legacy window > Trees).", r.unspent,
		r.unspent == 1 and "" or "s")
	if name then
		tip = tip .. string.format(" Next in the leveling build: %s %d/%d (%s). Build (%s): %s.", name, rank, goal, why,
			L.PLAN.source, L.PLAN.what)
	end
	return "|cffffd100Legacy " .. (name and (name .. " " .. rank .. "/" .. goal) or (r.unspent .. " to spend")) .. "|r", tip
end

-- One line for the tooltip: where this character's Legacy points stand. nil when unreadable.
function L.Line()
	local r = L.Read()
	if not r then return nil end
	local name, rank, goal = L.Next(r.ranks)
	local left = r.unspent and r.unspent > 0 and string.format(", %d to spend", r.unspent) or ""
	return string.format("Legacy: %d of %d points spent%s.%s", r.spent, L.CAP, left,
		name and string.format(" Next for leveling: %s %d/%d.", name, rank, goal) or "")
end

-- The class challenge you just hit, for the level card: text or nil. Marching Orders remembers which
-- milestones it has seen per class on this account (a second hunter to 25 earns nothing).
function L.MilestoneLine(level)
	local hit
	for _, m in ipairs(L.MILESTONES) do if m == level then hit = m end end
	if not hit or not ns.db then return nil end
	local class, className = select(2, UnitClass("player")), UnitClass("player")
	ns.db.legacySeen = ns.db.legacySeen or {}
	local seen = ns.db.legacySeen[class] or 0
	if seen >= hit then return nil end
	ns.db.legacySeen[class] = hit
	return string.format("Legacy challenge: the first %s on your account to reach %d earns a Legacy Point. "
		.. "Spend it in the Legacy window (Trees); the leveling build is %s.", className or "character", hit, L.PLAN.what)
end

-- Remember milestones characters already passed, so the card never claims one that's long done.
function L.NoteLevel(level)
	if not (ns.db and U.AreNumbers(level)) then return end
	local class = select(2, UnitClass("player"))
	ns.db.legacySeen = ns.db.legacySeen or {}
	local best = ns.db.legacySeen[class] or 0
	for _, m in ipairs(L.MILESTONES) do
		if level > m and m > best then best = m end
	end
	ns.db.legacySeen[class] = best
end

-- For the menu: what to take and why.
function L.Report()
	local r = L.Read()
	ns.Print("Legacy leveling build (%s): %s. Up to %d points per character; Legacy window > Trees.", L.PLAN.source,
		L.PLAN.what, L.CAP)
	if r then
		ns.Print(L.Line())
	else
		local name, rank, goal, why = L.Next()
		if name then ns.Print("Start with %s %d/%d: %s.", name, rank, goal, why) end
	end
	local pts = L.AccountPoints()
	if pts then ns.Print("Legacy Points earned on your account: %d.", pts) end
end

-- Legacy Points your account has earned: the client's own call from 1.60.2 on, before that the level of
-- the reward track behind it.
function L.AccountPoints()
	local ok, n
	if C_LegacySystem and C_LegacySystem.GetCurrentLegacyPoints then
		ok, n = pcall(C_LegacySystem.GetCurrentLegacyPoints)
	elseif C_MajorFactions and C_MajorFactions.GetCurrentRenownLevel and Constants and Constants.LegacyConsts then
		ok, n = pcall(C_MajorFactions.GetCurrentRenownLevel, Constants.LegacyConsts.LEGACY_REWARD_TRACK_FACTION_ID)
	end
	return ok and U.AreNumbers(n) and n or nil
end

-- For the review: what the game showed about the Legacy system.
function L.Diagnose(d)
	local r = L.Read()
	d.legacyRead = r and "trees" or "not found"
	if r then
		local parts = {}
		for name, rank in pairs(r.ranks) do if rank > 0 then parts[#parts + 1] = name .. " " .. rank end end
		table.sort(parts)
		d.legacyRanks = table.concat(parts, ", ")
		d.legacyUnspent = r.unspent
		local where = {}
		for _, t in ipairs(found or {}) do where[#where + 1] = t.treeID .. "@" .. t.configID end
		d.legacyWhere = table.concat(where, " ")
	end
	d.legacyPoints = L.AccountPoints()
	if type(C_LegacySystem) == "table" then
		local keys = {}
		for k in pairs(C_LegacySystem) do if type(k) == "string" then keys[#keys + 1] = k end end
		table.sort(keys)
		d.legacyApi = table.concat(keys, " "):sub(1, 800)
	end
	if C_Traits and C_Traits.GetConfigsByType then
		local kinds = {}
		for kind = 0, 6 do
			local ok, ids = pcall(C_Traits.GetConfigsByType, kind)
			if ok and type(ids) == "table" and #ids > 0 then kinds[#kinds + 1] = kind .. ":" .. #ids end
		end
		d.traitConfigs = table.concat(kinds, " ")
	end
end

ns:On("PLAYER_LEVEL_UP", function(level) L.NoteLevel((tonumber(level) or 0) - 1) end)
ns:On("MarchingOrders_Ready", function() L.NoteLevel(ns.PlayerLevel()) end)
