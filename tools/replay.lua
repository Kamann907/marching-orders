--
-- A character's saved data holds its whole history (Core/Recorder.lua, char.recording.events: every accept A, hand-in T with its XP,
-- abandon X, finished objective C, zone Z, hearth H, flight F, each with time, level and place). This tool goes back to every hour of play,
--   * how much of that quest XP was on the list, and for each quest that wasn't, why the planner left it out
--
-- usage, from the repo:  [DAYS=7] [EVERY=60] [FROM=epoch TO=epoch] lua5.1 tools/replay.lua . <character's saved file> <account's saved file>
--   one moment, to read:  AT=<epoch> [MAP= X= Y= LEVEL=] [WHY=id,id] [SAY=1] lua5.1 tools/replay.lua . <char> <account> one
-- The saved files may be the public build's (MarchingOrders...) or ours.
--
-- count as gone. So read the numbers against each other, build against build, not as the truth about one evening.
local repo, charSV, acctSV, mode = arg[1], arg[2], arg[3], arg[4]
assert(repo and charSV and acctSV, "usage: lua5.1 tools/replay.lua <repo> <character's saved file> <account's saved file> [one]")

local function Saved(path, key)
	local text = assert(io.open(path)):read("*a"):gsub("MarchingOrders", "Marching Orders")
	local env = {}
	local chunk = assert(loadstring(text, path))
	setfenv(chunk, env)
	chunk()
	return env[key]
end
local HOUR = 6 * 3600
local function Clock(t) return os.date("!%m-%d %H:%M", t - HOUR) end

------------------------------------------------------------------------------------------------------------------------------------
-- One moment: the list this build makes there, as lines a program can read
------------------------------------------------------------------------------------------------------------------------------------
if mode == "one" then
	local src = assert(io.open(repo .. "/tests/run.lua")):read("*a")
	local H = assert(loadstring(src:sub(1, src:find("\n%-%- Util\n")) .. "\nreturn { G = G, ns = ns, fire = fire, runTimers = runTimers }"))()
	local G, ns, fire, runTimers = H.G, H.ns, H.fire, H.runTimers
	C_EncodingUtil = dofile(repo .. "/tests/inflate.lua")
	local BOUNDS, Flat = dofile(repo .. "/tests/bounds.lua"), C_Map.GetWorldPosFromMapPos
	C_Map.GetWorldPosFromMapPos = function(m, v)
		local b, x, y = BOUNDS[m], v:GetXY()
		if not b then return Flat(m, v) end
		return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
	end
	MarchingOrdersDB, MarchingOrdersCharDB = Saved(acctSV, "MarchingOrdersDB"), Saved(charSV, "MarchingOrdersCharDB")
	local db = MarchingOrdersCharDB
	local CLASS = { HUNTER = { "Hunter", 3 }, WARLOCK = { "Warlock", 9 }, ROGUE = { "Rogue", 4 }, WARRIOR = { "Warrior", 1 }, PALADIN = { "Paladin", 2 }, PRIEST = { "Priest", 5 },
		SHAMAN = { "Shaman", 7 }, MAGE = { "Mage", 8 }, DRUID = { "Druid", 11 } }
	local class = (os.getenv("CLASS") or (db.hadPet and db.usesAmmo and "HUNTER") or (db.hadPet and "WARLOCK") or "HUNTER"):upper()
	UnitClass = function() return CLASS[class][1], class, CLASS[class][2] end
	local race = os.getenv("RACE") or "NightElf"
	UnitRace = function() return race, race, race == "Human" and 1 or 4 end
	C_SpellBook = { IsSpellKnown = function(id) return id == 6603 end }
	C_AddOns.IsAddOnLoaded = function() return false end
	C_QuestLog.GetMaxNumQuestsCanAccept = function() return 40 end -- (Forever's quest log)
	local AT = tonumber(os.getenv("AT") or "") or math.huge
	local state, ready, here, level, inn = {}, {}, nil, 1, nil
	for _, e in ipairs(db.recording and db.recording.events or {}) do
		if e.t > AT then break end
		if e.x and e.m then here = e end
		level = e.l or level
		if e.k == "H" then inn = e.n end
		if e.q then
			if e.k == "A" then state[e.q], ready[e.q] = "log", nil
			elseif e.k == "T" then state[e.q] = "done"
			elseif e.k == "X" then state[e.q], ready[e.q] = nil, nil
			elseif e.k == "C" then ready[e.q] = true end
		end
	end
	assert(here, "nothing recorded before that moment")
	level = tonumber(os.getenv("LEVEL") or "") or level
	G.level, G.xp, G.maxXP = level, 0, 106300
	G.mapID, G.px, G.py = tonumber(os.getenv("MAP") or "") or here.m, tonumber(os.getenv("X") or "") or here.x, tonumber(os.getenv("Y") or "") or here.y
	if AT < math.huge then
		db.loopList, db.loop, db.loopSkips, db.loopGot, db.byRoad, db.rode = nil, nil, {}, nil, false, nil
		local deaths = {}
		for _, d in ipairs(db.deaths or {}) do if d.t <= AT then deaths[#deaths + 1] = d end end
		db.deaths = deaths
		if inn and inn ~= db.bind then db.bind, db.bindAt = nil, nil end -- (another inn than today's: which one isn't on record with its place)
	end
	for id in (os.getenv("UNSKIP") or ""):gmatch("%d+") do if db.loopSkips then db.loopSkips[tonumber(id)] = nil end end
	GetBindLocation = function() return db.bind end
	G.quests = {}
	fire("ADDON_LOADED", "MarchingOrders") fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD", true, false)
	for _ = 1, 4 do runTimers() end
	ns.Ways.Forget() ns.Ways.Load(0) ns.Ways.Load(1)
	local L, Q, I = ns.Loop, ns.Quests, ns.Loop.Inner
	local done, held = 0, 0
	for id, s in pairs(state) do
		local q = Q.Get(id)
		if s == "done" then G.quests[id] = { done = true } done = done + 1
		elseif not (q and q.level > 0 and q.level < level - 12) then
			local o = {}
			for i, p in ipairs(q and q.parts or {}) do o[i] = { text = p.name, finished = ready[id] or false, numRequired = p.work or 1, numFulfilled = ready[id] and (p.work or 1) or 0 } end
			G.quests[id] = { onQuest = true, title = q and q.name or tostring(id), objectives = o }
			held = held + 1
		end
	end
	for id in pairs(ns.QuestLines) do local q = Q.Get(id) if q and not G.quests[id] and q.level > 0 and q.level < level - 12 then G.quests[id] = { done = true } end end
	if os.getenv("ROAD") == "0" then ns.db.options.road = false end
	-- the planner's newer rules, each to be switched off: the same moment without it (COMPANY=0: no quest rides on another one's kills;
	-- AGAIN=0: no second look at what wasn't worth its way; ATONCE=0: pick-ups stay where they cost the least, not at the first visit)
	if os.getenv("LOW") then for _, st in ipairs(L.STYLES) do st.low = tonumber(os.getenv("LOW")) end end -- (levels below you a quest may be: 7 as shipped)
	if os.getenv("COMPANY") == "0" then ns.db.options.company = false end
	if os.getenv("AGAIN") == "0" then ns.db.options.again = false end
	if os.getenv("ATONCE") == "0" then ns.db.options.atonce = false end
	if os.getenv("SAY") then L.Say = function(t) print(t) end end
	local human = not os.getenv("BOARD")
	if human then print(string.format("level %d at %s (%.1f, %.1f), %d handed in, %d in the log%s", level, tostring(G.mapID), G.px * 100, G.py * 100, done, held, AT < math.huge and "  as of " .. Clock(AT) or "")) end
	L.Reset() L.Start(true)
	for _ = 1, 900 do runTimers() if not select(3, L.Plan()) then break end end
	local p, why = L.Plan()
	if not p then print("NOLIST " .. tostring(why)) os.exit(0) end
	local Area = L.Area or function(m) return m end -- (builds before v0.70.0 have no L.Area: this tool scores them too)
	local on, zones, nz = {}, {}, 0
	local later, off = {}, false
	for _, s in ipairs(p.stops) do
		if (s.travel or 0) > 90 then off = true end
		if s.kind == "get" and off and state[s.q.id] ~= "log" then later[s.q.id] = true end
	end
	for _, s in ipairs(p.stops) do
		on[s.q.id] = true
		for _, q in ipairs(s.work and s.work.runs or {}) do on[q.id] = true end
		if s.at and s.at.m and not zones[Area(s.at.m)] then zones[Area(s.at.m)], nz = true, nz + 1 end
	end
	if human then
		print(string.format("%d quests, %d stops, about %d min, %d XP from quests and %d from kills%s", p.quests, #p.stops, p.seconds / 60, p.xp, p.kills, p.road and " (from the main road)" or p.towns and " (town by town)" or ""))
		for i, h in ipairs(L.Hubs(60)) do
			local what = {}
			for _, s in ipairs(h.acts) do what[#what + 1] = L.Describe(s, true) end
			print(string.format("%2d  %4d s way, %4d s there  %-5s %s %s", i, h.travel or 0, h.sec or 0, tostring(h.at.m), h.leg and ("[" .. tostring(h.leg.kind) .. " " .. tostring(h.leg.to or "") .. "]") or "", table.concat(what, "; "):sub(1, 170)))
		end
		io.write("left for later:")
		for _, l in ipairs(p.left or {}) do io.write(string.format("  [%s] %s (%s)", tostring(l.q.level), tostring(l.q.name), tostring(l.why))) end
		print()
	else
		local ids = {}
		for id in pairs(on) do ids[#ids + 1] = id end
		table.sort(ids)
		print("LIST " .. table.concat(ids, ","))
		print(string.format("PROMISE %d %d %d %d %d", p.xp, p.kills, p.seconds, nz, p.quests))
	end
	-- why a quest isn't on it: WHY=id,id
	local left = {}
	for _, l in ipairs(p.left or {}) do left[l.q.id] = l.why end
	I.Begin()
	for id in (os.getenv("WHY") or ""):gmatch("%d+") do
		id = tonumber(id)
		local q = Q.Get(id)
		local reason
		if on[id] and os.getenv("LATE") and later[id] then
			local can, cant = Q.Can(id)
			reason = not can and cant == "first" and "opens later (the list has what opens it)" or "on the list, picked up later"
		elseif on[id] then reason = "on the list"
		elseif not q then reason = "not in the data"
		else
			local can, cant, first = Q.Can(id)
			local w, none = I.Work(id)
			if not can and cant == "first" then reason = "opens later" .. (first and Q.Get(first) and on[first] and " (the list has what opens it)" or "")
			elseif not can and cant ~= "log" and cant ~= "done" then reason = "can't be picked up: " .. tostring(cant)
			elseif (q.elite or ns.QuestPlan and ns.QuestPlan[id]) and I.TooHard(q) then reason = "elite: too hard alone"
			elseif not w then reason = tostring(none)
			elseif left[id] and left[id] ~= "later" then reason = tostring(left[id])
			elseif not zones[Area(w.zone)] then reason = "another zone"
			else reason = "not worth the walk" end
		end
		print(string.format("WHY %d %s", id, reason))
	end
	if human then
		print("errors: " .. #(MarchingOrdersCharDB.errors or {}))
		for _, e in ipairs(MarchingOrdersCharDB.errors or {}) do print("  " .. tostring(e.msg):sub(1, 300)) end
	elseif #(MarchingOrdersCharDB.errors or {}) > 0 then print("ERRORS " .. #MarchingOrdersCharDB.errors .. " " .. tostring(MarchingOrdersCharDB.errors[1].msg):sub(1, 200)) end
	os.exit(0)
end

------------------------------------------------------------------------------------------------------------------------------------
-- The board: every hour of play in the days asked for
------------------------------------------------------------------------------------------------------------------------------------
local db = Saved(charSV, "MarchingOrdersCharDB")
local ev = assert(db.recording and db.recording.events, "no recording in that file")
local last = ev[#ev].t
local FROM = tonumber(os.getenv("FROM") or "") or last - (tonumber(os.getenv("DAYS") or "") or 7) * 86400
local TO = tonumber(os.getenv("TO") or "") or last
local EVERY = (tonumber(os.getenv("EVERY") or "") or 60) * 60
local BREAK = 20 * 60 -- nothing recorded for this long: he wasn't playing

-- quest names, for the words
local names = {}
for line in io.lines(repo .. "/Data/Quests.lua") do
	local id, name, level = line:match('^%s*%[(%d+)%]="([^%^"]*)%^(%d*)')
	if id then names[tonumber(id)] = { name, tonumber(level) or 0 } end
end

-- stretches of play, and a moment at the start of each and every hour in it
local moments, from, prev = {}, nil, nil
local function Stretch(a, b)
	local t = a
	while b - t >= 15 * 60 do
		moments[#moments + 1] = { t = t, to = math.min(b, t + EVERY) }
		t = t + EVERY
	end
end
for _, e in ipairs(ev) do
	if e.t >= FROM and e.t <= TO then
		if not from then from = e.t elseif e.t - prev > BREAK then Stretch(from, prev) from = e.t end
		prev = e.t
	end
end
if from then Stretch(from, prev) end

local function Quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local sum = { xp = 0, on = 0, n = 0, hit = 0, promised = 0, made = 0, hours = 0, zonesList = 0, zonesHis = 0, lists = 0, none = 0, errors = 0 }
local reasons, missed = {}, {}
print(string.format("%d moments, %s to %s (his clock). Each: the list this build makes there, against what he handed in until the next.", #moments, Clock(FROM), Clock(TO)))
print(string.format("%-12s %-3s %-22s %5s %7s %7s  %5s %5s  %s", "when", "lv", "the list", "min", "he made", "on list", "zones", "his", "not on the list"))
for _, m in ipairs(moments) do
	local did, zones, nz, level = {}, {}, 0, 0
	for _, e in ipairs(ev) do
		if e.t > m.t and e.t <= m.to then
			if e.k == "T" and e.q then did[#did + 1] = e end
			if e.m and (e.k == "A" or e.k == "T" or e.k == "C" or e.k == "O") and not zones[e.m] then zones[e.m], nz = true, nz + 1 end
		end
		if e.t <= m.t then level = e.l or level end
	end
	local ids = {}
	for _, e in ipairs(did) do ids[#ids + 1] = e.q end
	local cmd = string.format("AT=%d BOARD=1 WHY=%s lua5.1 %s %s %s %s one 2>&1", m.t, table.concat(ids, ","), Quote(repo .. "/tools/replay.lua"), Quote(repo), Quote(charSV), Quote(acctSV))
	local pipe = assert(io.popen(cmd))
	local out = pipe:read("*a")
	pipe:close()
	local list, why = {}, {}
	for id in (out:match("LIST ([%d,]*)") or ""):gmatch("%d+") do list[tonumber(id)] = true end
	local pxp, pkills, psec, pzones, pquests = out:match("PROMISE (%-?%d+) (%-?%d+) (%-?%d+) (%-?%d+) (%-?%d+)")
	for id, r in out:gmatch("WHY (%d+) ([^\n]*)") do why[tonumber(id)] = r end
	if out:find("ERRORS ") then sum.errors = sum.errors + 1 end
	local xp, on, off = 0, 0, {}
	for _, e in ipairs(did) do
		local v = tonumber(e.v) or 0
		xp, sum.n = xp + v, sum.n + 1
		if list[e.q] then on, sum.hit = on + v, sum.hit + 1
		else
			local r = why[e.q] or "?"
			reasons[r] = reasons[r] or { n = 0, xp = 0 }
			reasons[r].n, reasons[r].xp = reasons[r].n + 1, reasons[r].xp + v
			missed[#missed + 1] = { t = e.t, q = e.q, v = v, why = r, level = level }
			off[#off + 1] = (names[e.q] and names[e.q][1] or ("#" .. e.q)) .. " (" .. r .. ")"
		end
	end
	local hours = (m.to - m.t) / 3600
	sum.xp, sum.on, sum.hours, sum.zonesHis = sum.xp + xp, sum.on + on, sum.hours + hours, sum.zonesHis + nz
	if pxp then
		sum.lists, sum.zonesList = sum.lists + 1, sum.zonesList + tonumber(pzones)
		sum.promised = sum.promised + tonumber(pxp) / math.max(1, tonumber(psec)) * 3600 * hours
		sum.made = sum.made + xp
	else sum.none = sum.none + 1 end
	print(string.format("%-12s %-3d %-22s %5s %7d %6d%%  %5s %5d  %s", Clock(m.t), level, pxp and string.format("%s quests, %sk XP", pquests, math.floor((pxp + pkills) / 1000 + 0.5)) or (out:match("NOLIST ([^\n]*)") or "no list"):sub(1, 22),
		pxp and math.floor(psec / 60) or "-", xp, xp > 0 and math.floor(on / xp * 100 + 0.5) or 100, pzones or "-", nz, table.concat(off, "; "):sub(1, 150)))
end

local taken, turned = {}, {}
for _, e in ipairs(ev) do if e.k == "T" and e.q then turned[e.q] = e end end
for _, e in ipairs(ev) do
	if e.k == "A" and e.q and e.t >= FROM and e.t <= TO and turned[e.q] and turned[e.q].t >= e.t then taken[#taken + 1] = e end
end
local giver = { n = 0, on = 0, xp = 0, onXP = 0, runs = 0 }
local gwhy, gmiss = {}, {}
local i = 1
while i <= #taken do
	local first, group = taken[i], {}
	while i <= #taken and taken[i].t - first.t <= 300 and taken[i].m == first.m do group[#group + 1] = taken[i] i = i + 1 end
	local ids = {}
	for _, e in ipairs(group) do ids[#ids + 1] = e.q end
	local cmd = string.format("AT=%d MAP=%d X=%.4f Y=%.4f BOARD=1 WHY=%s lua5.1 %s %s %s %s one 2>&1", first.t - 1, first.m, first.x, first.y, table.concat(ids, ","), Quote(repo .. "/tools/replay.lua"), Quote(repo), Quote(charSV), Quote(acctSV))
	local pipe = assert(io.popen(cmd))
	local out = pipe:read("*a")
	pipe:close()
	giver.runs = giver.runs + 1
	local why = {}
	for id, r in out:gmatch("WHY (%d+) ([^\n]*)") do why[tonumber(id)] = r end
	for _, e in ipairs(group) do
		local v = tonumber(turned[e.q].v) or 0
		giver.n, giver.xp = giver.n + 1, giver.xp + v
		local r = why[e.q] or (out:match("NOLIST ([^\n]*)") and "no list" or "?")
		if r == "on the list" then giver.on, giver.onXP = giver.on + 1, giver.onXP + v
		else
			gwhy[r] = gwhy[r] or { n = 0, xp = 0 }
			gwhy[r].n, gwhy[r].xp = gwhy[r].n + 1, gwhy[r].xp + v
			gmiss[#gmiss + 1] = { t = e.t, q = e.q, v = v, why = r, level = e.l or 0 }
		end
	end
end

print()
print(string.format("THE BOARD   %.1f hours of play in %d moments, %d with a list, %d with an error", sum.hours, #moments, sum.lists, sum.errors))
print(string.format("  quest XP he earned that was on the list:   %d%%   (%d of %d XP, %d of %d quests)", sum.xp > 0 and math.floor(sum.on / sum.xp * 100 + 0.5) or 0, sum.on, sum.xp, sum.hit, sum.n))
print(string.format("  quest XP an hour:   he made %d, the lists promised %d", sum.hours > 0 and sum.made / sum.hours or 0, sum.hours > 0 and sum.promised / sum.hours or 0))
print(string.format("  zones in an hour:   he went through %.1f, a list wants %.1f", #moments > 0 and sum.zonesHis / #moments or 0, sum.lists > 0 and sum.zonesList / sum.lists or 0))
print(string.format("AT THE GIVER   quests he took and later handed in: %d of %d were on the list made right there (%d%% of their %d XP)", giver.on, giver.n, giver.xp > 0 and math.floor(giver.onXP / giver.xp * 100 + 0.5) or 0, giver.xp))
do
	local order = {}
	for r, e in pairs(gwhy) do order[#order + 1] = { r, e } end
	table.sort(order, function(a, b) return a[2].xp > b[2].xp end)
	for _, o in ipairs(order) do print(string.format("    %-44s %2d quests %7d XP", o[1], o[2].n, o[2].xp)) end
	table.sort(gmiss, function(a, b) return a.t < b.t end)
	for _, x in ipairs(gmiss) do
		print(string.format("      %s  L%d  %-36s [%s] %5d XP  %s", Clock(x.t), x.level, (names[x.q] and names[x.q][1] or ("#" .. x.q)):sub(1, 36), names[x.q] and names[x.q][2] or "?", x.v, x.why))
	end
end
print("BY THE HOUR, not on the list, by why (a list is blamed here for what the game opened later: read the numbers above first):")
local order = {}
for r, e in pairs(reasons) do order[#order + 1] = { r, e } end
table.sort(order, function(a, b) return a[2].xp > b[2].xp end)
for _, o in ipairs(order) do print(string.format("    %-44s %2d quests %7d XP", o[1], o[2].n, o[2].xp)) end
table.sort(missed, function(a, b) return a.v > b.v end)
print("  the biggest of them:")
for i = 1, math.min(15, #missed) do
	local x = missed[i]
	print(string.format("    %s  L%d  %-36s [%s] %5d XP  %s", Clock(x.t), x.level, (names[x.q] and names[x.q][1] or ("#" .. x.q)):sub(1, 36), names[x.q] and names[x.q][2] or "?", x.v, x.why))
end
