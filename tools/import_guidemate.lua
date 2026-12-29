-- Imports Forever GuideMate's hand-checked leveling chapters (GPL-3.0-or-later,
-- github.com/TylerAkins/forever-guide-mate) into one Marching Orders route per faction.
-- Usage (from the Marching Orders repo):  lua5.1 tools/import_guidemate.lua <guidemate-checkout> <faction>
local root, faction = arg[1], arg[2] or "Alliance"
assert(root, "usage: import_guidemate.lua <guidemate-checkout> <faction>")

-- Chapter order is the GuideMate TOC order (its Casual 1-60 route).
local chapters = {}
for line in io.lines(root .. "/ForeverGuideMate.toc") do
	local path = line:match("^(Guides[/\\]Leveling[/\\][%w%-]+%.lua)")
	if path then
		chapters[#chapters + 1] = path:gsub("\\", "/")
	end
end

local guides = {}
local ns = {}
function ns:RegisterGuide(guide) guides[#guides + 1] = guide end

-- Flatten an "all" condition tree into simple filters; "any" groups are kept as-is (ignored at runtime).
local function Flatten(cond, out)
	if type(cond) ~= "table" then return out end
	for _, c in ipairs(cond.all or {}) do
		if c.faction then out.faction = c.faction end
		if c.race then out.races = type(c.race) == "table" and c.race or { c.race } end
		if c.class then out.classes = type(c.class) == "table" and c.class or { c.class } end
		if c.level and c.level.min then out.levelMin = c.level.min end
		if c.all then Flatten(c, out) end
	end
	return out
end

local function QuestFrom(goal)
	local c = goal.complete or {}
	if c.quest and c.quest.id then return c.quest.id, c.quest.state end
	if c.questObjective and c.questObjective.id then return c.questObjective.id end
	local id = goal.id and goal.id:match("^%a+%-(%d+)%-")
	return tonumber(id)
end

-- Class quest steps reference shared definitions in ClassChains.lua.
assert(loadfile(root .. "/ClassChains.lua"))("ForeverGuideMate", ns)
local function Resolve(goal)
	local shared = goal.classAction and ns.classActions and ns.classActions[goal.classAction]
	if not shared then return goal end
	local merged = {}
	for k, v in pairs(shared) do merged[k] = v end
	for k, v in pairs(goal) do merged[k] = v end
	return merged
end

local steps, skipped = {}, 0
for _, path in ipairs(chapters) do
	local before = #guides
	local chunk = assert(loadfile(root .. "/" .. path))
	chunk("ForeverGuideMate", ns)
	for gi = before + 1, #guides do
		local guide = guides[gi]
		local gcond = Flatten(guide.conditions, {})
		local starters = faction == "Alliance" and { teldrassil = 1, ["elwynn-forest"] = 1, ["dun-morogh"] = 1 }
			or { durotar = 1, mulgore = 1, ["tirisfal-glades"] = 1 }
		local slug = (guide.id or ""):gsub("^leveling%-era%-", "")
		local isFaction = slug:find("^" .. faction:lower() .. "%-") or starters[slug]
		if isFaction then
			for _, rawGoal in ipairs(guide.goals or {}) do
				local goal = Resolve(rawGoal)
				local cond = Flatten(goal.conditions, {})
				if cond.faction and cond.faction ~= faction then
					skipped = skipped + 1
				else
					local route = goal.route or {}
					local dest = route[#route]
					local step = { text = goal.text, races = cond.races, classes = cond.classes, chapter = guide.title,
						chapterMin = gcond.levelMin or 1 }
					local qid, state = QuestFrom(goal)
					if goal.useClientPin == true then step.pin = true end -- author says: trust the game's quest marker
					local c = goal.complete or {}
					if goal.kind == "accept" then
						step.type, step.questID = "accept", qid
						-- Prerequisites: groups of quests; "any" needs one done, "all" needs every one.
						for _, group in ipairs(goal.requiredQuests or {}) do
							if type(group.quests) == "table" and #group.quests > 0 then
								step.needs = step.needs or {}
								step.needs[#step.needs + 1] = { mode = group.mode == "all" and "all" or "any", quests = group.quests }
							end
						end
					elseif goal.kind == "turnin" then
						step.type, step.questID = "turnin", qid
					elseif goal.kind == "objective" or goal.kind == "gossip" then
						step.questID = qid
						if c.questObjective and c.questObjective.index then
							step.type, step.objective = "objective", c.questObjective.index
						else
							step.type = "complete"
						end
					elseif c.level and c.level.min then
						step.type, step.level = "grind", c.level.min
					elseif c.map then
						step.type, step.mapID = "travel", c.map.id or c.map
					elseif goal.kind == "travel" and dest then
						step.type = "goto"
					else
						step.type = "note"
					end
					if step.questID == nil and (step.type == "accept" or step.type == "turnin"
						or step.type == "objective" or step.type == "complete") then
						step.type = "note"
					end
					if dest then
						step.mapID, step.x, step.y, step.npc = dest.mapID, dest.x, dest.y, dest.label
						if #route > 1 then
							step.via = {}
							for i = 1, #route - 1 do
								local p = route[i]
								step.via[#step.via + 1] = { mapID = p.mapID, x = p.x, y = p.y, label = p.label }
							end
						end
					end
					steps[#steps + 1] = step
				end
			end
		end
	end
end

-- Serialize
local function Q(s) return string.format("%q", s):gsub("\\\n", "\\n") end
local function V(v)
	if type(v) == "string" then return Q(v) end
	if type(v) == "number" then
		if v == math.floor(v) then return tostring(v) end
		return (string.format("%.4f", v):gsub("0+$", ""))
	end
	if type(v) == "table" then
		local parts = {}
		if #v > 0 then
			for _, x in ipairs(v) do parts[#parts + 1] = V(x) end
		else
			for _, k in ipairs({ "mapID", "x", "y", "label", "mode", "quests" }) do
				if v[k] ~= nil then parts[#parts + 1] = k .. " = " .. V(v[k]) end
			end
		end
		return "{ " .. table.concat(parts, ", ") .. " }"
	end
	return tostring(v)
end

local KEYS = { "type", "questID", "objective", "level", "text", "npc", "mapID", "x", "y", "via", "races", "classes", "needs", "pin" }
local out = {}
out[#out + 1] = "-- GENERATED by tools/import_guidemate.lua. Do not edit by hand."
out[#out + 1] = "-- Route data from Forever GuideMate by murgy (github.com/TylerAkins/forever-guide-mate), GPL-3.0-or-later."
out[#out + 1] = "local _, ns = ..."
out[#out + 1] = "-- Only the character's own faction route is kept in memory."
out[#out + 1] = string.format('local playerFaction = UnitFactionGroup and UnitFactionGroup("player")')
out[#out + 1] = string.format('if playerFaction and playerFaction ~= "%s" then return end', faction)
out[#out + 1] = ""
out[#out + 1] = "ns.RegisterRoute({"
out[#out + 1] = string.format('\tid = "%s-casual", name = "%s 1-60 (GuideMate)", faction = "%s", minLevel = 1, maxLevel = 60,',
	faction:lower(), faction, faction)
out[#out + 1] = "\tsteps = {"
local lastChapter
for _, s in ipairs(steps) do
	local parts = {}
	if s.chapter ~= lastChapter then
		out[#out + 1] = "\t\t-- " .. s.chapter
		lastChapter = s.chapter
		parts[#parts + 1] = "chapter = " .. V(s.chapter)
		parts[#parts + 1] = "chapterMin = " .. V(s.chapterMin)
	end
	for _, k in ipairs(KEYS) do
		if s[k] ~= nil then parts[#parts + 1] = k .. " = " .. V(s[k]) end
	end
	out[#out + 1] = "\t\t{ " .. table.concat(parts, ", ") .. " },"
end
out[#out + 1] = "\t},"
out[#out + 1] = "})"
local path = "Routes/" .. faction .. "Casual.lua"
local f = assert(io.open(path, "w"))
f:write(table.concat(out, "\n"), "\n")
f:close()
print(string.format("%s: %d steps from %d chapters (%d steps for the other faction skipped)", path, #steps, #chapters, skipped))
