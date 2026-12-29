-- Marching Orders: learned flight paths, and when flying beats walking.
-- The route's directions are walking directions. When this character knows a flight point
-- near the destination and one near where they stand, and flying is clearly faster,
-- the arrow sends them to the flight master instead.
local _, ns = ...
local U = ns.Util

local Flight = {}
ns.Flight = Flight

local legs = {}               -- flights worked out so far (Flight.Seconds)
local RUN_SPEED = 7          -- yards per second on foot
local FLY_SPEED = 25         -- yards per second along a straight line (flight paths curve)
local FLY_OVERHEAD = 40      -- seconds to talk to the flight master, take off and land
local TALK = 12              -- the same without the air part, when that's been timed
local MIN_WALK = 700         -- don't bother with flights for walks shorter than this
local SAVINGS = 0.7          -- flying must take at most this share of the walking time

local function Key(name)
	name = U.SafeString(name)
	if not name then
		return nil
	end
	-- Taxi map names read "Astranaar, Ashenvale"; the data uses "Astranaar".
	return (name:match("^([^,]+)") or name):lower():gsub("^%s+", ""):gsub("%s+$", "")
end

-- Which ones you have: what the flight master's own map shows, and where you've flown. Nothing else knows. (The game's list for a zone
-- says "discovered" to every one of them on Forever: until v0.54 a hunter of 39 "had" 40, Everlook and Cenarion Hold among them, and the
local function Known()
	if not ns.char.paths then
		ns.char.paths, ns.char.taxi = {}, nil
		Flight.LearnFromRecording()
	end
	return ns.char.paths
end

function Flight.Names()
	local out = {}
	for k in pairs(Known()) do
		if not k:find("^zz") then out[#out + 1] = (k:gsub("(%a)([%a']*)", function(a, b) return a:upper() .. b end)) end
	end
	table.sort(out)
	return out
end

local Guess -- (below)
function Flight.Sure(node)
	local k = Key(node)
	return k and Known()[k] or false
end
function Flight.Knows(node)
	local k = Key(node)
	return k and (Known()[k] or Guess()[k]) or false
end

function Flight.Learn(node)
	local k = Key(node)
	if k and not k:find("^zz") and not Known()[k] then
		Known()[k] = true
		legs = {}
		return true
	end
end

-- What the open flight map offers: the place you're at, and { [name] = slot } for every one you can fly to from here.
local function Offers()
	local here, to, E = nil, {}, Enum and Enum.FlightPathState
	local function Node(name, state, slot)
		local k = Key(name)
		if not k or k:find("^zz") then return end
		if state == "CURRENT" or state == (E and E.Current or 0) then here = k
		elseif state == "REACHABLE" or state == (E and E.Reachable or 1) then to[k] = slot or to[k] or true end
	end
	if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
		local okM, taxiMap = pcall(GetTaxiMapID or error)
		for _, mapID in ipairs({ okM and taxiMap or 0, C_Map.GetBestMapForUnit("player") or 0 }) do
			local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
			if U.AreNumbers(mapID) and mapID > 0 and ok and type(nodes) == "table" then
				for _, node in ipairs(nodes) do Node(node.name, node.state, node.slotIndex) end
			end
		end
	end
	if NumTaxiNodes and TaxiNodeName and TaxiNodeGetType then
		local ok, n = pcall(NumTaxiNodes)
		for i = 1, (ok and tonumber(n) or 0) do Node(TaxiNodeName(i), TaxiNodeGetType(i), i) end
	end
	return here, to
end

-- Read the open flight map: the place you're at and every one it can take you to are yours. Returns how many were new.
local stand -- where you talked to a flight master last
function Flight.ReadTaxiMap()
	local here, to = Offers()
	stand = here or stand
	local learned = here and Flight.Learn(here) and 1 or 0
	for name in pairs(to) do if Flight.Learn(name) then learned = learned + 1 end end
	if here or next(to) then -- (from here on it's sure which ones of this continent you don't have)
		local c = ns.MapToWorld(ns.GetPlayerMapPos())
		ns.char.pathsTold = ns.char.pathsTold or {}
		if c and not ns.char.pathsTold[c] then
			local was = {}
			for k in pairs(Guess()) do was[k] = true end
			ns.char.pathsTold[c] = true
			Flight.Forget()
			for k in pairs(was) do was[k] = not Flight.Knows(k) or nil end -- the ones we thought you had, and you don't
			if learned > 0 or next(was) then ns:Fire("MarchingOrders_Paths", was) end
		end
	end
	return learned
end
local function Told(c) return ns.char.pathsTold and ns.char.pathsTold[c] or false end

local worldCache = {}
function Flight.ResetWorld() worldCache = {} Flight.Forget() end -- tests

-- Until then the ones where you've been are probably yours.
-- The game knows where you've been; a city is looked up from outside, where its zone's map shows it.
local GATES = { [1453] = { 1429, 0.32, 0.49 }, [1455] = { 1426, 0.53, 0.35 }, [1454] = { 1411, 0.455, 0.12 }, [1456] = { 1412, 0.396, 0.357 }, [1458] = { 1420, 0.62, 0.72 } }
local HOME = { Human = "stormwind", Dwarf = "ironforge", Gnome = "ironforge", NightElf = "rut'theran village", Orc = "orgrimmar", Troll = "orgrimmar", Tauren = "thunder bluff", Scourge = "undercity" }
function Flight.Been(m)
	local f = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition
	if not (f and CreateVector2D) or m[1] == 1450 then return false end -- (nothing on Moonglade's map is ever dark: a level 1 had "been" there)
	local at = GATES[m[1]] or m
	local ok, ids = pcall(f, at[1], CreateVector2D(at[2], at[3]))
	return ok and type(ids) == "table" and #ids > 0
end
local guess, guessAt
function Flight.Forget() guess, legs = nil, {} end
Guess = function()
	if guess and GetTime() - guessAt < 60 and GetTime() >= guessAt then return guess end
	local was, more = guess, false
	guess, guessAt = {}, GetTime()
	local side, race = UnitFactionGroup("player"), select(2, UnitRace("player"))
	for _, m in ipairs(ns.FlightMasters or {}) do
		local k = Key(m[4])
		if (not m[6] or m[6] == side) and not Known()[k] and not Told((ns.MapToWorld(m[1], m[2], m[3]))) and (k == HOME[race] or Flight.Been(m)) then
			guess[k] = true
			more = more or not (was and was[k])
		end
	end
	if more then legs = {} end -- (ways through a place that counts now)
	return guess
end

-- Seconds in the air from one flight master to another over the ones you know: false when they aren't connected that way, nil
-- when nobody has timed them (Forever's new zones).
-- (legs: [from] = { [to] = seconds }, forgotten when you learn a new one)
local function Named(name) -- as the table of times writes it
	local k = Key(name)
	if not legs.names then
		legs.names = {}
		for n in pairs(ns.FlightTimes or {}) do legs.names[Key(n)] = n end
	end
	return k and legs.names[k]
end
function Flight.Seconds(from, to)
	local flown = ns.db and ns.db.flown and from and to and ns.db.flown[(Key(from) or "") .. ">" .. (Key(to) or "")]
	if flown then return flown end -- (you've done this one: Landed)
	from, to = Named(from), Named(to)
	if not (from and to) then return nil end
	if from == to then return 0 end
	local row = legs[from]
	if not row then
		row = { [from] = 0 }
		legs[from] = row
		local done = {}
		while true do -- (a couple of dozen places: no need for anything clever)
			local at, best
			for n, t in pairs(row) do if not done[n] and (not best or t < best) then at, best = n, t end end
			if not at then break end
			done[at] = true
			for n, t in pairs(ns.FlightTimes[at] or {}) do
				local all = best + t + (at ~= from and 2 or 0) -- (a dip at each place you pass)
				if Flight.Knows(n) and all < (row[n] or math.huge) then row[n] = all end
			end
		end
	end
	local t = row[to] or false
	-- (Frequent Flier, a Legacy perk: a fifth faster)
	return t and t > 0 and ns.Legacy and ns.Legacy.Quick and ns.Legacy.Quick() and t * 0.8 or t
end

local function Allowed(faction)
	return not faction or faction == UnitFactionGroup("player")
end

-- World position (continent, x, y in yards) for a flight master row.
local function MasterWorld(m)
	local w = worldCache[m]
	if not w then
		local c, x, y = ns.MapToWorld(m[1], m[2], m[3])
		if not c then return nil end -- (asked before the maps were there: ask again, don't remember that)
		w = { c = c, x = x, y = y }
		worldCache[m] = w
	end
	return w.c, w.x, w.y
end

local function NearestKnown(c, x, y, except)
	local best, bestD
	for _, m in ipairs(ns.FlightMasters or {}) do
		if m ~= except and Allowed(m[6]) and Flight.Knows(m[4]) then
			local mc, mx, my = MasterWorld(m)
			if mc == c then
				local d = U.Distance(x, y, mx, my)
				if not bestD or d < bestD then
					best, bestD = m, d
				end
			end
		end
	end
	return best, bestD
end

-- Is flying to (mapID, x, y) faster than walking? Returns a plan { from = master, to = master,
-- walk = seconds, fly = seconds } or nil. `sticky` keeps a plan already shown unless it stops paying off. `planned`: the loop says
function Flight.Plan(mapID, x, y, sticky, planned)
	if not ns.FlightMasters then
		return nil
	end
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy = ns.MapToWorld(pMap, px, py)
	local dc, dwx, dwy = ns.MapToWorld(mapID, x, y)
	if not (pc and dc) or pc ~= dc then
		return nil
	end
	-- yards on foot: the real way where the walking map knows it (Core/Ways.lua), else a straight line plus a bit, as the planner has it
	local function Foot(a, b)
		local known = ns.Ways and ns.Ways.Cost(a, b)
		local d = known or U.Distance(a.x, a.y, b.x, b.y)
		return known or d * (d > 900 and 1.4 or d > 320 and 1.25 or 1)
	end
	local here, there = { c = pc, x = pwx, y = pwy, m = pMap, mx = px, my = py }, { c = dc, x = dwx, y = dwy, m = mapID, mx = x, my = y }
	local walkYards = Foot(here, there)
	if walkYards < MIN_WALK then
		return nil
	end
	local to = NearestKnown(dc, dwx, dwy)
	if not to then
		return nil
	end
	local from = NearestKnown(pc, pwx, pwy, to)
	if not from then
		return nil
	end
	local _, fx, fy = MasterWorld(from)
	local _, tx, ty = MasterWorld(to)
	local walk = walkYards / RUN_SPEED
	local air = Flight.Seconds(from[4], to[4])
	if air == false then return nil end
	local lead = Foot(here, { c = pc, x = fx, y = fy, m = from[1], mx = from[2], my = from[3] })
	local tail = Foot({ c = dc, x = tx, y = ty, m = to[1], mx = to[2], my = to[3] }, there)
	local fly = (lead + tail) / RUN_SPEED + (air and air + TALK or U.Distance(fx, fy, tx, ty) / FLY_SPEED + FLY_OVERHEAD)
	if fly <= walk * (planned and 1.1 or sticky and 0.9 or SAVINGS) then
		return { from = from, to = to, walk = walk, fly = fly }
	end
end

-- Flight leg toward a point (the step, or the route's next walking leg), cached briefly
-- because the arrow asks every frame.
local cache = { t = 0 }
function Flight.LegFor(point)
	if not (point and point.mapID and point.x) or not ns.db.options.useFlights then
		return nil
	end
	if UnitOnTaxi and UnitOnTaxi("player") then
		return nil
	end
	local now = GetTime()
	local key = point.mapID .. ":" .. point.x .. ":" .. point.y
	if cache.key == key and now - cache.t < 1 then
		return cache.leg
	end
	local plan = Flight.Plan(point.mapID, point.x, point.y, cache.key == key and cache.leg ~= nil, point.fly)
	local leg
	if plan then
		leg = {
			mapID = plan.from[1], x = plan.from[2], y = plan.from[3], flight = true,
			label = string.format("Fly to %s (%s)", plan.to[4], plan.from[5]), short = "Fly to " .. plan.to[4],
			saves = plan.walk - plan.fly, to = plan.to[4],
		}
	end
	cache.key, cache.t, cache.leg = key, now, leg
	return leg
end

function Flight.Count()
	local n = 0
	for _ in pairs(Known()) do
		n = n + 1
	end
	return n
end

-- since Marching Orders is here. maps = only on these.
function Flight.Missing(maps)
	local out = {}
	for _, m in ipairs(ns.FlightMasters or {}) do
		if Allowed(m[6]) and (not maps or maps[m[1]]) and not Flight.Knows(m[4]) and Told((MasterWorld(m))) then
			out[#out + 1] = { name = m[4], npc = m[5], mapID = m[1], x = m[2], y = m[3] }
		end
	end
	return out
end

-- Flight masters close to you that you haven't talked to yet, nearest first:
-- { name, npc, mapID, x, y, yards }.
function Flight.MissingNear(maxYards)
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, wx, wy = ns.MapToWorld(pMap, px, py)
	if not pc or not Told(pc) then return {} end
	local out = {}
	for _, m in ipairs(ns.FlightMasters or {}) do
		if Allowed(m[6]) and not Flight.Knows(m[4]) then
			local c, x, y = MasterWorld(m)
			local yards = c == pc and U.Distance(wx, wy, x, y)
			if yards and yards <= maxYards then out[#out + 1] = { name = m[4], npc = m[5], mapID = m[1], x = m[2], y = m[3], yards = yards } end
		end
	end
	table.sort(out, function(a, b) return a.yards < b.yards end)
	return out
end

------------------------------------------------------------------------
-- map shows the place, so off you go. Shift held: you pick. In the air the arrow says how long it still is, and what it really took is kept
-- for the next plan.
------------------------------------------------------------------------
local open -- the flight map in front of you
local held -- the place you came to fly to isn't on his map after all: the next plan decides, not the next best flight
function Flight.Hold() held = true end
local air -- the flight you're on: { from, to, name, t = taken, up = took off, sec = how long it should be }

local function Board()
	if not open then return end
	if not ns.db.options.autoFly or (IsShiftKeyDown and IsShiftKeyDown()) then open = nil return end
	local t = ns.Waypoint.Target()
	if not (t and t.flight and t.to) or (InCombatLockdown and InCombatLockdown()) then return end
	local _, to = Offers()
	local slot = to[Key(t.to)]
	if type(slot) ~= "number" or type(TakeTaxiNode) ~= "function" then return end
	local ok, cost = pcall(TaxiNodeCost or error, slot)
	local have = GetMoney and GetMoney()
	if ok and U.AreNumbers(cost, have) and cost > have then return end
	open = nil
	if IsMounted and IsMounted() and Dismount then Dismount() end
	TakeTaxiNode(slot)
	return true
end

ns:On("TAXIMAP_OPENED", function()
	local n = Flight.ReadTaxiMap()
	-- In helper mode RestedXP does the routing, so learning a path stays quiet.
	if n > 0 and not (ns.HelperMode and ns.HelperMode()) then
		ns.Print("Learned %d flight path%s. Marching Orders will use %s when it's faster.", n, n == 1 and "" or "s",
			n == 1 and "it" or "them")
	end
	cache.t = 0
	local mine = {}
	open = not held and mine or nil
	held = nil
	-- (a moment for the arrow, which may only now have learned that this one flies there; and again after a stop that ends right here)
	for _, s in ipairs({ 0.4, 1.2, 2.5, 5 }) do ns.After(s, function() if open == mine then ns.Safe(Board) end end) end
end)
ns:On("TAXIMAP_CLOSED", function() open = nil end)

-- Down again: how long it was, when it went where it was meant to.
local function Landed()
	local a = air
	air, ns.char.air = nil, nil
	if a.late then return ns:Fire("MarchingOrders_TargetChanged") end -- (a reload on the way: nobody timed the start)
	local took = U.Round(GetTime() - a.up)
	local c, x, y = ns.MapToWorld(ns.GetPlayerMapPos())
	for _, m in ipairs(ns.FlightMasters or {}) do
		if a.from and Key(m[4]) == a.to and took >= 15 then
			local mc, mx, my = MasterWorld(m)
			if mc == c and x and U.Distance(x, y, mx, my) < 120 then
				ns.db.flown = ns.db.flown or {}
				ns.db.flown[a.from .. ">" .. a.to] = took
			end
		end
	end
	ns:Fire("MarchingOrders_TargetChanged")
end

local function Watch(a)
	local function Look()
		if air ~= a then return end
		if UnitOnTaxi and UnitOnTaxi("player") then a.up = a.up or GetTime()
		elseif a.up then return Landed()
		elseif GetTime() - a.t > 12 then air, ns.char.air = nil, nil return end -- (it never took off)
		ns.After(1, Look)
	end
	ns.After(0.5, Look)
end

-- Took off: the arrow moves on to the destination.
ns:On("MarchingOrders_Flight", function(slot)
	cache.t = 0
	local name = slot and TaxiNodeName and U.SafeString(TaxiNodeName(slot))
	if not name then return end
	local here = Offers() or stand
	local sec = here and Flight.Seconds(here, name)
	air = { from = here, to = Key(name), name = name:match("^([^,]+)") or name, t = GetTime(), sec = sec and sec > 0 and sec or nil }
	ns.char.air = { air.from or false, air.to, air.name, time(), air.sec or false } -- (for after a reload)
	Watch(air)
end)
-- Back from a reload in the air: the same flight goes on.
function Flight.Resume()
	local s = ns.char.air
	ns.char.air = nil
	if not (type(s) == "table" and s[3] and UnitOnTaxi and UnitOnTaxi("player")) or time() - (s[4] or 0) > 1200 then return end
	air = { from = s[1] or nil, to = s[2], name = s[3], t = GetTime(), up = GetTime() - math.max(0, time() - s[4] - 2), sec = s[5] or nil, late = true }
	ns.char.air = s
	Watch(air)
end
ns:On("MarchingOrders_Ready", Flight.Resume)

-- In the air? Then where to (false: nobody knows), and the seconds left when they're known.
function Flight.Air()
	if not (UnitOnTaxi and UnitOnTaxi("player")) then return nil end
	if not (air and air.up) then return false end
	return air.name, air.sec and math.max(0, air.sec - (GetTime() - air.up)) or nil
end

-- Flights taken before Marching Orders could read the flight map: where you flew to, and the flight
-- master you left from, are paths you know.
function Flight.LearnFromRecording()
	for _, e in ipairs(ns.char.recording and ns.char.recording.events or {}) do
		if e.k == "F" then
			Flight.Learn(e.n)
			for _, m in ipairs(ns.FlightMasters or {}) do
				if m[1] == e.m and e.x and math.abs(m[2] - e.x) < 0.02 and math.abs(m[3] - e.y) < 0.02 then
					Flight.Learn(m[4])
				end
			end
		end
	end
end

-- A character that has never opened a flight map here: ask once, so flights can be used.
ns:On("MarchingOrders_Ready", function()
	Flight.LearnFromRecording()
	ns.After(12, function()
		-- Once per character, and not next to RestedXP (it plans the travel then).
		if ns.db.options.useFlights and Flight.Count() == 0 and ns.PlayerLevel() >= 10
			and not ns.char.flightTipShown and not (ns.HelperMode and ns.HelperMode()) then
			ns.char.flightTipShown = true
			ns.Print("Next time you pass a flight master, open the flight map once: then Marching Orders knows your flight paths. "
				.. "Until then it goes by where you've been.")
		end
	end)
end)
