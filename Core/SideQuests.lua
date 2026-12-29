-- Marching Orders: side quests. Quests in your log that the route doesn't know about (new Forever quests,
-- things you picked up along the way). When one is ready to hand in, Questie's database says who
-- takes it and where they stand, and the step box and map show it next to the route.
local _, ns = ...

local Side = {}
ns.Side = Side

local list, builtAt = {}, -100
local REFRESH = 3 -- seconds

local function OffRoute(questID)
	return not (ns.Route.WantsTurnin(questID) or ns.Route.WantsAccept(questID))
end

-- Ready-to-hand-in quests that aren't on the route, nearest first.
function Side.Ready()
	local now = GetTime()
	if now - builtAt < REFRESH then
		return list
	end
	builtAt = now
	list = {}
	if not (ns.QDB and ns.QDB.Available() and C_QuestLog and C_QuestLog.GetNumQuestLogEntries) then
		return list
	end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		local id = info and not info.isHeader and info.questID
		if type(id) == "number" and id > 0 and ns.QuestReady(id) and OffRoute(id) then
			local p = ns.QDB.TurninPoint(id)
			if p then
				p.questID = id
				p.title = ns.QuestTitle(id) or info.title
				list[#list + 1] = p
			end
		end
	end
	table.sort(list, function(a, b)
		return (a.yards or math.huge) < (b.yards or math.huge)
	end)
	return list
end

function Side.Invalidate()
	builtAt = -100
end

-- One line for the step box: "Also ready: The Goddess Provides  ·  Shanda  ·  120 yd"
function Side.Line()
	local s = Side.Ready()[1]
	if not s then
		return nil
	end
	local parts = { "|cff66ccffAlso ready:|r " .. (s.title or "a quest") }
	if s.npc then
		parts[#parts + 1] = s.npc
	end
	parts[#parts + 1] = s.yards and ns.Util.FormatDistance(s.yards) or ns.MapName(s.mapID)
	local more = #Side.Ready() - 1
	return table.concat(parts, "  ·  ") .. (more > 0 and string.format("  (+%d more)", more) or "")
end

ns:On("MarchingOrders_QuestsChanged", Side.Invalidate)
ns:On("QUEST_LOG_UPDATE", Side.Invalidate)
