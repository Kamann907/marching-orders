local R = "/home/claude/wf-main/"
for _, s in ipairs({ { "Alliance", "Quests.lua" }, { "Horde", "QuestsHorde.lua" } }) do
	local ns = {}
	UnitFactionGroup = function() return s[1], s[1] end
	assert(loadfile(R .. "Data/" .. s[2]))("Marching Orders", ns)
	for id, line in pairs(ns.QuestLines) do
		local f, i = {}, 1 for x in (line .. "^"):gmatch("([^%^]*)%^") do f[i] = x i = i + 1 end
		local n = 0
		for p in (f[10] or ""):gmatch("[^;]+") do
			n = n + 1
			local b, j = {}, 1 for x in (p .. ":"):gmatch("([^:]*):") do b[j] = x j = j + 1 end
			local last = b[#b] or ""
			local ent = {}
			local thing = last:match("^@(%d+)$")
			if thing then ent[1] = "g" .. thing else for npc in last:gmatch("#(%d+)") do ent[#ent + 1] = "c" .. npc end end
			local spots = b[4] or ""
			print(s[1]:sub(1, 1) .. "\t" .. id .. "\t" .. f[1] .. "\t" .. f[2] .. "\t" .. (f[5] or "") .. "\t" .. n .. "\t" .. b[1] .. "\t" .. (b[2] or "") .. "\t" .. (b[3] or "") .. "\t" .. table.concat(ent, ",") .. "\t" .. spots)
		end
	end
end
