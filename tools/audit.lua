-- Dev-only: plans a loop for every level, on both sides, and names what no player would want: stops that are too dangerous or a long way off for
-- little, long swims, dives, one thing that takes forever. Before a release it has to come back clean.

--   lua5.1 tools/audit.lua . [Alliance|Horde] [plans|road]       CLASS=WARRIOR  LEVELS=10,20,40  PLACE=42,1425,0.10,0.45,Aerie Peak  CUT=0.5  TRIP=1  SHOW=1 (every loop in full)
--       NEW=1: just installed, no flight map seen yet: it goes by where you've been (zones up to your level).
--       STYLE=dungeons or all: the other ways to play.  GROUP=3: that many of you, the others without the addon.
local repo, SIDE, MODE = arg[1] or ".", arg[2] or "Alliance", arg[3] or "plans"
local src = assert(io.open(repo .. "/tests/run.lua")):read("*a")
src = src:gsub('UnitFactionGroup = function%(%) return "Alliance" end', 'UnitFactionGroup = function() return "' .. SIDE .. '", "' .. SIDE .. '" end', 1)
local H = assert(loadstring(src:sub(1, src:find("\n%-%- Util\n")) .. "\nreturn { G = G, ns = ns, fire = fire, runTimers = runTimers }"))()
local G, ns, fire, runTimers = H.G, H.ns, H.fire, H.runTimers
C_EncodingUtil = dofile(repo .. "/tests/inflate.lua")
local BOUNDS, Flat = dofile(repo .. "/tests/bounds.lua"), C_Map.GetWorldPosFromMapPos
C_Map.GetWorldPosFromMapPos = function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return Flat(m, v) end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end
local class = os.getenv("CLASS") or "HUNTER"
UnitClass = function() return class:sub(1, 1) .. class:sub(2):lower(), class, 3 end
local race -- (of the place the audit stands at: a start has its own, the rest are a Human or an Orc)
UnitRace = function() local r = race or (SIDE == "Horde" and { "Orc", 2 } or { "Human", 1 }) return r[1], r[1], r[2] end
C_SpellBook = { IsSpellKnown = function(id) return id == 6603 end }
C_AddOns.IsAddOnLoaded = function() return false end
MarchingOrdersDB, MarchingOrdersCharDB = nil, nil
fire("ADDON_LOADED", "MarchingOrders") fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD", true, false)
for _ = 1, 4 do runTimers() end
ns.Ways.Forget() ns.Ways.Load(0) ns.Ways.Load(1)
local L, Q = ns.Loop, ns.Quests
-- the planner's newer rules, each to be switched off (COMPANY=0, AGAIN=0, ATONCE=0): the same loops without it, to compare
if os.getenv("COMPANY") == "0" then ns.db.options.company = false end
if os.getenv("AGAIN") == "0" then ns.db.options.again = false end
if os.getenv("ATONCE") == "0" then ns.db.options.atonce = false end
-- LOW=5: how many levels below you a quest may be to be looked at (7 as shipped). BEHIND=8: a quest counts as done when it's more than
if os.getenv("LOW") then for _, st in ipairs(L.STYLES) do st.low = tonumber(os.getenv("LOW")) end end
local BEHIND = tonumber(os.getenv("BEHIND") or "") or 3
if os.getenv("CUT") then L.STYLES[1].cut = tonumber(os.getenv("CUT")) end
if os.getenv("TRIP") then L.STYLES[1].trip = tonumber(os.getenv("TRIP")) end

local NEW, stand = os.getenv("NEW"), nil
if NEW then
	C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(m)
		local z = ns.ZoneLevels and ns.ZoneLevels[m]
		return stand and z and (type(z) == "table" and z[1] or z) <= stand and { 1 } or nil
	end }
end
local GROUP = tonumber(os.getenv("GROUP") or "") or 1
if GROUP > 1 then IsInGroup, IsInRaid, GetNumGroupMembers = function() return true end, function() return false end, function() return GROUP end end

-- where people of that level are: { level, map, x, y, inn }
local PLACES = SIDE == "Horde" and {
	{ 10, 1411, 0.52, 0.43, "Razor Hill" }, { 10, 1420, 0.60, 0.52, "Brill" }, { 12, 1412, 0.47, 0.60, "Bloodhoof Village" }, { 14, 1413, 0.52, 0.30, "The Crossroads" }, { 14, 1421, 0.44, 0.41, "The Sepulcher" },
	{ 18, 1413, 0.45, 0.59, "Camp Taurajo" }, { 20, 1442, 0.47, 0.61, "Sun Rock Retreat" }, { 22, 1440, 0.73, 0.62, "Splintertree Post" }, { 22, 1424, 0.62, 0.20, "Tarren Mill" }, { 26, 1441, 0.46, 0.51, "Freewind Post" },
	{ 30, 1424, 0.62, 0.20, "Tarren Mill" }, { 32, 1443, 0.25, 0.72, "Shadowprey Village" }, { 34, 1417, 0.74, 0.35, "Hammerfall" }, { 36, 1434, 0.32, 0.28, "Grom'gol Base Camp" }, { 38, 1445, 0.36, 0.31, "Brackenwall Village" },
	{ 40, 1434, 0.27, 0.77, "Booty Bay" }, { 40, 1435, 0.46, 0.55, "Stonard" }, { 42, 1418, 0.06, 0.48, "Kargath" }, { 44, 1446, 0.52, 0.28, "Gadgetzan" }, { 46, 1444, 0.75, 0.43, "Camp Mojache" }, { 47, 1425, 0.78, 0.81, "Revantusk Village" },
	{ 50, 1449, 0.45, 0.08, "Gadgetzan" }, { 52, 1447, 0.22, 0.51, "Valormok" }, { 54, 1448, 0.34, 0.53, "Bloodvenom Post" }, { 56, 1452, 0.61, 0.38, "Everlook" }, { 58, 1423, 0.81, 0.59, "Light's Hope Chapel" } } or {
	{ 10, 1436, 0.56, 0.47, "Sentinel Hill" }, { 10, 1439, 0.37, 0.44, "Auberdine" }, { 12, 1432, 0.35, 0.47, "Thelsamar" }, { 16, 1433, 0.30, 0.45, "Lakeshire" }, { 16, 1439, 0.37, 0.44, "Auberdine" }, { 20, 1431, 0.75, 0.46, "Darkshire" },
	{ 20, 1440, 0.36, 0.50, "Astranaar" }, { 24, 1437, 0.10, 0.59, "Menethil Harbor" }, { 27, 1431, 0.75, 0.46, "Darkshire" }, { 30, 1424, 0.50, 0.57, "Southshore" }, { 32, 1434, 0.38, 0.04, "Darkshire" }, { 34, 1445, 0.68, 0.50, "Theramore Isle" },
	{ 34, 1443, 0.66, 0.07, "Nijel's Point" }, { 36, 1434, 0.27, 0.77, "Booty Bay" }, { 38, 1417, 0.46, 0.46, "Refuge Pointe" }, { 40, 1434, 0.27, 0.77, "Booty Bay" }, { 40, 1425, 0.11, 0.46, "Aerie Peak" }, { 42, 1446, 0.52, 0.28, "Gadgetzan" },
	{ 44, 1425, 0.14, 0.42, "Aerie Peak" }, { 45, 1444, 0.31, 0.43, "Feathermoon Stronghold" }, { 48, 1446, 0.52, 0.28, "Gadgetzan" }, { 50, 1419, 0.66, 0.21, "Nethergarde Keep" }, { 50, 1449, 0.45, 0.08, "Gadgetzan" }, { 52, 1447, 0.12, 0.78, "Astranaar" },
	{ 54, 1422, 0.43, 0.84, "Chillwind Camp" }, { 55, 1428, 0.84, 0.69, "Chillwind Camp" }, { 56, 1452, 0.61, 0.38, "Everlook" }, { 58, 1423, 0.81, 0.59, "Light's Hope Chapel" } }
-- Every start, as its own race, at 1, 3, 5 and 8
-- . RACE=NightElf,4 with PLACE for one of them by hand.
local STARTS = SIDE == "Horde" and {
	{ 1411, 0.431, 0.688, "Valley of Trials", { "Orc", 2 } }, { 1411, 0.431, 0.688, "Valley of Trials", { "Troll", 8 } }, { 1412, 0.448, 0.773, "Camp Narache", { "Tauren", 6 } },
	{ 1420, 0.305, 0.653, "Deathknell", { "Scourge", 5 } }, { 2521, 0.39, 0.29, "Thendal Village", { "Skyborne", 96 } } } or {
	{ 1429, 0.485, 0.425, "Northshire Valley", { "Human", 1 } }, { 1426, 0.297, 0.713, "Coldridge Valley", { "Dwarf", 3 } }, { 1426, 0.297, 0.713, "Coldridge Valley", { "Gnome", 7 } },
	{ 1438, 0.587, 0.443, "Shadowglen", { "NightElf", 4 } }, { 2521, 0.39, 0.29, "Thendal Village", { "Skyborne", 95 } } }
for i = #STARTS, 1, -1 do
	for _, level in ipairs({ 8, 5, 3, 1 }) do
		local s = STARTS[i]
		table.insert(PLACES, 1, { level, s[1], s[2], s[3], s[4] .. " (" .. s[5][1] .. ")", race = s[5], inn = s[4] })
	end
end
if os.getenv("PLACE") then -- PLACE=42,1425,0.10,0.45,Aerie Peak: just that one
	local l, m, x, y, inn = os.getenv("PLACE"):match("^(%d+),(%d+),([%d%.]+),([%d%.]+),(.+)$")
	local r, id = (os.getenv("RACE") or ""):match("^(%a+),(%d+)$")
	PLACES = { { tonumber(l), tonumber(m), tonumber(x), tonumber(y), inn, race = r and { r, tonumber(id) } or nil } }
end
local only
for l in (os.getenv("LEVELS") or ""):gmatch("%d+") do only = only or {} only[tonumber(l)] = true end

local NEEDS = assert(loadstring("return " .. assert(io.open(repo .. "/Core/Loop.lua")):read("*a"):match("local NEEDS = (%b{})")))()
local function Stand(p)
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopList, MarchingOrdersCharDB.loopLog, MarchingOrdersCharDB.paths, MarchingOrdersCharDB.deaths = nil, nil, nil, {}, {}
	G.level, G.maxXP, G.xp, G.mapID, G.px, G.py, G.now, G.clock = p[1], NEEDS[p[1]], 0, p[2], p[3], p[4], G.now + 9000, G.clock + 9000
	GetBindLocation = function() return p.inn or p[5] end
	race = p.race
	for _, m in ipairs(ns.FlightMasters or {}) do
		local z = ns.ZoneLevels and ns.ZoneLevels[m[1]]
		if not NEW and not p.race and (not z or (type(z) == "table" and z[1] or z) <= p[1]) then MarchingOrdersCharDB.paths[m[4]:lower()] = true end
	end
	stand = p[1]
	ns.Flight.Forget()
	MarchingOrdersCharDB.pathsTold, MarchingOrdersCharDB.guide = {}, os.getenv("STYLE")
	G.quests = {}
	for id in pairs(ns.QuestLines) do
		local q = Q.Get(id)
		if q and q.level > 0 and q.level < p[1] - BEHIND then G.quests[id] = { done = true } end
	end
	L.Reset() L.Start(true)
	for _ = 1, 900 do runTimers() if not select(3, L.Plan()) then break end end
	return L.Plan()
end

if MODE == "road" then
	local sum = 0
	for _, p in ipairs(PLACES) do
		if (only or { [10] = true, [20] = true, [30] = true, [40] = true })[p[1]] then
			Stand(p)
			local legs = L.BuildRoad()
			local s, x = 0, 0
			for _, l in ipairs(legs or {}) do s, x = s + l.seconds, x + l.xp end
			print(string.format("%d %s: %.1f h to 60, %.1fk an hour, %d legs", p[1], p[5], s / 3600, x / s * 3.6, #(legs or {})))
			sum = sum + s
		end
	end
	print(string.format("%s, cut %.2f, trip %.2f: %.1f h in all", SIDE, L.STYLES[1].cut, L.STYLES[1].trip, sum / 3600))
	return
end

local kinds, loops, rate, away = {}, 0, 0, 0
local news, xpNews, quests, xpAll, secAll = {}, {}, 0, 0, 0
local nears = {}
local below = {} -- [levels below the one stood at] = { quests, XP, seconds of their own work and ways }
local late = 0
for _, p in ipairs(PLACES) do
	if not only or only[p[1]] then
		local plan = Stand(p)
		local hubs = plan and L.Hubs() or {}
		local head = string.format("%d %s", p[1], p[5])
		if not plan then print("!! " .. head .. ": no loop, " .. tostring(select(2, L.Plan()))) end
		local function Flag(kind, text) kinds[kind] = (kinds[kind] or 0) + 1 print(string.format("%-8s %-24s %s", kind, head, text)) end
		local seconds, travel = 0, 0
		if plan then
			loops, rate = loops + 1, rate + plan.rate
			if os.getenv("SHOW") then print(string.format("== %s: %s, %d stops, %.1fk an hour", head, L.Where(plan), #hubs, plan.rate / 1000)) end
			-- the planner's newer rules at work: what rides on another quest's kills (Core/Loop.lua, In company), what a second look put back
			for _, w in ipairs(plan.works or {}) do
				local how = w.rides and "COMPANY" or w.again and "AGAIN"
				if how then
					news[how] = (news[how] or 0) + 1
					xpNews[how] = (xpNews[how] or 0) + (w.xp or 0)
					if os.getenv("NEWS") then
						local with = w.rides and Q.Get(w.rides)
						print(string.format("%-8s %-24s [%d] %s%s", how, head, w.q.level, w.q.name, with and string.format(" (with %s: its danger alone %.2f, in company %.2f)", with.name, w.alone or 0, w.company or 0) or ""))
					end
				end
			end
			quests, xpAll, secAll = quests + (plan.quests or 0), xpAll + (plan.xp or 0) + (plan.kills or 0), secAll + (plan.seconds or 0)
			for _, w in ipairs(plan.works or {}) do
				local d = math.max(-3, math.min(8, p[1] - w.q.level))
				below[d] = below[d] or { n = 0, xp = 0, sec = 0 }
				below[d].n, below[d].xp, below[d].sec = below[d].n + 1, below[d].xp + (w.xp or 0) + (w.fight or 0), below[d].sec + (w.inner or 0)
			end
			news.EARLY = (news.EARLY or 0) + (plan.early or 0)
			-- what starts the moment you take it (an escort) and has something else between its pick-up and its doing
			for i, s in ipairs(plan.stops) do
				if s.kind == "get" and s.q and ns.NoAutoAccept and ns.NoAutoAccept[s.q.id] then
					local nextOne = plan.stops[i + 1]
					for k = i + 1, #plan.stops do
						local o = plan.stops[k]
						if o.q and o.q.id == s.q.id then
							if o.kind == "do" and k > i + 1 then
								local between = {}
								for b = i + 1, k - 1 do between[#between + 1] = plan.stops[b].kind .. " " .. plan.stops[b].q.name end
								Flag("ESCORT", string.format("%s: picked up at stop %d, done at stop %d, in between: %s", s.q.name, i, k, table.concat(between, "; "):sub(1, 120)))
							end
							break
						end
					end
				end
			end
			-- pick-ups the list goes back to a town for, though they were open the first time it was there: given within 200 yards of an
			-- earlier stop, after what opens them was handed in, with work done somewhere in between
			for i, s in ipairs(plan.stops) do
				if s.kind == "get" and s.at and s.q and s.q.id > 0 and not (ns.NoAutoAccept and ns.NoAutoAccept[s.q.id]) then
					local after = 0
					for k = 1, i - 1 do
						local o = plan.stops[k]
						if o.kind == "hand" and o.q then for _, id in ipairs(Q.Follows(o.q.id)) do if id == s.q.id then after = k end end end
					end
					local was, work = after == 0 and plan.here.c == s.at.c and math.sqrt((plan.here.x - s.at.x) ^ 2 + (plan.here.y - s.at.y) ^ 2) <= 200, false
					for k = math.max(1, after), i - 1 do
						local o = plan.stops[k]
						local near = o.at and o.at.c == s.at.c and math.sqrt((o.at.x - s.at.x) ^ 2 + (o.at.y - s.at.y) ^ 2) <= 200
						if not was then was = near elseif o.kind == "do" or o.kind == "run" then work = true end
					end
					if was and work then
						late = late + 1
						if os.getenv("NEWS") then print(string.format("LATE     %-24s stop %d: pick up [%d] %s", head, i, s.q.level, s.q.name)) end
					end
				end
			end
			-- SPLIT=1: what the people you stand next to give that isn't on the list, and for the dangerous ones how far the list's own work is
			-- from theirs (yards). A small number is a camp the list sends you into and will send you into again.
			if os.getenv("SPLIT") then
				for _, l in ipairs(plan.near or {}) do
					local q = Q.Get(l[1])
					nears[l[2]] = (nears[l[2]] or 0) + 1
					if l[2] == "walk" then -- the same creatures as a quest on the list, or work of the list close by?
						local same, best, with
						for _, part in ipairs(q.parts) do
							for _, st in ipairs(plan.stops) do
								if st.kind == "do" and st.part then
									for _, m in ipairs(part.mobs or {}) do for _, o in ipairs(st.part.mobs or {}) do if m[2] and m[2] == o[2] then same = st end end end
									for _, sp in ipairs(part.spots) do
										local c, x, y = ns.MapToWorld(sp.m, sp.x, sp.y)
										if c and st.at and st.at.c == c then
											local d = math.sqrt((st.at.x - x) ^ 2 + (st.at.y - y) ^ 2)
											if not best or d < best then best, with = d, st end
										end
									end
								end
							end
						end
						local parts = {}
						for _, part in ipairs(q.parts) do parts[#parts + 1] = string.format("%s%s x%s", part.kind, part.lv and (" lv" .. part.lv) or "", tostring(part.fights or part.work)) end
						if same then nears.sameMobs = (nears.sameMobs or 0) + 1 end
						if best and best <= 150 then nears.walkClose = (nears.walkClose or 0) + 1 end
						print(string.format("WALK     %-24s [%d] %-30s %-28s %s%s", head, q.level, q.name:sub(1, 30), table.concat(parts, "; "):sub(1, 28), same and ("SAME CREATURES as " .. same.q.name .. "  ") or "",
							best and string.format("nearest work on the list %d yd (%s)", best, with.q.name) or "no work of the list on that map"))
					end
					if l[2] == "danger" then
						local best, with
						for _, part in ipairs(q.parts) do
							for _, sp in ipairs(part.spots) do
								local c, x, y = ns.MapToWorld(sp.m, sp.x, sp.y)
								for _, st in ipairs(c and plan.stops or {}) do
									if st.kind == "do" and st.at and st.at.c == c then
										local d = math.sqrt((st.at.x - x) ^ 2 + (st.at.y - y) ^ 2)
										if not best or d < best then best, with = d, st end
									end
								end
							end
						end
						local parts = {}
						for _, part in ipairs(q.parts) do parts[#parts + 1] = string.format("%s%s%s", part.kind, part.lv and (" lv" .. part.lv .. (part.elite and "e" or "")) or "", part.near and (" " .. part.near .. "x" .. part.nearLv) or "") end
						print(string.format("SPLIT    %-24s [%d] %-32s %s  nearest work on the list: %s", head, q.level, q.name:sub(1, 32), table.concat(parts, "; "),
							best and string.format("%d yd (%s)", best, with.q.name) or "none"))
					end
				end
			end
		end
		for i, h in ipairs(hubs) do
			seconds, travel = seconds + (h.travel or 0) + (h.sec or 0), travel + (h.travel or 0)
			local xp = 0
			for _, s in ipairs(h.acts) do
				if s.kind == "hand" then xp = xp + Q.XP(s.q.id, p[1]) end
				local part = s.kind == "do" and s.part
				if part then
					local what = string.format("%s: %s", s.q.name, L.Describe(s, true))
					-- an elite is worth three levels to one player, one to two or three of you, none to four; and more of you take on more
					local elite = part.elite and (GROUP == 1 and 3 or GROUP < 4 and 1 or 0) or 0
					local fights, up = part.fights or part.work, p[1] + (GROUP > 1 and 1 or 0)
					if part.lv and (part.lv + elite >= up + 4 or part.lv + elite == up + 3 and fights >= 4) then Flag("DANGER", string.format("%s (level %d%s)", what, part.lv, part.elite and " elite" or "")) end
					if part.near and part.near >= 2 * GROUP and part.nearLv >= up + 3 and (part.near >= 3 * GROUP or part.nearLv >= up + 4) then Flag("GUARDS", string.format("%s (%d of level %d)", what, part.near, part.nearLv)) end
					if part.deep and part.work * (part.deep * 0.43 + 8) > 60 then Flag("DIVE", what) end
					if (s.sec or 0) > 2400 then Flag("LONG", string.format("%s: %d minutes", what, s.sec / 60)) end
				end
			end
			if os.getenv("SHOW") then print(string.format("   %2d %-46s %-22s %4ds + %4ds  %5d XP  %s", i, L.HubTitle(h, true):sub(1, 46), ns.MapName(h.at.m), h.travel or 0, h.sec or 0, xp, ns.Tips and ns.Tips.For(h, true) or "")) end
		end
		away = away + (seconds > 0 and travel / seconds or 0)
		-- a trip: from one long way to the next, all there is to do there, and what the loop would save without it
		local trip, was
		-- moving around: long ways (three minutes and more) after the first, and how many of them bring you to another zone
		for i = 2, #hubs do
			if (hubs[i].travel or 0) >= 180 then longs = (longs or 0) + 1 if hubs[i].at.m ~= hubs[i - 1].at.m then moves = (moves or 0) + 1 end end
		end
		-- the list and the arrow say the same
		do
			local m, x, y = G.mapID, G.px, G.py
			for i, h in ipairs(hubs) do
				local b = hubs[i - 1]
				if b and h.leg and h.leg.kind == "fly" then
					G.mapID, G.px, G.py, G.now = b.at.m, b.at.mx, b.at.my, G.now + 3
					local leg = ns.Flight.LegFor({ mapID = h.at.m, x = h.at.mx, y = h.at.my, fly = true })
					flights = (flights or 0) + 1
					if not (leg and leg.to:lower() == h.leg.to:lower()) then Flag("ARROW", string.format("the list flies to %s, the arrow %s (%s to %s)", h.leg.to, leg and "to " .. leg.to or "walks", ns.MapName(b.at.m) or b.at.m, ns.MapName(h.at.m) or h.at.m)) end
				end
			end
			G.mapID, G.px, G.py = m, x, y
		end
		local function Close(after)
			local last = trip
			trip = nil
			if not last or last.way < 240 then return end
			local direct = was and after and L.TravelBetween(was.at.m, was.at.mx, was.at.my, after.at.m, after.at.mx, after.at.my) or 0
			local saved = last.sec + (after and after.travel or 0) - direct
			if saved > 480 and last.xp / (saved / 3600) < 8000 + 150 * p[1] then
				Flag("FAR", string.format("%s in %s: %d minutes for %d XP", last.name, last.zone, saved / 60, last.xp))
			end
		end
		local runs = {} -- a dungeon is judged by itself: its pickups, the way there, the run and its hand-ins against all it pays
		for i, h in ipairs(hubs) do
			local door = h.acts[1].work and h.acts[1].work.q and h.acts[1].work.q.door and h.acts[1].work
			if door then
				Close(h)
				was = hubs[i - 1] or was
				local r = runs[door] or { name = door.q.name, sec = 0, xp = (door.xp or 0) + (door.fight or 0) }
				runs[door], r.sec = r, r.sec + (h.travel or 0) + (h.sec or 0)
			elseif not trip or (h.travel or 0) >= 240 then
				Close(h)
				was = hubs[i - 1] or was
				trip = { name = L.HubTitle(h, true), zone = ns.MapName(h.at.m), way = h.travel or 0, sec = 0, xp = 0 }
			end
			if trip then trip.sec = trip.sec + (h.travel or 0) + (h.sec or 0) end
			-- (what a quest pays counts where its work is done: without the trip it wouldn't be on the list at all, and its pick-up and hand-in in town
			-- cost next to nothing. A third of it for each of "get, do, hand" named every single quest out of town as far for little.)
			for _, s in ipairs(trip and h.acts or {}) do
				local n, dos = 0, 0
				for _, o in ipairs(plan.stops) do if o.work == s.work then n = n + 1 if o.kind == "do" or o.kind == "run" then dos = dos + 1 end end end
				local share = dos > 0 and ((s.kind == "do" or s.kind == "run") and 1 / dos or 0) or 1 / math.max(1, n)
				trip.xp = trip.xp + ((s.work and s.work.xp or 0) + (s.work and s.work.fight or 0)) * share
			end
		end
		Close()
		for _, r in pairs(runs) do
			if r.xp / (r.sec / 3600) < 8000 + 150 * p[1] then Flag("RUN", string.format("%s: %d minutes for %d XP", r.name, r.sec / 60, r.xp)) end
		end
	end
end
local s = {} for k, n in pairs(kinds) do s[#s + 1] = k .. " " .. n end table.sort(s)
print(string.format("A loop has %.1f long ways, %.1f of them to another zone", (longs or 0) / math.max(1, loops), (moves or 0) / math.max(1, loops)))
if os.getenv("SPLIT") then
	local t = {} for k, n in pairs(nears) do t[#t + 1] = k .. " " .. n end table.sort(t)
	print("Offered where you stand and not on the list: " .. table.concat(t, ", "))
end
if os.getenv("BELOW") then
	for d = -3, 8 do
		local b = below[d]
		if b then print(string.format("BELOW    %2d level%s %s: %3d quests, %7d XP, %.1fk XP an hour of their own work and ways", math.abs(d), math.abs(d) == 1 and "" or "s", d < 0 and "above" or "below", b.n, b.xp, b.sec > 0 and b.xp / b.sec * 3.6 or 0)) end
	end
end
print(string.format("All loops together: %d quests, %d XP, %.1f hours. In company: %d quests (%d XP). Put back by a second look: %d quests (%d XP).", quests, xpAll, secAll / 3600,
	news.COMPANY or 0, xpNews.COMPANY or 0, news.AGAIN or 0, xpNews.AGAIN or 0))
print(string.format("Pick-ups the list goes back to a town for, though they were open the first time: %d. Moved to the first visit: %d.", late, news.EARLY or 0))
print(string.format("%s %s" .. (os.getenv("STYLE") and ", style " .. os.getenv("STYLE") or "") .. (GROUP > 1 and ", " .. GROUP .. " of you" or "") .. ": %d loops, %.1fk XP an hour, %.0f%% of the time on the way. Flags: %s", SIDE, class, loops, rate / loops / 1000, away / loops * 100, #s > 0 and table.concat(s, ", ") or "none"))
-- FAR=2: that many FAR flags are known and looked at (NEXT.md), so a release doesn't stop on them. Any other flag, or one more FAR, still does.
local far = tonumber(os.getenv("FAR") or "")
if #s > 0 and not (far and #s == 1 and (kinds.FAR or 0) > 0 and kinds.FAR <= far) then os.exit(1) end
