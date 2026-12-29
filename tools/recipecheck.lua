-- Holds the profession plans against the recipes the game itself handed over (MarchingOrdersDB.recipes, written when a crafting
-- window is opened): lua5.1 tools/recipecheck.lua <account MarchingOrders.lua>
-- A step is wrong when the recipe isn't there, goes gray before the step ends, or takes something else.
local env = {}
local chunk = assert(loadfile(assert(arg[1], "account SavedVariables/MarchingOrders.lua")))
setfenv(chunk, env)
chunk()
local ns = {}
for _, f in ipairs({ "Data/ItemIDs.lua", "Data/ProfGuide.lua" }) do assert(loadfile(f))("Marching Orders", ns) end
local ids = ns.ItemIDs or {}
local nameOf = {}
for name, id in pairs(ids) do nameOf[id] = name end
for prof, list in pairs(env.MarchingOrdersDB.recipes or {}) do
	local route = ns.ProfRoutes[prof]
	if route and #list > 20 then
		local by = {}
		for _, line in ipairs(list) do
			local f = {}
			for x in (line .. "|"):gmatch("([^|]*)|") do f[#f + 1] = x end
			local r = { id = tonumber(f[1]), name = f[2], known = f[3] == "1", gray = tonumber(f[5]) or 0, item = tonumber(f[7]), takes = {} }
			for id, n in (f[8] or ""):gmatch("(%d+):(%d+)") do r.takes[tonumber(id)] = tonumber(n) end
			if not by[r.name] or r.gray > by[r.name].gray then by[r.name] = r end
		end
		print("== " .. prof .. ": " .. #list .. " recipes")
		for _, s in ipairs(route) do
			local r, wrong = by[s[3]], {}
			if not r then wrong[1] = "not in the game's list" else
				if r.gray < s[2] then wrong[#wrong + 1] = "gray at " .. r.gray .. ", the step ends at " .. s[2] end
				local want, n = {}, 0
				for _, m in ipairs(s[4] or {}) do
					local id = ids[m[1]]
					if not id then wrong[#wrong + 1] = "no ID for " .. m[1] else want[id] = m[2] end
				end
				for id, count in pairs(r.takes) do if want[id] ~= count then wrong[#wrong + 1] = string.format("takes %s x%d, the plan says %s", nameOf[id] or ("item " .. id), count, tostring(want[id])) end n = n + 1 end
				for id in pairs(want) do if not r.takes[id] then wrong[#wrong + 1] = "doesn't take " .. (nameOf[id] or id) end end
			end
			print(string.format("  %3d-%3d %-28s %s", s[1], s[2], s[3], #wrong == 0 and "ok (gray at " .. r.gray .. ")" or "WRONG: " .. table.concat(wrong, "; ")))
		end
	end
end
