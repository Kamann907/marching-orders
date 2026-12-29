-- Marching Orders: reads the talent trees of all nine classes, once per game version, a class at a time while nothing is going
-- on. It uses the call the game itself uses to show somebody else's build. The review checks every plan's names, ranks and
-- rows against it, so a plan for a class nobody here plays is still right, and does its math with the numbers each rank
-- really has. Only for testers; kept with the account (MarchingOrdersDB.trees).
local _, ns = ...
local U = ns.Util

local Scan = {}
ns.TreeScan = Scan

local CLASSES = { 1, 2, 3, 4, 5, 7, 8, 9, 11 } -- the game's class numbers

local function Build()
	local ok, version, build = pcall(GetBuildInfo)
	return ok and tostring(version) .. "." .. tostring(build) or "?"
end

-- One class: { spec, names = { tree names }, "node|x|y|max|gate|spell|targets|groups|name|entry" , ... }, or nil and why.
function Scan.Read(classID, level)
	local CT, TR = C_ClassTalents, C_Traits
	local view = Constants and Constants.TraitConsts and Constants.TraitConsts.VIEW_TRAIT_CONFIG_ID
	local specOf = GetSpecializationInfoForClassID or (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfoForClassID)
	if not (CT and CT.InitializeViewLoadout and CT.GetTraitTreeForSpec and TR and TR.GetTreeNodes and view and specOf) then return nil, "no view call" end
	local specID = specOf(classID, 1)
	if not U.AreNumbers(specID) then return nil, "no spec" end
	local treeID = CT.GetTraitTreeForSpec(specID)
	if not U.AreNumbers(treeID) then return nil, "no tree for spec " .. specID end
	CT.InitializeViewLoadout(specID, level or 60)
	local spellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local out = { spec = specID, tree = treeID, names = {} }
	for i, info in ipairs(TR.GetGroupDisplayInfoByTreeID and TR.GetGroupDisplayInfoByTreeID(treeID) or {}) do out.names[i] = tostring(info.groupID) .. "=" .. (U.SafeString(info.displayName) or "") end
	for _, nodeID in ipairs(TR.GetTreeNodes(treeID) or {}) do
		local node = TR.GetNodeInfo(view, nodeID)
		local entryID = node and node.entryIDs and node.entryIDs[1]
		local entry = entryID and TR.GetEntryInfo(view, entryID)
		local def = entry and entry.definitionID and TR.GetDefinitionInfo(entry.definitionID)
		local name = def and (U.SafeString(def.overrideName) or (def.spellID and U.SafeString((spellName(def.spellID)))))
		if name then
			local to = {}
			for _, e in ipairs(node.visibleEdges or {}) do to[#to + 1] = e.targetNode end
			out[#out + 1] = table.concat({ nodeID, node.posX or 0, node.posY or 0, node.maxRanks or 1, ns.Talents.Gate(TR, view, node) or "", def.spellID or "", table.concat(to, ","), table.concat(node.groupIDs or {}, ","), name, entryID }, "|")
		end
	end
	if #out == 0 then return nil, "no nodes in tree " .. treeID end
	return out
end

-- What the first and the last rank of each talent do, in the game's words (the text loads a moment after the first ask).
local function Describe(class)
	class.say = class.say or {}
	for _, line in ipairs(class) do
		local max, name, entry = select(4, strsplit("|", line)), select(9, strsplit("|", line))
		max, entry = tonumber((max)), tonumber((entry))
		local last = max and ns.Talents.Words(entry, max)
		if last then class.say[name] = { last:sub(1, 300), max > 1 and (ns.Talents.Words(entry, 1) or ""):sub(1, 300) or nil } end
	end
end
Scan.Describe = Describe

local running
function Scan.Run()
	if running then return end
	if not (ns.Tour and ns.Tour.Tester()) then ns.db.trees = nil return end
	local build = Build()
	local saved = ns.db.trees
	if saved and saved.build == build and saved.done and saved.format == 2 then return end
	running = true
	saved = { build = build, format = 2, classes = {}, by = select(2, UnitClass("player")) }
	ns.db.trees = saved
	local has = C_ClassTalents and C_ClassTalents.GetHasStarterBuild
	saved.starter = has and tostring(select(2, pcall(has))) or "none"
	local i = 0
	local function Next()
		if InCombatLockdown and InCombatLockdown() then return ns.After(15, Next) end
		i = i + 1
		local id = CLASSES[i]
		if not id then
			saved.done, running = true, nil
			return
		end
		local ok, class, why = pcall(Scan.Read, id)
		saved.classes[id] = ok and class or tostring(ok and why or class)
		if ok and class then
			ns.Safe(Describe, class)
			ns.After(4, function() ns.Safe(Describe, class) end)
		end
		ns.After(1, Next)
	end
	Next()
end

ns:On("MarchingOrders_Ready", function() ns.After(45, function() ns.Safe(Scan.Run) end) end)
