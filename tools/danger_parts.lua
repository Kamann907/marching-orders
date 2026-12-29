-- For tools/gen_danger.py: every objective of one side and every place it's at. usage: lua5.1 tools/danger_parts.lua Alliance <repo>
-- prints: quest <tab> objective <tab> kind <tab> creature numbers <tab> map,x,y;map,x,y...
local side, repo = ...
UnitFactionGroup = function() return side, side end
local ns = { On = function() end, OnQuest = function() end }
ns.Util = { AreNumbers = function(...) for _, v in ipairs({ ... }) do if type(v) ~= "number" then return false end end return true end }
assert(loadfile(repo .. "/Data/" .. (side == "Horde" and "QuestsHorde" or "Quests") .. ".lua"))("Marching Orders", ns)
assert(loadfile(repo .. "/Core/Quests.lua"))("Marching Orders", ns)
local ids = {}
for id in pairs(ns.QuestLines) do ids[#ids + 1] = id end
table.sort(ids)
for _, id in ipairs(ids) do
	local q = ns.Quests.Get(id)
	for n, part in ipairs(q.parts) do
		local at, who = {}, {}
		local places = ns.Quests.Places(part)
		if #places == 0 then places = part.spots end
		for _, p in ipairs(places) do at[#at + 1] = string.format("%d,%.4f,%.4f", p.m, p.x, p.y) end
		for _, m in ipairs(part.mobs or {}) do if m[2] then who[#who + 1] = m[2] end end
		print(id .. "\t" .. n .. "\t" .. part.kind .. "\t" .. table.concat(who, ",") .. "\t" .. table.concat(at, ";"))
	end
end
