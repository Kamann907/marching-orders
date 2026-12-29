-- Dev-only: works out the main road from level 1 to 60 for one starting zone, offline, from the addon's own data and sums, and writes
-- Data/Roads.lua.
--   lua5.1 tools/roadgen.lua . today   plays today's planner stop by stop from a fresh character: the measure the new road is held against
--   lua5.1 tools/roadgen.lua . gen     plays the town-by-town planner (Core/Loop.lua, L.ByTown) from level 1, list after list, and writes Data/Roads.lua
--       PEEK=26 ZONE=1431: what the planner sees at that level (every zone, and each quest of that one)   DEBUG=1: every list
--       FLOOR, CAREFUL, GAP and MOVE, SEA, MANY, FEW, SOON, LINE, SHARE, ENTRY: other numbers to try (the defaults made the road that's in)
--   lua5.1 tools/roadgen.lua . missed  plays Data/Roads.lua, then names every quest it never does and what keeps it off (FROM=27 TO=40 NAMES=30)
--   lua5.1 tools/roadgen.lua . play    plays Data/Roads.lua step by step and checks every step (research/road-check.txt)
--   lua5.1 tools/roadgen.lua . text    the road for a person to read (research/road-nightelf.md)
--       CLASS=WARRIOR (HUNTER, ROGUE, PRIEST, DRUID)   UPTO=60   QUIET=1   ROAD=nightelf
-- It plays the way the game is played: every stop costs the way there (L.Inner.Travel, with the flight paths and the inn it has by then) and
-- the work there (L.Inner.Work, at the level it has by then), a hand-in pays what the quest pays at that level, a level up opens what it opens.
-- A flight master it comes past is talked to, the inn where the quests are becomes home, the hearthstone has its hour.
local repo, MODE = arg[1] or ".", arg[2] or "gen"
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

-- Who walks it. The main road is the same for every class that starts there, so it's worked out for somebody without a pet and without a
local STARTS = {
	nightelf = { side = "Alliance", race = { "Night Elf", "NightElf", 4 }, at = { 1438, 0.587, 0.443 }, classes = { "WARRIOR", "HUNTER", "ROGUE", "PRIEST", "DRUID" } },
}
local CLASSID = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
local ROAD = os.getenv("ROAD") or "nightelf"
local START = assert(STARTS[ROAD], "no such start")
local CLASS = os.getenv("CLASS")
UnitClass = function() if CLASS then return CLASS:sub(1, 1) .. CLASS:sub(2):lower(), CLASS, CLASSID[CLASS] end return "Anybody", "NONE", 0 end
UnitRace = function() return START.race[1], START.race[2], START.race[3] end
C_SpellBook = { IsSpellKnown = function(id) return id == 6603 end }
C_AddOns.IsAddOnLoaded = function() return false end
MarchingOrdersDB, MarchingOrdersCharDB = nil, nil
fire("ADDON_LOADED", "MarchingOrders") fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD", true, false)
for _ = 1, 4 do runTimers() end
ns.Ways.Forget() ns.Ways.Load(0) ns.Ways.Load(1)
local L, Q, U = ns.Loop, ns.Quests, ns.Util
local I = L.Inner
local NEEDS = assert(loadstring("return " .. assert(io.open(repo .. "/Core/Loop.lua")):read("*a"):match("local NEEDS = (%b{})")))()
local SLACK = 1.4 -- what real play takes over the sums (L.Slack with the walking map read)
local UPTO = tonumber(os.getenv("UPTO") or "") or 60
local QUIET = os.getenv("QUIET")
-- (the game names its maps itself; out here somebody has to)
local MAPS = { [1411] = "Durotar", [1412] = "Mulgore", [1413] = "The Barrens", [1416] = "Alterac Mountains", [1417] = "Arathi Highlands", [1418] = "Badlands", [1419] = "Blasted Lands",
	[1420] = "Tirisfal Glades", [1421] = "Silverpine Forest", [1422] = "Western Plaguelands", [1423] = "Eastern Plaguelands", [1424] = "Hillsbrad Foothills", [1425] = "The Hinterlands",
	[1426] = "Dun Morogh", [1427] = "Searing Gorge", [1428] = "Burning Steppes", [1429] = "Elwynn Forest", [1430] = "Deadwind Pass", [1431] = "Duskwood", [1432] = "Loch Modan",
	[1433] = "Redridge Mountains", [1434] = "Stranglethorn Vale", [1435] = "Swamp of Sorrows", [1436] = "Westfall", [1437] = "Wetlands", [1438] = "Teldrassil", [1439] = "Darkshore",
	[1440] = "Ashenvale", [1441] = "Thousand Needles", [1442] = "Stonetalon Mountains", [1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow Marsh", [1446] = "Tanaris",
	[1447] = "Azshara", [1448] = "Felwood", [1449] = "Un'Goro Crater", [1450] = "Moonglade", [1451] = "Silithus", [1452] = "Winterspring", [1453] = "Stormwind City", [1454] = "Orgrimmar",
	[1455] = "Ironforge", [1456] = "Thunder Bluff", [1457] = "Darnassus", [1458] = "Undercity", [2482] = "Mount Hyjal", [2521] = "Zephras Isle", [2548] = "Riverglades", [2652] = "Shen'dralas" }
ns.MapName = function(m) return MAPS[m] or ("map " .. tostring(m)) end
local function say(...) if not QUIET then print(string.format(...)) io.stdout:flush() end end

------------------------------------------------------------------------
-- The character it plays: { level, xp, here, clock, way, deaths, bind, hearthAt, zone, steps = {} } and the game's own quest log (G.quests)
------------------------------------------------------------------------
local S -- the planner's picture, kept in step with the one here
local PATH_NEAR, PATH_TALK = tonumber(os.getenv("PATH_NEAR") or "") or 350, 10
local INN_NEAR, INN_TALK, INN_FAR = 160, 12, 900
local HEARTH, HOUR = 25, 3600
local RIDE_LEVEL, RIDE_SPEED = 40, 10 -- from 40 on a mount carries you on the long ways: a bit under the 60% it adds, the fights are on foot

-- How picky a list is: what a quest has to pay of plain killing to be on it is KILLING (0.85) * cut / 0.33 (Core/Loop.lua, Grow).
local STYLE = {}
for k, v in pairs(L.STYLES[1]) do STYLE[k] = v end
STYLE.cut = tonumber(os.getenv("CUT") or "") or 0.15 -- (the planner's own is 0.33: with that a list is three quests and the road never stays in a zone)
STYLE.trip = tonumber(os.getenv("TRIP") or "") or STYLE.trip
STYLE.floor = tonumber(os.getenv("FLOOR") or "") or STYLE.floor -- (what a quest has to pay of plain killing for its own way: Core/Loop.lua, "Town by town")
local KILL = tonumber(os.getenv("KILL") or "") or 28 -- seconds from one pull to the next (L.KillTime before the fight coach has measured yours)
local NOSEA = tonumber(os.getenv("NOSEA") or "") or 20 -- below this level the road stays on the continent you start on
for k in pairs(L.TOWN) do L.TOWN[k] = tonumber(os.getenv(k:upper()) or "") or L.TOWN[k] end -- (MOVE, SEA, MANY, FEW, SOON, LINE: how zones are compared, Core/Loop.lua)
local CAREFUL = tonumber(os.getenv("CAREFUL") or "") or 0.15 -- a quest with this chance of a death or more isn't on the main road (the planner's own limit is 0.3)
local REACH = tonumber(os.getenv("REACH") or "") or 2 -- levels a list may count on gaining on its way
local side = START.side
local MASTERS, INNS = {}, {}
for i, m in ipairs(ns.FlightMasters) do
	if not m[6] or m[6] == side then MASTERS[#MASTERS + 1] = { n = i, name = m[4], npc = m[5], w = I.World(m[1], m[2], m[3]) } end
end
for i, n in ipairs(ns.Inns) do if n[5]:find(side:sub(1, 1), 1, true) then INNS[#INNS + 1] = { n = i, name = n[4], w = I.World(n[1], n[2], n[3]) } end end

local function Yards(a, b) return a.c == b.c and U.Distance(a.x, a.y, b.x, b.y) or 1e9 end

local Sim = {}
Sim.__index = Sim

function Sim.New()
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopList, MarchingOrdersCharDB.loopLog, MarchingOrdersCharDB.deaths, MarchingOrdersCharDB.loopSkips = nil, nil, nil, {}, nil
	MarchingOrdersCharDB.paths, MarchingOrdersCharDB.pathsTold, MarchingOrdersCharDB.guide = {}, { [0] = true, [1] = true }, nil
	GetBindLocation = function() return nil end
	G.quests, G.level, G.xp, G.maxXP, G.rested = {}, 1, 0, NEEDS[1], 0
	G.mapID, G.px, G.py = START.at[1], START.at[2], START.at[3]
	ns.Flight.Forget()
	L.Reset()
	S = assert(I.Begin(), "nowhere to stand")
	S.ways, S.group, S.style, S.wanted, S.rested = true, 1, STYLE, {}, 0
	for _, m in ipairs(MASTERS) do m.w = I.World(m.w.m, m.w.mx, m.w.my) end -- (the planner forgot its places: the same ones again)
	for _, n in ipairs(INNS) do n.w = I.World(n.w.m, n.w.mx, n.w.my) end
	local sim = setmetatable({ level = 1, xp = 0, here = S.here, clock = 0, way = 0, deaths = 0, hearthAt = 0, steps = {}, moves = 0, quests = 0, ground = 0, live = false }, Sim)
	sim:Sync()
	return sim
end

-- Put the planner's picture in step.
function Sim:Sync()
	G.level, G.xp, G.maxXP, G.mapID, G.px, G.py = self.level, self.xp, NEEDS[self.level] or NEEDS[59], self.here.m, self.here.mx, self.here.my
	S.level, S.xp, S.here, S.works, S.done, S.air, S.graves = self.level, self.xp, self.here, {}, {}, nil, nil
	S.log, S.held = {}, {}
	for id, q in pairs(G.quests) do if q.onQuest then S.log[#S.log + 1] = id S.held[id] = true end end
	table.sort(S.log)
	local ready = self.bind and self.clock >= self.hearthAt
	S.home, S.homeName = ready and self.bind.w or nil, ready and self.bind.name or nil
	S.stay, S.ahead, S.reach, S.careful = self.zone, not self.live or nil, not self.live and REACH or nil, not self.live and CAREFUL or nil
	S.speed = self.level >= RIDE_LEVEL and RIDE_SPEED or 7
	S.kill = KILL
	I.State(S)
end

-- Everything that can be put back: for looking ahead and coming back.
function Sim:Save()
	local quests = {}
	for id, q in pairs(G.quests) do
		local o
		if q.objectives then o = {} for i, e in ipairs(q.objectives) do o[i] = { text = e.text, finished = e.finished, numRequired = e.numRequired, numFulfilled = e.numFulfilled } end end
		quests[id] = { onQuest = q.onQuest, done = q.done, objectives = o, title = q.title }
	end
	local paths = {}
	for k in pairs(MarchingOrdersCharDB.paths) do paths[k] = true end
	local copy = {}
	for k, v in pairs(self) do copy[k] = v end
	copy.steps = #self.steps
	return { sim = copy, quests = quests, paths = paths }
end
function Sim:Load(snap)
	local steps = self.steps
	for k in pairs(self) do self[k] = nil end
	for k, v in pairs(snap.sim) do self[k] = v end
	for i = #steps, snap.sim.steps + 1, -1 do steps[i] = nil end
	self.steps = steps
	local quests = {}
	for id, q in pairs(snap.quests) do
		local o
		if q.objectives then o = {} for i, e in ipairs(q.objectives) do o[i] = { text = e.text, finished = e.finished, numRequired = e.numRequired, numFulfilled = e.numFulfilled } end end
		quests[id] = { onQuest = q.onQuest, done = q.done, objectives = o, title = q.title }
	end
	G.quests = quests
	local same = true
	for k in pairs(snap.paths) do if not MarchingOrdersCharDB.paths[k] then same = false end end
	for k in pairs(MarchingOrdersCharDB.paths) do if not snap.paths[k] then same = false end end
	if not same then
		MarchingOrdersCharDB.paths = {}
		for k in pairs(snap.paths) do MarchingOrdersCharDB.paths[k] = true end
		ns.Flight.Forget()
		I.Paths()
	end
	self:Sync()
end

function Sim:Gain(xp)
	self.xp = self.xp + xp
	local up = false
	while self.level < 60 and self.xp >= NEEDS[self.level] do self.xp, self.level, up = self.xp - NEEDS[self.level], self.level + 1, true end
	if self.level >= 60 then self.xp = 0 end
	G.level, G.xp, G.maxXP = self.level, self.xp, NEEDS[self.level] or NEEDS[59]
	return up
end
function Sim:Total() -- all the XP so far
	local sum = self.xp
	for l = 1, self.level - 1 do sum = sum + NEEDS[l] end
	return sum
end

local SHOW = os.getenv("SHOW")
local WORDS = { get = "Pick up", ["do"] = "Do", hand = "Hand in", path = "Flight path", home = "Make home", grind = "Kill to level" }
function Sim:Step(kind, at, way, sec, a, b, c)
	if SHOW and not self.quiet then
		local q = (kind == "get" or kind == "do" or kind == "hand") and Q.Get(a)
		local what = q and (q.name .. (b and ": " .. q.parts[b].name or "") .. " [" .. q.level .. "]") or kind == "path" and ns.FlightMasters[a][4] or kind == "home" and ns.Inns[a][4] or tostring(a or "")
		print(string.format("%5.2fh L%-2d %-11s %-52s %-18s %4d+%4ds %s", self.clock * SLACK / 3600, self.level, WORDS[kind] or kind, what:sub(1, 52), ns.MapName(at.m) .. string.format(" %.0f,%.0f", at.mx * 100, at.my * 100), way, sec, c or ""))
	end
	if self.zone and at.m ~= self.zone then self.moves = self.moves + 1 end
	if self.zone and I.Area(at.m) ~= I.Area(self.zone) then self.zones = (self.zones or 0) + 1 end
	if at.c ~= self.here.c then self.seas = (self.seas or 0) + 1 end
	if kind == "grind" then self.camped, self.longest = (self.camped or 0) + sec, math.max(self.longest or 0, sec) end
	self.zone = at.m
	self.clock, self.way, self.here = self.clock + way + sec, self.way + way, at
	self.steps[#self.steps + 1] = { kind = kind, at = at, way = way, sec = sec, a = a, b = b, c = c, level = self.level, xp = self.xp, clock = self.clock }
end

-- Flight masters next to where you are (or a dock you used) that you haven't talked to.
function Sim:Masters(at)
	for _, m in ipairs(MASTERS) do
		if not ns.Flight.Sure(m.name) and Yards(at, m.w) <= PATH_NEAR then
			local t = at == self.here and I.Travel(self.here, m.w) or Yards(at, m.w) / S.speed * 1.25
			ns.Flight.Learn(m.name)
			I.Paths()
			self:Step("path", m.w, t, PATH_TALK, m.n)
		end
	end
end

-- The inn where most of this list's people are becomes home (Core/Errands.lua, Home: four of them, and the stone leads somewhere else).
function Sim:Inn(stops, from, early)
	if self.level < (early and 4 or 8) then return end
	local best, most
	for _, n in ipairs(INNS) do
		local count = 0
		for _, s in ipairs(stops) do if (s.kind == "get" or s.kind == "hand") and Yards(s.at, n.w) <= INN_NEAR then count = count + 1 end end
		if count >= 4 and (not most or count > most) then best, most = n, count end
	end
	if best and not (self.bind and Yards(self.bind.w, best.w) <= INN_FAR) then return best end
end

local DOCKS
local function Dock(name)
	if not DOCKS then
		DOCKS = {}
		for _, b in ipairs(L.BOATS) do DOCKS[b[1]] = DOCKS[b[1]] or I.World(b[2][1], b[2][2], b[2][3]) DOCKS[b[3]] = DOCKS[b[3]] or I.World(b[4][1], b[4][2], b[4][3]) end
	end
	return DOCKS[name]
end

-- One stop of a list: the way there, the work, what it pays. inn = the one to make home when you're next to it.
function Sim:Stop(s, inn, share)
	if s.kind == "town" then -- the follower's own: a flight master, an inn, a camp
		local e, way = s.work.errand, I.Travel(self.here, s.at)
		if e.key:find("^path:") then
			local n
			for i, m in ipairs(ns.FlightMasters) do if m[4] == e.key:sub(6) and (not m[6] or m[6] == side) then n = i end end
			self:Step("path", s.at, way, PATH_TALK, n)
			ns.Flight.Learn(e.key:sub(6))
			I.Paths()
		elseif e.key:find("^home:") then
			local n
			for i, inn_ in ipairs(ns.Inns) do if inn_[4] == e.key:sub(6) then n = i end end
			self:Step("home", s.at, way, INN_TALK, n)
			self.bind = { n = n, name = e.key:sub(6), w = s.at }
			MarchingOrdersCharDB.bindAt = { name = e.key:sub(6), m = s.at.m, x = s.at.mx, y = s.at.my }
		elseif e.key:find("^camp:") then
			local need = -self.xp
			for l = self.level, e.level - 1 do need = need + NEEDS[l] end
			self:Step("grind", s.at, way, need / I.KillPay(), e.level)
			self.ground = self.ground + need
			return self:Gain(need)
		end
		return false
	end
	local way, leg = I.Travel(self.here, s.at)
	local stone = s.leg and s.leg.kind == "hearth" and self.bind and self.clock >= self.hearthAt
	if stone then
		local t = HEARTH + I.Travel(self.bind.w, s.at)
		if t < way then way, leg, self.hearthAt = t, { kind = "hearth" }, self.clock + HOUR / SLACK end
	end
	if leg and leg.kind == "boat" and not self.byroad then -- the flight masters by the docks
		for _, d in ipairs({ leg.dock, Dock(leg.to) }) do
			for _, m in ipairs(MASTERS) do
				if not ns.Flight.Sure(m.name) and Yards(d, m.w) <= PATH_NEAR then
					ns.Flight.Learn(m.name)
					I.Paths()
					self.clock = self.clock + PATH_TALK + 2 * Yards(d, m.w) / S.speed * 1.25
					self.steps[#self.steps + 1] = { kind = "path", at = m.w, way = 0, sec = PATH_TALK, a = m.n, level = self.level, xp = self.xp, clock = self.clock }
				end
			end
		end
	end
	local id, part = s.q.id, nil
	for i, p in ipairs(s.q.parts or {}) do if p == s.part then part = i end end
	-- the work as it is at the level you have when you get there (a list is made with the level of its first minute)
	local sec, fight = s.sec or 0, (s.work.fight or 0) * (share or 1)
	if s.kind == "do" and s.part then
		self:Sync()
		local w, open = I.Work(id), 0
		for _, o in ipairs(w and w.stops or {}) do if o.kind == "do" then open = open + 1 if o.part == s.part then sec = o.sec end end end
		if w and open > 0 then fight = w.fight / open end
	end
	self:Step(s.kind, s.at, way, sec, id, part, leg and leg.kind)
	local up = false
	local q = G.quests[id]
	if s.kind == "get" then
		local o = {}
		for i, p in ipairs(s.q.parts) do o[i] = { text = p.name, finished = p.kind == "q", numRequired = p.work, numFulfilled = 0 } end
		G.quests[id] = { onQuest = true, objectives = o, title = s.q.name }
	elseif s.kind == "do" then
		if q and part and q.objectives[part] then q.objectives[part].finished, q.objectives[part].numFulfilled = true, q.objectives[part].numRequired end
		up = self:Gain(fight)
		self.ground = self.ground + fight
		if s.part then self.deaths = self.deaths + I.PartRisk(s.part, 1, s.q) end
	elseif s.kind == "hand" then
		G.quests[id] = { done = true }
		self.quests = self.quests + 1
		up = self:Gain(Q.XP(id, self.level))
	end
	if not self.byroad then self:Masters(self.here) end
	if inn and Yards(self.here, inn.w) <= INN_NEAR then
		self:Step("home", inn.w, I.Travel(self.here, inn.w), INN_TALK, inn.n)
		self.bind, self.hearthAt = inn, self.hearthAt
	end
	return up
end

-- Nothing worth doing: a level at the nearest camp of your level (L.BuildRoad does the same), or where you stand.
function Sim:Grind(near)
	local camp = I.Camp()
	if camp and self.level < NOSEA and camp.at.c ~= self.here.c then camp = nil end -- (not over the sea for a camp either: kill where you are)
	if camp and near and I.Area(camp.at.m) ~= I.Area(self.here.m) then camp = nil end -- (to fill a gap: what's around you)
	local need = NEEDS[self.level] - self.xp
	local at, way = self.here, 0
	local spot
	if camp then
		at, way = camp.at, camp.travel
		for i, g in ipairs(ns.GoldSpots) do if g == camp.spot then spot = i end end
	end
	self:Step("grind", at, way, need / I.KillPay(), self.level + 1, spot)
	self.ground = self.ground + need
	self:Gain(need)
end

-- A list of stops, played until it's done or a level is up (the game plans again then). Returns how many stops it played.
function Sim:Play(p, most, through)
	local inn = not p.road and self:Inn(p.stops, self.here, not self.live)
	local parts = {}
	for _, s in ipairs(p.stops) do if s.work and s.kind == "do" then parts[s.work] = (parts[s.work] or 0) + 1 end end
	local n, dead = 0, {}
	for _, s in ipairs(p.stops) do
		n = n + 1
		-- (a quest the list counted on and that isn't open after all: it and its stops wait for the next list)
		if s.kind == "get" and not dead[s.work] and not Q.Can(s.q.id) then dead[s.work] = true self.late = (self.late or 0) + 1 end
		if not dead[s.work] and (s.kind == "get" or s.kind == "town" or G.quests[s.q.id] and G.quests[s.q.id].onQuest) then
			local up = self:Stop(s, inn, s.work and parts[s.work] and 1 / parts[s.work] or 1)
			if inn and self.bind == inn then inn = nil end
			if self.level >= 60 or (up and not through) or (most and n >= most) then break end
		end
	end
	return n
end

-- What the planner would do from here: { plan }, best first.
function Sim:Plans(minutes)
	self:Sync()
	minutes = minutes or math.min(S.style.ahead, 20 + 13 * self.level)
	local plans = I.Compare(minutes * 60 / SLACK)
	local out = {}
	for _, p in ipairs(plans) do if #p.stops > 0 and p.seconds >= 60 then out[#out + 1] = p end end
	return out
end
local function Pay(p) return (p.xp + p.kills) / p.seconds end

function Sim:Report(name)
	local quest = self:Total() - self.ground
	return string.format("%s: level %d after %.1f h (%.1f h of sums), %.1fk XP an hour, %.0f%% of the time on the way, %d quests, %.0f%% of the XP from hand-ins, %d zone changes (%d map changes, %d sea crossings), %.1f h at camps (the longest %.1f h), %.1f deaths expected, %d steps",
		name, self.level, self.clock * SLACK / 3600, self.clock / 3600, self:Total() / (self.clock * SLACK) * 3.6, self.way / self.clock * 100, self.quests, quest / self:Total() * 100, self.zones or 0, self.moves, self.seas or 0,
		(self.camped or 0) * SLACK / 3600, (self.longest or 0) * SLACK / 3600, self.deaths, #self.steps)
end

------------------------------------------------------------------------
-- today: the planner as it is, one list after another, the way the game would hand them to you
------------------------------------------------------------------------
-- CAMP=1: with L.BuildRoad's rule, a level at a camp whenever the best list pays less than plain killing. REPLAN=end: a list is played to its
-- end even when a level comes up on the way. MINUTES=200: how far each list looks.
local CAMP, REPLAN, MINUTES, PEEK = os.getenv("CAMP"), os.getenv("REPLAN") or "level", tonumber(os.getenv("MINUTES") or ""), tonumber(os.getenv("PEEK") or "")
local STICK = tonumber(os.getenv("STICK") or "")
-- Stay where you are while that pays at least this share of the best there is anywhere.
local function Sticky(sim, plans, stick)
	local best = plans[1]
	for _, o in ipairs(stick and best and plans or {}) do
		if o.zone == sim.zone and o.quests >= 2 and Pay(o) >= stick * Pay(best) then return o end
	end
	return best
end
local function Today(sim, upto, show)
	local guard, level = 0, sim.level
	while sim.level < upto and guard < 4000 do
		guard = guard + 1
		local plans = sim:Plans(MINUTES)
		local p = Sticky(sim, plans, STICK)
		if PEEK and sim.level >= PEEK then
			print(string.format("at level %d in %s, plain killing pays %.2f a second", sim.level, ns.MapName(sim.here.m), I.KillPay()))
			for _, o in ipairs(plans) do print(string.format("   %-20s %2d quests %5d s  %6d XP + %6d  pays %.2f  score %.2f  first way %d", ns.MapName(o.zone), o.quests, o.seconds, o.xp, o.kills, Pay(o), o.score, o.travel)) end
			PEEK = nil
		end
		if not p or (CAMP and Pay(p) < I.KillPay() and I.Camp()) then sim:Grind() else sim:Play(p, nil, REPLAN == "end") end
		if show and sim.level ~= level then
			level = sim.level
			say("  %2d  %6.1f h  %-22s %4d quests  way %2.0f%%", level, sim.clock * SLACK / 3600, ns.MapName(sim.here.m), sim.quests, sim.way / sim.clock * 100)
		end
	end
	return sim
end

-- why: play today's rule to a level, then say for every quest of a zone what the planner makes of it
if MODE == "why" then
	local sim = Sim.New()
	sim.live = not os.getenv("REACHED")
	CAMP = 1
	Today(sim, UPTO, false)
	sim:Sync()
	local zone = tonumber(os.getenv("ZONE") or "") or sim.here.m
	local all = I.Candidates()
	local by = {}
	for _, w in ipairs(all) do by[w.q.id] = w end
	print(string.format("level %d in %s; plain killing pays %.2f a second; %d candidates in all", sim.level, ns.MapName(sim.here.m), I.KillPay(), #all))
	local n = { cand = 0 }
	for level = sim.level - 7, sim.level + 3 do
		for _, id in ipairs(Q.AtLevel(level)) do
			local q = Q.Get(id)
			if q.giver and q.giver.m == zone and not (q.races or q.classes) then
				local w = by[id]
				local why
				if w then
					n.cand = n.cand + 1
					why = string.format("ok   pays %.2f alone: %5d XP + %5d fights in %4d s (kills %d)", w.solo, w.xp, w.fight, w.inner, w.kills)
				elseif G.quests[id] and G.quests[id].done then why = "done"
				else
					local ok, no, what = Q.Can(id)
					if not ok then why = "closed: " .. tostring(no) .. " " .. tostring(what or "")
					elseif I.TooHard(q) then why = "too hard" .. (q.dungeon and " (dungeon)" or q.elite and " (elite)" or "")
					elseif L.Unwanted(id) then why = "said to skip"
					else local _, no2 = I.Work(id) why = "no work: " .. tostring(no2) end
				end
				n[why:match("^[%a ]+")] = (n[why:match("^[%a ]+")] or 0) + 1
				print(string.format("  [%2d] %-38s %s", q.level, q.name:sub(1, 38), why))
			end
		end
	end
	for k, v in pairs(n) do io.write(k, " ", v, "; ") end print()
	return
end

if MODE == "today" then
	local sim = Sim.New()
	sim.live = true
	Today(sim, UPTO, true)
	print(sim:Report("Today's planner, " .. (CLASS or "anybody")))
	return
end

------------------------------------------------------------------------
-- gen: the town-by-town planner, list after list. (Until v0.70 every choice of zone was played ahead for a level and a half and the quickest
-- taken: with quests and plain killing within a tenth of each other that flipped between camps and zig-zag, and no zone was ever finished.)
------------------------------------------------------------------------
local OUT = os.getenv("OUT") or (repo .. "/Data/Roads.lua")
local GAP = tonumber(os.getenv("GAP") or "") or 1800 -- seconds of sums: killing this long for the next level beats leaving a zone that has more for you then
local Write -- (below)

local function Generate(upto)
	local sim = Sim.New()
	local level, guard, lists, camps = 1, 0, 0, 0
	while sim.level < upto and guard < 9000 do
		guard = guard + 1
		-- Town by town (Core/Loop.lua, CompareTowns): the zone you're in while it has anything for you, then the zone that has the most. Each
		-- list is played to its end. Only when no zone has a quest for you is a level made at a camp.
		local p = sim:Plans()[1]
		if PEEK and sim.level >= PEEK then -- what the planner sees here: the zones, what was left out, and every quest of the zone you're in
			PEEK = nil
			sim:Sync()
			local plans, _, all, zones = I.Compare(math.min(S.style.ahead, 20 + 13 * sim.level) * 60 / SLACK)
			print(string.format("at level %d in %s (%.0f, %.0f); plain killing pays %.2f a second", sim.level, ns.MapName(sim.here.m), sim.here.mx * 100, sim.here.my * 100, I.KillPay()))
			for _, z in ipairs(zones) do if z.n > 0 then print(string.format("   %-20s %2d quests  worth %6d  %5d s there  %4d s away  score %.2f", ns.MapName(z.zone), z.n, z.value, z.time, z.trip or 0, z.score or 0)) end end
			for _, w in ipairs(plans[1] and plans[1].left_ or {}) do print(string.format("   left out as not worth its way: [%d] %s (%d s of its own)", w.q.level, w.q.name, w.inner)) end
			local by, zone = {}, tonumber(os.getenv("ZONE") or "") or I.Area(sim.here.m)
			for _, w in ipairs(all) do by[w.q.id] = w end
			local on = {}
			for _, w in ipairs(plans[1] and plans[1].works or {}) do on[w.q.id] = true end
			for level = sim.level - 7, sim.level + 5 do
				for _, id in ipairs(Q.AtLevel(level)) do
					local q = Q.Get(id)
					if q.giver and I.Area(q.giver.m) == zone and not (q.races or q.classes) and not (G.quests[id] and G.quests[id].done) then
						local w, why = by[id], nil
						if on[id] then why = "ON THE LIST"
						elseif w then why = string.format("candidate, not on the list: %d XP + %d fights, %d s of its own", w.xp, w.fight, w.inner)
						else
							local ok, no, what = Q.Can(id)
							if not ok then why = "closed: " .. tostring(no) .. " " .. tostring(what or "")
							elseif I.TooHard(q) then why = "too hard" .. (q.dungeon and " (dungeon)" or q.elite and " (elite)" or "")
							elseif L.Unwanted(id) then why = "said to skip"
							else local _, no2 = I.Work(id) why = "no work: " .. tostring(no2) end
						end
						print(string.format("  [%2d] %-38s %s", q.level, q.name:sub(1, 38), why))
					end
				end
			end
		end
		if os.getenv("DEBUG") and p then print(string.format("   L%d %-18s %2d quests, %3d stops, %5d s", sim.level, ns.MapName(p.zone), p.quests, #p.stops, p.seconds)) end
		-- A little killing to fill a gap: the list would leave the zone, the next level is close, and with it this zone has a good list again.
		local cur = sim.zone and I.Area(sim.zone)
		local gap = (NEEDS[sim.level] - sim.xp) / I.KillPay()
		local function Stays(list) -- quests of a list with something to do in the zone you're in
			local n, seen = 0, {}
			for _, st in ipairs(list and list.stops or {}) do
				if st.q and st.kind ~= "get" and not seen[st.q.id] and I.Area(st.at.m) == cur then seen[st.q.id] = true n = n + 1 end
			end
			return n
		end
		if p and cur and Stays(p) < 3 and gap <= GAP and sim.level >= 6 then
			local snap = sim:Save()
			sim.quiet = true
			sim:Grind(true)
			local q = sim:Plans()[1]
			local stays = Stays(q) >= 4
			sim.quiet = nil
			sim:Load(snap)
			if stays then
				camps = camps + 1
				sim:Grind(true)
				p = sim:Plans()[1]
			end
		end
		if p then
			lists = lists + 1
			sim:Play(p, nil, true)
		else
			camps = camps + 1
			sim:Grind()
		end
		if sim.level ~= level then
			level = sim.level
			say("  %2d  %6.1f h  %-22s %4d quests  way %2.0f%%  (%d lists, %d camps)", level, sim.clock * SLACK / 3600, ns.MapName(sim.here.m), sim.quests, sim.way / sim.clock * 100, lists, camps)
			if Write then Write(sim, OUT .. ".part") end
		end
	end
	return sim
end

-- Data/Roads.lua: the steps taken while at each level, as short words. +456 pick up, -456 hand in, 456.2 its second objective (456.2:3 at the
-- third of its places, 456.2@1438,587,443 somewhere the data has no number for), F12 the flight path of the 12th flight master, H7 the 7th inn
-- becomes home, G14:88 kill at the 88th camp until level 14. Names, places and times the addon builds itself.
local function Word(s)
	if s.kind == "get" then return "+" .. s.a end
	if s.kind == "hand" then return "-" .. s.a end
	if s.kind == "path" then return "F" .. s.a end
	if s.kind == "home" then return "H" .. s.a end
	if s.kind == "grind" then return "G" .. s.a .. (s.b and ":" .. s.b or "") end
	local part = Q.Get(s.a).parts[s.b or 0]
	for k, spot in ipairs(part and part.spots or {}) do
		if spot.m == s.at.m and spot.x == s.at.mx and spot.y == s.at.my then return s.a .. "." .. s.b .. (k > 1 and ":" .. k or "") end
	end
	return string.format("%d.%d@%d,%d,%d", s.a, s.b or 0, s.at.m, s.at.mx * 1000 + 0.5, s.at.my * 1000 + 0.5)
end
function Write(sim, path)
	local by = {}
	for _, s in ipairs(sim.steps) do
		by[s.level] = by[s.level] or {}
		table.insert(by[s.level], Word(s))
	end
	local out = { "-- GENERATED by tools/roadgen.lua from the addon's own quest data, travel and times. Do not edit by hand.",
		"-- The main road from level 1 to 60 for each starting zone: the steps taken while at each level, as short words.",
		"-- +456 pick up, -456 hand in, 456.2 its second objective (456.2:3 at the third of its places, 456.2@1438,587,443 at that spot),",
		"-- F12 talk to the 12th flight master (Data/FlightMasters.lua), H7 make the 7th inn home (Data/Inns.lua), G14:88 kill at the 88th camp",
		"-- (Data/GoldSpots.lua) until level 14. Core/Road.lua follows it.",
		"local _, ns = ...", "", "ns.Roads = ns.Roads or {}",
		string.format("ns.Roads.%s = { side = %q, race = %d, start = { %d, %.3f, %.3f }, made = %q, hours = %.1f, upto = %d,", ROAD, START.side, START.race[3], START.at[1], START.at[2], START.at[3],
			(assert(io.open(repo .. "/MarchingOrders.toc")):read("*a"):match("## Version: *(%S+)")), sim.clock * SLACK / 3600, sim.level) }
	for level = 1, 59 do if by[level] then out[#out + 1] = string.format("\t[%d] = %q,", level, table.concat(by[level], " ")) end end
	out[#out + 1] = "}"
	local f = assert(io.open(path, "w"))
	f:write(table.concat(out, "\n"), "\n")
	f:close()
end

if MODE == "gen" then
	local sim = Generate(UPTO)
	Write(sim, OUT)
	os.remove(OUT .. ".part")
	print(sim:Report("The main road, " .. ROAD))
	return
end

------------------------------------------------------------------------
-- play: Data/Roads.lua, read the way the addon reads it (Core/Road.lua) and played step by step. Every step is checked: can the quest be
-- taken there and then (level, earlier quests, race, skill, reputation), is the place the quest's own, would the planner send this class
-- there alone today, how likely does it end at the graveyard.
------------------------------------------------------------------------
local RISKY = 0.1 -- a step with this chance of a death or more is named
local function PlayRoad(show)
	local r = assert(ns.Roads and ns.Roads[ROAD], "Data/Roads.lua has no road " .. ROAD)
	local sim = Sim.New()
	sim.byroad = true
	local flags, risks, told, stretches = {}, {}, {}, {}
	local function Flag(kind, level, s, text)
		local q = s.id and Q.Get(s.id)
		flags[#flags + 1] = string.format("%-8s level %2d  %-44s %s", kind, level, q and (q.name .. " (" .. s.id .. ")"):sub(1, 44) or s.kind, text)
		flags[kind] = (flags[kind] or 0) + 1
	end
	local function At(spot) return spot and I.World(spot.m, spot.x, spot.y) end
	local function Note(kind, at, text, leg) -- for the road in words
		local last = stretches[#stretches]
		if not last or last.m ~= at.m then
			last = { m = at.m, from = sim.level, t0 = sim.clock, acts = {}, places = {} }
			stretches[#stretches + 1] = last
		end
		if leg and leg.kind ~= "hearth" and leg.from then last.acts[#last.acts + 1] = { kind = leg.kind, text = string.format("%s to %s", leg.from, leg.to) }
		elseif leg then last.acts[#last.acts + 1] = { kind = "hearth", text = "" } end
		last.acts[#last.acts + 1] = { kind = kind, text = text }
		last.places[#last.places + 1] = at
		last.to, last.t1 = sim.level, sim.clock
	end
	for level = 1, 59 do
		for _, s in ipairs(ns.Road.Steps(r, level)) do
			sim:Sync()
			if sim.level ~= level and not told[level] then told[level] = true Flag("LEVEL", level, s, "the road says level " .. level .. " here, the play is at " .. sim.level) end
			local q = s.id and Q.Get(s.id)
			local stop, name
			if s.id and not q then Flag("DATA", level, s, "no such quest")
			elseif s.kind == "get" then
				local ok, why, what = Q.Can(s.id)
				if not ok then Flag("CLOSED", level, s, "can't be picked up: " .. tostring(why) .. " " .. tostring(what or ""))
				else
					local w, no = I.Work(s.id)
					if I.TooHard(q) then Flag("HARD", level, s, "too hard alone at this level") elseif not w then Flag("PLANNER", level, s, "the planner leaves it out today: " .. tostring(no)) end
					stop, name = { kind = "get", at = At(q.giver), sec = 9, q = q, work = { fight = 0 } }, q.name
				end
			elseif s.kind == "do" then
				local e, part = G.quests[s.id], q.parts[s.part]
				if not (e and e.onQuest) then Flag("ORDER", level, s, "worked on before it's picked up")
				elseif not part then Flag("DATA", level, s, "no such objective")
				else
					local w, no = I.Work(s.id)
					local sec, open
					for _, o in ipairs(w and w.stops or {}) do if o.kind == "do" then open = (open or 0) + 1 if o.part == part then sec = o.sec end end end
					if not w then Flag("PLANNER", level, s, "the planner leaves it out today: " .. tostring(no)) end
					local at = At(s.m and s or part.spots[s.spot])
					local own = s.m ~= nil
					for _, spot in ipairs(part.spots) do if At(spot) == at then own = true end end
					if not at or not own then Flag("PLACE", level, s, "not one of the objective's places") end
					local risk = I.PartRisk(part, 1, q)
					if risk >= RISKY then risks[#risks + 1] = { risk = risk, level = level, name = q.name .. ": " .. part.name, zone = at and ns.MapName(at.m) or "?" } end
					stop, name = at and { kind = "do", at = at, sec = sec or 150, q = q, part = part, work = { fight = 0 } }, q.name .. " (" .. part.name .. ")"
				end
			elseif s.kind == "hand" then
				local e = G.quests[s.id]
				if not (e and e.onQuest) then Flag("ORDER", level, s, "handed in before it's picked up")
				else
					for i, o in ipairs(e.objectives) do if not o.finished then Flag("ORDER", level, s, "handed in before " .. (q.parts[i] and q.parts[i].name or "it") .. " is done") end end
					if not q.taker then Flag("PLACE", level, s, "nobody takes it") else stop, name = { kind = "hand", at = At(q.taker), sec = 9, q = q, work = { fight = 0 } }, q.name end
				end
			elseif s.kind == "path" then
				local m = ns.FlightMasters[s.n]
				local at = m and I.World(m[1], m[2], m[3])
				if not at then Flag("DATA", level, s, "no such flight master")
				elseif ns.Flight.Sure(m[4]) then Flag("TWICE", level, s, "flight path " .. m[4] .. " is known already")
				else
					local way, leg = I.Travel(sim.here, at)
					if way >= 7200 then Flag("PLACE", level, s, "no way to " .. m[4]) end
					Note("path", at, m[4], leg)
					sim:Step("path", at, way, PATH_TALK, s.n)
					ns.Flight.Learn(m[4])
					I.Paths()
				end
			elseif s.kind == "home" then
				local n = ns.Inns[s.n]
				local at = n and I.World(n[1], n[2], n[3])
				if not at then Flag("DATA", level, s, "no such inn") else
					Note("home", at, n[4])
					sim:Step("home", at, I.Travel(sim.here, at), INN_TALK, s.n)
					sim.bind = { n = s.n, name = n[4], w = at }
				end
			elseif s.kind == "camp" then
				local c = s.n and ns.GoldSpots[s.n]
				local at = c and I.World(c[1], c[2] / 100, c[3] / 100) or sim.here
				if sim.level >= s.level then Flag("TWICE", level, s, "already level " .. s.level) else
					local need = NEEDS[sim.level] - sim.xp
					local way, leg = I.Travel(sim.here, at)
					Note("camp", at, string.format("%s at %.0f, %.0f until level %d", c and type(c[8]) == "string" and c[8]:match("^[^,]+") or "what's around", at.mx * 100, at.my * 100, s.level), leg)
					sim:Step("grind", at, way, need / I.KillPay(), s.level, s.n)
					sim.ground = sim.ground + need
					sim:Gain(need)
				end
			end
			if stop and stop.at then
				local way, leg = I.Leave({ at = sim.here, home = S.home }, stop.at)
				if way >= 7200 then Flag("PLACE", level, s, "no way there") end
				stop.leg = leg and leg.kind == "hearth" and leg or nil
				if not stop.leg then _, leg = I.Travel(sim.here, stop.at) end
				Note(s.kind, stop.at, name, leg)
				sim:Stop(stop, nil, 1)
			end
		end
	end
	if show then print(sim:Report("The main road, " .. ROAD .. ", played as " .. (CLASS or "anybody"))) end
	return sim, flags, risks, stretches
end

-- missed: the road played, then every quest it never does, each at one level above its own, with what keeps it off the road
if MODE == "missed" then
	local sim = PlayRoad(false)
	local n, by, names = 0, {}, {}
	local ids = {}
	for id in pairs(ns.QuestLines) do ids[#ids + 1] = id end
	table.sort(ids)
	local FROM, TO = tonumber(os.getenv("FROM") or "") or 1, tonumber(os.getenv("TO") or "") or 60
	for _, id in ipairs(ids) do
		local q = Q.Get(id)
		if q and q.level >= FROM and q.level <= TO and q.level > 0 and not (G.quests[id] and G.quests[id].done) and Q.Fits({ races = q.races, classes = q.classes, giver = q.giver or {} }) then
			sim.level, sim.xp = math.min(60, q.level + 1), 0
			sim:Sync()
			local why
			local ok, no = Q.Can(id)
			if q.dungeon then why = "dungeon"
			elseif not q.giver then why = "nobody gives it (starts from an item, or the data has no giver)"
			elseif not ok and no == "first" then why = "what comes before it wasn't done"
			elseif not ok then why = "closed: " .. tostring(no)
			elseif I.TooHard(q) then why = "elite or group"
			elseif L.Unwanted(id) then why = "said to skip"
			else
				local w, no2 = I.Work(id)
				if not w then why = "no work: " .. tostring(no2) else why = w.gate and "dangerous a level above it" or "could be done: never chosen" end
			end
			n, by[why] = n + 1, (by[why] or 0) + 1
			names[why] = names[why] or {}
			if #names[why] < (tonumber(os.getenv("NAMES") or "") or 12) then table.insert(names[why], string.format("[%d] %s (%s)", q.level, q.name, q.giver and ns.MapName(q.giver.m) or "?")) end
		end
	end
	print(string.format("%d quests of levels %d to %d for this start are never done on the road (%d are):", n, FROM, TO, sim.quests))
	local kinds = {}
	for k in pairs(by) do kinds[#kinds + 1] = k end
	table.sort(kinds, function(a, b) return by[a] > by[b] end)
	for _, k in ipairs(kinds) do print(string.format("  %4d  %s\n          %s", by[k], k, table.concat(names[k], "; "))) end
	return
end

if MODE == "play" then
	local sim, flags, risks = PlayRoad(true)
	local kinds = {}
	for k, n in pairs(flags) do if type(k) == "string" then kinds[#kinds + 1] = k .. " " .. n end end
	table.sort(kinds)
	table.sort(risks, function(a, b) return a.risk > b.risk end)
	if os.getenv("LEVELS") then -- hours of real play at which each level comes
		local at, line = {}, {}
		for _, st in ipairs(sim.steps) do if not at[st.level] then at[st.level] = st.clock end end
		for l = 2, 60 do if at[l] and (l % 2 == 0) then line[#line + 1] = string.format("%d: %.1f", l, at[l] * SLACK / 3600) end end
		print("hours at level  " .. table.concat(line, "  "))
	end
	print(string.format("%d steps checked. Flags: %s", #sim.steps, #kinds > 0 and table.concat(kinds, ", ") or "none"))
	for _, f in ipairs(flags) do print("  " .. f) end
	print(string.format("%d steps with a chance of dying of %d%% or more; the worst:", #risks, RISKY * 100))
	for i = 1, math.min(12, #risks) do print(string.format("  %2.0f%%  level %2d  %-18s %s", risks[i].risk * 100, risks[i].level, risks[i].zone, risks[i].name)) end
	return
end

------------------------------------------------------------------------
-- follow: the follower itself (Core/Road.lua, Road.Follow) asked for list after list, the way the game asks, and each list played. Where it
-- has nothing, today's planner makes the list, as in the game.
------------------------------------------------------------------------
if MODE == "follow" then
	local sim = Sim.New()
	sim.byroad, sim.live = true, true
	ns.db.options.road = true
	GetBindLocation = function() return sim.bind and sim.bind.name or nil end
	local lists, own, guard, level, stuck = 0, 0, 0, 1, 0
	while sim.level < UPTO and guard < 6000 do
		guard = guard + 1
		sim:Sync()
		local before = sim.clock
		local p, near = ns.Road.Follow()
		S = I.State() -- (the follower began anew: its picture is the planner's now)
		sim:Sync()
		if p then
			lists = lists + 1
			sim:Play(p)
		else
			own = own + 1
			local plans = sim:Plans()
			local q = plans[1]
			for _, o in ipairs(plans) do if near and o.zone == near and o.quests >= 2 then q = o break end end
			if q then sim:Play(q) else sim:Grind() end
		end
		stuck = sim.clock == before and stuck + 1 or 0
		if stuck > 3 then print("stuck at level " .. sim.level .. " in " .. ns.MapName(sim.here.m)) break end
		if sim.level ~= level then
			level = sim.level
			say("  %2d  %6.1f h  %-22s %4d quests  way %2.0f%%  (%d lists from the road, %d from the planner)", level, sim.clock * SLACK / 3600, ns.MapName(sim.here.m), sim.quests, sim.way / sim.clock * 100, lists, own)
		end
	end
	print(sim:Report("The follower on the main road, " .. (CLASS or "anybody")))
	print(string.format("%d lists from the road, %d from today's planner", lists, own))
	return
end

------------------------------------------------------------------------
-- text: the road for a person to read
------------------------------------------------------------------------
if MODE == "text" then
	local sim, _, _, stretches = PlayRoad(false)
	local function Time(sec)
		local m = math.floor(sec * SLACK / 60 + 0.5)
		return m >= 60 and string.format("%d h %02d min", math.floor(m / 60), m % 60) or (m .. " min")
	end
	local function List(names)
		if #names <= 1 then return names[1] or "" end
		return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
	end
	local VERB = { get = "Pick up %s.", ["do"] = "Do %s.", hand = "Hand in %s.", path = "Get the flight path: %s.", home = "Make the inn your home (%s).", camp = "Kill %s.",
		fly = "Fly from %s.", boat = "Take the boat from %s.", hearth = "Use your hearthstone." }
	-- who trains near a stretch's stops
	local function Trainers(st)
		local have, n = {}, 0
		for _, t in ipairs(ns.Trainers or {}) do
			for _, class in ipairs(START.classes) do
				if t[1] == class and not have[class] and t[6]:find("A", 1, true) then
					local w = I.World(t[2], t[3], t[4])
					for _, at in ipairs(w and st.places or {}) do if Yards(at, w) <= 400 then have[class], n = t[5], n + 1 break end end
				end
			end
		end
		if n == 0 then return nil end
		if n == #START.classes then return "Every class has a trainer here." end
		local out = {}
		for _, class in ipairs(START.classes) do if have[class] then out[#out + 1] = class:sub(1, 1) .. class:sub(2):lower() .. " (" .. have[class] .. ")" end end
		return "Trainers here: " .. List(out) .. "."
	end
	local out = { "# The main road for a Night Elf, level 1 to 60", "",
		"Made by `tools/roadgen.lua` from the addon's own quests, ways and times (Data/Roads.lua). Minutes are what the addon expects of real play,",
		"breaks left out. It's the same road for every class: your trainer, class quests, weapon and professions come on top, from the addon itself.", "",
		string.format("All of it: about %d hours, %d quests, %d stretches. %d%% of the time is on the way.", sim.clock * SLACK / 3600 + 0.5, sim.quests, #stretches, sim.way / sim.clock * 100), "",
		"## The road at a glance", "", "| Level | Zone | Time | Quests handed in | Camp |", "|---|---|---|---|---|" }
	-- at a glance: stretches in the same zone one after another, small visits folded into the one before
	local rows = {}
	for i, st in ipairs(stretches) do
		st.sec = (stretches[i + 1] and stretches[i + 1].t0 or sim.clock) - st.t0
		st.hands, st.camp = 0, nil
		for _, a in ipairs(st.acts) do if a.kind == "hand" then st.hands = st.hands + 1 elseif a.kind == "camp" then st.camp = (a.text:gsub(" until level %d+", "")) end end
		local last = rows[#rows]
		if last and (last.m == st.m or st.sec * SLACK < 600) then
			last.sec, last.hands, last.to, last.camp = last.sec + st.sec, last.hands + st.hands, st.to or last.to, last.camp or st.camp
		else rows[#rows + 1] = { m = st.m, from = st.from, to = st.to or st.from, sec = st.sec, hands = st.hands, camp = st.camp } end
	end
	for _, row in ipairs(rows) do
		out[#out + 1] = string.format("| %s | %s | %s | %s | %s |", row.from == row.to and row.from or (row.from .. " to " .. row.to), ns.MapName(row.m), Time(row.sec), row.hands > 0 and row.hands or "", row.camp or "")
	end
	out[#out + 1] = ""
	out[#out + 1] = "## Step by step"
	for _, st in ipairs(stretches) do
		out[#out + 1] = ""
		out[#out + 1] = string.format("**Level %s, %s (%s).**", st.from == st.to and st.from or (st.from .. " to " .. st.to), ns.MapName(st.m), Time(st.sec))
		local line, i = {}, 1
		while i <= #st.acts do
			local a, names = st.acts[i], {}
			while st.acts[i] and st.acts[i].kind == a.kind do
				if names[#names] ~= st.acts[i].text then names[#names + 1] = st.acts[i].text end
				i = i + 1
			end
			line[#line + 1] = string.format(VERB[a.kind], List(names))
		end
		local train = Trainers(st)
		if train then line[#line + 1] = train end
		out[#out + 1] = table.concat(line, " ")
	end
	local path = repo .. "/research/road-" .. ROAD .. ".md"
	local f = assert(io.open(path, "w"))
	f:write(table.concat(out, "\n"), "\n")
	f:close()
	print("wrote " .. path .. ": " .. #stretches .. " stretches, " .. #rows .. " rows")
	return
end
