-- Reads what the one-click test run left behind (UI/Tour.lua) and says what needs a look.
-- usage, from the repo: lua5.1 tools/testrun.lua <character's MarchingOrders.lua> <account's MarchingOrders.lua>
local charSV, acctSV = ...
local src = assert(io.open("tests/run.lua")):read("*a")
local cut = assert(src:find("\n%-%- Util\n"), "harness marker")
local H = assert(loadstring(src:sub(1, cut) .. "\nreturn { G = G, ns = ns }\n", "harness"))()
local ns = H.ns
local function Load(path, name)
	local env = {}
	local c = assert(loadfile(path))
	setfenv(c, env)
	c()
	return env[name] or {}
end
local char, acct = Load(charSV, "MarchingOrdersCharDB"), Load(acctSV, "MarchingOrdersDB")
local function Head(s) print("\n== " .. s) end
local function Split(s) local out = {} for part in (s .. "|"):gmatch("(.-)|") do out[#out + 1] = part end return out end

Head("errors")
for _, e in ipairs(char.errors or {}) do print("  " .. tostring(e.version) .. "  " .. tostring(e.msg)) end
print("  " .. #(char.errors or {}) .. " in all; character last seen on version " .. tostring(char.seenVersion))

Head("test run")
local t = char.tour
if t then
	print(string.format("  version %s, %d pictures%s", tostring(t.version), #(t.shots or {}), t.stopped and (", stopped by " .. t.stopped) or ""))
	for i, s in ipairs(t.shots or {}) do print(string.format("  %2d %s  %-40s %6s ms%s", i, os.date("!%H:%M:%S", s.t), s.name, tostring(s.ms), s.waited and ("  waited " .. s.waited .. " s") or "")) end
	print("  odd:")
	for _, l in ipairs(t.odd or {}) do print("    " .. l) end
end

local p = acct.probe or {}
Head("maps (no painting, or no name)")
for _, l in ipairs(type(p.maps) == "table" and p.maps or { tostring(p.maps) }) do
	local f = Split(l)
	if f[3] == "0" or f[2] == "?" or tonumber(f[1]) and tonumber(f[1]) > 2400 then print("  " .. l) end
end

Head("dungeon doors: the game's against ours")
local doors = type(p.doors) == "table" and p.doors or {}
if #doors == 0 then print("  " .. tostring(p.doors)) end
local used = {}
for _, d in ipairs(ns.Doors) do
	local best, off
	for i, l in ipairs(doors) do
		local f = Split(l)
		if tonumber(f[1]) == d[2] then
			local dx, dy = tonumber(f[3]) - d[3] * 100, tonumber(f[4]) - d[4] * 100
			local far = math.sqrt(dx * dx + dy * dy)
			if f[2] == d[1] then far = far - 1000 end
			if not off or far < off then best, off = i, far end
		end
	end
	if best then used[best] = true end
	print(string.format("  %-26s ours %d %.1f %.1f   game %s", d[1], d[2], d[3] * 100, d[4] * 100, best and doors[best] or "nothing on that map"))
end
for i, l in ipairs(doors) do if not used[i] then print("  not in ours: " .. l) end end

Head("recipes")
for name, list in pairs(p.recipes or {}) do
	if type(list) ~= "table" then print("  " .. name .. ": " .. tostring(list)) else
		local have, known = {}, 0
		for _, l in ipairs(list) do local f = Split(l) have[f[2]] = f if f[3] == "1" then known = known + 1 end end
		print(string.format("  %s %s/%s: %d recipes, %d known", name, tostring(list.rank), tostring(list.max), #list, known))
		for _, step in ipairs(ns.ProfRoutes[name] or {}) do
			local f = have[step[3]]
			if not f then print("    not in the game: " .. step[3])
			else
				local mats = {}
				for id, n in f[8]:gmatch("(%d+):(%d+)") do mats[#mats + 1] = n .. "x" .. id end
				print(string.format("    %3d-%3d %-28s grey at %s, color now %s, %s", step[1], step[2], step[3], f[5], f[4], table.concat(mats, " ")))
			end
		end
	end
end

Head("quest rewards and worn gear")
for _, k in ipairs({ "rewards", "worn" }) do
	if type(p[k]) == "table" then for _, l in ipairs(p[k]) do print("  " .. k .. " " .. l) end else print("  " .. k .. ": " .. tostring(p[k])) end
end

Head("talent plans against the real trees")
local TOKEN = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST", [7] = "SHAMAN", [8] = "MAGE", [9] = "WARLOCK", [11] = "DRUID" }
local trees = acct.trees or {}
print(string.format("  build %s, done %s, starter build %s", tostring(trees.build), tostring(trees.done), tostring(trees.starter)))
for id, token in pairs(TOKEN) do
	local class = trees.classes and trees.classes[id]
	if type(class) ~= "table" then print("  " .. token .. ": " .. tostring(class)) else
		local groups, order = {}, {}
		for i, g in ipairs(class.names or {}) do local gid, label = g:match("^(.-)=(.*)$") groups[gid] = i order[i] = label end
		local byID, map = {}, {}
		for _, l in ipairs(class) do
			local f = Split(l)
			local home
			for gid in (f[8] or ""):gmatch("%d+") do home = home or groups[gid] end
			local n = { id = f[1], x = tonumber(f[2]) or 0, y = tonumber(f[3]) or 0, max = tonumber(f[4]) or 1, gate = tonumber(f[5]) or 0, to = f[7], name = f[9], home = home or 0, req = {} }
			byID[n.id] = n
			map[n.name] = map[n.name] or n
		end
		for _, n in pairs(byID) do for to in n.to:gmatch("%d+") do local o = byID[to] if o and map[o.name] and o.y > n.y then table.insert(map[o.name].req, n.name) end end end
		print(string.format("  %s: %d talents in %s", token, #class, table.concat(order, ", ")))
		for _, plan in ipairs(ns.TalentPlans[token] or {}) do
			local bad = {}
			for _, list in ipairs({ plan.order, plan.fill or {} }) do
				for _, e in ipairs(list) do
					local name, want = e[1] or e, e[2]
					local n = map[name]
					if not n then bad[#bad + 1] = "no " .. name elseif want and want > n.max then bad[#bad + 1] = string.format("%s %d of %d", name, want, n.max) end
				end
			end
			-- walk it from 10 to 60 and see when the big ones come
			local ranks, line, last = {}, {}, nil
			for level = 10, 60 do
				local name = ns.Talents.Walk and ns.Talents.Walk(plan, ranks, map)
				if not name then line[#line + 1] = level .. " stuck" break end
				ranks[name] = (ranks[name] or 0) + 1
				if name ~= last then line[#line + 1] = level .. " " .. name last = name end
			end
			print(string.format("    %-14s %s", plan.spec, #bad == 0 and "every name and rank fits" or table.concat(bad, "; ")))
			print("      " .. table.concat(line, ", "))
		end
	end
end
