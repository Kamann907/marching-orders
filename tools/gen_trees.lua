-- Writes tests/trees.lua from what the game itself told the addon: lua5.1 tools/gen_trees.lua <account MarchingOrders.lua>
-- (MarchingOrdersDB.trees, read by Core/TreeScan.lua: every talent of all nine classes with its ranks, row and what it hangs on).
local env = {}
local chunk = assert(loadfile(assert(arg[1], "account SavedVariables/MarchingOrders.lua")))
setfenv(chunk, env)
chunk()
local saved = env.MarchingOrdersDB.trees
local NAMES = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST", [7] = "SHAMAN", [8] = "MAGE", [9] = "WARLOCK", [11] = "DRUID" }
local out = { "-- The talent trees of WoW Forever for the tests, as the game gave them (client " .. saved.build .. ", read by Core/TreeScan.lua,",
	"-- written by tools/gen_trees.lua): { name, ranks, points needed in its tree, talent it hangs on }. Not shipped.", "return {" }
for _, id in ipairs({ 1, 2, 3, 4, 5, 7, 8, 9, 11 }) do
	local class = saved.classes[id]
	assert(type(class) == "table", NAMES[id] .. ": " .. tostring(class))
	local byID, trees, home = {}, {}, {}
	for i, n in ipairs(class.names) do
		local group, name = n:match("^(%d+)=(.*)$")
		trees[i] = { name = name, nodes = {} }
		home[group] = trees[i]
	end
	for _, line in ipairs(class) do
		local f = {}
		for x in (line .. "|"):gmatch("([^|]*)|") do f[#f + 1] = x end
		local n = { id = f[1], x = tonumber(f[2]), y = tonumber(f[3]), max = tonumber(f[4]), gate = tonumber(f[5]) or 0, to = f[7], name = f[9] }
		byID[n.id] = n
		for g in f[8]:gmatch("%d+") do if home[g] then n.tree = home[g] end end
		assert(n.tree, n.name .. " has no tree")
		table.insert(n.tree.nodes, n)
	end
	for _, n in pairs(byID) do
		for to in n.to:gmatch("%d+") do
			local o = byID[to]
			if o and o.y > n.y then o.req = n.name end -- (some lines are listed from both ends)
		end
	end
	out[#out + 1] = "\t" .. NAMES[id] .. " = {"
	for _, t in ipairs(trees) do
		table.sort(t.nodes, function(a, b) if a.y ~= b.y then return a.y < b.y end return a.x < b.x end)
		local parts = {}
		for _, n in ipairs(t.nodes) do parts[#parts + 1] = string.format("{ %q, %d, %d%s }", n.name, n.max, n.gate, n.req and string.format(", %q", n.req) or "") end
		out[#out + 1] = string.format("\t\t{ %q, {", t.name)
		for i = 1, #parts, 6 do out[#out + 1] = "\t\t\t" .. table.concat(parts, ", ", i, math.min(i + 5, #parts)) .. "," end
		out[#out + 1] = "\t\t} },"
	end
	out[#out + 1] = "\t},"
end
out[#out + 1] = "}"
local f = assert(io.open("tests/trees.lua", "w"))
f:write(table.concat(out, "\n"), "\n")
f:close()
print("tests/trees.lua written")
