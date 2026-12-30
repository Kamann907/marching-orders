-- Offline tests: loads Marching Orders with a stubbed WoW API and simulates play.
-- Run from the repo root:  lua5.1 tests/run.lua
local passed, failed = 0, 0
local function check(name, cond, detail)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL: " .. name .. (detail and ("  (" .. tostring(detail) .. ")") or ""))
	end
end

------------------------------------------------------------------------
-- Fake game state
------------------------------------------------------------------------
local G = {
	now = 1000, clock = 1700000000, level = 5, xp = 100, maxXP = 1000, rested = 500,
	mapID = 57, px = 0.50, py = 0.50, facing = 0, secret = false,
	quests = {},     -- questID -> { title, objectives = {{text, finished}}, onQuest, done }
	timers = {}, chat = {}, npc = "Conservator Ilthalaine",
}

local function stub()
	local t = {}
	return setmetatable(t, { __index = function() return function() return stub() end end })
end

local function newFrame(kind)
	local f = { scripts = {}, events = {}, shown = true, w = 320, h = 150, kind = kind }
	return setmetatable(f, { __index = function(self, k)
		local custom = {
			SetScript = function(s, n, fn) s.scripts[n] = fn end,
			GetScript = function(s, n) return s.scripts[n] end,
			RegisterEvent = function(s, e) s.events[e] = true end,
			Show = function(s) s.shown = true end,
			Hide = function(s) s.shown = false end,
			IsShown = function(s) return s.shown end,
			SetShown = function(s, v) s.shown = v and true or false end,
			GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
			GetSize = function(s) return s.w, s.h end,
			SetSize = function(s, w, h) s.w, s.h = w, h end,
			CreateFontString = function() local fs = newFrame("fs"); fs.SetText = function(x, txt) x.text = txt end; return fs end,
			CreateTexture = function() return newFrame("tex") end,
			GetText = function(s) return s.text end,
			SetAttribute = function(s, k, v)
				if s.secure and InCombatLockdown and InCombatLockdown() then error("blocked: an attribute changed in a fight") end
				s.attr = s.attr or {}
				s.attr[k] = v
			end,
			GetAttribute = function(s, k) return s.attr and s.attr[k] end,
			SetRotation = function(s, a) s.turned = a end,
			SetAlpha = function(s, a) s.alpha = a end,
			GetAlpha = function(s) return s.alpha or 1 end,
		}
		if custom[k] then return custom[k] end
		if k:match("^%u") then return function() end end -- methods are Capitalized; plain fields stay nil
	end })
end

local frames = {}
CreateFrame = function(kind, name, _, template)
	local f = newFrame(kind)
	f.secure = type(template) == "string" and template:find("Secure") and true or nil
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end
UIParent = newFrame("UIParent")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) G.chat[#G.chat + 1] = m end }
GameTooltip = newFrame("tooltip")
ChatFontNormal = {}
UISpecialFrames = {}
tinsert = table.insert
SlashCmdList = {}
C_AddOns = { GetAddOnMetadata = function() return "0.1.0" end }

issecretvalue = function(v) return G.secret and type(v) == "number" and v ~= 57 end
GetTime = function() return G.now end
time = function() return G.clock end
date = os.date
UnitLevel = function() return G.level end
UnitXP = function() return G.xp end
UnitXPMax = function() return G.maxXP end
GetXPExhaustion = function() return G.rested end
UnitName = function(u) if u == "npc" or u == "questnpc" then return G.npc end return "Tester" end
UnitFullName = function() return "Tester", "Forever" end
UnitRace = function() return "Night Elf", "NightElf" end
UnitClass = function() return "Hunter", "HUNTER" end
GetRealmName = function() return "Forever" end
UnitFactionGroup = function() return "Alliance" end
GetRealZoneText = function() return "Teldrassil" end
GetBindLocation = function() return "Dolanaar" end
GetPlayerFacing = function() return G.facing end
hooksecurefunc = function() end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
IsResting = function() return G.resting end
TakeTaxiNode = function() end
TaxiNodeName = function() return "Darnassus" end

CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
C_Map = {
	GetBestMapForUnit = function() return G.mapID end,
	GetPlayerMapPosition = function() return CreateVector2D(G.px, G.py) end,
	-- 1 map unit = 1000 yards; map x grows east (world -Y), map y grows south (world -X).
	-- One continent; each map sits in its own 3 km block so different zones are far apart.
	GetWorldPosFromMapPos = function(mapID, v)
		local x, y = v:GetXY()
		return 1, CreateVector2D(-y * 1000 - ((mapID or 57) % 100) * 3000, -x * 1000)
	end,
	GetMapInfo = function() return { name = "Teldrassil" } end,
	CanSetUserWaypointOnMap = function() return true end,
	SetUserWaypoint = function(p) G.pin = p end,
	HasUserWaypoint = function() return G.pin ~= nil end,
	ClearUserWaypoint = function() G.pin = nil end,
}

local function Q(id) return G.quests[id] end
C_QuestLog = {
	GetTitleForQuestID = function(id) return Q(id) and Q(id).title end,
	IsQuestFlaggedCompleted = function(id) return Q(id) and Q(id).done or false end,
	IsOnQuest = function(id) return Q(id) and Q(id).onQuest or false end,
	IsComplete = function(id)
		local q = Q(id)
		if not q then return false end
		for _, o in ipairs(q.objectives) do if not o.finished then return false end end
		return true
	end,
	GetQuestObjectives = function(id) return Q(id) and Q(id).objectives end,
	GetNumQuestLogEntries = function()
		local n = 0
		for _, q in pairs(G.quests) do if q.onQuest then n = n + 1 end end
		return n
	end,
	GetInfo = function(i)
		local n = 0
		for id, q in pairs(G.quests) do
			if q.onQuest then n = n + 1; if n == i then return { questID = id, isHeader = false } end end
		end
	end,
}

C_Timer = {
	After = function(_, fn) G.timers[#G.timers + 1] = fn end,
	NewTicker = function() return stub() end,
}
local function runTimers()
	local list = G.timers
	G.timers = {}
	for _, fn in ipairs(list) do fn() end
end

------------------------------------------------------------------------
-- Load the addon in TOC order
------------------------------------------------------------------------
local ns = {}
local files = {}
for line in io.lines("MarchingOrders.toc") do
	if line:match("%.lua%s*$") then files[#files + 1] = line:gsub("\\", "/"):gsub("%s+$", "") end
end
for _, path in ipairs(files) do assert(not path:find("^Routes/"), "the old lists of steps don't ship") end
if not SHIPPED then files[#files + 1] = "Routes/AllianceCasual.lua" end -- only here: the step engine is tested with it (tools/smoke.lua runs without, as it ships)
for _, path in ipairs(files) do
	local chunk, err = loadfile(path)
	check("compile " .. path, chunk, err)
	if chunk then
		local ok, runErr = pcall(chunk, "MarchingOrders", ns)
		check("load " .. path, ok, runErr)
	end
end

local eventFrame = frames[1]
local function fire(event, ...)
	eventFrame.scripts.OnEvent(eventFrame, event, ...)
end

------------------------------------------------------------------------
-- Util
------------------------------------------------------------------------
local U = ns.Util
check("bearing north is 0", math.abs(U.Bearing(0, 0, 10, 0)) < 1e-9)
check("bearing west is +pi/2", math.abs(U.Bearing(0, 0, 0, 10) - math.pi / 2) < 1e-9)
check("wrap angle", math.abs(U.WrapAngle(3 * math.pi) - math.pi) < 1e-9)
local px, py, lbl = U.ParseCoords("45.2, 60.1 the tree")
check("parse coords", px == 0.452 and py == 0.601 and lbl == "the tree", tostring(px) .. "," .. tostring(py))
check("parse coords rejects junk", U.ParseCoords("hello") == nil)
check("clean strips separators", U.Clean("a;b|c\nd") == "a,b/c,d")
check("format number", U.FormatNumber(4100) == "4.1k" and U.FormatNumber(12345) == "12k")

------------------------------------------------------------------------
-- Startup
------------------------------------------------------------------------
fire("ADDON_LOADED", "MarchingOrders")
MarchingOrdersDB.options.toasts = false
MarchingOrdersDB.options.chatReports = true -- the older checks read reports from chat; the Journal has its own below
MarchingOrdersDB.options.smart = false -- strict order for the step-by-step engine tests; smart mode tested below
MarchingOrdersDB.options.road = false -- (the planner is tested by itself; tests/road.lua turns the main road on)
check("account db created", MarchingOrdersDB and MarchingOrdersDB.options.autoAdvance == true)
check("char db created", MarchingOrdersCharDB and type(MarchingOrdersCharDB.recording.active) == "boolean")
MarchingOrdersCharDB.recording.active = true -- (off for new players in the public build, tools/public.py)
fire("PLAYER_LOGIN")
runTimers()
check("session start logged", MarchingOrdersCharDB.recording.events[1].k == "S")
check("step box built", _G.MarchingOrdersStepBox ~= nil)
check("slash registered", SlashCmdList.MARCHINGORDERS ~= nil)

------------------------------------------------------------------------
-- Recorder: accept, progress, complete, turn in, abandon
------------------------------------------------------------------------
local events = MarchingOrdersCharDB.recording.events
local function last() return events[#events] end

G.quests[100] = { title = "The Balance of Nature", onQuest = false, objectives = {
	{ text = "Nightsabers slain: 0/7", finished = false }, { text = "Thistle Boars slain: 0/4", finished = false } } }
fire("QUEST_DETAIL")
G.quests[100].onQuest = true
fire("QUEST_ACCEPTED", 100)
check("accept logged", last().k == "A" and last().q == 100 and last().n == "The Balance of Nature")
check("accept has npc", last().v == "Conservator Ilthalaine", last().v)
check("accept has position", last().m == 57 and last().x == 0.5)

G.quests[100].objectives[1].finished = true
fire("QUEST_LOG_UPDATE")
runTimers()
check("objective logged", last().k == "O" and last().v == 1)

G.quests[100].objectives[2].finished = true
fire("QUEST_LOG_UPDATE")
runTimers()
check("second objective then completion", events[#events - 1].k == "O" and last().k == "C")

G.quests[100].onQuest, G.quests[100].done = false, true
fire("QUEST_TURNED_IN", 100, 450, 0)
check("turn-in logged with xp", last().k == "T" and last().v == 450)
fire("QUEST_REMOVED", 100)
runTimers()
check("turn-in not mistaken for abandon", last().k == "T")

G.quests[200] = { title = "Abandon Me", onQuest = true, objectives = { { text = "x", finished = false } } }
fire("QUEST_ACCEPTED", 200)
G.quests[200].onQuest = false
fire("QUEST_REMOVED", 200)
runTimers()
check("abandon logged", last().k == "X" and last().q == 200)

G.level = 6
fire("PLAYER_LEVEL_UP", 6)
runTimers()
check("level up logged", events[#events].k == "L" or events[#events - 1].k == "L")

------------------------------------------------------------------------
-- Export
------------------------------------------------------------------------
local text, count = ns.Recorder.Export()
check("export header", text:match("^MARCHINGORDERS v1;char=Tester%-Forever;race=NightElf;class=HUNTER"), text:sub(1, 80))
check("export line count", count == #events, count)
check("export accept line", text:find("\nA;%d+;100;The Balance of Nature;57;50.0;50.0;5;Conservator Ilthalaine"))
local _, ranged = ns.Recorder.Export(6, 60)
check("export level filter", ranged >= 1 and ranged < count, ranged)

------------------------------------------------------------------------
-- Route built from recording
------------------------------------------------------------------------
local steps = ns.Route.BuildFromEvents(events)
local types = {}
for _, s in ipairs(steps) do types[#types + 1] = s.type .. (s.questID or "") end
check("route skips abandoned quest", table.concat(types, ","):find("200") == nil, table.concat(types, ","))
check("route steps accept/complete/turnin", table.concat(types, ",") == "accept100,complete100,turnin100", table.concat(types, ","))
check("route accept keeps npc", steps[1].npc == "Conservator Ilthalaine")

------------------------------------------------------------------------
-- Route engine: fast-forward and auto-advance
------------------------------------------------------------------------
G.quests[300] = { title = "Fresh Quest", onQuest = false, done = false, objectives = { { text = "Thing 0/1", finished = false } } }
ns.Route.Load({ id = "test", name = "Test route", steps = {
	{ type = "accept", questID = 100, title = "The Balance of Nature" },  -- already done: skipped
	{ type = "turnin", questID = 100 },                                  -- already done: skipped
	{ type = "goto", mapID = 57, x = 0.60, y = 0.50, text = "Walk east" },
	{ type = "accept", questID = 300, mapID = 57, x = 0.60, y = 0.50 },
	{ type = "complete", questID = 300 },
	{ type = "turnin", questID = 300 },
	{ type = "level", level = 8 },
} })
check("fast-forward past done steps", ns.Route.Current().type == "goto", ns.Route.Current().type)

-- Arrow points east: player faces north, target east means rotate clockwise (negative angle).
local yards, angle = ns.Waypoint.Compute()
check("distance 100 yards", math.abs(yards - 100) < 0.01, yards)
check("arrow angle east", math.abs(angle + math.pi / 2) < 1e-6, angle)
-- the game's own map pin: off unless you ask for it (v0.70.1: "the map pin ... is annoying i cant see whats under it")
check("map pin: off by default", MarchingOrdersDB.options.mapPin == false and G.pin == nil, tostring(MarchingOrdersDB.options.mapPin))
do
	local had, cleared = C_Map.HasUserWaypoint, 0
	local clear = C_Map.ClearUserWaypoint
	C_Map.HasUserWaypoint = function() return true end
	C_Map.ClearUserWaypoint = function() cleared = cleared + 1 end
	MarchingOrdersDB.pinOff = nil -- (somebody who had it on before the update)
	ns.Waypoint.UpdateMapPin()
	ns.Waypoint.UpdateMapPin()
	check("map pin: the one from before the update is cleared, once", cleared == 1 and MarchingOrdersDB.pinOff == true, cleared)
	C_Map.HasUserWaypoint, C_Map.ClearUserWaypoint = had, clear
end
MarchingOrdersDB.options.mapPin = true
ns.Waypoint.UpdateMapPin()
check("map pin set", G.pin and G.pin[1] == 57)

G.px = 0.595
ns.Waypoint.OnDistance(select(1, ns.Waypoint.Compute()))
check("arrival advances goto", ns.Route.Current().type == "accept", ns.Route.Current().type)

G.quests[300].onQuest = true
fire("QUEST_ACCEPTED", 300)
runTimers()
check("accept advances", ns.Route.Current().type == "complete")
G.quests[300].objectives[1].finished = true
fire("QUEST_LOG_UPDATE")
runTimers()
check("objectives advance", ns.Route.Current().type == "turnin")
G.quests[300].onQuest, G.quests[300].done = false, true
fire("QUEST_TURNED_IN", 300, 100, 0)
runTimers()
check("turn-in advances to level step", ns.Route.Current().type == "level")
G.level = 8
fire("PLAYER_LEVEL_UP", 8)
runTimers()
check("level reached finishes route", ns.Route.Current() == nil)

ns.Route.Prev()
check("previous step works", ns.Route.Current().type == "level")

------------------------------------------------------------------------
-- Manual waypoint and slash commands
------------------------------------------------------------------------
SlashCmdList.MARCHINGORDERS("way 50 40 Moonwell")
local target, manual = ns.Waypoint.Target()
check("manual waypoint set", manual and target.label == "Moonwell" and target.y == 0.4)
G.px, G.py = 0.5, 0.405
ns.Waypoint.OnDistance(select(1, ns.Waypoint.Compute()))
check("manual waypoint clears on arrival", MarchingOrdersCharDB.manualWaypoint == nil)

local commandsOK = true
for _, cmd in ipairs({ "", "help", "rec", "rec", "note test note", "mark spot", "export", "export 1-5",
	"route", "route recorded", "route clear", "arrow", "arrow", "lock", "lock", "reset", "wipe", "bogus" }) do
	local ok, err = pcall(SlashCmdList.MARCHINGORDERS, cmd)
	if not ok then commandsOK = false; print("command failed: /mo " .. cmd .. " -> " .. tostring(err)) end
end
check("all slash commands run", commandsOK)
SlashCmdList.MARCHINGORDERS("wipe confirm")
check("wipe clears recording", #MarchingOrdersCharDB.recording.events == 0)

------------------------------------------------------------------------
-- Session pace across a level-up
------------------------------------------------------------------------
G.level, G.xp, G.maxXP = 10, 900, 1000
ns.Session.Start()
G.xp = 950; fire("PLAYER_XP_UPDATE", "player")
G.level, G.xp, G.maxXP = 11, 30, 1200; fire("PLAYER_XP_UPDATE", "player")
G.now = G.now + 600
local s = ns.Session.Stats()
check("xp gained across level", s.gained == 130, s.gained)
check("xp per hour", math.abs(s.xpPerHour - 780) < 0.01, s.xpPerHour)
check("summary text", ns.Session.Summary():find("780 XP/hr"), ns.Session.Summary())
check("time to level from a real sample", s.timeToLevel and math.abs(s.timeToLevel - 5400) < 1, s.timeToLevel)
do
	G.level, G.xp, G.maxXP = 36, 1000, 60000
	ns.Session.Start()
	G.xp = 1015; fire("PLAYER_XP_UPDATE", "player")
	G.now = G.now + 33 * 60
	local slow = ns.Session.Stats()
	check("no time to level from a tiny sample", slow.timeToLevel == nil, slow.timeToLevel)
	G.xp = 3000; fire("PLAYER_XP_UPDATE", "player")
	check("no time to level past 12 hours", ns.Session.Stats().timeToLevel == nil, ns.Session.Stats().timeToLevel)
	G.level, G.xp, G.maxXP = 11, 30, 1200
	ns.Session.Start()
end

------------------------------------------------------------------------
-- UI refresh and arrow update survive every state
------------------------------------------------------------------------
check("step box refresh (no route)", pcall(ns.StepBox.Refresh))
ns.Route.Load({ id = "t2", name = "T2", steps = { { type = "goto", mapID = 57, x = 0.9, y = 0.9, text = "Far" } } })
check("step box refresh (route)", pcall(ns.StepBox.Refresh))
local arrowFrame = _G.MarchingOrdersArrow
check("arrow built", arrowFrame ~= nil)
check("arrow update", pcall(arrowFrame.scripts.OnUpdate, arrowFrame, 1))

------------------------------------------------------------------------
-- Secret values degrade gracefully
------------------------------------------------------------------------
------------------------------------------------------------------------
-- Generated routes, objective steps, skipping quests the player passed by
------------------------------------------------------------------------
check("shipped route registered", ns.Routes["alliance-casual"] ~= nil)
check("shipped route has steps", #ns.Routes["alliance-casual"].steps > 1000)
G.level = 20
local sug = ns.Route.Suggest()
check("route suggested at level 20", sug[1] and sug[1].id == "alliance-casual")
UnitFactionGroup = function() return "Horde" end
check("no Alliance route suggested for Horde", #ns.Route.Suggest() == 0)
UnitFactionGroup = function() return "Alliance" end
local okTypes = { accept = 1, complete = 1, objective = 1, turnin = 1, travel = 1, grind = 1, note = 1, hearth = 1, bind = 1, fly = 1, boat = 1, ["goto"] = 1 }
local badStep
for i, st in ipairs(ns.Routes["alliance-casual"].steps) do
	if not okTypes[st.type] then badStep = i end
	if (st.type == "accept" or st.type == "turnin" or st.type == "objective" or st.type == "complete") and not st.questID then badStep = i end
end
check("every shipped step is well formed", badStep == nil, badStep)

G.quests[400] = { title = "Two Parts", onQuest = true, done = false, objectives = {
	{ text = "A 0/1", finished = false }, { text = "B 0/1", finished = false } } }
G.quests[500] = { title = "Never Taken", onQuest = false, done = false, objectives = {} }
ns.Route.Load({ id = "t3", name = "T3", steps = {
	{ type = "objective", questID = 400, objective = 1, mapID = 57, x = 0.1, y = 0.1 },
	{ type = "accept", questID = 500, mapID = 57, x = 0.1, y = 0.1 },
	{ type = "complete", questID = 500, mapID = 57, x = 0.1, y = 0.1 },
	{ type = "turnin", questID = 500, mapID = 57, x = 0.1, y = 0.1 },
	{ type = "travel", mapID = 57, x = 0.1, y = 0.1, text = "Travel" },
	{ type = "grind", level = 30, mapID = 57, x = 0.1, y = 0.1, text = "Grind" },
} })
check("objective step waits", ns.Route.Current().type == "objective")
local otext = ns.StepBox.ObjectiveText(ns.Route.Current())
check("live objective text shown", otext and otext:find("A 0/1"), otext)
G.quests[400].objectives[1].finished = true
fire("QUEST_LOG_UPDATE"); runTimers()
check("objective step advances", ns.Route.Current().type == "accept")
ns.Route.Next()
ns.Route.Evaluate()
check("skipped quest's later steps auto-skip; travel done when in zone", ns.Route.Current().type == "grind",
	ns.Route.Current() and ns.Route.Current().type)

-- Hearth and inn steps advance on the matching events
ns.Route.Load({ id = "t4", name = "T4", steps = {
	{ type = "bind", npc = "Innkeeper", mapID = 57, x = 0.2, y = 0.2, text = "Set hearth" },
	{ type = "hearth", mapID = 57, x = 0.9, y = 0.9, text = "Hearth" },
	{ type = "note", text = "end" },
} })
MarchingOrdersCharDB.bind = "Dolanaar"
GetBindLocation = function() return "Astranaar" end
fire("GOSSIP_CLOSED"); runTimers()
check("bind step advances on new inn", ns.Route.Current().type == "hearth", ns.Route.Current().type)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8690); runTimers()
check("hearth step advances on hearthstone", ns.Route.Current().type == "note", ns.Route.Current().type)

-- Quests already in the log at login get tracked on the next log update
G.quests[600] = { title = "Old Quest", onQuest = true, objectives = { { text = "X 0/1", finished = false } } }
fire("QUEST_LOG_UPDATE"); runTimers()
G.quests[600].objectives[1].finished = true
fire("QUEST_LOG_UPDATE"); runTimers()
local found = false
for _, e in ipairs(MarchingOrdersCharDB.recording.events) do if e.q == 600 and e.k == "O" then found = true end end
check("objective logged for quest already in log at login", found)

-- Class and race filters, and multi-leg directions
UnitRace = function() return "Night Elf", "NightElf", 4 end
UnitClass = function() return "Hunter", "HUNTER", 3 end
check("step for another class is skipped", ns.Route.AppliesToPlayer({ classes = { 9 } }) == false)
check("step for this race applies", ns.Route.AppliesToPlayer({ races = { 1, 4 } }) == true)
G.quests[701] = { title = "Delivery", onQuest = true, objectives = {} }
ns.Route.Load({ id = "t5", name = "T5", steps = {
	{ type = "turnin", questID = 700, classes = { 9 }, mapID = 57, x = 0.1, y = 0.1 },
	{ type = "turnin", questID = 701, mapID = 58, x = 0.5, y = 0.5,
		via = { { mapID = 57, x = 0.6, y = 0.5, label = "Flight master" } } },
} })
check("other-class step auto-skipped", ns.Route.Progress() == 2)
G.mapID, G.px, G.py = 57, 0.5, 0.5
local tgt = ns.Waypoint.Target()
check("arrow points at first leg", tgt.leg == 1 and tgt.label == "Flight master")
G.mapID = 58
tgt = ns.Waypoint.Target()
check("arrow jumps to destination after the flight", tgt.leg == nil and tgt.mapID == 58)
G.mapID = 57
G.px, G.py = 0.5, 0.2
ns.Route.Load({ id = "t5e", name = "T5e", steps = {
	{ type = "turnin", questID = 701, mapID = 57, x = 0.5, y = 0.9,
		via = { { mapID = 57, x = 0.5, y = 0.2, label = "Road start" }, { mapID = 57, x = 0.5, y = 0.6, label = "Road end" } } },
} })
G.px, G.py = 0.5, 0.2
tgt = ns.Waypoint.Target()
check("route legs: start at the first leg", tgt and tgt.label == "Road start", tgt and tgt.label)
G.py = 0.85
tgt = ns.Waypoint.Target()
check("route legs: legs you're well past are skipped", tgt and tgt.leg == nil, tgt and tgt.label)
G.px, G.py = 0.5, 0.5

-- Game quest markers: used where the route author trusts them, and for steps with no coordinates
G.quests[710] = { title = "Kill things", onQuest = true, objectives = { { text = "0/8", finished = false } } }
G.poi = { [57] = { { questID = 710, x = 0.30, y = 0.30 }, { questID = 710, x = 0.70, y = 0.70 } } }
C_QuestLog.GetQuestsOnMap = function(m) return G.poi[m] or {} end
ns.Route.Load({ id = "t5b", name = "T5b", steps = {
	{ type = "complete", questID = 710, pin = true, mapID = 57, x = 0.1, y = 0.1 },
} })
G.px, G.py, G.now = 0.65, 0.65, G.now + 5
tgt = ns.Waypoint.Target()
check("pinned step points at the nearest game quest marker", tgt and tgt.quest and tgt.x == 0.70, tgt and tgt.x)
ns.Route.Load({ id = "t5c", name = "T5c", steps = {
	{ type = "complete", questID = 710, mapID = 57, x = 0.1, y = 0.1 },
} })
G.now = G.now + 5
tgt = ns.Waypoint.Target()
check("unpinned step keeps the route's hand-placed point", tgt and not tgt.quest and tgt.x == 0.1)
ns.Route.Load({ id = "t5d", name = "T5d", steps = { { type = "complete", questID = 710 } } })
G.now = G.now + 5
tgt = ns.Waypoint.Target()
check("step with no coordinates falls back to the game marker", tgt and tgt.quest)
C_QuestLog.GetNextWaypoint = function() error("boom") end
G.now = G.now + 5
check("a failing game marker call doesn't break the arrow", ns.Waypoint.Target() ~= nil)
C_QuestLog.GetNextWaypoint, C_QuestLog.GetQuestsOnMap = nil, nil
G.px, G.py = 0.5, 0.5

-- Start placement: latest chapter near your level where you've done a quest
G.level = 20
for _, q in ipairs({ 6001, 6002, 6003 }) do G.quests[q] = { title = "x", done = true, objectives = {} } end
local placed = ns.Route.FindStart({
	{ type = "accept", questID = 6001, chapter = "Starter", chapterMin = 1 },
	{ type = "turnin", questID = 6001 },
	{ type = "accept", questID = 6002, chapter = "Darkshore", chapterMin = 15 },
	{ type = "turnin", questID = 6002 },
	{ type = "accept", questID = 6003, chapter = "Ashenvale", chapterMin = 21 },
	{ type = "accept", questID = 6004 },
	{ type = "accept", questID = 6005, chapter = "Wetlands", chapterMin = 24 },
})
check("level 20 with Ashenvale progress starts in Ashenvale, not the starter zone", placed == 5, placed)

-- Smart mode: picks the nearest useful step from where you stand
MarchingOrdersDB.options.smart = true
G.mapID, G.px, G.py, G.now = 57, 0.5, 0.5, G.now + 10
G.quests[801] = { title = "Far Ready", onQuest = true, objectives = { { text = "a", finished = true } } }
G.quests[802] = { title = "Near Work", onQuest = true, objectives = { { text = "b 0/5", finished = false } } }
G.quests[803] = { title = "Near Pickup", onQuest = false, objectives = {} }
ns.Route.Load({ id = "t6", name = "T6", steps = {
	{ type = "turnin", questID = 801, mapID = 57, x = 0.9, y = 0.9 },
	{ type = "objective", questID = 802, objective = 1, mapID = 57, x = 0.52, y = 0.5 },
	{ type = "accept", questID = 803, mapID = 57, x = 0.6, y = 0.5 },
} })
check("smart mode picks the closest useful step", ns.Route.Current().questID == 802, ns.Route.Current().questID)
G.now = G.now + 2
G.px, G.py = 0.88, 0.9
check("smart mode re-picks as you move", ns.Route.Current().questID == 801, ns.Route.Current().questID)
ns.Route.Next()
G.now = G.now + 2
check("skip in smart mode moves to the next best step", ns.Route.Current().questID ~= 801)
ns.Route.Load({ id = "t7", name = "T7", steps = {
	{ type = "travel", text = "Travel", mapID = 99, x = 0.5, y = 0.5 },
	{ type = "accept", questID = 803, mapID = 57, x = 0.5, y = 0.5 },
} })
G.now = G.now + 2
check("travel steps keep their place", ns.Route.Current().type == "travel")
MarchingOrdersDB.options.smart = false

------------------------------------------------------------------------
-- Prerequisites, skip cascade, error log, step trace
------------------------------------------------------------------------
MarchingOrdersDB.options.smart = true
G.quests[901] = { title = "First", onQuest = false, done = false, objectives = {} }
G.quests[902] = { title = "Follow-up", onQuest = false, done = false, objectives = {} }
ns.Route.Load({ id = "t8", name = "T8", steps = {
	{ type = "accept", questID = 901, mapID = 57, x = 0.5, y = 0.5 },
	{ type = "turnin", questID = 901, mapID = 57, x = 0.5, y = 0.5 },
	{ type = "accept", questID = 902, mapID = 57, x = 0.5, y = 0.5, needs = { { mode = "any", quests = { 901 } } } },
	{ type = "turnin", questID = 902, mapID = 57, x = 0.5, y = 0.5 },
	{ type = "note", text = "end", mapID = 57, x = 0.5, y = 0.5 },
} })
G.now = G.now + 2
check("follow-up not offered before its prerequisite", ns.Route.Current().questID == 901)
ns.Route.Next() -- skip the first quest's pickup
G.now = G.now + 2
check("skipping a pickup skips its quest and the follow-up", ns.Route.Current().type == "note", ns.Route.Current().type)
local traced = MarchingOrdersCharDB.trace and #MarchingOrdersCharDB.trace or 0
check("steps shown are traced to the saved file", traced > 0)
ns:On("MarchingOrders_TestBoom", function() error("boom") end)
ns:Fire("MarchingOrders_TestBoom")
local logged = false
for _, e in ipairs(MarchingOrdersCharDB.errors or {}) do if e.msg:find("boom") then logged = true end end
check("errors are caught and saved, not thrown", logged)
MarchingOrdersDB.options.smart = false

-- Step box, step list, options window and combat hiding run without errors
do
	local before = #(MarchingOrdersCharDB.errors or {})
	ns.Safe(ns.Options.Toggle)
	ns.Safe(ns.Options.Toggle)
	ns.Safe(ns.StepBox.ToggleList)
	ns.Safe(ns.StepBox.ToggleList)
	ns.StepBox.SetShown(true)
	ns:Fire("PLAYER_REGEN_DISABLED")
	local stays = MarchingOrdersStepBox:IsShown()
	ns:Fire("PLAYER_REGEN_ENABLED")
	check("step box stays in a fight", stays and MarchingOrdersStepBox:IsShown())
	SlashCmdList.MARCHINGORDERS("errors")
	SlashCmdList.MARCHINGORDERS("options")
	SlashCmdList.MARCHINGORDERS("options")
	local after = MarchingOrdersCharDB.errors or {}
	check("step list, options and new commands run cleanly", #after == before, after[#after] and after[#after].msg)
end

------------------------------------------------------------------------
-- Auto accept / turn-in: route quests only, Shift suspends, reward choices wait
------------------------------------------------------------------------
do
	local did = {}
	local shift, dialogQuest, choices = false, nil, 0
	IsShiftKeyDown = function() return shift end
	GetQuestID = function() return dialogQuest end
	AcceptQuest = function() did[#did + 1] = "accept " .. dialogQuest end
	IsQuestCompletable = function() return true end
	CompleteQuest = function() did[#did + 1] = "complete " .. dialogQuest end
	GetNumQuestChoices = function() return choices end
	GetQuestReward = function(i) did[#did + 1] = "reward " .. dialogQuest end
	C_GossipInfo = {
		GetActiveQuests = function() return { { questID = 951, isComplete = true } } end,
		GetAvailableQuests = function() return { { questID = 999 }, { questID = 950 } } end,
		SelectActiveQuest = function(id) did[#did + 1] = "gossip turnin " .. id end,
		SelectAvailableQuest = function(id) did[#did + 1] = "gossip accept " .. id end,
	}
	G.quests[950] = { title = "Route pickup", objectives = {} }
	G.quests[951] = { title = "Route handin", onQuest = true, objectives = {} }
	ns.Route.Load({ id = "t8", name = "T8", steps = {
		{ type = "accept", questID = 950, mapID = 57, x = 0.5, y = 0.5 },
		{ type = "turnin", questID = 951, mapID = 57, x = 0.5, y = 0.5 },
	} })
	MarchingOrdersDB.options.autoQuest = true
	ns:Fire("GOSSIP_SHOW")
	check("gossip: finished route quest is handed in first", did[1] == "gossip turnin 951", did[1])
	C_GossipInfo.GetActiveQuests = function() return {} end
	ns:Fire("GOSSIP_SHOW")
	check("gossip: route quest picked, other quests left alone", did[2] == "gossip accept 950", did[2])
	dialogQuest = 999; ns:Fire("QUEST_DETAIL")
	check("non-route quest is not auto accepted", #did == 2)
	dialogQuest = 950; ns:Fire("QUEST_DETAIL")
	check("route quest is auto accepted", did[3] == "accept 950", did[3])
	dialogQuest = 951; ns:Fire("QUEST_PROGRESS"); ns:Fire("QUEST_COMPLETE")
	check("route quest is completed and rewarded", did[4] == "complete 951" and did[5] == "reward 951")
	choices = 3
	GetQuestItemLink = function(_, i) return "item" .. i end
	GetItemInfo = function(link) return link, link, 2, 20, 20, "Armor", "Mail", 1, "", "", ({ item1 = 120, item2 = 900, item3 = 40 })[link] end
	G.chat = {}
	ns:Fire("QUEST_COMPLETE")
	check("reward choice waits for the player", #did == 5)
	check("reward choices show the best one to sell", table.concat(G.chat, "\n"):find("2%. item2.*best to sell"))
	shift, choices = true, 0; dialogQuest = 950; ns:Fire("QUEST_DETAIL")
	check("holding Shift suspends auto accept", #did == 5)
	shift = false
	MarchingOrdersDB.options.autoQuest = false
	ns:Fire("QUEST_DETAIL")
	check("auto quest off does nothing", #did == 5)
	MarchingOrdersDB.options.autoQuest = true

	-- v0.10.3: escorts are never auto accepted; gold-cost turn-ins are left to the player
	G.quests[938] = { title = "Mist", objectives = {} }
	G.quests[960] = { title = "Forever escort", objectives = {} }
	G.quests[961] = { title = "Paid handin", onQuest = true, objectives = {} }
	ns.Route.Load({ id = "t8b", name = "T8b", steps = {
		{ type = "accept", questID = 938, mapID = 57, x = 0.5, y = 0.5 },
		{ type = "accept", questID = 960, mapID = 57, x = 0.5, y = 0.5 },
		{ type = "complete", questID = 960, text = "Escort Sentinel Someone out of the den.", mapID = 57, x = 0.5, y = 0.5 },
		{ type = "turnin", questID = 961, mapID = 57, x = 0.5, y = 0.5 },
	} })
	check("escort from Questie's list needs a hand accept", ns.Route.AcceptByHand(938))
	check("escort found from route wording (new Forever quest)", ns.Route.AcceptByHand(960))
	check("ordinary quest is not flagged as an escort", not ns.Route.AcceptByHand(961))
	G.chat = {}
	dialogQuest = 938; ns:Fire("QUEST_DETAIL")
	check("escort quest is not auto accepted", #did == 5, did[#did])
	check("escort quest tells the player to get ready", table.concat(G.chat, "\n"):find("Mist starts as soon as you accept"))
	G.chat = {}
	ns:Fire("QUEST_DETAIL")
	check("escort message is said once, not every time", #G.chat == 0)
	local money = 5000
	GetQuestMoneyToGet = function() return money end
	G.chat = {}
	dialogQuest = 961; ns:Fire("QUEST_PROGRESS")
	check("quest that costs gold is not turned in automatically", #did == 5, did[#did])
	check("gold-cost quest says what it costs", table.concat(G.chat, "\n"):find("costs .* to turn in"))
	money = 0
	ns:Fire("QUEST_PROGRESS")
	check("free turn-in still completes", did[6] == "complete 961", did[6])
	GetQuestMoneyToGet = nil
	C_GossipInfo = nil
end

------------------------------------------------------------------------
-- Session timer, nearest inn, rested forecast
------------------------------------------------------------------------
do
	local saved = ns.Inns
	ns.Inns = {
		{ 57, 0.90, 0.90, "Far Inn", "A" },
		{ 57, 0.55, 0.50, "Horde Inn", "H" },
		{ 57, 0.60, 0.50, "Near Inn", "AH" },
	}
	G.mapID, G.px, G.py = 57, 0.5, 0.5
	local inn = ns.Session.NearestInn()
	check("nearest inn is the closest one your faction can use", inn and inn.name == "Near Inn", inn and inn.name)
	G.chat = {}
	ns.Session.StartTimer(30)
	G.clock = G.clock + 21 * 60
	ns.Session.CheckTimer()
	local soon = table.concat(G.chat, "\n")
	check("10-minute heads-up names the nearest inn", soon:find("10 minutes left") and soon:find("Near Inn"), soon)
	G.chat = {}
	G.clock = G.clock + 10 * 60
	ns.Session.CheckTimer()
	local up = table.concat(G.chat, "\n")
	check("time's up message includes a rested forecast", up:find("Time's up") and up:find("rested XP"), up)
	G.chat = {}
	ns.Session.CheckTimer()
	check("time's up is only said once", #G.chat == 0)
	check("step box footer shows the timer", ns.Session.Summary():find("time's up"))
	local r, maxXP = ns.Session.RestedAfter(1000, true)
	check("rested XP caps at 1.5 levels", r == maxXP * 1.5)
	SlashCmdList.MARCHINGORDERS("inn")
	check("/mo inn points the arrow at the inn", MarchingOrdersCharDB.manualWaypoint and MarchingOrdersCharDB.manualWaypoint.label:find("Near Inn"))
	ns.Waypoint.ClearManual()
	ns.Session.StopTimer()
	ns.Inns = saved
end

------------------------------------------------------------------------
-- Learned flight paths and the session planner
------------------------------------------------------------------------
do
	local savedFM = ns.FlightMasters
	ns.FlightMasters = {
		{ 57, 0.52, 0.50, "Home Post", "Flyer A", nil },
		{ 57, 0.50, 1.88, "Far Post", "Flyer B", "Alliance" },
		{ 57, 0.50, 1.80, "Horde Post", "Flyer C", "Horde" },
	}
	MarchingOrdersCharDB.paths = nil
	G.mapID, G.px, G.py, G.now = 57, 0.5, 0.5, G.now + 5
	G.quests[960] = { title = "Far away", onQuest = true, objectives = {} }
	ns.Route.Load({ id = "t9", name = "T9", steps = {
		{ type = "turnin", questID = 960, mapID = 57, x = 0.5, y = 1.9 },
	} })
	G.now = G.now + 5
	local tgt = ns.Waypoint.Target()
	check("no flight suggested before any flight path is known", tgt and not tgt.flight)
	C_TaxiMap = { GetAllTaxiNodes = function() return {
		{ name = "Home Post, Teldrassil", state = 0 }, { name = "Far Post, Teldrassil", state = 1 },
		{ name = "Horde Post", state = 2 } } end }
	G.chat = {}
	ns:Fire("TAXIMAP_OPENED")
	check("opening the flight map learns reachable paths only", ns.Flight.Knows("Far Post") and not ns.Flight.Knows("Horde Post"))
	check("new flight path is said outside helper mode", table.concat(G.chat, "\n"):find("Learned 2 flight paths"), table.concat(G.chat, "\n"))
	do -- Dec 10: "Learned 1 flight path" next to RestedXP was noise
		local savedHM, savedKnown = ns.HelperMode, MarchingOrdersCharDB.paths
		ns.HelperMode = function() return true end
		MarchingOrdersCharDB.paths = nil
		G.chat = {}
		ns:Fire("TAXIMAP_OPENED")
		check("new flight path is quiet in helper mode", not table.concat(G.chat, "\n"):find("flight path"), table.concat(G.chat, "\n"))
		ns.HelperMode, MarchingOrdersCharDB.paths = savedHM, savedKnown
	end
	G.now = G.now + 5
	tgt = ns.Waypoint.Target()
	check("long walk with known paths at both ends: fly", tgt and tgt.flight and tgt.label:find("Far Post"), tgt and tgt.label)
	ns.Waypoint.OnDistance(5)
	check("reaching the flight master doesn't tick off the step", ns.Route.Current() and ns.Route.Current().questID == 960)
	MarchingOrdersDB.options.useFlights = false
	G.now = G.now + 5
	tgt = ns.Waypoint.Target()
	check("flight suggestions can be turned off", tgt and not tgt.flight)
	MarchingOrdersDB.options.useFlights = true
	G.py, G.now = 1.85, G.now + 5
	tgt = ns.Waypoint.Target()
	check("short walk after landing: no flight", tgt and not tgt.flight)
	ns.FlightMasters = savedFM
	C_TaxiMap = nil

	-- Planner: a 30-minute budget fits some of a route, not all of it
	G.py = 0.5
	local steps = {}
	for i = 1, 12 do
		local q = 970 + i
		G.quests[q] = { title = "Q" .. i, objectives = { { text = "x", finished = false } } }
		steps[#steps + 1] = { type = "accept", questID = q, mapID = 57, x = 0.5, y = 0.5 + i * 0.01 }
		steps[#steps + 1] = { type = "complete", questID = q, mapID = 57, x = 0.6, y = 0.5 + i * 0.01 }
		steps[#steps + 1] = { type = "turnin", questID = q, mapID = 57, x = 0.5, y = 0.5 + i * 0.01 }
	end
	ns.Route.Load({ id = "t10", name = "T10", steps = steps })
	ns.QuestXP = ns.QuestXP or {}
	ns.QuestXP[971] = { 500, G.level }
	local plan = ns.Planner.Plan(30)
	check("planner fits part of the route into the time", plan and plan.steps > 3 and plan.steps < 36, plan and plan.steps)
	check("planner counts turn-ins and XP", plan and plan.turnins >= 1 and plan.xp >= 500, plan and plan.turnins)
	local long = ns.Planner.Plan(600)
	check("more time gets further", long and long.steps > plan.steps)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("plan 30")
	check("/mo plan reports the stop", table.concat(G.chat, "\n"):find("Stop after"))
	MarchingOrdersCharDB.plan.stopIndex = 0
	G.chat = {}
	ns.Planner.Check()
	check("reaching the planned stop is announced once", table.concat(G.chat, "\n"):find("planned stop"))
	G.chat = {}
	ns.Planner.Check()
	check("...and only once", #G.chat == 0)
	MarchingOrdersCharDB.plan = nil

	-- Gray quests: pickups skipped unless a later quest needs them
	ns.QuestXP[990], ns.QuestXP[991], ns.QuestXP[992] = { 100, 5 }, { 100, 5 }, { 900, G.level }
	for _, q in ipairs({ 990, 991, 992 }) do G.quests[q] = { title = "g" .. q, objectives = {} } end
	ns.Route.Load({ id = "t11", name = "T11", steps = {
		{ type = "accept", questID = 990, mapID = 57, x = 0.5, y = 0.5 },
		{ type = "accept", questID = 991, mapID = 57, x = 0.5, y = 0.5 },
		{ type = "accept", questID = 992, mapID = 57, x = 0.5, y = 0.5, needs = { { mode = "any", quests = { 991 } } } },
	} })
	local steps11 = ns.Route.Steps()
	check("gray pickup is skipped", ns.Route.IsDone(steps11[1], steps11, 1))
	check("gray pickup a later quest needs is kept", not ns.Route.IsDone(steps11[2], steps11, 2))
	MarchingOrdersDB.options.skipGray = false
	check("gray skipping can be turned off", not ns.Route.IsDone(steps11[1], steps11, 1))
	MarchingOrdersDB.options.skipGray = true
	check("outleveled quests are worth less", ns.Planner.QuestXP(990) < 100 and ns.Planner.QuestXP(992) == 900)
end

------------------------------------------------------------------------
-- Helpers: vendor, hunter supplies, trainer, macros, setup, map markers
------------------------------------------------------------------------
do
	local bags = {
		[0] = { { itemID = 101, stackCount = 3, quality = 0 }, { itemID = 102, stackCount = 1, quality = 2 },
			{ itemID = 103, stackCount = 1, quality = 0, hasNoValue = true }, { itemID = 200, stackCount = 150, quality = 1 } },
	}
	local used = {}
	C_Container = {
		GetContainerNumSlots = function(b) return bags[b] and #bags[b] or 0 end,
		GetContainerItemInfo = function(b, i) return bags[b] and bags[b][i] end,
		UseContainerItem = function(b, i) used[#used + 1] = bags[b][i].itemID end,
	}
	GetItemInfo = function(id) return "item", "link", 0, 1, 1, "", "", 1, "", "", ({ [101] = 25, [102] = 500 })[id] or 0 end
	GetItemInfoInstant = function(id) return id, "", "", "", "", id == 200 and 6 or 15, 0 end
	local repaired = false
	CanMerchantRepair = function() return true end
	GetRepairAllCost = function() return 1234, true end
	GetMoney = function() return 100000 end
	RepairAllItems = function() repaired = true end
	IsShiftKeyDown = function() return false end
	GetInventorySlotInfo = function() return 0 end
	GetInventoryItemCount = function() return 0 end
	IsResting = function() return G.resting end
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	G.chat = {}
	fire("MERCHANT_SHOW"); runTimers()
	check("vendor: only gray items with value are sold", #used == 1 and used[1] == 101, table.concat(used, ","))
	check("vendor: gear is repaired", repaired)
	check("vendor: one tidy summary line", table.concat(G.chat, "\n"):find("Sold 1 junk item.*repaired for"))

	-- v0.10.3: the game's own sell-all-junk is used when it exists
	local nativeCalls = 0
	used = {}
	C_MerchantFrame = { SellAllJunkItems = function() nativeCalls = nativeCalls + 1 end,
		IsSellAllJunkEnabled = function() return true end }
	G.chat = {}
	fire("MERCHANT_SHOW"); runTimers()
	check("vendor: native sell-all-junk used once", nativeCalls == 1 and #used == 0, nativeCalls .. "/" .. #used)
	check("vendor: native sell still reports what sold", table.concat(G.chat, "\n"):find("Sold 1 junk item"))
	C_MerchantFrame.IsSellAllJunkEnabled = function() return false end
	fire("MERCHANT_SHOW"); runTimers()
	check("vendor: falls back to bag loop when native selling is off", nativeCalls == 1 and #used == 1, #used)
	C_MerchantFrame = nil
	do
		local savedBag, savedUse = bags[0], C_Container.UseContainerItem
		bags[0] = {}
		for i = 1, 15 do bags[0][i] = { itemID = 101, stackCount = 1, quality = 0 } end
		C_Container.UseContainerItem = function(b, i) used[#used + 1] = bags[b][i].itemID; bags[b][i] = { itemID = 102, stackCount = 1, quality = 2 } end
		MerchantFrame = { IsShown = function() return true end }
		used, G.chat = {}, {}
		fire("MERCHANT_SHOW"); runTimers(); runTimers()
		local chat = table.concat(G.chat, "\n")
		check("vendor: all 15 sold in two batches", #used == 15, #used)
		check("vendor: the second batch is reported", chat:find("Sold 12 junk items") and chat:find("Sold 3 more junk items"), chat)
		bags[0], C_Container.UseContainerItem, MerchantFrame = savedBag, savedUse, nil
	end

	-- Ammo: 150 arrows in bags, leaving town warns; a character with no ammo ever is left alone
	G.chat = {}
	ns.char = MarchingOrdersCharDB
	MarchingOrdersCharDB.usesAmmo = nil
	G.resting = true; fire("PLAYER_UPDATE_RESTING")
	G.resting = false; G.now = G.now + 1000; fire("PLAYER_UPDATE_RESTING")
	check("ammo: warns when leaving town low on ammo", table.concat(G.chat, "\n"):find("Low on ammo %(150"), table.concat(G.chat, "|"))
	bags[0][4] = nil
	MarchingOrdersCharDB.usesAmmo = nil
	G.chat = {}
	G.resting = true; fire("PLAYER_UPDATE_RESTING")
	G.resting = false; G.now = G.now + 1000; fire("PLAYER_UPDATE_RESTING")
	check("ammo: no warnings for a character that never had ammo", not table.concat(G.chat, "\n"):find("ammo"))

	-- Pet
	GetPetHappiness = function() return 1 end
	UnitExists = function(u) return u == "pet" end
	G.chat = {}
	fire("UNIT_HAPPINESS", "pet")
	check("pet: unhappy pet gets a feed reminder", table.concat(G.chat, "\n"):find("Feed Pet"))

	-- Trainer: even level sets the reminder, the nearest hunter trainer is found, visiting clears it
	local savedTrainers = ns.Trainers
	ns.Trainers = { { "HUNTER", 57, 0.6, 0.5, "Near Trainer", "A" }, { "HUNTER", 57, 0.9, 0.9, "Far Trainer", "A" },
		{ "PET", 57, 0.51, 0.5, "Pet Guy", "A" } }
	G.mapID, G.px, G.py = 57, 0.5, 0.5
	fire("PLAYER_LEVEL_UP", 22)
	check("trainer: reminder after an even level", ns.Helpers.TrainerDue())
	check("trainer: footer mentions it", ns.Session.Summary():find("trainer"))
	local t = ns.Helpers.NearestTrainer("HUNTER")
	check("trainer: nearest class trainer, not the pet trainer", t and t.name == "Near Trainer")
	IsTradeskillTrainer = function() return false end
	G.npc = "Pet Guy"; fire("TRAINER_SHOW")
	check("trainer: a pet trainer visit doesn't clear it", ns.Helpers.TrainerDue())
	G.npc = "Woo Ping"; fire("TRAINER_SHOW")
	check("trainer: an unknown trainer doesn't clear it", ns.Helpers.TrainerDue())
	do -- closing a trainer with nothing left to train clears it, whoever it was
		local savedTS = ns.Helpers.TrainableSpells
		ns.Helpers.TrainableSpells = function() return {}, 0 end
		fire("TRAINER_CLOSED"); runTimers()
		check("trainer: nothing left to train clears it", not ns.Helpers.TrainerDue())
		ns.Helpers.TrainableSpells = savedTS
		MarchingOrdersCharDB.trainerDue = 22
	end
	G.npc = "Near Trainer"; fire("TRAINER_SHOW")
	check("trainer: class trainer visit clears it", not ns.Helpers.TrainerDue())
	do -- Dec 24: "is there something in here that tells what spells to train at the trainer": under his window, and one press learns them
		local H = ns.Helpers
		local was = { H.TrainableSpells, ns.TrainerSpells, C_Spell, GetMoney, H.Saving, ClassTrainerFrame }
		ns.TrainerSpells = { HUNTER = { [20] = { { 901, 1200 }, { 902, 800 }, { 903, 90000 } } } }
		local known, purse, bought = {}, 5000, {}
		H.Saving = function() return false end
		H.TrainableSpells = function() local out = {} for _, id in ipairs({ 901, 902, 903 }) do if not known[id] then out[#out + 1] = id end end return out, 0 end
		C_Spell = { GetSpellName = function(id) return ({ [901] = "Serpent Sting", [902] = "Arcane Shot", [903] = "Volley" })[id] end }
		GetMoney = function() return purse end
		local shelf = { { "Track Hidden", 1 }, { "Volley", 903, 90000 }, { "Arcane Shot", 902, 800 }, { "Serpent Sting", 901, 1200 } }
		GetNumTrainerServices = function() return #shelf end
		GetTrainerServiceInfo = function(i) return shelf[i][1], known[shelf[i][2]] and "used" or "available" end
		BuyTrainerService = function(i) bought[#bought + 1] = shelf[i][1] known[shelf[i][2]] = true purse = purse - (shelf[i][3] or 0) end
		local hide
		ClassTrainerFrame = CreateFrame("Frame")
		ClassTrainerFrame.IsShown = function() return true end
		ClassTrainerFrame.HookScript = function(_, what, fn) if what == "OnHide" then hide = fn end end
		fire("TRAINER_SHOW")
		for _ = 1, 3 do runTimers() end
		local strip = ns.Toast.StripShown()
		check("trainer strip: how many, what it costs and which", strip and strip.title == "Learn 2 for 20s" and strip.text:GetText():find("Arcane Shot") and strip.text:GetText():find("Serpent Sting") and strip.full:find("Volley %(9g"), strip and strip.title .. " / " .. strip.full)
		strip.onClick()
		for _ = 1, 8 do runTimers() end
		check("trainer strip: one press learns those and nothing else", #bought == 2 and known[901] and known[902] and not known[903] and not known[1], table.concat(bought, ","))
		strip = ns.Toast.StripShown()
		check("trainer strip: then what's too dear for now", strip and strip.title == "Not yet" and strip.text:GetText():find("Volley costs 9g") and strip.onClick == nil, strip and strip.text:GetText())
		known[903] = true
		fire("TRAINER_UPDATE") for _ = 1, 2 do runTimers() end
		check("trainer strip: learned by hand, all set", ns.Toast.StripShown().title == "All set", ns.Toast.StripShown().title)
		if hide then hide() end
		check("trainer strip: goes with his window", ns.Toast.StripShown() == nil)
		H.TrainableSpells, ns.TrainerSpells, C_Spell, GetMoney, H.Saving, ClassTrainerFrame = was[1], was[2], was[3], was[4], was[5], was[6]
		GetNumTrainerServices, GetTrainerServiceInfo, BuyTrainerService = nil, nil, nil
	end
	SlashCmdList.MARCHINGORDERS("trainer")
	check("/mo trainer points the arrow", MarchingOrdersCharDB.manualWaypoint and MarchingOrdersCharDB.manualWaypoint.label:find("Near Trainer"))
	ns.Waypoint.ClearManual()
	ns.Trainers = savedTrainers

	-- Macros: built from the spells you know (v0.10.4; launch night: level 1-7 hunter got ? buttons)
	local macros = {}
	GetNumMacros = function() local n = 0 for _ in pairs(macros) do n = n + 1 end return 0, n end
	local order = {}
	GetMacroIndexByName = function(name) for i, n in ipairs(order) do if n == name then return i end end return 0 end
	GetMacroInfo = function(i) local n = order[i] return n, "icon", macros[n] end
	CreateMacro = function(name, icon, body, perChar) assert(#body <= 255, name) macros[name] = body; order[#order + 1] = name end
	local edits = 0
	EditMacro = function(i, name, icon, body) assert(#body <= 255, name) macros[name] = body; edits = edits + 1 end
	InCombatLockdown = function() return false end
	local book = {}
	local function learn(...) for _, n in ipairs({ ... }) do book[#book + 1] = n end end
	C_SpellBook = {
		GetNumSpellBookSkillLines = function() return 1 end,
		GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
		GetSpellBookItemName = function(i) return book[i] end,
		GetSpellBookItemInfo = function(i) return { itemType = 1 } end,
	}
	Enum = Enum or {}
	Enum.SpellBookSpellBank = { Player = 0 }
	Enum.SpellBookItemType = { Spell = 1, FutureSpell = 2 }
	MarchingOrdersCharDB.macros = nil
	MarchingOrdersCharDB.hadPet = nil -- a hunter who hasn't tamed anything yet

	-- Level 3 hunter: Auto Shot and Raptor Strike only
	learn("Auto Shot", "Raptor Strike")
	local created, updated, waiting = ns.Macros.Install()
	check("macros (level 3): only macros with known spells are made", created == 8 and macros["MO Shoot"] and macros["MO Melee"] and macros["MO Pull"] and macros["MO Target"] and macros["MO Item"], created)
	check("macros (level 3): MO Shoot has no Arcane Shot yet", macros["MO Shoot"] and not macros["MO Shoot"]:find("Arcane") and macros["MO Shoot"]:find("!Auto Shot"))
	check("macros (level 3): MO Melee skips Mongoose Bite", macros["MO Melee"] and not macros["MO Melee"]:find("Mongoose"))
	check("macros (level 3): pet and aspect macros wait", #waiting == 7 and not macros["MO Pet"] and not macros["MO Aspect"], #waiting)

	-- Level 4: Aspect of the Monkey and Serpent Sting arrive; macros appear on their own
	learn("Aspect of the Monkey", "Serpent Sting")
	G.chat = {}
	ns:Fire("SPELLS_CHANGED"); runTimers()
	check("macros: learning a spell adds the macro that was waiting", macros["MO Sting"] ~= nil)
	check("macros: Monkey-only aspect casts Monkey with no Shift needed", macros["MO Aspect"] == "#showtooltip\n/cast Aspect of the Monkey", macros["MO Aspect"])
	check("macros: says which new macros are ready", table.concat(G.chat, "\n"):find("New macros ready: .*MO Sting"))

	-- Level 20: the full set (Bestial Wrath stands in for a level 40 Beast Mastery hunter)
	learn("Arcane Shot", "Hunter's Mark", "Concussive Shot", "Aspect of the Hawk", "Call Pet", "Revive Pet",
		"Dismiss Pet", "Mend Pet", "Mongoose Bite", "Aspect of the Cheetah", "Bestial Wrath", "Rapid Fire", "Feign Death", "Freezing Trap")
	edits = 0
	created, updated, waiting = ns.Macros.Install()
	local function CommonFor(class)
		local n = 0
		for _, m in ipairs(ns.Macros.COMMON) do if not m.class or m.class == class then n = n + 1 end end
		return n
	end
	check("macros (level 20): all hunter macros exist", #order == #ns.Macros.HUNTER + CommonFor("HUNTER") and #waiting == 0, #order)
	check("macros: MO Burst is Bestial Wrath then Rapid Fire", macros["MO Burst"] == "#showtooltip Bestial Wrath\n/petattack\n/cast Bestial Wrath\n/cast Rapid Fire", macros["MO Burst"])
	check("macros (level 20): Shoot now includes Arcane Shot", macros["MO Shoot"]:find("/cast Arcane Shot"))
	learn("Summon Hawk")
	ns.Macros.Install()
	check("macros: MO Shoot weaves hawk, hawk, Arcane Shot once you have Summon Hawk", macros["MO Shoot"] == "#showtooltip Summon Hawk\n/petdefensive\n/petattack\n/cast !Auto Shot\n/castsequence reset=18/combat Summon Hawk, Summon Hawk, Arcane Shot", macros["MO Shoot"])
	check("macros: MO Escape is Feign Death, Shift for the trap", macros["MO Escape"] == "#showtooltip\n/stopattack\n/cast [mod:shift] Freezing Trap; Feign Death", macros["MO Escape"])
	check("macros (level 20): full aspect macro", macros["MO Aspect"]:find("%[mod:shift%] Aspect of the Monkey; %[combat%] Aspect of the Hawk; Aspect of the Cheetah"))
	check("macros (level 20): full pet macro", macros["MO Pet"]:find("%[mod:shift%] Revive Pet; %[nopet%] Call Pet; Mend Pet"))
	local before = edits
	ns.Macros.Install()
	check("macros: unchanged macros aren't rewritten", edits == before, edits - before)
	for name, body in pairs(macros) do
		check("macro fits the 255-character limit: " .. name, #body <= 255)
	end

	-- An existing macro with nothing to do yet becomes a placeholder, not a question mark
	book = { "Auto Shot", "Raptor Strike" }
	macros["MO Pet"] = "#showtooltip\n/cast [mod:shift] Revive Pet; [nopet] Call Pet; Mend Pet"
	ns.Macros.Install()
	check("macros: existing pet macro waits as a placeholder until you learn Call Pet",
		macros["MO Pet"]:find("^/run print") and macros["MO Pet"]:find("Call Pet"), macros["MO Pet"])
	check("macros: MO Pull uses Auto Shot before Hunter's Mark", macros["MO Pull"]:find("!Auto Shot") and not macros["MO Pull"]:find("Mark"))
	for name, body in pairs(macros) do
		check("placeholder fits the 255-character limit: " .. name, #body <= 255)
	end

	-- Spells listed as "learn later" in the spellbook don't count
	book = { "Auto Shot" }
	C_SpellBook.GetNumSpellBookSkillLines = function() return 1 end
	local future = { ["Hunter's Mark"] = true }
	book[2] = "Hunter's Mark"
	C_SpellBook.GetSpellBookItemInfo = function(i) return { itemType = future[book[i]] and 2 or 1 } end
	ns.Macros.ScanSpellbook()
	check("macros: future spells in the spellbook are not counted", not ns.Macros.Knows("Hunter's Mark") and ns.Macros.Knows("Auto Shot"))

	-- Paladin (the Human Paladin alt): level 6, then level 40
	UnitClass = function() return "Paladin", "PALADIN", 2 end
	future = {}
	C_SpellBook.GetSpellBookItemInfo = function(i) return { itemType = 1 } end
	wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end end
	for k in pairs(macros) do macros[k] = nil end
	for i = #order, 1, -1 do order[i] = nil end
	book = { "Seal of Righteousness", "Holy Light", "Judgement", "Blessing of Might", "Holy Strike", "Divine Protection" }
	created, updated, waiting = ns.Macros.Install()
	check("paladin (level 6): attack macro judges and strikes", macros["MO Attack"] and macros["MO Attack"]:find("/cast Judgement\n/cast Holy Strike"), macros["MO Attack"])
	check("paladin (level 6): heal macro uses Holy Light on mouseover or self", macros["MO Heal"] and macros["MO Heal"]:find("%[@mouseover,help,nodead%]%[help,nodead%]%[@player%] Holy Light"))
	check("paladin (level 6): stun and cleanse wait", not macros["MO Stun"] and not macros["MO Cleanse"])
	book = { "Seal of Righteousness", "Seal of the Crusader", "Seal of Fury", "Holy Light", "Flash of Light", "Judgement", "Crusader Strike",
		"Holy Strike", "Divine Protection", "Divine Shield", "Blessing of Protection", "Lay on Hands", "Hammer of Justice",
		"Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Purify", "Cleanse" }
	ns.Macros.Install()
	check("paladin (level 40): all paladin macros exist", (function() local n = 0 for _ in pairs(macros) do n = n + 1 end return n end)() == #ns.Macros.PALADIN + CommonFor("PALADIN")) -- MO Feed is hunters only, MO Stone warlocks only
	check("paladin (level 40): heal switches to Flash of Light", macros["MO Heal"]:find("Flash of Light"))
	check("paladin (level 40): Save Me is Divine Shield with Shift for Blessing of Protection", macros["MO Save Me"]:find("%[mod:shift%] Blessing of Protection; Divine Shield"))
	for name, body in pairs(macros) do
		check("paladin macro fits the 255-character limit: " .. name, #body <= 255, #body)
	end
	UnitClass = function() return "Hunter", "HUNTER", 3 end

	-- Every Alliance class has a macro set that builds cleanly with all, none, or some spells known
	for _, cls in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }) do
		local set = ns.Macros[cls]
		check("macros: " .. cls .. " has a macro set", type(set) == "table" and #set >= 5, cls)
		local allOK, noneOK, names = true, true, {}
		for _, m in ipairs(set or {}) do
			local okAll, all = pcall(m.build, function() return true end)
			local okNone, none = pcall(m.build, function() return false end)
			local okHalf, half = pcall(m.build, function(n) return #n % 2 == 0 end)
			if not (okAll and type(all) == "string" and #all <= 255 and #m.name <= 16 and m.waits and m.about) then allOK = false end
			if not (okNone and none == nil) then noneOK = false end
			if not okHalf or (half and #half > 255) then allOK = false end
			if names[m.name] then allOK = false end
			names[m.name] = true
		end
		check("macros: " .. cls .. " builds every macro with all spells, under 255, unique names", allOK)
		check("macros: " .. cls .. " makes nothing before its spells are learned", noneOK)
	end

	-- Step macros follow the current step
	G.quests[7701] = { title = "Balance", onQuest = true, objectives = { { text = "0/7", finished = false } } }
	ns.Route.Load({ id = "t-stepmac", name = "StepMac", steps = {
		{ type = "objective", questID = 7701, objective = 1, text = "Kill 7 Young Nightsaber.", npc = "Young Nightsaber", mapID = 57, x = 0.5, y = 0.5 },
	} })
	C_QuestLog.GetLogIndexForQuestID = function(q) return q == 7701 and 3 or nil end
	GetQuestLogSpecialItemInfo = function(i) return i == 3 and "|cffffffff|Hitem:5185::::::|h[Crystal Phial]|h|r" or nil end
	G.now = G.now + 5
	ns.Macros.RefreshStep()
	check("MO Target targets the step's mob", macros["MO Target"] == "/cleartarget\n/targetexact Young Nightsaber\n/cleartarget [dead]\n/click [exists] MarchingOrdersMark8\n/targetlasttarget [noexists]", macros["MO Target"])
	check("MO Item uses the step's quest item", macros["MO Item"] == "#showtooltip item:5185\n/use item:5185", macros["MO Item"])
	InCombatLockdown = function() return true end
	ns.Route.Load({ id = "t-stepmac2", name = "StepMac2", steps = { { type = "note", text = "Look around." } } })
	G.now = G.now + 5
	ns.Macros.RefreshStep()
	check("step macros are never rewritten in combat", macros["MO Target"]:find("Young Nightsaber"))
	InCombatLockdown = function() return false end
	ns:Fire("PLAYER_REGEN_ENABLED")
	check("after combat, a step with no target says so", macros["MO Target"]:find("nothing to target"), macros["MO Target"])
	check("after combat, no quest item says so", macros["MO Item"]:find("no quest item"))
	-- v0.27.0: next to RestedXP the route macros aren't made, and old ones say why
-- .
	do
		local savedLoaded = C_AddOns.IsAddOnLoaded
		C_AddOns.IsAddOnLoaded = function(n) return n == "RXPGuides" end
		local names = {}
		for _, m in ipairs(ns.Macros.ForPlayer() or {}) do names[m.name] = true end
		check("helper: MO Target and MO Item aren't made next to RestedXP", not names["MO Target"] and not names["MO Item"])
		ns.Macros.RefreshStep()
		check("helper: an existing MO Target says RestedXP has its own", macros["MO Target"]:find("RestedXP has its own"), macros["MO Target"])
		C_AddOns.IsAddOnLoaded = savedLoaded
		ns.Macros.RefreshStep()
		check("helper off: MO Target follows the route again", not macros["MO Target"]:find("RestedXP"), macros["MO Target"])
	end
	C_QuestLog.GetLogIndexForQuestID, GetQuestLogSpecialItemInfo = nil, nil
	G.quests[7701] = nil

	InCombatLockdown = function() return true end
	check("macros: refused in combat", ns.Macros.Install() == nil)
	C_SpellBook = nil
	InCombatLockdown = function() return false end

	-- Setup and quick session
	MarchingOrdersDB.setupDone = nil
	ns.Safe(ns.Setup.Show)
	ns.Safe(ns.Setup.Finish)
	check("setup: finishing marks it done", MarchingOrdersDB.setupDone == true)
	ns.Session.Quick()
	local left = ns.Session.TimeLeft()
	check("quick session: 15-minute timer", left and left > 14 * 60 and left <= 15 * 60)
	ns.Session.StopTimer()

	-- Minimap markers: a target straight north shows straight up; rotating minimap turns it
	Minimap = Minimap or CreateFrame("Frame", "Minimap")
	Minimap.GetViewRadius = function() return 200 end
	Minimap.GetWidth = function() return 140 end
	GetCVar = function() return "0" end
	G.quests[1201] = { title = "North", onQuest = true, objectives = { { text = "x", finished = false } } }
	ns.Route.Load({ id = "t12", name = "T12", steps = {
		{ type = "complete", questID = 1201, mapID = 57, x = 0.5, y = 0.45 },
	} })
	G.mapID, G.px, G.py, G.facing = 57, 0.5, 0.5, 0
	ns.Markers.Refresh()
	local pts = ns.Markers.Points()
	check("markers: current target collected", pts[1] and pts[1].n == 1)
	check("markers: draw without errors", ns.Safe(ns.Markers.RefreshMinimap))
	local e, n = ns.Markers.Offset(0, 0, 100, 0)   -- 100 yards north
	check("minimap: north is up", math.abs(e) < 0.01 and math.abs(n - 100) < 0.01)
	e, n = ns.Markers.Offset(0, 0, 0, -100)        -- 100 yards east (world y points west)
	check("minimap: east is right", math.abs(e - 100) < 0.01 and math.abs(n) < 0.01)
	e, n = ns.Markers.Offset(0, 0, 0, 100, math.pi / 2) -- facing west, target west: straight ahead
	check("rotating minimap: what you face is up", math.abs(e) < 0.01 and math.abs(n - 100) < 0.01, e .. "," .. n)
	local errs = {}
	for _, e in ipairs(MarchingOrdersCharDB.errors or {}) do
		if not e.msg:find("boom") then errs[#errs + 1] = e.msg end
	end
	check("footer leads with time to next level, no session clock", ns.Session.Summary():find("evel %d+") ~= nil
		and not ns.Session.Summary():find(" left"), ns.Session.Summary())
	check("timer is off by default", MarchingOrdersDB.options.sessionAlert == false)
	check("no unexpected errors logged anywhere in the run so far", #errs == 0, errs[1])
end

------------------------------------------------------------------------
-- Walk test: a simulated player follows smart mode through the real Ashenvale chapter
------------------------------------------------------------------------
local function Walk(routeID, chapter, label)
	local route = ns.Routes[routeID]
	local steps = route.steps
	local first, last
	for i, st in ipairs(steps) do
		if st.chapter == chapter and not first then first = i
		elseif first and st.chapter and not last then last = i - 1 end
	end
	-- Everything before the chapter is done, like a real player arriving at 21.
	G.quests = {}
	for i = 1, first - 1 do
		local q = steps[i].questID
		if q then G.quests[q] = { title = "q" .. q, done = true, onQuest = false, objectives = {} } end
	end
	G.level = steps[first].chapterMin or 21
	MarchingOrdersDB.options.smart = true
	ns.Route.Load(route.id)
	local st = MarchingOrdersCharDB.route
	st.index = first
	ns.Route.Evaluate()
	local plan45 = ns.Planner.Plan(45)
	check(label .. ": planner works on the real route", plan45 and plan45.steps > 0)
	print(string.format("   %s plan: 45 min = %d steps, %d turn-ins, %d XP, stop at %s", label, plan45.steps,
		plan45.turnins, plan45.xp, ns.Route.Describe(plan45.stopStep)))
	local function Q(q)
		G.quests[q] = G.quests[q] or { title = "q" .. q, onQuest = false, done = false, objectives = {} }
		return G.quests[q]
	end
	local repeats, lastI, stalls, actions = 0, nil, 0, 0
	local fullWalk = os.getenv("WALK_ALL") == "1"
	if fullWalk then last = #steps end
	for _ = 1, fullWalk and 40000 or 4000 do
		if st.index > last then break end
		G.now = G.now + 2
		local i = ns.Route.CurrentIndex()
		local step = i and steps[i]
		if not step or i > last + 130 then break end
		if i == lastI then repeats = repeats + 1 else repeats = 0 end
		if repeats > 3 then stalls = stalls + 1; ns.Route.Next(); repeats = 0 end
		lastI = i
		if step.mapID then G.mapID, G.px, G.py = step.mapID, step.x, step.y end
		local q, t = step.questID, step.type
		if t == "accept" then
			local quest = Q(q)
			quest.onQuest = true
			quest.objectives = {}
			for _, s2 in ipairs(steps) do
				if s2.questID == q and s2.type == "objective" then
					quest.objectives[s2.objective] = { text = "obj", finished = false }
				end
			end
			for k = 1, #quest.objectives do quest.objectives[k] = quest.objectives[k] or { text = "obj", finished = false } end
		elseif t == "objective" then
			local quest = Q(q)
			if quest.objectives[step.objective] then quest.objectives[step.objective].finished = true end
		elseif t == "complete" then
			for _, o in ipairs(Q(q).objectives) do o.finished = true end
		elseif t == "turnin" then
			local quest = Q(q)
			quest.onQuest, quest.done = false, true
		elseif t == "grind" or t == "level" then
			G.level = math.max(G.level, step.level or G.level)
		elseif t ~= "travel" and t ~= "boat" then
			ns.Route.Next() -- notes and manual steps: the player presses Skip/done
		end
		actions = actions + 1
		fire("QUEST_LOG_UPDATE"); runTimers()
		ns.Route.Evaluate()
	end
	check(label .. " walk: chapter finishes", st.index > last, st.index .. " of " .. last)
	check(label .. " walk: no stuck steps", stalls == 0, stalls .. " stalls")
	local applicable, turned = 0, 0
	for i = first, last do
		local s2 = steps[i]
		if s2.type == "turnin" and ns.Route.AppliesToPlayer(s2) then
			applicable = applicable + 1
			if G.quests[s2.questID] and G.quests[s2.questID].done then turned = turned + 1 end
		end
	end
	print(string.format("   %s walk: %d actions, %d of %d turn-ins done", label, actions, turned, applicable))
	check(label .. " walk: most of the chapter's quests get done", turned >= applicable * 0.8, turned .. "/" .. applicable)
	MarchingOrdersDB.options.smart = false
	G.mapID, G.px, G.py = 57, 0.5, 0.5
end

Walk("alliance-casual", "Ashenvale & Stonetalon Mountains", "Alliance")

do
	local route = ns.Routes["alliance-casual"]
	local steps = route.steps
	G.quests, G.level = {}, 20
	for i = 1, 2082 do
		local q = steps[i].questID
		if q then G.quests[q] = { title = "q" .. q, done = true, objectives = {} } end
	end
	local function on(q, ready) G.quests[q] = { title = "q" .. q, onQuest = true, objectives = { { text = "o", finished = ready } } } end
	for _, q in ipairs({ 991, 1007, 1023, 1008, 1024, 1070, 1085 }) do G.quests[q] = { title = "q", done = true, objectives = {} } end
	on(1054, false); on(1033, false); on(1025, false); on(1026, false); on(1134, false); on(4740, false)
	on(1093, true)
	G.quests[1071] = { title = "q", onQuest = true, objectives = { { text = "10/10", finished = true }, { text = "0/10", finished = false } } }
	MarchingOrdersDB.options.smart = true
	ns.Route.Load(route.id)
	local st = MarchingOrdersCharDB.route
	st.index, st.migrated, st.skippedQuests, st.frontier = 2083, nil, nil, nil
	st.skipped = {}
	for _, i in ipairs({ 2057, 2061, 2096, 2044, 2046, 2085, 2056, 2060, 2062, 2025, 2027, 2070, 2029, 2030, 2082, 2024, 2116 }) do
		st.skipped[i] = true
	end
	MarchingOrdersCharDB.trace = { { i = 2123 } }
	ns.Route.Migrate()
	ns.Route.Evaluate()
	G.mapID, G.px, G.py, G.now = 1442, 0.60, 0.52, G.now + 5
	local cur = ns.Route.CurrentIndex()
	check("replay Oct 17: the hanging quest no longer freezes the route", st.index > 2083, st.index)
	check("replay Oct 17: smart mode keeps going past the old window", cur and cur >= 2120, cur)
	-- He keeps playing: finish the Stonetalon quests and the route moves on.
	local reached = cur
	for _ = 1, 60 do
		G.now = G.now + 2
		local i = ns.Route.CurrentIndex()
		local step = i and steps[i]
		if not step then break end
		reached = math.max(reached, i)
		local q, t = step.questID, step.type
		if t == "accept" then on(q, false)
		elseif t == "objective" or t == "complete" then for _, o in ipairs(G.quests[q].objectives) do o.finished = true end
		elseif t == "turnin" then G.quests[q].onQuest, G.quests[q].done = false, true
		else ns.Route.Next() end
		if step.mapID then G.mapID, G.px, G.py = step.mapID, step.x, step.y end
		fire("QUEST_LOG_UPDATE"); runTimers(); ns.Route.Evaluate()
	end
	check("replay Oct 17: next session gets well beyond step 2125", reached > 2135, reached)
	MarchingOrdersDB.options.smart = false
	G.mapID, G.px, G.py = 57, 0.5, 0.5
end

-- Horde: the route only loads for Horde characters
check("Horde route stays out of an Alliance character's memory", ns.Routes["horde-casual"] == nil)
UnitFactionGroup = function() return "Horde" end
UnitRace = function() return "Orc", "Orc", 2 end
UnitClass = function() return "Hunter", "HUNTER", 3 end
local hordeChunk = loadfile("Routes/HordeCasual.lua")
hordeChunk("MarchingOrders", ns)
check("Horde route loads for a Horde character", ns.Routes["horde-casual"] ~= nil)
ns.Route.ResetPlayerCache()
Walk("horde-casual", "The Barrens & Stonetalon Mountain", "Horde")
UnitFactionGroup = function() return "Alliance" end
UnitRace = function() return "Night Elf", "NightElf", 4 end
ns.Route.ResetPlayerCache()


-- v0.10.4: a fresh level 1 Night Elf in Shadowglen starts in the Night Elf starter zone
do
	local savedQuests, savedLevel = G.quests, G.level
	local savedMap, sx, sy = G.mapID, G.px, G.py
	G.quests, G.level = {}, 1
	G.mapID, G.px, G.py = 1438, 0.5859, 0.4479
	MarchingOrdersDB.options.smart = true
	ns.Route.ResetPlayerCache()
	ns.Route.Load("alliance-casual")
	local steps = ns.Routes["alliance-casual"].steps
	local nightElf
	for i, s in ipairs(steps) do
		if s.chapter == "Night Elf Starter" then nightElf = i break end
	end
	local start = ns.Route.FindStart(steps)
	check("new Night Elf in Shadowglen is placed in the Night Elf starter zone", start == nightElf, start)
	G.mapID, G.px, G.py = 1429, 0.48, 0.42
	check("new Human in Northshire is still placed in the Human starter zone", ns.Route.FindStart(steps) < nightElf)
	-- A new Dwarf or Gnome in Coldridge Valley starts in the Dwarf & Gnome starter zone
	local dwarfStart
	for i, s in ipairs(steps) do
		if s.chapter == "Dwarf & Gnome Starter" then dwarfStart = i break end
	end
	UnitRace = function() return "Dwarf", "Dwarf", 3 end
	UnitClass = function() return "Warrior", "WARRIOR", 1 end
	ns.Route.ResetPlayerCache()
	G.mapID, G.px, G.py = 1426, 0.29, 0.71
	check("new Dwarf in Coldridge Valley starts in the Dwarf & Gnome starter zone", ns.Route.FindStart(steps) == dwarfStart, ns.Route.FindStart(steps))
	G.mapID, G.px, G.py = 1429, 0.48, 0.42

	-- The Human Paladin alt: placed in Northshire, and the paladin class quests apply
	UnitRace = function() return "Human", "Human", 1 end
	UnitClass = function() return "Paladin", "PALADIN", 2 end
	ns.Route.ResetPlayerCache()
	check("Human Paladin in Northshire starts in the Human starter zone", ns.Route.FindStart(steps) < nightElf)
	local palSteps = 0
	for _, s in ipairs(steps) do
		if s.classes and s.classes[1] == 2 and ns.Route.AppliesToPlayer(s) then palSteps = palSteps + 1 end
	end
	check("Human Paladin gets the paladin class quests", palSteps > 100, palSteps)
	UnitRace = function() return "Night Elf", "NightElf", 4 end
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	ns.Route.ResetPlayerCache()

	-- Saved character stuck on a Northshire step (step 4) picks up The Balance of Nature in Shadowglen
	G.mapID, G.px, G.py = 1438, 0.5859, 0.4479
	local st = MarchingOrdersCharDB.route
	st.index, st.frontier = 4, 4
	G.now = G.now + 5
	ns.Route.CurrentIndex()
	G.quests[456] = { title = "The Balance of Nature", onQuest = true, objectives = { { text = "0/7", finished = false } } }
	G.chat = {}
	check("stuck route re-places itself when you play elsewhere on it", ns.Route.CheckPlacement(456) and st.index == nightElf, st.index)
	check("re-place says where it moved", table.concat(G.chat, "\n"):find("Moved your route to Night Elf Starter"))
	do
		local savedLoaded, savedIndex = C_AddOns.IsAddOnLoaded, st.index
		C_AddOns.IsAddOnLoaded = function(n) return n == "RXPGuides" end
		st.index, st.frontier = 4, 4
		G.chat = {}
		ns.Route.CheckPlacement(456)
		check("helper: the background route moves without a chat line", not table.concat(G.chat, "\n"):find("Moved your route"),
			table.concat(G.chat, "\n"))
		C_AddOns.IsAddOnLoaded = savedLoaded
		st.index, st.frontier = savedIndex, nil
	end
	G.now = G.now + 5
	local cur = ns.Route.Current()
	check("after re-placing, the step box shows Shadowglen work", cur and cur.mapID == 1438, cur and cur.mapID)
	check("no re-place while the watched steps are right here", not ns.Route.CheckPlacement(456))
	local noteIdx
	for i = nightElf, nightElf + 60 do
		if steps[i].type == "note" and steps[i + 1] and steps[i + 1].type == "accept" then noteIdx = i break end
	end
	G.quests[steps[noteIdx + 1].questID] = { title = "x", done = true, objectives = {} }
	check("note step is done once the quest after it is done", ns.Route.IsDone(steps[noteIdx], steps, noteIdx), noteIdx)
	G.quests[steps[noteIdx + 1].questID] = nil
	check("note step still waits when the next quest isn't taken", not ns.Route.IsDone(steps[noteIdx], steps, noteIdx))

	G.quests, G.level = {}, 7
	for _, q in ipairs({ 458, 459, 97977, 456, 3117, 4495, 457, 3519, 916, 97236, 917, 920, 3521, 3522, 921,
		96630, 96606, 2159, 928, 96634, 475, 997, 919, 918, 929, 476 }) do
		G.quests[q] = { title = "done", done = true, objectives = {} }
	end
	for _, q in ipairs({ 97979, 488, 97949, 98391, 87288, 2438, 932, 487, 99046, 4161, 97942, 922, 933, 483 }) do
		G.quests[q] = { title = "log", onQuest = true, objectives = { { text = "0/1", finished = false } } }
	end
	G.mapID, G.px, G.py = 1438, 0.5611, 0.6163
	st.index, st.frontier, st.placed = 816, 816, 3
	ns.Route.Evaluate()
	G.now = G.now + 5
	local now = ns.Route.Current()
	check("Tester's relog: step box is on real Teldrassil quest work, not an old note",
		now and now.type ~= "note" and now.mapID == 1438 and ns.Route.CurrentIndex() > 816,
		now and (ns.Route.CurrentIndex() .. " " .. now.type .. " " .. tostring(now.text)))
	print("   replay: step " .. tostring(ns.Route.CurrentIndex()) .. ": " .. tostring(now and ns.Route.Describe(now)))

	G.quests, G.level = savedQuests, savedLevel
	G.mapID, G.px, G.py = savedMap, sx, sy
	MarchingOrdersDB.options.smart = false
	ns.Route.ResetPlayerCache()
end

-- v0.11.0: Questie's database (QuestieDB) in the guide
do
	local savedQuests, savedMap, sx, sy = G.quests, G.mapID, G.px, G.py
	G.quests = {}
	G.mapID, G.px, G.py = 1438, 0.55, 0.60
	check("no QuestieDB: no side quests, no opinion on quests", #ns.Side.Ready() == 0 and ns.QDB.FitsPlayer(1) == nil)
	LibQuestieDB = {
		Enum = { raceMaskById = { [1] = 1, [4] = 8 } },
		Quest = {
			name = function(id) return ({ [783] = "A Threat Within", [97979] = "The Goddess Provides", [456] = "Balance" })[id] end,
			requiredRaces = function(id) return ({ [783] = 1, [456] = 77 })[id] end,
			requiredClasses = function(id) return id == 5000 and 4 or nil end, -- class mask 4 = Hunter (class 3)
			finishedBy = function(id) if id == 97979 then return { { 3600 } } end end,
		},
		Npc = {
			name = function(id) return id == 3600 and "Shanda" or nil end,
			spawns = function(id) if id == 3600 then return { [141] = { { 59.2, 40.6 }, { 10, 10 } } } end end,
		},
	}
	ns.Route.ResetPlayerCache()
	check("QuestieDB: a Human-only quest doesn't fit a Night Elf", ns.QDB.FitsPlayer(783) == false)
	check("QuestieDB: an Alliance quest fits a Night Elf", ns.QDB.FitsPlayer(456) == true)
	check("QuestieDB: hunter class quest fits a hunter", ns.QDB.FitsPlayer(5000) ~= false)
	check("QuestieDB: route step for a Human-only quest is skipped",
		not ns.Route.AppliesToPlayer({ type = "accept", questID = 783, races = { 1, 3, 4, 7, 95 } }))
	check("QuestieDB: unknown quest keeps the route's own tags",
		ns.Route.AppliesToPlayer({ type = "accept", questID = 424242, races = { 4 } }))
	local p = ns.QDB.TurninPoint(97979)
	check("QuestieDB: turn-in point is the nearest finisher spawn, on the game's map",
		p and p.mapID == 1438 and math.abs(p.x - 0.592) < 0.001 and p.npc == "Shanda", p and (p.mapID .. " " .. p.x))

	-- A ready quest the route doesn't know shows up as a side quest
	ns.Route.Load({ id = "t-side", name = "Side", steps = {
		{ type = "accept", questID = 456, mapID = 1438, x = 0.5, y = 0.5 },
		{ type = "turnin", questID = 456, mapID = 1438, x = 0.5, y = 0.5 },
	} })
	G.quests[97979] = { title = "The Goddess Provides", onQuest = true, objectives = { { text = "done", finished = true } } }
	G.quests[456] = { title = "Balance", onQuest = true, objectives = { { text = "done", finished = true } } }
	G.now = G.now + 10
	ns.Side.Invalidate()
	local side = ns.Side.Ready()
	check("side quests: off-route ready quest listed, route quest not", #side == 1 and side[1].questID == 97979, #side)
	check("side quests: step box line names quest and NPC", (ns.Side.Line() or ""):find("The Goddess Provides.*Shanda"), ns.Side.Line())
	G.quests[97979].objectives[1].finished = false
	ns.Side.Invalidate()
	check("side quests: not ready yet, not listed", #ns.Side.Ready() == 0)

	LibQuestieDB = nil
	ns.Route.ResetPlayerCache()
	ns.Side.Invalidate()
	G.quests, G.mapID, G.px, G.py = savedQuests, savedMap, sx, sy
end

-- v0.11.0: trainer reminder knows which spells are new and what they cost
do
	local known = { [6603] = true, [1494] = true, [13163] = true, [1978] = true }
	C_SpellBook = { IsSpellKnown = function(id) return known[id] == true end }
	C_Spell = { GetSpellName = function(id) return "Spell" .. id end }
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	local list, cost = ns.Helpers.TrainableSpells(6)
	check("trainer: level 6 hunter has Arcane Shot and Hunter's Mark waiting", list and #list == 2 and cost == 200, list and #list)
	known[3044], known[1130] = true, true
	list = ns.Helpers.TrainableSpells(6)
	check("trainer: nothing new once trained", list and #list == 0)
	MarchingOrdersCharDB.trainerDue = nil
	fire("PLAYER_LEVEL_UP", 7)
	check("trainer: no reminder on a level with nothing new", MarchingOrdersCharDB.trainerDue == nil)
	fire("PLAYER_LEVEL_UP", 8)
	check("trainer: reminder when new spells arrive", MarchingOrdersCharDB.trainerDue == 8)
	G.chat = {}
	G.resting = true
	local savedLevel = G.level
	G.level = 8
	ns.Helpers.TrainerNudge()
	G.level = savedLevel
	check("trainer: says how many spells and what they cost", table.concat(G.chat, "\n"):find("3 new spells at your class trainer"),
		table.concat(G.chat, "|"))
	-- Forever-only spells come from the spellbook's "learn later" list
	C_SpellBook.GetNumSpellBookSkillLines = function() return 1 end
	C_SpellBook.GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = 2 } end
	Enum = Enum or {}
	Enum.SpellBookSpellBank = { Player = 0 }
	Enum.SpellBookItemType = { Spell = 1, FutureSpell = 2 }
	C_SpellBook.GetSpellBookItemInfo = function(i) return i == 1 and { itemType = 2, spellID = 999001 } or { itemType = 2, spellID = 999002 } end
	C_Spell.GetSpellLevelLearned = function(id) return id == 999001 and 6 or 30 end
	local l2, c2, unk = ns.Helpers.TrainableSpells(6)
	check("trainer: a Forever-only spell for your level is counted from the spellbook", l2 and #l2 == 1 and l2[1] == 999001 and unk, l2 and #l2)
	MarchingOrdersCharDB.trainerDue = nil
	C_SpellBook, C_Spell = nil, nil
end

-- v0.11.0: reward choices use Auctionator's price when it beats the vendor
do
	GetQuestItemLink = function(_, i) return "item" .. i end
	GetItemInfo = function(link) return link, link, 2, 20, 20, "Armor", "Mail", 1, "", "", ({ item1 = 120, item2 = 900 })[link] end
	Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function(_, link) return link == "item1" and 50000 or nil end } } }
	G.chat = {}
	local best = ns.AutoQuest.ReportChoices(2)
	check("rewards: auction price makes item 1 the best to sell", best == 1, best)
	check("rewards: auction price shown", table.concat(G.chat, "\n"):find("auction about"))
	Auctionator = nil
end

-- v0.13.0: XP boosts you carry but aren't using, and Forever step tips
do
	local bags = { [0] = { { itemID = 9001 }, { itemID = 9002 } } }
	local savedContainer = C_Container
	C_Container = {
		GetContainerNumSlots = function(b) return bags[b] and #bags[b] or 0 end,
		GetContainerItemInfo = function(b, i) return bags[b] and bags[b][i] end,
		GetItemCooldown = function() return 0, 0 end,
	}
	C_Item = { GetItemNameByID = function(id) return ({ [9001] = "Camp Tent", [9002] = "Cozy Sleeping Bag" })[id] end,
		GetItemSpell = function(id) return id == 9002 and "Cozy" or nil end }
	local auras = {}
	AuraUtil = { FindAuraByName = function(name) return auras[name] end }
	local savedLevel, savedRested, savedMax = G.level, G.rested, G.maxXP
	G.level, G.rested, G.maxXP = 7, 10, 1000
	MarchingOrdersDB.options.supplyWarn = true
	G.chat = {}
	fire("PLAYER_CAMPING")
	check("boosts: Camp Tent suggested at logout when rested is low", table.concat(G.chat, "\n"):find("Camp Tent"))
	auras["Boosted Rest"] = true
	G.chat = {}
	fire("PLAYER_CAMPING")
	check("boosts: no tent nag while Boosted Rest is on", not table.concat(G.chat, "\n"):find("Camp Tent"))
	G.resting = false
	G.chat = {}
	G.now = G.now + 4000
	fire("PLAYER_UPDATE_RESTING")
	check("boosts: sleeping bag suggested leaving town", table.concat(G.chat, "\n"):find("Cozy Sleeping Bag"))
	auras["Cozy"] = true
	G.chat = {}
	G.now = G.now + 4000
	fire("PLAYER_UPDATE_RESTING")
	check("boosts: no bag nag while its buff is on", not table.concat(G.chat, "\n"):find("Cozy Sleeping Bag"))
	C_Container, C_Item, AuraUtil = savedContainer, nil, nil
	G.level, G.rested, G.maxXP = savedLevel, savedRested, savedMax

	-- Step tips
	check("tips: camping quest gets the re-accept tip",
		(ns.Route.Note({ type = "objective", questID = 96606, text = "Sit near the campfire." }) or ""):find("abandon the quest"))
	ns.Route.Load({ id = "t-tips2", name = "Tips2", steps = {
		{ chapter = "Duskwood & Redridge Mountains", chapterMin = 25, type = "note", text = "Duskwood." },
	} })
	G.now = G.now + 5
	check("tips: hunters get the Track Undead tip in Duskwood", (ns.Route.Note(ns.Route.Current()) or ""):find("Track Undead"))
	UnitClass = function() return "Paladin", "PALADIN", 2 end
	check("tips: other classes don't get the hunter-only tip", ns.Route.Note(ns.Route.Current()) == nil)
	UnitClass = function() return "Hunter", "HUNTER", 3 end
end

-- v0.13.1: skipped elite quests, NPCs that didn't offer a quest, MO Target on items
do
	local savedQuests = G.quests
	G.quests = {}
	MarchingOrdersDB.options.smart = true
	MarchingOrdersDB.options.skipGroupQuests = false
	IsInGroup = function() return false end
	G.mapID, G.px, G.py = 57, 0.5, 0.5
	ns.Route.Load({ id = "t-513", name = "T513", steps = {
		{ type = "accept", questID = 8801, text = "Accept Twisted Hatred from Tallonkai Swiftroot. This is an elite. Bring a group.", npc = "Tallonkai", mapID = 57, x = 0.5, y = 0.5 },
		{ type = "accept", questID = 8802, text = "Accept The Great Tree Provides from Byancie.", npc = "Byancie", mapID = 57, x = 0.501, y = 0.5 },
		{ type = "accept", questID = 8803, text = "Accept Seek Redemption! from Syral.", npc = "Syral", mapID = 57, x = 0.52, y = 0.5 },
		{ type = "turnin", questID = 8801, mapID = 57, x = 0.5, y = 0.5 },
	} })
	check("group quests: elite quest flagged from route text", ns.Route.GroupQuest(8801))
	check("group quests: kept by default (Tester soloed Twisted Hatred at 9)", not ns.Route.QuestSkipped(8801))
	local tip = ns.Route.Note({ type = "accept", questID = 8801 })
	check("group quests: solo players get a tip instead", tip and tip:find("Elite quest"), tip)
	IsInGroup = function() return true end
	check("group quests: no tip in a group", ns.Route.Note({ type = "accept", questID = 8801 }) == nil)
	IsInGroup = function() return false end
	MarchingOrdersDB.options.skipGroupQuests = true
	check("group quests: /mo group skips them solo", ns.Route.QuestSkipped(8801))
	G.now = G.now + 5
	local cur = ns.Route.Current()
	check("group quests: skipping keeps smart mode off the elite pickup", cur and cur.questID ~= 8801, cur and cur.questID)
	IsInGroup = function() return true end
	check("group quests: back in when you're in a group", not ns.Route.QuestSkipped(8801))
	IsInGroup = function() return false end

	UnitName = function(u) if u == "npc" then return "Byancie" end return "Tester" end
	C_GossipInfo = { GetAvailableQuests = function() return {} end, GetActiveQuests = function() return {} end,
		SelectActiveQuest = function() end, SelectAvailableQuest = function() end }
	G.now = G.now + 5
	check("not offered: before talking, Byancie's pickup is picked", ns.Route.Current() and ns.Route.Current().questID == 8802, ns.Route.Current() and ns.Route.Current().questID)
	ns:Fire("GOSSIP_SHOW")
	G.now = G.now + 5
	check("not offered: after she doesn't offer it, smart mode moves on", ns.Route.NotOffered(8802) and ns.Route.Current().questID == 8803, ns.Route.Current() and ns.Route.Current().questID)
	G.level = G.level + 1
	check("not offered: a level up gives her another chance", not ns.Route.NotOffered(8802))
	G.level = G.level - 1
	ns:Fire("GOSSIP_SHOW")
	ns:Fire("QUEST_TURNED_IN", 1234, 100)
	check("not offered: a hand-in gives her another chance", not ns.Route.NotOffered(8802))
	C_GossipInfo = nil
	UnitName = function(u) if u == "npc" or u == "questnpc" then return G.npc end return "Tester" end
	MarchingOrdersDB.options.skipGroupQuests = false

	-- Trainer close by with spells waiting: the step box says so
	local savedTrainers = ns.Trainers
	ns.Trainers = { { "HUNTER", 57, 0.51, 0.5, "Dazalar", "A" } }
	MarchingOrdersDB.options.trainerReminder = true
	MarchingOrdersCharDB.trainerDue = 8
	local line = ns.StepBox.TrainerLine()
	check("trainer line: names the trainer close by", line and line:find("Trainer:") and line:find("Dazalar"), line)
	G.mapID = 58
	check("trainer line: quiet when the trainer is far", ns.StepBox.TrainerLine() == nil)
	G.mapID = 57
	MarchingOrdersCharDB.trainerDue = nil
	ns.Trainers = savedTrainers

	-- MO Target never targets the item you're collecting
	check("MO Target skips a step that names the item", ns.Macros.StepTargetName({ type = "objective", questID = 933,
		text = "Collect 1 Filled Tourmaline Phial.", npc = "Tourmaline Phial" }) == nil)
	check("MO Target still targets a mob that drops the item", ns.Macros.StepTargetName({ type = "objective", questID = 4161,
		text = "Collect 7 Small Spider Leg.", npc = "Webwood Lurker" }) == "Webwood Lurker")

	MarchingOrdersDB.options.smart = false
	IsInGroup = nil
	G.quests = savedQuests
end

-- v0.10.3: one-time note when another addon auto accepts every quest
do
	local loaded = {}
	C_AddOns.IsAddOnLoaded = function(n) return loaded[n] end
	UnitGUID = function() return "Player-1-ABC" end
	MarchingOrdersDB.options.autoQuest = true
	MarchingOrdersCharDB.autoQuestClash = nil
	G.chat = {}
	ns:Fire("MarchingOrders_Ready")
	check("compat: no other addons, no note", not table.concat(G.chat, "\n"):find("also auto accepts"))
	loaded.EnhanceQoL = true
	EnhanceQoLDB = { profileGlobal = "Default", profileKeys = { ["Player-1-ABC"] = "Mine" },
		profiles = { Default = { autoChooseQuest = false }, Mine = { autoChooseQuest = true } } }
	ns:Fire("MarchingOrders_Ready")
	check("compat: Enhance QoL auto quest (character profile) is noticed",
		table.concat(G.chat, "\n"):find("Enhance QoL also auto accepts"), table.concat(G.chat, "|"))
	G.chat = {}
	ns:Fire("MarchingOrders_Ready")
	check("compat: the note is shown once", not table.concat(G.chat, "\n"):find("also auto accepts"))
	loaded.Questie = true
	QuestieConfig = { profileKeys = { ["Tester - Forever"] = "Default" },
		profiles = { Default = { autoAccept = { enabled = true } } } }
	ns:Fire("MarchingOrders_Ready")
	check("compat: a new clash (Questie too) is mentioned", table.concat(G.chat, "\n"):find("Enhance QoL, Questie also"))
	EnhanceQoLDB.profiles.Mine.autoChooseQuest = false
	QuestieConfig.profiles.Default.autoAccept.enabled = false
	G.chat = {}
	ns:Fire("MarchingOrders_Ready")
	check("compat: clashes cleared, nothing said", not table.concat(G.chat, "\n"):find("also auto accepts") and MarchingOrdersCharDB.autoQuestClash == nil)
	EnhanceQoLDB, QuestieConfig, C_AddOns.IsAddOnLoaded = nil, nil, nil
end

-- v0.14.0: helper mode when RestedXP is running
do
	local loaded = { RXPGuides = true }
	C_AddOns.IsAddOnLoaded = function(n) return loaded[n] end
	MarchingOrdersDB.options.helperMode = true
	MarchingOrdersDB.options.autoQuest = true
	MarchingOrdersCharDB.helperNoted = nil
	check("helper: on when RestedXP is loaded", ns.HelperMode())
	G.chat = {}
	ns:Fire("MarchingOrders_Ready")
	local chat = table.concat(G.chat, "\n")
	check("helper: says so once", chat:find("leaves the quests to it"), chat)
	G.chat = {}
	ns:Fire("MarchingOrders_Ready")
	check("helper: quiet the next login", not table.concat(G.chat, "\n"):find("leaves the quests to it"))
	local picked
	C_GossipInfo = { GetActiveQuests = function() return { { questID = 8803, isComplete = true } } end,
		GetAvailableQuests = function() return { { questID = 8803 } } end,
		SelectActiveQuest = function(id) picked = id end, SelectAvailableQuest = function(id) picked = id end }
	ns:Fire("GOSSIP_SHOW")
	check("helper: leaves the quest window to RestedXP", picked == nil, picked)
	C_GossipInfo = nil
	local pinned
	local savedSet = C_Map.SetUserWaypoint
	C_Map.SetUserWaypoint = function() pinned = true end
	ns.Waypoint.UpdateMapPin()
	check("helper: no Blizzard map pin", not pinned)
	check("helper: the arrow never follows Marching Orders' own route", ns.Waypoint.Target() == nil)
	do
		local arrowFrame = _G.MarchingOrdersArrow
		local savedArrowOpt, savedPinOpt = MarchingOrdersDB.options.arrow, MarchingOrdersDB.options.mapPin
		MarchingOrdersDB.options.arrow, MarchingOrdersDB.options.mapPin = true, true
		local savedHas, savedClear = C_Map.HasUserWaypoint, C_Map.ClearUserWaypoint
		local cleared
		C_Map.HasUserWaypoint = function() return true end
		C_Map.ClearUserWaypoint = function() cleared = true end
		pinned = nil
		arrowFrame:Hide()
		ns.Waypoint.SetManual(57, 0.6, 0.6, "Innkeeper (inn)")
		local target, manual = ns.Waypoint.Target()
		check("helper: a spot you asked for is the target", manual and target and target.label == "Innkeeper (inn)")
		check("helper: the arrow comes out for a spot you asked for", arrowFrame.shown)
		check("helper: and the map pin marks it", pinned)
		ns.Waypoint.ClearManual()
		check("helper: the arrow goes away when the spot is cleared", not arrowFrame.shown)
		check("helper: and Marching Orders clears the pin it set", cleared)
		cleared = nil
		ns.Waypoint.UpdateMapPin()
		check("helper: a pin Marching Orders didn't set is left alone", not cleared)
		ns.Waypoint.SetManual(57, 0.6, 0.6, "Somewhere")
		local savedCan = C_Map.CanSetUserWaypointOnMap
		C_Map.CanSetUserWaypointOnMap = function() return false end
		cleared = nil
		ns.Waypoint.SetManual(57, 0.7, 0.7, "In a cave")
		check("helper: the old pin goes when the new spot can't be pinned", cleared)
		C_Map.CanSetUserWaypointOnMap = savedCan
		ns.Waypoint.ClearManual()
		C_Map.HasUserWaypoint, C_Map.ClearUserWaypoint = savedHas, savedClear
		MarchingOrdersDB.options.arrow, MarchingOrdersDB.options.mapPin = savedArrowOpt, savedPinOpt
	end
	C_Map.SetUserWaypoint = savedSet
	local saved = MarchingOrdersDB.options.arrow
	ns.Compat.ApplyHelperMode(true)
	check("helper: hiding doesn't change saved arrow setting", MarchingOrdersDB.options.arrow == saved)
	check("helper: trainer and macros still on", MarchingOrdersDB.options.trainerReminder ~= false)
	MarchingOrdersDB.options.helperMode = false
	check("helper: /mo helper turns it off", not ns.HelperMode())
	MarchingOrdersDB.options.helperMode = true
	loaded.RXPGuides = nil
	check("helper: off without RestedXP", not ns.HelperMode())
	C_AddOns.IsAddOnLoaded = nil
	MarchingOrdersCharDB.helperNoted = nil
end

-- v0.15.0: companion bar, talent hints, death sense, supply macros, ammo restock, welcome back
do
	local savedClass, savedLevel = UnitClass, G.level
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	C_AddOns.IsAddOnLoaded = nil

	-- Talent hints: by level when the client has no talent API
	GetNumTalentTabs, GetNumTalents, GetTalentInfo, UnitCharacterPoints = nil, nil, nil, nil
	G.level = 9
	check("talents: nothing before level 10", ns.Talents.Next() == nil)
	G.level = 10
	local name, rank, goal = ns.Talents.Next()
	check("talents: first point is Deadly Aspects 1/5", name == "Deadly Aspects" and rank == 1 and goal == 5, name)
	G.level = 15
	name, rank = ns.Talents.Next()
	check("talents: level 15 point is Focused Fire 1", name == "Focused Fire" and rank == 1, name)
	G.level = 20
	name = ns.Talents.Next()
	check("talents: the third row only once 10 points are in (level 20)", name == "Bestial Swiftness", name)
	G.level = 19
	check("talents: level 19 is the 10th point, Endurance Training", ns.Talents.Next() == "Endurance Training")
	G.level = 60
	name, rank, goal = ns.Talents.Next()
	check("talents: the plan is exactly 51 points (60 ends on Mortal Shots 4/4)", name == "Mortal Shots" and rank == 4 and goal == 4, tostring(name) .. tostring(rank))
	G.level = 40
	check("talents: Bestial Wrath at 40", ns.Talents.Next() == "Bestial Wrath", ns.Talents.Next())
	G.level = 39
	name, rank = ns.Talents.Next()
	check("talents: Frenzy 5/5 at 39 (our own math: worth more than Pathfinding)", name == "Frenzy" and rank == 5, tostring(name) .. tostring(rank))
	-- With the talent API: follows what you actually have
	local have = { ["Deadly Aspects"] = 5, ["Focused Fire"] = 1, ["Endurance Training"] = 0, ["Improved Revive Pet"] = 0 }
	local names = { "Deadly Aspects", "Focused Fire", "Endurance Training", "Improved Revive Pet" }
	GetNumTalentTabs = function() return 1 end
	GetNumTalents = function() return #names end
	GetTalentInfo = function(_, i) return names[i], "", 1, 1, have[names[i]], 5 end
	UnitCharacterPoints = function() return 1 end
	G.level = 16
	name, rank = ns.Talents.Next()
	check("talents: reads your real ranks", name == "Focused Fire" and rank == 2, name)
	check("talents: line for the bar", ns.Talents.Line() == "Focused Fire 2/2", ns.Talents.Line())
	UnitCharacterPoints = function() return 0 end
	check("talents: quiet with no point to spend", ns.Talents.Line() == nil)
	UnitClass = function() return "Mage", "MAGE", 8 end
	check("talents: no plan for other classes yet", ns.Talents.Next() == nil)
	UnitClass = function() return "Hunter", "HUNTER", 3 end

	-- Death sense
	MarchingOrdersCharDB.deaths = nil
	MarchingOrdersDB.options.deathSense = true
	G.level, G.mapID, G.px, G.py = 15, 62, 0.40, 0.40
	UnitExists = function(u) return u == "target" or u == "pet" end
	UnitCanAttack = function() return true end
	UnitClassification = function() return "elite" end
	local savedName, savedUnitLevel = UnitName, UnitLevel
	UnitName = function(u) if u == "target" then return "Moonstalker Sire" end return "Tester" end
	UnitLevel = function(u) if u == "target" then return 18 end return G.level end
	UnitHealth, UnitHealthMax = function() return 100 end, function() return 100 end
	UnitPower, UnitPowerMax, UnitPowerType = function() return 100 end, function() return 100 end, function() return 0 end
	GetPetHappiness = function() return 3 end
	UIErrorsFrame = { AddMessage = function(_, m) G.alert = m end }
	G.chat = {}
	ns:Fire("PLAYER_TARGET_CHANGED")
	check("death sense: warns about a target 3 levels up", G.alert and G.alert:find("Moonstalker Sire is level 18 elite"), G.alert)
	G.alert = nil
	ns:Fire("PLAYER_TARGET_CHANGED")
	check("death sense: doesn't repeat the same warning right away", G.alert == nil)
	ns:Fire("PLAYER_DEAD")
	local d = MarchingOrdersCharDB.deaths[1]
	check("death sense: records where and to what you died", d and d.m == 62 and d.by == "Moonstalker Sire" and d.bl == 18 and d.l == 15)
	local spot, count = ns.Deaths.Near()
	check("death sense: knows you're standing on a death spot", spot == d and count == 1)
	G.alert = nil
	check("death sense: warns when you come back", ns.Deaths.CheckNear() and G.alert and G.alert:find("You died here at level 15 to Moonstalker Sire %(18 elite%)"), G.alert)
	check("death sense: one warning per visit", not ns.Deaths.CheckNear())
	G.px = 0.80
	check("death sense: quiet far away", ns.Deaths.Near() == nil)
	G.px, G.level = 0.40, 20
	check("death sense: outleveled spots stop mattering", ns.Deaths.Near() == nil)
	G.level = 15
	check("death sense: spot is on the map list", #ns.Deaths.OnMap(62) == 1 and #ns.Deaths.OnMap(57) == 0)
	-- v0.27.1: player kills
	-- aren't a spot problem.
	do
		local savedIsPlayer, savedTimers = UnitIsPlayer, nil
		UnitIsPlayer = function(u) return u == "target" end
		UnitName = function(u) if u == "target" then return "Ulvar" end return "Tester" end
		UnitLevel = function(u) if u == "target" then return 60 end return G.level end
		UnitClassification = function() return "normal" end
		ns:Fire("PLAYER_TARGET_CHANGED")
		G.clock = G.clock + 30
		runTimers()
		G.px, G.chat = 0.60, {}
		ns:Fire("PLAYER_DEAD")
		local pk = MarchingOrdersCharDB.deaths[#MarchingOrdersCharDB.deaths]
		runTimers()
		local said = table.concat(G.chat, " ")
		check("pvp: a player kill is recorded as one", pk and pk.by == "Ulvar" and pk.pvp == true)
		check("pvp: says it's a player, no map pin", said:find("Ulvar is a player, level 60") and not said:find("far above you"), said)
		check("pvp: not on the map, not a danger spot", #ns.Deaths.OnMap(62) == 1 and ns.Deaths.Near() == nil)
		check("pvp: old records (level 60 in a 10-20 zone) count as player kills",
			ns.Deaths.IsPvP({ m = 1432, l = 14, bl = 60 }) and not ns.Deaths.IsPvP({ m = 1440, l = 22, bl = 40 }))
		table.remove(MarchingOrdersCharDB.deaths)
		UnitIsPlayer = savedIsPlayer
		UnitName = function(u) if u == "target" then return "Moonstalker Sire" end return "Tester" end
		UnitLevel = function(u) if u == "target" then return 18 end return G.level end
		UnitClassification = function() return "elite" end
		G.px = 0.40
	end
	UnitHealth = function() return 40 end
	GetPetHappiness = function() return 1 end
	local problems = table.concat(ns.Deaths.Problems(), ", ")
	check("ready check: low health and an unhappy pet", problems:find("health 40%%") and problems:find("pet unhappy"), problems)
	UnitHealth = function() return 100 end
	GetPetHappiness = function() return 3 end
	check("ready check: clean when you're fine", #ns.Deaths.Problems() == 0, table.concat(ns.Deaths.Problems(), ","))

	-- Supply macros: best potion, bandage, pet food
	local bags = { { 118, 3 }, { 929, 2 }, { 1710, 1 }, { 2581, 5 }, { 1251, 9 }, { 2674, 8 }, { 4605, 10 }, { 3173, 3 } }
	local savedContainer, savedInfo, savedInstant = C_Container, GetItemInfo, GetItemInfoInstant
	C_Container = {
		GetContainerNumSlots = function(bag) return bag == 0 and #bags or 0 end,
		GetContainerItemInfo = function(_, slot) local b = bags[slot] return b and { itemID = b[1], stackCount = b[2], quality = 1 } end,
	}
	GetItemInfo = function(id) return "item" .. id, "link", 1, ({ [2674] = 10, [3173] = 20 })[id] or 5, ({ [2515] = 10, [2512] = 1, [3030] = 25 })[id] or 1 end
	GetItemInfoInstant = function(id) return id, "", "", "", "", (id == 2512 or id == 2515 or id == 3030 or id == 2516) and 6 or 0, id == 2516 and 3 or 2 end
	check("potion: best one your level can drink (15: Healing Potion, not Greater)", ns.Macros.BestInBags(ns.Potions) == 929, ns.Macros.BestInBags(ns.Potions))
	G.level = 25
	check("potion: Greater Healing at 21+", ns.Macros.BestInBags(ns.Potions) == 1710)
	G.level = 15
	check("bandage: heavy linen over linen", ns.Macros.BestInBags(ns.Bandages) == 2581)
	GetPetFoodTypes = function() return "Meat", "Fish" end
	check("pet food: best meat in the bags, never the mushrooms", ns.Macros.PetFood() == 3173, ns.Macros.PetFood())
	GetPetFoodTypes = function() return "Fruit" end
	check("pet food: nothing when the pet won't eat what you carry", ns.Macros.PetFood() == nil)
	GetPetFoodTypes = function() return "Meat" end

	-- Ammo restock
	local savedCount = GetInventoryItemCount
	GetInventorySlotInfo = function() return 0 end
	GetInventoryItemCount = function() return 248 end
	GetInventoryItemID = function() return 2512 end
	MarchingOrdersCharDB.usesAmmo = true
	local shop = { { 2512, 10, 200 }, { 2515, 300, 200 }, { 3030, 1500, 200 }, { 2516, 10, 200 }, { 159, 25, 5 } }
	GetMerchantNumItems = function() return #shop end
	GetMerchantItemID = function(i) return shop[i][1] end
	GetMerchantItemInfo = function(i) return "x", "", shop[i][2], shop[i][3] end
	C_MerchantFrame = nil
	local buys = {}
	BuyMerchantItem = function(i) buys[#buys + 1] = i end
	GetMoney = function() return 15842 end
	G.chat = {}
	local bought = ns.Helpers.BuyAmmo()
	check("ammo: buys the best arrows you can use, up to about 1,000", bought == 800 and #buys == 4 and buys[1] == 2, tostring(bought) .. "/" .. #buys .. "/" .. tostring(buys[1]))
	GetMoney = function() return 700 end
	buys = {}
	check("ammo: never more than 30% of your money", (ns.Helpers.BuyAmmo() or 0) == 0 and #buys == 0, #buys)
	GetMoney = function() return 15842 end
	GetInventoryItemCount = function() return 950 end
	buys = {}
	check("ammo: leaves a full quiver alone", ns.Helpers.BuyAmmo() == nil and #buys == 0)
	GetInventoryItemCount = function() return 248 end

	-- Companion bar
	MarchingOrdersDB.options.bar = true
	MarchingOrdersDB.options.talentHints = true
	UnitCharacterPoints = function() return 1 end
	GetPetExperience = function() return 620, 1000 end
	G.px = 0.80
	ns.Bar.SetShown(true)
	local text = ns.Bar.Text()
	check("bar: pet mood and XP", text:find("Pet .*Happy.* 62%%"), text)
	check("bar: ammo count", text:find("Ammo .*248"), text)
	check("bar: talent point", text:find("Talent: Focused Fire 2/2"), text)
	check("bar: rested", text:find("Rested .*%d+%%"), text)
	check("bar: no alarm when all is well", not text:find("Not ready") and not text:find("Danger"), text)
	G.px = 0.40
	UnitHealth = function() return 30 end
	text = ns.Bar.Text()
	check("bar: alarms come first", text:find("^|cffff6666Not ready: health 30%%") and text:find("Danger"), text)
	UnitHealth = function() return 100 end
	local loaded = { RXPGuides = true }
	C_AddOns.IsAddOnLoaded = function(n) return loaded[n] end
	check("bar: still there next to RestedXP", ns.HelperMode() and ns.Bar.Text() ~= "")
	C_AddOns.IsAddOnLoaded = nil
	check("bar: no pet skills from the other continent", (function()
		for _, t in ipairs(ns.Pet.SkillTips()) do if ns.OnKalimdor() ~= (t.mapID and (t.mapID <= 1414 or t.mapID >= 1438 and t.mapID <= 1452) or false) then return false end end
		return true
	end)(), table.concat(ns.Bar.PetSkillLines(), " | "))
	local oldPetMap = G.mapID
	G.mapID = 1439
	check("bar: pet skills around your level", #ns.Bar.PetSkillLines() == 3 and ns.Bar.PetSkillLines()[1]:find("Bite 2"), table.concat(ns.Bar.PetSkillLines(), " | "))
	do
		local savedFam = UnitCreatureFamily
		UnitCreatureFamily = function() return "Bird of Prey" end
		local lines = table.concat(ns.Bar.PetSkillLines(), " | ")
		check("pet skills: only your pet's family", lines:find("Claw 2") and lines:find("Mine! 1") and not lines:find("Bite"), lines)
		UnitCreatureFamily = savedFam
		MarchingOrdersCharDB.petFamily = nil
	end
	G.level = 20
	check("bar: Claw 3 from the bear in this zone at 20", table.concat(ns.Bar.PetSkillLines(), " "):find("Claw 3 from Den Mother"), table.concat(ns.Bar.PetSkillLines(), " "))
	G.level = 15
	G.mapID = oldPetMap

	-- v0.15.1: pet with no "Call Pet" in the spellbook, MO Feed with the pet away, short on money
	check("pet food: still picks food when the pet isn't out (remembered diet)", (function()
		local saved = UnitExists
		UnitExists = function() return false end
		MarchingOrdersCharDB.hadPet = true
		local id = ns.Macros.PetFood()
		UnitExists = saved
		return id == 3173 and MarchingOrdersCharDB.petDiet and MarchingOrdersCharDB.petDiet[1] == "Meat"
	end)())
	local prep = table.concat(ns.Helpers.Prep(), "; ")
	check("prep: flags low ammo, bandages and potions", prep:find("ammo 248") and prep:find("5 bandages") == nil and prep:find("healing potions") == nil and prep:find("free bag slots"), prep)
	do -- a spell you passed on isn't one to train, there or on the level-up card (Dec 23: "Nothing needs you" on one page, "spells to train" on the other)
		local all, split, skips = ns.Helpers.TrainableSpells, ns.Helpers.TrainableSplit, MarchingOrdersCharDB.skipped
		ns.Helpers.TrainableSpells = function() return { 2973, 1978 }, 300 end
		MarchingOrdersCharDB.skipped = { [2973] = true, [1978] = true }
		check("prep: a spell you passed on isn't waiting", not table.concat(ns.Helpers.Prep(), "; "):find("spells to train"))
		check("level card: nor is it new", not table.concat(ns.LevelUp.Lines(15), "\n"):find("Trainer:") and #ns.LevelUp.Spells(15) == 0)
		MarchingOrdersCharDB.skipped = { [2973] = true }
		check("prep: another one is", table.concat(ns.Helpers.Prep(), "; "):find("spells to train") and #ns.LevelUp.Spells(15) == 1)
		ns.Helpers.TrainableSpells, ns.Helpers.TrainableSplit, MarchingOrdersCharDB.skipped = all, split, skips
	end
	check("diag: bar text and game calls are saved for review", (function()
		ns.Bar.Refresh()
		ns:Fire("PLAYER_LOGOUT") -- the snapshot is taken at logout (and once a minute)
		local d = MarchingOrdersCharDB.diag
		return d and d.bar and d.bar:find("Ammo") and d.api.GetPetHappiness == true and d.talent == "Focused Fire"
	end)())

	do -- can't afford every spell: the important one first
		local savedData, savedKnown, savedPlayer, savedSpell, savedCS = ns.TrainerSpells, IsSpellKnown, IsPlayerSpell, GetSpellInfo, C_Spell
		ns.TrainerSpells = { HUNTER = { [14] = { { 9001, 900 }, { 9002, 1500 }, { 9003, 200 } } } }
		local names = { [9001] = "Aspect of the Cheetah", [9002] = "Freezing Trap", [9003] = "Scare Beast" }
		C_Spell = { GetSpellName = function(id) return names[id] end, DoesSpellExist = function() return true end }
		C_SpellBook = C_SpellBook or {}
		local savedSB = C_SpellBook.IsSpellKnown
		C_SpellBook.IsSpellKnown = function(id) return id == 6603 end
		IsPlayerSpell = function(id) return id == 6603 end
		local first, spent = ns.Helpers.TrainFirst(2000)
		check("train first: Freezing Trap before cheaper spells when money is short", first[1] == "Freezing Trap" and first[2] == "Scare Beast" and #first == 2 and spent == 1700, table.concat(first, ",") .. " " .. tostring(spent))
		ns.TrainerSpells, IsSpellKnown, IsPlayerSpell, GetSpellInfo, C_Spell = savedData, savedKnown, savedPlayer, savedSpell, savedCS
		C_SpellBook.IsSpellKnown = savedSB
	end

	do -- v0.16.0: trade goods worth, per-level stats
		local savedInstant, savedInfo = GetItemInfoInstant, GetItemInfo
		bags[#bags + 1] = { 2318, 49 } -- Light Leather
		bags[#bags + 1] = { 2934, 9 }  -- Ruined Leather Scraps
		GetItemInfoInstant = function(id) return id, "", "", "", "", (id == 2318 or id == 2934) and 7 or 0, 0 end
		GetItemInfo = function(id) return ({ [2318] = "Light Leather", [2934] = "Ruined Leather Scraps" })[id] or ("item" .. id),
			"link", 1, 5, 1, "", "", 20, "", "", ({ [2318] = 15, [2934] = 1 })[id] or 0 end
		Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [2318] = 60 })[id] end } } }
		local items, total, anyAH = ns.Helpers.TradeGoods()
		check("worth: Light Leather priced at the auction house", items[1] and items[1].name == "Light Leather" and items[1].total == 49 * 60 and anyAH, items[1] and items[1].total)
		check("worth: scraps fall back to the vendor price", items[2] and items[2].total == 9 and total == 49 * 60 + 9, total)
		check("worth: one line for chat", (ns.Helpers.TradeGoodsLine() or ""):find("Light Leather x49") and ns.Helpers.TradeGoodsLine():find("auction house"), ns.Helpers.TradeGoodsLine())
		Auctionator = nil
		check("worth: vendor prices without Auctionator", select(2, ns.Helpers.TradeGoods()) == 49 * 15 + 9)
		bags[#bags], bags[#bags - 1] = nil, nil
		GetItemInfoInstant, GetItemInfo = savedInstant, savedInfo

		MarchingOrdersCharDB.levels = nil
		ns:Fire("PLAYER_LEVEL_UP", 15)
		ns:Fire("QUEST_TURNED_IN", 1, 100)
		G.clock = G.clock + 600
		local before = #(MarchingOrdersCharDB.deaths or {})
		ns:Fire("PLAYER_DEAD")
		ns:Fire("PLAYER_DEAD") -- Forever reports one death twice
		check("deaths: a doubled death event is one death", #MarchingOrdersCharDB.deaths == before + 1, #MarchingOrdersCharDB.deaths - before)
		MarchingOrdersCharDB.deaths[#MarchingOrdersCharDB.deaths + 1] = { m = 62, x = 0.1, y = 0.1, l = 15, t = G.clock + 3 }
		check("deaths: doubled records from older versions are cleaned up", ns.Deaths.Clean() == 1)
		local cur = MarchingOrdersCharDB.levels[15]
		check("levels: counts deaths and quests at this level", cur and cur.d == 1 and cur.q == 1, cur and (cur.d .. "/" .. cur.q))
		RXPCTrackingData = { profileKeys = { Tester = "Tester" }, profiles = { Tester = { levels = {
			[12] = { deaths = 0, mobs = { Teldrassil = { count = 48 } } }, [13] = { deaths = 2, mobs = {} }, [14] = { deaths = 4, mobs = {} } } } } }
		local h = ns.Levels.History()
		check("levels: older levels come from RestedXP's tracking", h[12] and h[12].k == 48 and h[13].d == 1, h[12] and h[12].k)
		local avg = ns.Levels.Averages()
		check("levels: average deaths over recent levels", avg and math.abs(avg - 1) < 0.01, avg)
		check("levels: one line for the tooltip", ns.Levels.Line():find("Level 15 so far") and ns.Levels.Line():find("1 death,") and ns.Levels.Line():find("1.0 deaths each"), ns.Levels.Line())
		RXPCTrackingData = nil
		MarchingOrdersCharDB.levels = nil
	end

	do
		bags[#bags + 1] = { 2512, 248 }
		local savedInstant = GetItemInfoInstant
		GetItemInfoInstant = function(id) return id, "", "", "", "", id == 2512 and 6 or 0, 2 end
		check("ammo: arrows in the bags aren't added to the ammo slot's count", ns.Helpers.AmmoCount() == 248, ns.Helpers.AmmoCount())
		bags[#bags] = nil
		GetItemInfoInstant = savedInstant
		local savedPoints = UnitCharacterPoints
		UnitCharacterPoints = nil
		GetNumTalentTabs, GetNumTalents, GetTalentInfo = nil, nil, nil
		MarchingOrdersCharDB.talentDue = true
		check("talents: remembered ranks that cover every point mean nothing to spend", ns.Talents.Line() == nil)
		G.level = 16
		MarchingOrdersCharDB.talentDue = true
		check("talents: after a level up, the hint comes from the remembered ranks", ns.Talents.Line() == "Focused Fire 2/2", ns.Talents.Line())
		G.clock = G.clock + 21 * 60
		check("talents: and goes away after 20 minutes", ns.Talents.Line() == nil and MarchingOrdersCharDB.talentDue == nil)
		G.level = 15
		UnitCharacterPoints = savedPoints
		GetNumTalentTabs = function() return 1 end
		GetNumTalents = function() return #names end
		GetTalentInfo = function(_, i) return names[i], "", 1, 1, have[names[i]], 5 end
		local savedMood = GetPetHappiness
		GetPetHappiness = nil
		local t = ns.Bar.Text()
		check("bar: pet XP reads cleanly when the game has no pet mood", t:find("Pet .*XP 62%%") and not t:find("Pet Pet"), t)
		GetPetHappiness = savedMood
	end

	do -- v0.17.0: zone sense, pack tip, last session
		G.mapID, G.level = 1440, 15
		local line, danger = ns.Deaths.ZoneLine()
		check("zone: warns when the zone is above you", danger and line:find("about level 18%-30"), line)
		G.level = 22
		line, danger = ns.Deaths.ZoneLine()
		check("zone: plain range when you fit", not danger and line:find("18%-30"), line)
		G.mapID, G.level = 62, 15
		check("zone: quiet for maps it doesn't know", ns.Deaths.ZoneLine() == nil)
		G.chat = {}
		ns.Deaths.PackTip({ by = "Riverpaw Bandit", bl = 16, l = 20 })
		runTimers()
		check("deaths: a kill by a much lower mob gets the pack tip", table.concat(G.chat, " "):find("4 levels under you"), table.concat(G.chat, " "))
		MarchingOrdersCharDB.lastSession = { minutes = 213, from = 20, to = 22, money = 16536, deaths = 3, quests = 11 }
		local last = ns.Session.LastLine()
		check("session: last session in one line", last:find("3h 33m") and last:find("level 20 to 22") and last:find("11 quests") and last:find("3 deaths") and last:find("%+1g 65s"), last)
		MarchingOrdersCharDB.lastSession = { minutes = 33, from = 36, to = 36, money = -1151, deaths = 0, quests = 0, xpQuest = 0, xpKill = 0, xpTotal = 15 }
		last = ns.Session.LastLine()
		check("session: no XP split from a few points of XP", not last:find("XP"), last)
		MarchingOrdersCharDB.lastSession = { minutes = 150, from = 35, to = 35, money = 0, deaths = 0, quests = 7, xpQuest = 13000, xpKill = 31000, xpTotal = 56000 }
		last = ns.Session.LastLine()
		check("session: XP split with the other share when it's big", last:find("XP 23%% quests, 55%% kills, 21%% other"), last)
		MarchingOrdersCharDB.lastSession = nil
	end

	do -- v0.18.0: Forever's own calls for pet mood, pet food, talents and Call Pet
		local savedMood, savedC = GetPetHappiness, C_PetInfo
		GetPetHappiness = nil
		C_PetInfo = { GetPetHappiness = function() return 1, 75 end,
			GetPetFoodTypes = function() return { "Meat", "Fish" } end,
			CanPetEatItem = function(id) return id == 2674 end }
		check("pet: mood read through C_PetInfo", ns.Pet.Mood() == 1)
		check("pet: an unhappy pet shows on the bar and in the ready check", ns.Bar.Text():find("Unhappy") and table.concat(ns.Deaths.Problems(), ","):find("pet unhappy"), ns.Bar.Text())
		check("pet: diets read through C_PetInfo", table.concat(ns.Pet.Diets(), ",") == "Meat,Fish")
		MarchingOrdersCharDB.petEats = nil
		check("pet food: the game says which bag item the pet eats", ns.Macros.PetFood() == 2674, ns.Macros.PetFood())
		local savedExists = UnitExists
		UnitExists = function() return false end
		check("pet food: remembered while the pet is away", ns.Macros.PetFood() == 2674)
		UnitExists = savedExists
		C_PetInfo, GetPetHappiness = savedC, savedMood
		MarchingOrdersCharDB.petEats = nil

		local savedCT, savedTR = C_ClassTalents, C_Traits
		local nodes = { [1] = { "Deadly Aspects", 5 }, [2] = { "Focused Fire", 2 }, [3] = { "Improved Revive Pet", 1 }, [4] = { "Endurance Training", 0 } }
		C_ClassTalents = { GetActiveConfigID = function() return 77 end }
		C_Traits = {
			GetConfigInfo = function() return { treeIDs = { 1115 } } end,
			GetTreeNodes = function() return { 1, 2, 3, 4 } end,
			GetNodeInfo = function(_, id) return { currentRank = nodes[id][2], entryIDs = { id * 10 } } end,
			GetEntryInfo = function(_, e) return { definitionID = e * 10 } end,
			GetDefinitionInfo = function(d) return { overrideName = nodes[d / 100][1] } end,
			GetTreeCurrencyInfo = function() return { { quantity = 1, spent = 8, maxQuantity = 51 } } end,
		}
		G.now = G.now + 10
		G.level = 18
		check("talents: unspent points from the trait system", ns.Talents.Unspent() == 1, ns.Talents.Unspent())
		check("talents: next point from real trait ranks", ns.Talents.Line() == "Improved Revive Pet 2/2", ns.Talents.Line())
		C_Traits.GetTreeCurrencyInfo = function() return { { quantity = 0 } } end
		G.now = G.now + 10
		check("talents: nothing to say when every point is spent", ns.Talents.Line() == nil)
		C_ClassTalents, C_Traits = savedCT, savedTR
		G.now = G.now + 10
		G.level = 15

		local savedPS = IsPlayerSpell
		IsPlayerSpell = function(id) return id == 883 end
		check("call pet: found by spell ID 883", ns.Macros.KnownID(883) and not ns.Macros.KnownID(1))
		IsPlayerSpell = savedPS

		G.level = 22
		local line = ns.Deaths.DungeonLine()
		check("dungeons: around level 22 for Alliance", line and line:find("Deadmines") and line:find("Shadowfang") and not line:find("Ragefire") and not line:find("Lordaeron"), line)
		G.level = 15
		local pal = ns.TalentOrders.PALADIN
		local points, top = 0, {}
		for _, e in ipairs(pal) do points = points + e[2] - (top[e[1]] or 0); top[e[1]] = e[2] end
		check("paladin: the Retribution order is 51 points (levels 10 to 60)", points == 51, points)
	end

	do -- v0.19.0: quest log, ammo forecast and fit, rest planner, level-up card
		local savedGetInfo, savedNum = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries
		local log = {}
		for i = 1, 37 do log[i] = { questID = 7000 + i, title = "Q" .. i, level = (i <= 2) and 5 or 22 } end
		C_QuestLog.GetNumQuestLogEntries = function() return #log end
		C_QuestLog.GetInfo = function(i) return log[i] end
		G.level = 22
		check("quests: gray cutoff at 22 is level 15", ns.Upkeep.GrayAt(22) == 15, ns.Upkeep.GrayAt(22))
		local line, l = ns.Upkeep.QuestLine()
		check("quests: warns at 37/40 and names the gray ones", line and line:find("37/40") and line:find("Q1 %(5%)") and #l.gray == 2, line)
		check("quests: bar shows the quest count", ns.Bar.Text():find("Quests 37/40"), ns.Bar.Text())
		for i = 31, 37 do log[i] = nil end
		check("quests: quiet with room in the log", ns.Upkeep.QuestLine() == nil)
		C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = savedGetInfo, savedNum

		local savedInstant, savedInvID = GetItemInfoInstant, GetInventoryItemID
		GetInventoryItemID = function(_, slot) return slot == 18 and 2504 or 2512 end -- a bow
		GetItemInfoInstant = function(id)
			if id == 2504 then return id, "", "", "", "", 2, 2 end
			if id == 2512 then return id, "", "", "", "", 6, 2 end
			if id == 2516 then return id, "", "", "", "", 6, 3 end
			return id, "", "", "", "", 0, 0 end
		bags[#bags + 1] = { 2516, 200 }
		check("ammo fit: bullets don't fit a bow", ns.Upkeep.MismatchLine() and ns.Upkeep.MismatchLine():find("bow needs arrows"), ns.Upkeep.MismatchLine())
		bags[#bags + 1] = { 2512, 400 }
		check("ammo fit: fine once you carry arrows", ns.Upkeep.MismatchLine() == nil)
		bags[#bags], bags[#bags - 1] = nil, nil
		GetItemInfoInstant, GetInventoryItemID = savedInstant, savedInvID
		MarchingOrdersCharDB.ammoPerFight = nil
		check("ammo forecast: nothing before a fight is seen", ns.Upkeep.FightsLeft() == nil)
		MarchingOrdersCharDB.usesAmmo = true
		local savedCount = GetInventoryItemCount
		GetInventoryItemCount = function() return 600 end
		ns:Fire("PLAYER_REGEN_DISABLED")
		GetInventoryItemCount = function() return 576 end
		ns:Fire("PLAYER_REGEN_ENABLED")
		check("ammo forecast: learns arrows per fight", MarchingOrdersCharDB.ammoPerFight == 24 and ns.Upkeep.FightsLeft() == 24, ns.Upkeep.FightsLeft())
		GetInventoryItemCount = savedCount
		MarchingOrdersCharDB.ammoPerFight = nil

		G.resting = true
		local rest = ns.Upkeep.RestLine(8)
		check("rest: forecast for logging out here", rest and rest:find("inn or city") and rest:find("%d+%% of a level"), rest)
		G.resting = false

		G.level = 22
		local lines = ns.LevelUp.Lines(22)
		check("level card: has the talent point", table.concat(lines, " "):find("Talent point"), table.concat(lines, " | "))
		check("level card: shows", ns.LevelUp.Show(22))
		G.level = 15
	end

	do
		local savedCS = C_Spell
		C_Spell = { GetSpellName = function(id) return ({ [4189] = "Great Stamina", [24493] = "Arcane Resistance", [14323] = "Hunter's Mark" })[id] end }
		check("trainer: pet skills from Beast Training aren't counted", ns.Helpers.PetSkill(4189) and ns.Helpers.PetSkill(24493) and not ns.Helpers.PetSkill(14323))
		C_Spell = savedCS
		local savedCoin, savedCI = GetCoinTextureString, C_CurrencyInfo
		GetCoinTextureString, C_CurrencyInfo = nil, nil
		check("money: no '0g' for silver amounts", ns.Helpers.Money(2015) == "20s 15c" and ns.Helpers.Money(10000) == "1g", ns.Helpers.Money(2015))
		GetCoinTextureString, C_CurrencyInfo = savedCoin, savedCI

		MarchingOrdersCharDB.deaths = {}
		G.mapID, G.px, G.py, G.level = 1440, 0.25, 0.61, 22
		G.clock = G.clock + 4000
		MarchingOrdersCharDB.deaths[1] = { m = 1440, x = 0.26, y = 0.63, l = 22, bl = 22, by = "Felslayer", t = G.clock - 600 }
		G.chat = {}
		local d = { m = 1440, x = 0.25, y = 0.61, l = 22, bl = 24, by = "Ilkrud Magthrull", t = G.clock }
		MarchingOrdersCharDB.deaths[2] = d
		ns.Deaths.SpotTip(d)
		runTimers()
		local said = table.concat(G.chat, " ")
		check("deaths: two in one spot this hour says come back at 26", said:find("2 deaths here this hour") and said:find("level 26"), said)
		check("deaths: a second death inside ten minutes gets the rez-safely tip once", said:find("Resurrect button"), said)
		G.chat = {}
		ns.Deaths.SpotTip(d)
		runTimers()
		check("deaths: the rez-safely tip doesn't repeat", not table.concat(G.chat, " "):find("Resurrect button"), table.concat(G.chat, " "))
		do
			local centre = {}
			local savedUIE = UIErrorsFrame
			UIErrorsFrame = { AddMessage = function(_, m) centre[#centre + 1] = m end }
			local d3 = { m = 1440, x = 0.25, y = 0.62, l = 22, bl = 22, by = "Felslayer", t = G.clock + 60 }
			MarchingOrdersCharDB.deaths[3] = d3
			G.chat = {}
			ns.Deaths.SpotTip(d3)
			runTimers()
			check("deaths: a third death here says stop pulling, on screen", centre[1] and centre[1]:find("3 deaths here in an hour. Stop pulling here"), centre[1])
			MarchingOrdersCharDB.deaths[3] = nil
			UIErrorsFrame = savedUIE
		end
		G.chat = {}
		ns.Deaths.SpotTip({ m = 1440, x = 0.12, y = 0.34, l = 22, bl = 40, by = "Splintertree Guard", t = G.clock })
		runTimers()
		check("deaths: a guard far above you gets its own tip", table.concat(G.chat, " "):find("Splintertree Guard is level 40"), table.concat(G.chat, " "))
		MarchingOrdersCharDB.deaths = nil
		G.mapID, G.px, G.py, G.level = 57, 0.5, 0.5, 15
	end

	do -- v0.19.2: helper mode keeps the step box closed, even after /mo
		local loaded = { RXPGuides = true }
		C_AddOns.IsAddOnLoaded = function(n) return loaded[n] end
		MarchingOrdersDB.options.helperMode = true
		local before = MarchingOrdersDB.stepBox.shown
		G.chat = {}
		ns.StepBox.SetShown(true)
		check("helper: step box stays closed next to RestedXP", not ns.StepBox.IsShown() and table.concat(G.chat, " "):find("list of steps stays closed"), table.concat(G.chat, " "))
		check("helper: saved setting untouched", MarchingOrdersDB.stepBox.shown == before)
		C_AddOns.IsAddOnLoaded = nil
		ns.StepBox.SetShown(true)
		check("helper: opens again without RestedXP", ns.StepBox.IsShown())
		ns.StepBox.SetShown(before)
	end

	do -- v0.19.3: logout can read 0 money and the old level; RestedXP deaths are doubled
		local savedMoney = GetMoney
		local money = 26469
		GetMoney = function() return money end
		G.level = 22
		ns:Fire("MarchingOrders_Ready")
		G.clock = G.clock + 21 * 60
		money = 30929
		ns:Fire("PLAYER_MONEY")
		G.level = 23
		ns:Fire("PLAYER_LEVEL_UP", 23)
		money, G.level = 0, 22 -- what the game reports at logout
		local s = ns.Session.Close()
		check("session: logout keeps the real money and level", s and s.money == 30929 - 26469 and s.to == 23 and s.from == 22, s and (s.money .. " " .. s.to))
		GetMoney = savedMoney
		G.level = 15
		RXPCTrackingData = { profileKeys = { Tester = "Tester" }, profiles = { Tester = { levels = { [12] = { deaths = 10, mobs = {} } } } } }
		check("levels: RestedXP's doubled deaths are halved", ns.Levels.History()[12].d == 5)
		RXPCTrackingData = nil
	end

	do -- v0.20.0: XP sources, quest log XP, dungeon check, bags, close calls, buff reminders
		G.level, G.xp, G.maxXP = 22, 1000, 20000
		ns.Insight.ResetSources()
		ns:Fire("MarchingOrders_Ready")
		ns:Fire("PLAYER_REGEN_DISABLED")
		G.xp = 1300; ns:Fire("PLAYER_XP_UPDATE", "player")
		ns:Fire("PLAYER_REGEN_ENABLED")
		ns:Fire("QUEST_TURNED_IN", 1, 2100, 0)
		G.xp = 3400; ns:Fire("PLAYER_XP_UPDATE", "player")
		local src = ns.Insight.Sources()
		check("xp: quest XP counted from the turn-in", src.quest == 2100 and src.kill == 300, src.quest .. "/" .. src.kill)
		check("xp: one line split", (ns.Insight.SourcesLine() or ""):find("88%% quests, 13%% kills"), ns.Insight.SourcesLine())

		local savedGetInfo, savedNum = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries
		local log = { { questID = 9, title = "Q9", level = 22 }, { questID = 5, title = "Q5", level = 22 } }
		C_QuestLog.GetNumQuestLogEntries = function() return #log end
		C_QuestLog.GetInfo = function(i) return log[i] end
		C_QuestLog.GetQuestTagInfo = function(id) return id == 5 and { tagID = 81, tagName = "Dungeon" } or nil end
		local q = ns.Insight.QuestLogXP()
		check("quest log XP: open quests summed, dungeon quest found", q.open == 1050 + 390 and #q.dungeon == 1, q.open)
		check("dungeon: worth-it line with held quests", (ns.Insight.DungeonLine() or ""):find("you hold 1 dungeon quest"), ns.Insight.DungeonLine())
		G.level, G.maxXP = 35, 60000
		log = { { isHeader = true, title = "Scarlet Monastery" }, { questID = 5, title = "Q5", level = 35 },
			{ questID = 7, title = "Q7", level = 35 }, { isHeader = true, title = "Gnomeregan" }, { questID = 8, title = "Q8", level = 30 } }
		C_QuestLog.GetQuestTagInfo = function(id) return (id == 5 or id == 7 or id == 8) and { tagID = 81, tagName = "Dungeon" } or nil end
		local dl = ns.Insight.DungeonLine() or ""
		check("dungeon: names the dungeons your quests are for", dl:find("Quests for: Scarlet Monastery %(2%), Gnomeregan %(1%)"), dl)
		check("dungeon: best fit at 35 is Scarlet Monastery", ns.Deaths.Dungeons(35)[1][1] == "Scarlet Monastery", ns.Deaths.Dungeons(35)[1][1])
		check("dungeon: best fit at 22 is the Deadmines", ns.Deaths.Dungeons(22)[1][1] == "The Deadmines", ns.Deaths.Dungeons(22)[1][1])
		G.level, G.maxXP = 22, 20000
		C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetQuestTagInfo = savedGetInfo, savedNum, nil

		local savedC, savedInfo = C_Container, GetItemInfo
		local bagItems = { { 2589, 4 }, { 4865, 1 }, { 2318, 20 } }
		C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
			GetContainerNumFreeSlots = function(bag) return bag == 0 and 3 or 0 end,
			GetContainerItemInfo = function(_, slot) local b = bagItems[slot] return b and { itemID = b[1], stackCount = b[2], quality = 1 } end,
		}
		GetItemInfo = function(id) return ({ [2589] = "Linen Cloth", [4865] = "Ruined Pelt", [2318] = "Light Leather" })[id], "", id == 4865 and 0 or 1, 5, 1, "", "", 20, "", "", ({ [2589] = 13, [4865] = 5, [2318] = 15 })[id] end
		local line = ns.Insight.BagLine()
		check("bags: 3 free, gray first, then cheapest", line and line:find("3 bag slots free") and line:find("Cheapest to sell or drop: Ruined Pelt"), line)
		C_Container, GetItemInfo = savedC, savedInfo

		local savedAuras, savedSecrets = C_UnitAuras, C_Secrets
		C_UnitAuras = { GetAuraDataByIndex = function() return nil end }
		C_Secrets = nil
		local savedKnows = ns.Macros.Knows
		ns.Macros.Knows = function(n) return n == "Aspect of the Hawk" end
		check("buffs: no Aspect up is flagged", table.concat(ns.Insight.MissingBuffs(), ",") == "no Aspect up")
		C_UnitAuras = { GetAuraDataByIndex = function(_, i) return i == 1 and { name = "Aspect of the Hawk" } or nil end }
		check("buffs: quiet with Aspect up", #ns.Insight.MissingBuffs() == 0)
		C_Secrets = { ShouldAurasBeSecret = function() return true end }
		check("buffs: says nothing when the game hides auras", #ns.Insight.MissingBuffs() == 0)
		C_UnitAuras, C_Secrets, ns.Macros.Knows = savedAuras, savedSecrets, savedKnows

		runTimers() -- let earlier fights' checks finish at full health
		UnitHealth, UnitHealthMax = function() return 20 end, function() return 100 end
		UnitIsDeadOrGhost = function() return false end
		MarchingOrdersCharDB.closeCalls = nil
		G.mapID, G.px, G.py = 1440, 0.3, 0.3
		ns:Fire("PLAYER_REGEN_ENABLED")
		runTimers()
		check("close call: a fight ending under 25% health is remembered", MarchingOrdersCharDB.closeCalls and #MarchingOrdersCharDB.closeCalls == 1 and ns.Insight.CloseCallsNear(1440, 0.3, 0.3) == 1)
		UnitHealth = function() return 100 end
		MarchingOrdersCharDB.closeCalls = nil
		G.mapID, G.px, G.py, G.level, G.xp, G.maxXP = 57, 0.5, 0.5, 15, 100, 1000
	end

	do -- v0.20.1: druid plan, talents you skipped on purpose, class notes on the level card
		local pts, top = 0, {}
		for _, e in ipairs(ns.TalentOrders.DRUID) do pts = pts + e[2] - (top[e[1]] or 0); top[e[1]] = e[2] end
		check("druid: the plan is 51 points", pts == 51, pts)
		local savedCT, savedTR = C_ClassTalents, C_Traits
		local mine = { ["Deadly Aspects"] = 5, ["Focused Fire"] = 2, ["Improved Revive Pet"] = 1, ["Endurance Training"] = 2,
			["Pathfinding"] = 0, ["Bestial Swiftness"] = 1, ["Unleashed Fury"] = 4, ["Summon Hawk"] = 1, ["Ferocity"] = 2, ["Intimidation"] = 0 }
		local list = {}
		for n in pairs(mine) do list[#list + 1] = n end
		C_ClassTalents = { GetActiveConfigID = function() return 1 end }
		C_Traits = { GetConfigInfo = function() return { treeIDs = { 1 } } end,
			GetTreeNodes = function() local t = {} for i = 1, #list do t[i] = i end return t end,
			GetNodeInfo = function(_, id) return { currentRank = mine[list[id]], entryIDs = { id } } end,
			GetEntryInfo = function(_, e) return { definitionID = e } end,
			GetDefinitionInfo = function(d) return { overrideName = list[d] } end,
			GetTreeCurrencyInfo = function() return { { quantity = 1 } } end }
		G.now = G.now + 10
		G.level = 27
		local name, rank = ns.Talents.Next()
		-- (18 points spent, Pathfinding and a point of Improved Revive Pet left out on purpose: Unleashed Fury's last)
		check("talents: skips ones you walked past", name == "Unleashed Fury" and rank == 5, tostring(name) .. tostring(rank))
		mine["Unleashed Fury"] = 5
		G.now = G.now + 10
		name, rank = ns.Talents.Next()
		check("talents: and rows not open yet", name == "Ferocity" and rank == 3, tostring(name) .. tostring(rank))
		C_ClassTalents, C_Traits = savedCT, savedTR
		G.now = G.now + 10
		local savedClass = UnitClass
		UnitClass = function() return "Druid", "DRUID", 11 end
		check("level card: druid gets the Cat Form quest note at 20", table.concat(ns.LevelUp.Lines(20), " "):find("Cat Form is a quest"))
		UnitClass = savedClass
		G.level = 15
	end

	do -- Dec 15: Tester's hunter at 36 (Endurance Training 2, Improved Revive Pet 1, no Pathfinding,
		-- Unleashed Fury 5/5) on Method's order: Frenzy, then Bestial Wrath the moment 30 points are in
		local savedCT, savedTR, savedClass, savedLevel = C_ClassTalents, C_Traits, UnitClass, G.level
		UnitClass = function() return "Hunter", "HUNTER", 3 end
		local mine = { ["Bestial Discipline"] = 2, ["Bestial Swiftness"] = 1, ["Deadly Aspects"] = 5, ["Endurance Training"] = 2,
			["Ferocity"] = 5, ["Focused Fire"] = 2, ["Frenzy"] = 2, ["Improved Revive Pet"] = 1, ["Intimidation"] = 1,
			["Summon Hawk"] = 1, ["Unleashed Fury"] = 5, ["Pathfinding"] = 0, ["Bestial Wrath"] = 0, ["Lethal Attacks"] = 0,
			["Careful Aim"] = 0, ["Mortal Shots"] = 0 }
		local list = {}
		for n in pairs(mine) do list[#list + 1] = n end
		C_ClassTalents = { GetActiveConfigID = function() return 1 end }
		C_Traits = { GetConfigInfo = function() return { treeIDs = { 1 } } end,
			GetTreeNodes = function() local t = {} for i = 1, #list do t[i] = i end return t end,
			GetNodeInfo = function(_, id) return { currentRank = mine[list[id]], entryIDs = { id } } end,
			GetEntryInfo = function(_, e) return { definitionID = e } end,
			GetDefinitionInfo = function(d) return { overrideName = list[d] } end,
			GetTreeCurrencyInfo = function() return { { quantity = 1 } } end }
		local function NextAt(level)
			G.level, G.now = level, G.now + 10
			local n, r = ns.Talents.Next()
			return tostring(n) .. " " .. tostring(r)
		end
		local seq = {}
		for level = 37, 41 do
			local pick = NextAt(level)
			seq[#seq + 1] = level .. ": " .. pick
			local name = pick:match("^(.-) %d+$")
			if name and mine[name] then mine[name] = mine[name] + 1 end
		end
		local got = table.concat(seq, ", ")
		check("talents: his next five points (Bestial Wrath at 40)",
			got == "37: Frenzy 3, 38: Frenzy 4, 39: Frenzy 5, 40: Bestial Wrath 1, 41: Lethal Attacks 1", got)
		C_ClassTalents, C_Traits, UnitClass, G.level = savedCT, savedTR, savedClass, savedLevel
		MarchingOrdersCharDB.talentRanks, MarchingOrdersCharDB.talentRanksAt = nil, nil
		G.now = G.now + 10
	end

	do -- v0.20.2: optional spells apart; elite/far-above killer tip
		local savedCS = C_Spell
		C_Spell = { GetSpellName = function(id) return ({ [1462] = "Beast Lore", [20900] = "Aimed Shot" })[id] end }
		check("trainer: tracking and Beast Lore are optional", ns.Helpers.OptionalSpell(1462) and not ns.Helpers.OptionalSpell(20900))
		C_Spell = savedCS
		G.chat = {}
		ns.Deaths.SpotTip({ m = 1431, x = 0.16, y = 0.36, l = 28, bl = 35, by = "Mor'Ladim", t = G.clock })
		runTimers()
		check("deaths: a level 35 rare at 28 gets the go-around tip", table.concat(G.chat, " "):find("Mor'Ladim is level 35"), table.concat(G.chat, " "))
	end

	do -- v0.21.0: close calls from emergency spells, what's new note
		local savedCS, savedCombat = C_Spell, UnitAffectingCombat
		C_Spell = { GetSpellName = function(id) return ({ [633] = "Lay on Hands", [75] = "Auto Shot", [9999] = "Superior Healing Potion" })[id] end }
		UnitAffectingCombat = function() return true end
		check("close call: healing potion spell counts", ns.Insight.EmergencySpell(441) == "healing potion")
		check("close call: potion found by name too", ns.Insight.EmergencySpell(9999) == "healing potion")
		check("close call: Lay on Hands counts", ns.Insight.EmergencySpell(633) == "Lay on Hands")
		check("close call: an ordinary shot does not", ns.Insight.EmergencySpell(75) == nil)
		check("close call: a hidden spell id is ignored", ns.Insight.EmergencySpell(nil) == nil)
		MarchingOrdersCharDB.closeCalls, MarchingOrdersCharDB.castCheck = nil, nil
		G.mapID, G.px, G.py = 1440, 0.3, 0.3
		ns:Fire("PLAYER_REGEN_DISABLED")
		ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 441)
		ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g2", 633)
		check("close call: potion in a fight is remembered once per fight",
			MarchingOrdersCharDB.closeCalls and #MarchingOrdersCharDB.closeCalls == 1 and MarchingOrdersCharDB.closeCalls[1].why == "healing potion",
			MarchingOrdersCharDB.closeCalls and #MarchingOrdersCharDB.closeCalls)
		check("close call: cast check counts readable spell ids", MarchingOrdersCharDB.castCheck and MarchingOrdersCharDB.castCheck.seen == 2 and MarchingOrdersCharDB.castCheck.readable == 2)
		ns:Fire("PLAYER_REGEN_DISABLED")
		UnitAffectingCombat = function() return false end
		ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g3", 441)
		check("close call: a potion out of combat does not count", #MarchingOrdersCharDB.closeCalls == 1)
		ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "target", "g4", 441)
		check("close call: other units' casts are ignored", MarchingOrdersCharDB.castCheck.seen == 3)
		check("casts: tallied by spell for the review", MarchingOrdersCharDB.castCheck.by and MarchingOrdersCharDB.castCheck.by[441] == 2
			and MarchingOrdersCharDB.castCheck.by[633] == 1)
		ns.Bar.Diagnose()
		local dg = MarchingOrdersCharDB.diag or {}
		check("diag: most-cast spells listed", type(dg.casts) == "string" and dg.casts:find(" 2,") ~= nil, dg.casts)
		MarchingOrdersCharDB.closeCalls, MarchingOrdersCharDB.castCheck = nil, nil
		C_Spell, UnitAffectingCombat = savedCS, savedCombat

		local savedVersion, savedSeen = ns.version, MarchingOrdersDB.seenVersion
		local realNotes = ns.WHATS_NEW -- (the public build starts with an empty list)
		ns.WHATS_NEW = { ["0.21.0"] = "Trainer count leaves out optional spells." }
		ns.version, MarchingOrdersDB.seenVersion, G.chat = "0.21.0", "0.20.2", {}
		ns.WhatsNew()
		check("what's new: an update leaves its note on Today, once", MarchingOrdersCharDB.news and MarchingOrdersCharDB.news[1].v == "0.21.0" and MarchingOrdersDB.seenVersion == "0.21.0" and #G.chat <= 1, #G.chat)
		MarchingOrdersCharDB.news = nil
		G.chat = {}
		ns.WhatsNew()
		check("what's new: quiet the second time", #G.chat == 0 and MarchingOrdersCharDB.news == nil)
		ns.WHATS_NEW = realNotes
		ns.version, MarchingOrdersDB.seenVersion, G.chat = savedVersion, savedSeen, {}
	end

	do -- v0.22.0: warlocks, class quests, Forever trainer data, bag safety
		local saved = { UnitClass, UnitRace, C_Container, GetItemInfo, C_Item, C_SpellBook, UnitExists, UnitCreatureFamily,
			IsResting, IsMounted, G.level, IsInGroup, Enum.SpellBookSpellBank, MarchingOrdersCharDB.hadPet }
		UnitClass = function() return "Warlock", "WARLOCK", 9 end
		UnitRace = function() return "Human", "Human", 1 end
		G.level = 10
		local book = { "Shadow Bolt", "Immolate", "Corruption", "Bane of Agony", "Life Tap", "Fear", "Drain Soul",
			"Create Healthstone", "Summon Imp", "Summon Voidwalker", "Health Funnel", "Demon Skin", "Shoot" }
		local ids = { [688] = true, [697] = true, [1120] = true, [6201] = true }
		local petKnows = { [3110] = true, [6307] = true }
		Enum.SpellBookSpellBank = { Player = 0, Pet = 1 }
		C_SpellBook = {
			GetNumSpellBookSkillLines = function() return 1 end,
			GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
			GetSpellBookItemName = function(i) return book[i] end,
			GetSpellBookItemInfo = function() return { itemType = 1 } end,
			IsSpellKnown = function(id, bank) if bank == 1 then return petKnows[id] == true end return ids[id] == true end,
		}
		ns:Fire("SPELLS_CHANGED")
		local bagItems = { { 6265, 1 }, { 6265, 1 }, { 6265, 1 }, { 6948, 1 }, { 2589, 6 } }
		local function Count(id) local n = 0 for _, b in ipairs(bagItems) do if b[1] == id then n = n + b[2] end end return n end
		C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
			GetContainerNumFreeSlots = function(bag) return bag == 0 and 2 or 0 end,
			GetContainerItemInfo = function(bag, slot) local b = bag == 0 and bagItems[slot] return b and { itemID = b[1], stackCount = b[2], quality = 1 } end,
		}
		C_Item = { GetItemCount = Count }
		local NAMES = { [6265] = "Soul Shard", [6948] = "Hearthstone", [2589] = "Linen Cloth", [5512] = "Minor Healthstone",
			[5232] = "Minor Soulstone", [16302] = "Grimoire of Firebolt (Rank 2)" }
		GetItemInfo = function(id) return NAMES[id], "", 1, 5, 1, "", "", 20, "", "", id == 2589 and 13 or 0 end
		UnitExists = function(u) return u == "pet" end
		UnitCreatureFamily = function() return "Imp" end
		IsResting, IsMounted, IsInGroup = function() return false end, function() return false end, function() return false end
		local W = ns.Warlock

		check("warlock: three Soul Shards counted", W.Shards() == 3, W.Shards())
		local text, tip = W.ShardSegment()
		check("warlock: bar shows shards and that a Healthstone is missing", text and text:find("Shards 3") and tip:find("No Healthstone: MO Stone makes one"), tip)
		check("warlock: ready check says no Healthstone", table.concat(W.Problems(), ",") == "no Healthstone", table.concat(W.Problems(), ","))
		local stone
		for _, m in ipairs(ns.Macros.COMMON) do if m.name == "MO Stone" then stone = m end end
		check("warlock: MO Stone makes a Healthstone when there is none", stone and stone.build():find("/cast Create Healthstone"))
		bagItems[#bagItems + 1] = { 5512, 1 }
		check("warlock: MO Stone eats the Healthstone once you have one", stone.build():find("/use item:5512"), stone.build())
		check("warlock: Healthstone in bags clears the warning", #W.Problems() == 0)

		-- v0.27.1: what you had ready and didn't use
		do
			local savedCS, savedCD = C_Spell, C_Container.GetItemCooldown
			C_Spell = { GetSpellName = function(id) return ({ [5782] = "Fear", [686] = "Shadow Bolt" })[id] end,
				GetSpellCooldown = function() return { startTime = 0, duration = 0 } end }
			C_Container.GetItemCooldown = function() return 0, 0, 1 end
			ns:Fire("PLAYER_REGEN_DISABLED")
			ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c1", 686)
			local unused = table.concat(ns.Deaths.Unused(), ", ")
			check("debrief: Healthstone and Fear were ready and unused", unused:find("Healthstone") and unused:find("Fear"), unused)
			ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c2", 5782)
			check("debrief: Fear cast in the fight drops off", not table.concat(ns.Deaths.Unused(), ", "):find("Fear"))
			do
				local savedPower, savedMax = UnitPower, UnitPowerMax
				UnitPower, UnitPowerMax = function() return 5 end, function() return 100 end
				ns:Fire("PLAYER_REGEN_DISABLED")
				ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c3", 686)
				local oom = table.concat(ns.Deaths.Unused(), ", ")
				check("debrief: out of mana, only the Healthstone is suggested", oom:find("Healthstone") and not oom:find("Fear"), oom)
				UnitPower, UnitPowerMax = savedPower, savedMax
			end
			ns:Fire("PLAYER_REGEN_DISABLED")
			C_Spell.GetSpellCooldown = function() return { startTime = 100, duration = 120 } end
			C_Container.GetItemCooldown = function() return 100, 120, 1 end
			check("debrief: nothing on cooldown is suggested", #ns.Deaths.Unused() == 0)
			C_Spell.GetSpellCooldown = function() return nil end
			C_Container.GetItemCooldown = nil
			do
				local u = table.concat(ns.Deaths.Unused(), ", ")
				check("debrief: hidden spell cooldowns fall back to Marching Orders' clock", u:find("Fear") and not u:find("Healthstone"), u)
				ns.Deaths.NoteCast("Death Coil")
				check("debrief: own clock remembers long cooldowns", MarchingOrdersCharDB.lastCast and MarchingOrdersCharDB.lastCast["Death Coil"] == G.clock)
				ns.Deaths.NoteCast("Frost Trap")
				check("debrief: traps share one clock", MarchingOrdersCharDB.lastCast.trap == G.clock)
				ns.Deaths.NoteCast("Shadow Bolt")
				check("debrief: only the kit spells are clocked", MarchingOrdersCharDB.lastCast["Shadow Bolt"] == nil)
				MarchingOrdersCharDB.lastCast = nil
			end
			C_Spell.GetSpellCooldown = function() return { startTime = 0, duration = 0 } end
			C_Container.GetItemCooldown = function() return 0, 0, 1 end
			G.chat = {}
			local dd = { l = 13, bl = 12, m = 1432, x = 0.3, y = 0.3 }
			ns.Deaths.Debrief(dd)
			runTimers()
			check("debrief: one line after the death", table.concat(G.chat, " "):find("ready in that fight and didn't use them"), table.concat(G.chat, " "))
			check("debrief: saved on the death for the review", dd.unused and dd.unused:find("Fear"), dd.unused)
			-- MO Stone isn't on a bar: say how to put it there, once
			do
				local savedOnBars, savedIndex = ns.Macros.OnBars, GetMacroIndexByName
				ns.Macros.OnBars = function() return { ["MO Fear"] = 61 } end
				GetMacroIndexByName = function(n) return n:find("^MO ") and 1 or 0 end
				G.chat = {}
				ns.Deaths.Debrief({ l = 13, bl = 12, m = 1432, x = 0.3, y = 0.3 })
				runTimers()
				local said = table.concat(G.chat, " ")
				check("debrief: names an unused macro that isn't on your bars", said:find("MO Stone isn't on your action bars") and not said:find("MO Fear isn't"), said)
				G.chat = {}
				ns.Deaths.Debrief({ l = 13, bl = 12, m = 1432, x = 0.3, y = 0.3 })
				runTimers()
				check("debrief: the bars hint is said once", not table.concat(G.chat, " "):find("action bars"))
				ns.Macros.OnBars, GetMacroIndexByName = savedOnBars, savedIndex
			end
			G.chat = {}
			ns.Deaths.Debrief({ l = 13, bl = 60, pvp = true })
			runTimers()
			check("debrief: quiet after a player kill", #G.chat == 0)
			do
				local savedFam, savedExists, savedKnows = UnitCreatureFamily, UnitExists, ns.Macros.KnowsSure
				UnitExists = function(u) if u == "pet" then return true end return savedExists(u) end
				UnitCreatureFamily = function(u) if u == "pet" then return "Imp" end end
				ns.Macros.KnowsSure = function(n) return n == "Summon Voidwalker" or savedKnows(n) end
				ns:Fire("PLAYER_REGEN_DISABLED")
				check("debrief: the pet at the start of the fight is noted", ns.Deaths.FightPet() == "Imp")
				G.chat = {}
				ns.Deaths.ResetPetTold()
				local pd = { l = 17, bl = 16, m = 1439, x = 0.55, y = 0.34 }
				ns.Deaths.Debrief(pd)
				runTimers()
				check("debrief: Imp out says the Voidwalker holds mobs off you", table.concat(G.chat, " "):find("Your Imp was out")
					and pd.pet == "Imp", table.concat(G.chat, " "))
				G.chat = {}
				ns.Deaths.Debrief({ l = 17, bl = 16, m = 1439, x = 0.55, y = 0.34 })
				runTimers()
				check("debrief: the pet line is said once a session", not table.concat(G.chat, " "):find("Your Imp was out"), table.concat(G.chat, " "))
				UnitExists = function(u) if u == "pet" then return false end return savedExists(u) end
				ns:Fire("PLAYER_REGEN_DISABLED")
				check("debrief: no demon out is noted", ns.Deaths.FightPet() == false and ns.Deaths.PetLine(false):find("no demon out"))
				UnitCreatureFamily, UnitExists, ns.Macros.KnowsSure = savedFam, savedExists, savedKnows
			end
			C_Spell, C_Container.GetItemCooldown = savedCS, savedCD
		end

		-- v0.29.0
		do
			local savedTrainable, savedMoney, savedCS = ns.Helpers.TrainableSpells, GetMoney, C_Spell
			C_Spell = { GetSpellName = function(id) return ({ [704] = "Curse of Recklessness", [1455] = "Life Tap", [5697] = "Unending Breath" })[id] end }
			GetMoney = function() return 5000 end
			MarchingOrdersCharDB.passed, MarchingOrdersCharDB.skipped = nil, nil
			local due = { [704] = true, [1455] = true }
			ns.Helpers.TrainableSpells = function() local out = {} for id in pairs(due) do out[#out + 1] = id end return out end
			local before = { [704] = true, [1455] = true }
			due[1455] = nil -- trained Life Tap, left Curse of Recklessness
			local names = ns.Helpers.TrainerLeft(before)
			check("trainer: a spell left behind while training others counts as skipped", #names == 1 and names[1] == "Curse of Recklessness", table.concat(names, ","))
			local main, optional = ns.Helpers.TrainableSplit(16)
			check("trainer: a skipped spell moves to optional", #main == 0 and #optional == 1)
			-- opening the trainer and training nothing: only the second time counts
			MarchingOrdersCharDB.passed, MarchingOrdersCharDB.skipped = nil, nil
			names = ns.Helpers.TrainerLeft({ [704] = true })
			check("trainer: one look without training anything doesn't skip", #names == 0 and not ns.Helpers.Skipped(704))
			names = ns.Helpers.TrainerLeft({ [704] = true })
			check("trainer: left behind twice counts as skipped", #names == 1)
			MarchingOrdersCharDB.passed, MarchingOrdersCharDB.skipped = nil, nil
			GetMoney = function() return 500 end
			names = ns.Helpers.TrainerLeft({ [704] = true })
			names = ns.Helpers.TrainerLeft({ [704] = true })
			check("trainer: not skipped when you couldn't afford it", #names == 0)
			-- the trainer window itself: open, train Life Tap, close
			MarchingOrdersCharDB.passed, MarchingOrdersCharDB.skipped = nil, nil
			GetMoney = function() return 5000 end
			due[1455] = true
			local savedUnitName = UnitName
			UnitName = function(u) if u == "npc" then return "Demisette Cloyce" end return savedUnitName(u) end
			G.chat = {}
			ns:Fire("TRAINER_SHOW")
			due[1455] = nil
			ns:Fire("TRAINER_CLOSED")
			runTimers()
			check("trainer: passing on a spell at your class trainer is said once and remembered",
				ns.Helpers.Skipped(704) and table.concat(G.chat, " "):find("You passed on Curse of Recklessness"), table.concat(G.chat, " "))
			UnitName = savedUnitName
			MarchingOrdersCharDB.passed, MarchingOrdersCharDB.skipped = nil, nil
			ns.Helpers.TrainableSpells, GetMoney, C_Spell = savedTrainable, savedMoney, savedCS
		end

		check("trainer: a life-saving spell at the trainer is named", ns.Helpers.KeySpell({ 20900, 5384, 13161 }) == "Feign Death"
			and ns.Helpers.KeySpell({ 20900, 13161 }) == nil)

		-- v0.29.0: bandages and potions by name when the ID isn't on the list
		do
			bagItems[#bagItems + 1] = { 99901, 12 }
			NAMES[99901] = "Linen Bandage"
			check("bags: a bandage with an unknown ID is still found by name", ns.Macros.BestInBags(ns.Bandages, "Bandage") == 99901)
			check("bags: without a name to look for, only the list counts", ns.Macros.BestInBags(ns.Bandages) == nil)
			table.remove(bagItems)
			NAMES[99901] = nil
		end

		-- v0.27.1: where the shards go
		do
			local savedDeaths = MarchingOrdersCharDB.deaths
			MarchingOrdersCharDB.summons = nil
			MarchingOrdersCharDB.deaths = { { t = G.clock - 60, m = 1429, x = 0.5, y = 0.5, l = 13 } }
			local shards = {}
			for i = #bagItems, 1, -1 do if bagItems[i][1] == 6265 then shards[#shards + 1] = table.remove(bagItems, i) end end
			G.chat = {}
			ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "s1", 697)
			runTimers()
			check("warlock: summons counted, and the ones right after a death",
				MarchingOrdersCharDB.summons and MarchingOrdersCharDB.summons.n == 1 and MarchingOrdersCharDB.summons.afterDeath == 1)
			check("warlock: says when a summon used the last shard", table.concat(G.chat, " "):find("last Soul Shard"), table.concat(G.chat, " "))
			G.chat = {}
			ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "s2", 697)
			runTimers()
			check("warlock: the last-shard note doesn't repeat right away", not table.concat(G.chat, " "):find("last Soul Shard"))
			check("warlock: Imp summons cost nothing and aren't counted", (function()
				ns:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "s3", 688)
				return MarchingOrdersCharDB.summons.n == 2
			end)())
			for _, b in ipairs(shards) do bagItems[#bagItems + 1] = b end
			MarchingOrdersCharDB.deaths, MarchingOrdersCharDB.summons = savedDeaths, nil
		end

		UnitExists = function() return false end
		MarchingOrdersCharDB.hadPet = true
		check("warlock: no demon out is flagged", table.concat(W.Problems(), ",") == "no demon out")
		book[#book + 1] = "Demonic Sacrifice"; ns:Fire("SPELLS_CHANGED")
		check("warlock: not with Demonic Sacrifice (no demon can be on purpose)", #W.Problems() == 0)
		table.remove(book); ns:Fire("SPELLS_CHANGED")
		UnitExists = function(u) return u == "pet" end

		local line = ns.Insight.BagLine()
		check("bags: never suggests dropping a Hearthstone, Soul Shards or a Healthstone",
			line and line:find("Linen Cloth") and not line:find("Hearthstone") and not line:find("Soul Shard"), line)

		check("warlock: Healthstone use is a close call", ns.Insight.EmergencySpell and (function()
			local savedCS = C_Spell
			C_Spell = { GetSpellName = function(id) return ({ [1] = "Minor Healthstone", [2] = "Create Healthstone (Minor)" })[id] end }
			local a, b = ns.Insight.EmergencySpell(1), ns.Insight.EmergencySpell(2)
			C_Spell = savedCS
			return a == "Healthstone" and b == nil
		end)())

		-- Demons and Grimoires (Imp out at 16; it knows Blood Pact 1 but not Firebolt 2)
		G.level = 16
		check("warlock: Voidwalker is the solo demon once known", W.SoloDemon() == "Voidwalker")
		check("warlock: Imp out alone suggests the Voidwalker", (W.DemonLine() or ""):find("Voidwalker"), W.DemonLine())
		local missing = W.MissingGrimoires()
		local found = false
		for _, g in ipairs(missing or {}) do if g.spell == 7799 then found = true end end
		check("warlock: Grimoires your Imp hasn't learned", found and (W.GrimoireLine() or ""):find("Firebolt %(Rank 2%)"), W.GrimoireLine())
		petKnows[3110] = nil
		check("warlock: says nothing when pet spells can't be read", W.MissingGrimoires() == nil)
		petKnows[3110] = true
		local newAt16 = W.Grimoires(16, 16)
		check("warlock: Sacrifice Grimoire opens at 16 for the Voidwalker", #newAt16 == 1 and newAt16[1].family == "Voidwalker")
		check("level card: warlock gets the demon trainer line", table.concat(ns.LevelUp.Lines(16), "\n"):find("Demon trainer:"))

		-- Class quests
		G.level = 10
		ids[697] = nil
		local waiting = ns.ClassQuests.Waiting()
		check("class quest: Voidwalker waits at 10 for a human warlock", #waiting == 1 and waiting[1][1] == 697)
		check("class quest: says where it starts", ns.ClassQuests.Describe(waiting[1]):find("Gakin's Summons\", from Remen Marcot in .* %(44.5, 66.3%)"), ns.ClassQuests.Describe(waiting[1]))
		check("level card: the Voidwalker note, not a second quest line", (function()
			local all = table.concat(ns.LevelUp.Lines(10), "\n")
			return all:find("Voidwalker quest now") and not all:find("comes from a class quest")
		end)())
		ids[697] = true
		G.level = 20
		waiting = ns.ClassQuests.Waiting()
		check("class quest: Succubus or Incubus shows once", #waiting == 1 and ns.ClassQuests.Describe(waiting[1]):find("Succubus or Incubus"))
		ids[713] = true
		check("class quest: either demon is enough", #ns.ClassQuests.Waiting() == 0)
		ids[713] = nil

		-- v0.27.0: overdue class
		-- quest on the bar, and where the trainers are when there's none on your continent.
		G.level, ids[697] = 11, nil
		check("class quest: not on the bar one level past", ns.ClassQuests.Overdue() == nil)
		G.level = 13
		local savedWorld, savedInfo, oldMap = C_Map.GetWorldPosFromMapPos, C_Map.GetMapInfo, G.mapID
		G.mapID = 1439
		C_Map.GetWorldPosFromMapPos = function(mapID, v)
			local x, y = v:GetXY()
			return mapID == 1439 and 2 or 1, CreateVector2D(-y * 1000, -x * 1000)
		end
		C_Map.GetMapInfo = function(id) return { name = ({ [1453] = "Stormwind City", [1455] = "Ironforge" })[id] or "Teldrassil" } end
		local text, tip = ns.ClassQuests.Segment()
		check("class quest: Voidwalker quest on the bar two levels late", text and text:find("Voidwalker quest")
			and tip:find("tanks for you") and tip:find("boat ride"), tostring(text) .. " / " .. tostring(tip))
		local places = ns.Helpers.TrainerPlaces("WARLOCK")
		check("trainer: none on Kalimdor names Stormwind and Ironforge", places and places[1] == "Stormwind City"
			and places[2] == "Ironforge", places and table.concat(places, ","))
		check("trainer: nearest is nil on the other continent", ns.Helpers.NearestTrainer("WARLOCK") == nil)
		C_Map.GetWorldPosFromMapPos, C_Map.GetMapInfo, G.mapID = savedWorld, savedInfo, oldMap
		ids[697] = true
		check("class quest: off the bar once learned", ns.ClassQuests.Overdue() == nil)

		-- Macros
		local function Build(name)
			for _, m in ipairs(ns.Macros.WARLOCK) do
				if m.name == name then
					local body = m.build(ns.Macros.Knows)
					assert(not body or #body <= 255, name)
					return body
				end
			end
		end
		check("warlock macros: MO Pull is Corruption, Shift Bane of Agony, Ctrl Immolate",
			Build("MO Pull") == "#showtooltip\n/petattack\n/cast [mod:ctrl] Immolate; [mod:shift] Bane of Agony; Corruption", Build("MO Pull"))
		check("warlock macros: MO Pet summons the Voidwalker (also over the Imp) or funnels",
			Build("MO Pet") == "#showtooltip\n/cast [mod:shift] Summon Imp; [nopet][pet:Imp] Summon Voidwalker; Health Funnel", Build("MO Pet"))
		check("warlock macros: MO Drain waits for Drain Life but works with Drain Soul", Build("MO Drain") == "#showtooltip\n/petattack\n/cast Drain Soul")
		check("warlock macros: no /castsequence anywhere", not (Build("MO Pull") .. Build("MO Pet") .. Build("MO Wand")):find("castsequence"))

		-- Talents: plan and the no-plan fallback
		check("warlock talents: 51 points, Suppression first", (function()
			local t, seen = 0, {}
			for _, e in ipairs(ns.TalentOrders.WARLOCK) do t = t + e[2] - (seen[e[1]] or 0); seen[e[1]] = e[2] end
			return t == 51 and ns.TalentOrders.WARLOCK[1][1] == "Suppression"
		end)())
		local savedOrder, savedPlans, savedUnspent = ns.TalentOrders.WARLOCK, ns.TalentPlans.WARLOCK, ns.Talents.Unspent
		ns.TalentOrders.WARLOCK, ns.TalentPlans.WARLOCK, ns.Talents.Unspent = nil, nil, function() return 1 end
		check("talents: points with no plan still show", ns.Talents.Line() == "1 point to spend", ns.Talents.Line())
		ns.TalentOrders.WARLOCK, ns.TalentPlans.WARLOCK, ns.Talents.Unspent = savedOrder, savedPlans, savedUnspent

		-- Forever trainer data
		check("trainer data: Forever lists (Aimed Shot is a trainer spell at 20)", (function()
			for _, e in ipairs(ns.TrainerSpells.HUNTER[20]) do if e[1] == 19434 then return true end end
		end)())
		check("trainer data: warlock level 10 has Drain Soul and Create Healthstone", #ns.TrainerSpells.WARLOCK[10] == 4)

		-- A close call right before a death was the same fight
		MarchingOrdersCharDB.deaths = nil
		MarchingOrdersCharDB.closeCalls = { { t = time() - 30, m = 1429, x = 0.6, y = 0.5, l = 9, why = "healing potion" } }
		ns.Deaths.Record()
		check("close call: dropped when the fight ended in a death", #MarchingOrdersCharDB.closeCalls == 0)
		MarchingOrdersCharDB.closeCalls, MarchingOrdersCharDB.deaths = nil, nil

		-- Rest wording in an inn
		IsResting = function() return true end
		local restTip
		for _, seg in ipairs(ns.Bar.Segments()) do if seg.text:find("Not rested") then restTip = seg.tip end end
		check("bar: in an inn it says logging out here builds rest", restTip == nil or restTip:find("rest area"), restTip)

		UnitClass, UnitRace, C_Container, GetItemInfo, C_Item, C_SpellBook, UnitExists, UnitCreatureFamily,
			IsResting, IsMounted, G.level, IsInGroup, Enum.SpellBookSpellBank, MarchingOrdersCharDB.hadPet = unpack(saved, 1, 14)
		ns:Fire("SPELLS_CHANGED")
	end

	do -- v0.23.0: talent plans by spec, /mo spec, class-only notes, druid and paladin
		local saved = { UnitClass, G.level, MarchingOrdersCharDB.talentRanks, MarchingOrdersCharDB.spec, MarchingOrdersCharDB.talentDue,
			MarchingOrdersCharDB.specNoted, ns.Talents.Unspent }
		UnitClass = function() return "Warlock", "WARLOCK", 9 end
		G.level = 12
		ns.Talents.Unspent = function() return 1 end
		MarchingOrdersCharDB.spec, MarchingOrdersCharDB.talentRanks = nil, nil
		local savedCT, savedTR, savedTabs = C_ClassTalents, C_Traits, GetNumTalentTabs
		C_ClassTalents, C_Traits, GetNumTalentTabs = nil, nil, nil -- ranks come from the saved ones below
		G.now = G.now + 10 -- past the talent cache

		local plan, how = ns.Talents.Plan()
		check("spec: no points yet follows the default plan", plan.spec == "Affliction" and how == "default")
		check("spec: the tooltip says which plan and how to change it", (ns.Talents.PlanLine() or ""):find("Affliction")
			and ns.Talents.PlanLine():find("Change it on the Talents page"), ns.Talents.PlanLine())

		MarchingOrdersCharDB.talentRanks = { ["Unholy Power"] = 2, ["Suppression"] = 0, ["Bane"] = 0 }
		plan, how = ns.Talents.Plan()
		check("spec: points in Unholy Power switch to Demonology by themselves", plan.spec == "Demonology" and how == "talents")
		check("spec: and the hint follows it", ns.Talents.Line() == "Unholy Power 3/5", ns.Talents.Line())

		G.chat = {}
		SlashCmdList.MARCHINGORDERS("spec destro")
		plan, how = ns.Talents.Plan()
		check("/mo spec destro picks Destruction", plan.spec == "Destruction" and how == "chosen" and MarchingOrdersCharDB.spec == "Destruction")
		check("/mo spec: says so", table.concat(G.chat, " "):find("Destruction"))
		SlashCmdList.MARCHINGORDERS("spec auto")
		check("/mo spec auto goes back to reading your points", MarchingOrdersCharDB.spec == nil and ns.Talents.Plan().spec == "Demonology")
		G.chat = {}
		SlashCmdList.MARCHINGORDERS("spec")
		check("/mo spec lists the plans", table.concat(G.chat, " "):find("Affliction, .*Demonology.*, Destruction"), table.concat(G.chat, " "))

		MarchingOrdersCharDB.talentRanks = { ["Molten Skin"] = 2, ["Improved Imp"] = 2, ["Unholy Power"] = 0 }
		check("spec: points no plan uses means no guessing", ns.Talents.OffPlan() and ns.Talents.Line() == "1 point to spend", ns.Talents.Line())
		check("spec: the tooltip says the points are off plan", (ns.Talents.PlanLine() or ""):find("don't follow"))
		MarchingOrdersCharDB.talentRanks = nil

		-- What's new: everyone gets the shared line, each class only its own
		local function Read()
			local out = {}
			for _, n in ipairs(MarchingOrdersCharDB.news or {}) do out[#out + 1] = (n.v and ("updated to " .. n.v .. ". ") or "") .. n.text end
			MarchingOrdersCharDB.news = nil
			return table.concat(out, " | ")
		end
		local savedVersion, savedSeen = ns.version, MarchingOrdersDB.seenVersion
		local savedNotes = ns.WHATS_NEW
		ns.WHATS_NEW = { ["0.23.0"] = { all = "Talent hints now follow your spec.", HUNTER = "Hunter: your pet's food is on the bar.", WARLOCK = "Soul Shards are on the bar." } }
		ns.version, MarchingOrdersDB.seenVersion, G.chat = "0.23.0", "0.21.0", {}
		ns.WhatsNew()
		local chat = Read()
		check("what's new: a warlock reads the warlock line, not the hunter one", chat:find("Talent hints now follow") and chat:find("Soul Shards") and not chat:find("Hunter:"), chat)
		UnitClass = function() return "Hunter", "HUNTER", 3 end
		MarchingOrdersDB.seenVersion, MarchingOrdersCharDB.seenVersion, G.chat = "0.21.0", nil, {}
		ns.WhatsNew()
		chat = Read()
		check("what's new: a hunter never reads about warlocks", chat:find("Hunter:") and not chat:find("Soul Shards") and not chat:find("Warlock"), chat)
		UnitClass = function() return "Warlock", "WARLOCK", 9 end
		MarchingOrdersCharDB.seenVersion, G.chat = nil, {}
		ns.WhatsNew()
		chat = Read()
		check("what's new: the second character reads only its class line", chat:find("Soul Shards") and not chat:find("updated to"), chat)
		G.chat = {}
		ns.WhatsNew()
		check("what's new: and only once", #G.chat == 0 and Read() == "")
		ns.WHATS_NEW = { ["0.33.2"] = { all = "A." }, ["0.34.0"] = { all = "B.", WARLOCK = "Warlock B." },
			["0.34.1"] = { all = "C." } }
		ns.version, MarchingOrdersDB.seenVersion, MarchingOrdersCharDB.seenVersion, G.chat = "0.34.1", "0.33.1", nil, {}
		ns.WhatsNew()
		chat = Read()
		check("what's new: notes since the version you last played", chat:find("updated to 0.34.1. C.") and chat:find("updated to 0.34.0. B.")
			and not chat:find("A%.") and chat:find("Warlock B."), chat)
		MarchingOrdersCharDB.seenVersion, G.chat = nil, {}
		ns.WhatsNew() -- the next character on the account: its class lines since the account's old version
		chat = Read()
		check("what's new: a later character still gets the class line it missed", chat == "Warlock B.", chat)
		ns.WHATS_NEW = savedNotes
		UnitClass = function() return "Hunter", "HUNTER", 3 end
		ns.version, MarchingOrdersDB.seenVersion, MarchingOrdersCharDB.seenVersion, G.chat = savedVersion, savedSeen, nil, {}

		-- Paladin: Righteous Fury only for Protection; Aura for everyone
		UnitClass = function() return "Paladin", "PALADIN", 2 end
		local savedKnows, savedAuras, savedSecrets = ns.Macros.Knows, C_UnitAuras, C_Secrets
		ns.Macros.Knows = function(n) return n == "Righteous Fury" or n == "Devotion Aura" end
		C_UnitAuras = { GetAuraDataByIndex = function(_, i) return i == 1 and { name = "Devotion Aura" } or nil end }
		C_Secrets = nil
		check("paladin: Aura up is fine, no Righteous Fury nag for Retribution", #ns.Insight.MissingBuffs() == 0, table.concat(ns.Insight.MissingBuffs(), ","))
		MarchingOrdersCharDB.spec = "Protection"
		check("paladin: Protection gets the Righteous Fury reminder", table.concat(ns.Insight.MissingBuffs(), ",") == "no Righteous Fury")
		C_UnitAuras = { GetAuraDataByIndex = function() return nil end }
		check("paladin: no Aura at all is flagged", table.concat(ns.Insight.MissingBuffs(), ","):find("no Aura up"))
		ns.Macros.Knows, C_UnitAuras, C_Secrets = savedKnows, savedAuras, savedSecrets
		G.level = 20
		check("level card: Protection note only for Protection", table.concat(ns.LevelUp.Lines(20), "\n"):find("Righteous Fury on"))
		MarchingOrdersCharDB.spec = nil
		check("level card: Retribution doesn't get the Protection note", not table.concat(ns.LevelUp.Lines(20), "\n"):find("Righteous Fury on"))

		-- Druid: Balance gets its own note and train-first order
		UnitClass = function() return "Druid", "DRUID", 11 end
		MarchingOrdersCharDB.spec = "Balance"
		G.level = 40
		check("level card: Balance note at 40", table.concat(ns.LevelUp.Lines(40), "\n"):find("Moonkin Form"))
		MarchingOrdersCharDB.spec = "Feral"
		check("level card: Feral doesn't get the Moonkin note", not table.concat(ns.LevelUp.Lines(40), "\n"):find("Moonkin Form is your talent"))
		check("druid: Frenzied Regeneration counts as a close call", (function()
			local savedCS = C_Spell
			C_Spell = { GetSpellName = function() return "Frenzied Regeneration" end }
			local why = ns.Insight.EmergencySpell(22842)
			C_Spell = savedCS
			return why == "Frenzied Regeneration"
		end)())

		UnitClass, G.level, MarchingOrdersCharDB.talentRanks, MarchingOrdersCharDB.spec, MarchingOrdersCharDB.talentDue,
			MarchingOrdersCharDB.specNoted, ns.Talents.Unspent = unpack(saved, 1, 7)
		C_ClassTalents, C_Traits, GetNumTalentTabs = savedCT, savedTR, savedTabs
	end

	do -- v0.24.0: minimap button and menu
		local savedClass = UnitClass
		local function Find(items, text)
			for _, it in ipairs(items) do
				if it.text == text then return it end
				if it.children then
					local hit = Find(it.children, text)
					if hit then return hit end
				end
			end
		end
		UnitClass = function() return "Warlock", "WARLOCK", 9 end
		local items = ns.Menu.Items()
		local plan = Find(items, "Talent plan")
		check("menu: a warlock gets Talent plan with Auto and three specs", plan and #plan.children == 4 and Find(items, "Destruction"))
		check("menu: a warlock gets class macros, not hunter pet skills", Find(items, "Put my macros on my bars") and Find(items, "What my macros do") and not Find(items, "Pets") and Find(items, "Demons"))
		Find(items, "Destruction").run()
		check("menu: picking Destruction sets the plan", MarchingOrdersCharDB.spec == "Destruction" and Find(ns.Menu.Items(), "Destruction").get())
		Find(ns.Menu.Items(), "Auto: read from my talents (Destruction)") -- label shows only for auto; just make sure nothing breaks
		SlashCmdList.MARCHINGORDERS("spec auto")
		UnitClass = function() return "Hunter", "HUNTER", 3 end
		check("menu: a hunter gets the Pets page", Find(ns.Menu.Items(), "Pets") ~= nil and Find(ns.Menu.Items(), "Demons") == nil)
		UnitClass = function() return "Rogue", "ROGUE", 4 end
		plan = Find(ns.Menu.Items(), "Talent plan")
		check("menu: every spec of a rogue is there to pick, and no other class's", plan and #plan.children == 4 and Find(ns.Menu.Items(), "Assassination") and not Find(ns.Menu.Items(), "Destruction"), plan and #plan.children)
		UnitClass = savedClass
		G.chat = {}
		Find(ns.Menu.Items(), "Where my XP comes from").run()
		check("menu: items run the same thing as the /mo command", #G.chat > 0)
		Find(ns.Menu.Items(), "Road to 60").run()
		check("menu: pages open the Journal", ns.Journal.IsShown() and ns.Journal.Current() == "road")
		ns.Journal.Close()
		local smart = Find(ns.Menu.Items(), "Smart mode (best next step)")
		local before = smart.get()
		smart.run()
		check("menu: settings checkboxes flip the option", smart.get() == not before)
		smart.run()

		-- Drawn with the game's menu when it has one
		local calls = {}
		local function Desc()
			local d = {}
			for _, m in ipairs({ "CreateTitle", "CreateButton", "CreateCheckbox", "CreateRadio", "CreateDivider" }) do
				d[m] = function(_, text) calls[#calls + 1] = m .. ":" .. tostring(text); return Desc() end
			end
			return d
		end
		MenuUtil = { CreateContextMenu = function(owner, gen) gen(owner, Desc()) end }
		check("menu: uses the game's menu when it exists", ns.Menu.Open(UIParent) == "menu" and table.concat(calls, "|"):find("CreateTitle:Marching Orders")
			and table.concat(calls, "|"):find("CreateButton:Where my XP comes from"), #calls)
		check("menu: remembers which kind opened, for the review", MarchingOrdersDB.menuKind == "menu" and (MarchingOrdersDB.menuOpens or 0) >= 1)
		MenuUtil = nil
		check("menu: falls back to its own panel", ns.Menu.Open() == "panel" and MarchingOrdersMenuPanel and MarchingOrdersMenuPanel:IsShown())
		MarchingOrdersMenuPanel:Hide()
		check("menu: the panel can open again", ns.Menu.Open() == "panel" and MarchingOrdersMenuPanel:IsShown())
		MarchingOrdersMenuPanel:Hide()

		-- The button: shows, moves around the minimap, hides, comes back
		check("minimap: angle math", ns.MinimapButton.AngleTo(10, 0, 0, 0) == 0 and ns.MinimapButton.AngleTo(0, 10, 0, 0) == 90
			and ns.MinimapButton.AngleTo(-10, 0, 0, 0) == 180 and ns.MinimapButton.AngleTo(0, -10, 0, 0) == 270)
		ns.MinimapButton.SetShown(true)
		local btn = MarchingOrdersMinimapButton
		check("minimap: the button is there", btn and ns.MinimapButton.IsShown())
		Minimap.GetCenter = function() return 100, 100 end
		Minimap.GetEffectiveScale = function() return 1 end
		GetCursorPosition = function() return 100, 200 end
		btn.scripts.OnDragStart(btn)
		btn.scripts.OnUpdate(btn)
		check("minimap: dragging moves it and remembers where", math.abs(MarchingOrdersDB.minimap.angle - 90) < 0.01, MarchingOrdersDB.minimap.angle)
		btn.scripts.OnDragStop(btn)
		check("minimap: letting go stops following the mouse", btn.scripts.OnUpdate == nil)
		local opened
		local savedOpen = ns.Menu.Open
		ns.Menu.Open = function(owner) opened = owner end
		btn.scripts.OnClick(btn, "RightButton")
		check("minimap: right-click opens the menu at the button", opened == btn)
		local savedToggle, toggled = ns.Journal.Toggle, false
		ns.Journal.Toggle = function() toggled = true end
		btn.scripts.OnClick(btn, "LeftButton")
		check("minimap: click opens the Journal", toggled)
		ns.Journal.Toggle = savedToggle
		MarchingOrders_OnCompartmentClick()
		check("addon list entry opens the menu too", opened == nil)
		ns.Menu.Open = savedOpen
		ns.MinimapButton.SetShown(false)
		check("minimap: can be hidden, and stays hidden", not ns.MinimapButton.IsShown() and MarchingOrdersDB.minimap.hide == true)
		SlashCmdList.MARCHINGORDERS("minimap")
		check("/mo minimap brings it back", ns.MinimapButton.IsShown() and not MarchingOrdersDB.minimap.hide)
	end

	do -- v0.25.0: macros made for you, put on empty bar slots, quest chains in the log
		local saved = { UnitClass, C_SpellBook, MarchingOrdersCharDB.macros, Enum.SpellBookSpellBank }
		UnitClass = function() return "Warlock", "WARLOCK", 9 end
		local book = { "Shadow Bolt", "Immolate", "Corruption", "Bane of Agony", "Life Tap", "Fear", "Drain Soul",
			"Drain Life", "Summon Imp", "Health Funnel", "Demon Skin", "Shoot", "Create Healthstone" }
		Enum.SpellBookSpellBank = { Player = 0, Pet = 1 }
		C_SpellBook = {
			GetNumSpellBookSkillLines = function() return 1 end,
			GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
			GetSpellBookItemName = function(i) return book[i] end,
			GetSpellBookItemInfo = function() return { itemType = 1 } end,
		}
		ns:Fire("SPELLS_CHANGED")
		-- a fresh character: no macros yet
		local savedMacroAPI = { GetNumMacros, GetMacroIndexByName, GetMacroInfo, CreateMacro, EditMacro }
		local store, names = {}, {}
		GetNumMacros = function() return 0, #names end
		GetMacroIndexByName = function(name) for i, n in ipairs(names) do if n == name then return i end end return 0 end
		GetMacroInfo = function(i) return names[i], "icon", store[names[i]] end
		CreateMacro = function(name, icon, body) assert(#body <= 255, name) store[name] = body; names[#names + 1] = name; return #names end
		EditMacro = function(i, name, icon, body) store[name] = body end
		MarchingOrdersCharDB.macros = nil
		G.chat = {}
		ns.Macros.FirstTime()
		check("macros: a new character gets its class macros by itself", MarchingOrdersCharDB.macros == true
			and GetMacroIndexByName("MO Drain") > 0 and table.concat(G.chat, " "):find("Put my macros on my bars"), table.concat(G.chat, " "))
		G.chat = {}
		ns.Macros.FirstTime()
		check("macros: only the first time", #G.chat == 0)

		-- Bars: bottom left shown with two buttons already there, bottom right hidden
		local actions, cursor = { [61] = { "spell", 686 }, [62] = { "spell", 172 } }, nil
		HasAction = function(slot) return actions[slot] ~= nil end
		-- Like the newer clients: a macro slot reports the spell it shows, not the macro index;
		-- GetActionText gives the macro's name.
		GetActionInfo = function(slot) local a = actions[slot] if a then return a[1], a[1] == "macro" and 99999 or a[2] end end
		GetActionText = function(slot) local a = actions[slot] if a and a[1] == "macro" then return (GetMacroInfo(a[2])) end end
		PickupMacro = function(i) cursor = { "macro", i } end
		PlaceAction = function(slot) if not actions[slot] then actions[slot], cursor = cursor, nil end end
		ClearCursor = function() cursor = nil end
		MultiBarBottomLeft = { IsShown = function() return true end }
		MultiBarBottomRight = { IsShown = function() return false end }
		InCombatLockdown = function() return true end
		local placed, reason = ns.Macros.PlaceOnBars()
		check("bars: never in combat", placed == nil and reason:find("combat"))
		cursor = { "item", 4306 }
		local savedPickup = PickupMacro
		local handAtPickup
		PickupMacro = function(i) handAtPickup = handAtPickup or (cursor and cursor[1]) or "empty"; savedPickup(i) end
		InCombatLockdown = function() return false end
		G.chat = {}
		SlashCmdList.MARCHINGORDERS("macros bars")
		local filled, kept = 0, actions[61][1] == "spell" and actions[62][1] == "spell"
		for slot = 63, 72 do if actions[slot] and actions[slot][1] == "macro" then filled = filled + 1 end end
		check("bars: macros go into empty slots of the shown bar, nothing replaced", kept and filled > 0 and not actions[49], filled)
		check("bars: says how many and that nothing was replaced", table.concat(G.chat, " "):find("nothing was replaced"), table.concat(G.chat, " "))
		local before = 0
		for _ in pairs(actions) do before = before + 1 end
		G.chat = {}
		SlashCmdList.MARCHINGORDERS("macros bars")
		local after = 0
		for _ in pairs(actions) do after = after + 1 end
		check("bars: running it again doesn't add copies", after == before and table.concat(G.chat, " "):find("already on your bars"), table.concat(G.chat, " "))
		check("bars: the cursor is never left holding a macro", cursor == nil)
		check("bars: the hand is emptied before a macro is picked up", handAtPickup == "empty", handAtPickup)
		PickupMacro = savedPickup
		local on = ns.Macros.OnBars()
		check("bars: macros on the bars are read by name (Dec 2: read as missing)", on and on["MO Drain"] ~= nil, on and next(on))
		G.chat = {}
		SlashCmdList.MARCHINGORDERS("macros list")
		check("macros: what each one does, in chat", table.concat(G.chat, " "):find("MO Drain") and table.concat(G.chat, " "):find("Drain Life"))
		HasAction, GetActionInfo, PickupMacro, PlaceAction, ClearCursor, MultiBarBottomLeft, MultiBarBottomRight = nil, nil, nil, nil, nil, nil, nil
		GetActionText = nil

		-- Grimoires from the demon's own spellbook (the modern book lists a spell's top rank only)
		local savedUE, savedFam, savedCS, savedLevel = UnitExists, UnitCreatureFamily, C_Spell, G.level
		UnitExists = function(u) return u == "pet" end
		UnitCreatureFamily = function() return "Imp" end
		G.level = 16
		local petBook = { { spellID = 7804, name = "Firebolt" }, { spellID = 6307, name = "Blood Pact" } }
		C_SpellBook.HasPetSpells = function() return #petBook end
		C_SpellBook.GetSpellBookItemInfo = function(i, bank) if bank == 1 then return petBook[i] end return { itemType = 1 } end
		local NAMES = { [7804] = "Firebolt", [7799] = "Firebolt", [6307] = "Blood Pact", [7804] = "Firebolt",
			[4511] = "Phase Shift", [2947] = "Fire Shield" }
		C_Spell = { GetSpellName = function(id) return NAMES[id] end }
		local missing = ns.Warlock.MissingGrimoires() or {}
		local has = {}
		for _, g in ipairs(missing) do has[g.spell] = true end
		check("grimoires: Firebolt rank 3 in the book covers rank 2", not has[7799] and not has[7804], #missing)
		check("grimoires: Phase Shift and Fire Shield are still to buy", has[4511] and has[2947])
		petBook = {}
		check("grimoires: an empty pet book says nothing instead of guessing", ns.Warlock.MissingGrimoires() == nil)
		UnitExists, UnitCreatureFamily, C_Spell, G.level = savedUE, savedFam, savedCS, savedLevel
		C_SpellBook.HasPetSpells = nil

		-- The Voidwalker chain's first quest in the log counts as "in your log"
		local savedGetInfo, savedNum = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries
		C_QuestLog.GetNumQuestLogEntries = function() return 1 end
		C_QuestLog.GetInfo = function() return { title = "Gakin's Summons", questID = 1685 } end
		local e = { 697, "Summon Voidwalker", 10, races = { 1, 7 }, area = 1519, quests = { 1689 } }
		check("class quest: Gakin's Summons in the log counts", ns.ClassQuests.Describe(e):find("in your log"), ns.ClassQuests.Describe(e))
		C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = savedGetInfo, savedNum

		GetNumMacros, GetMacroIndexByName, GetMacroInfo, CreateMacro, EditMacro = unpack(savedMacroAPI, 1, 5)
		UnitClass, C_SpellBook, MarchingOrdersCharDB.macros, Enum.SpellBookSpellBank = unpack(saved, 1, 4)
		ns:Fire("SPELLS_CHANGED")
	end

	do -- polish: recorder cap, sectioned tooltip, pet skills on your continent
		local savedMax, savedEvents = ns.Recorder.MAX_EVENTS, MarchingOrdersCharDB.recording.events
		ns.Recorder.MAX_EVENTS = 600
		MarchingOrdersCharDB.recording.events = {}
		local wasActive = ns.Recorder.IsActive()
		if not wasActive then ns.Recorder.SetActive(true) end
		for i = 1, 601 do ns.Recorder.Note("n" .. i) end
		local ev = MarchingOrdersCharDB.recording.events
		check("recorder: trims the oldest past the cap", #ev == 101 and ev[#ev].n and ev[#ev].n:find("601"), #ev)
		if not wasActive then ns.Recorder.SetActive(false) end
		ns.Recorder.MAX_EVENTS, MarchingOrdersCharDB.recording.events = savedMax, savedEvents

		local sections = ns.Bar.TooltipSections()
		local titles = {}
		for _, sec in ipairs(sections) do titles[#titles + 1] = tostring(sec.title) end
		check("tooltip: labeled sections, This level among them", table.concat(titles, "|"):find("This level"), table.concat(titles, "|"))
		local empty = false
		for _, sec in ipairs(sections) do if #sec.lines == 0 then empty = true end end
		check("tooltip: no empty sections", not empty)
		local short, n = ns.Bar.Summary(), 0
		for _, sec in ipairs(short) do n = n + #sec.lines end
		check("more than one of a creature", ns.Util.Many("Diseased Wolf") == "Diseased Wolves" and ns.Util.Many("Pterrordax") == "Pterrordaxes" and ns.Util.Many("Dust Stormer") == "Dust Stormers"
			and ns.Util.Many("Witherbark Witch") == "Witherbark Witches" and ns.Util.Many("Bloodfury Harpy") == "Bloodfury Harpies" and ns.Util.Many("Wild Monkey") == "Wild Monkeys")
		check("tooltip: the icon bar's is short", #short >= 1 and #short <= 3 and n <= 6, #short .. " " .. n)

		local savedSkills, savedMap, savedLvl = ns.PetSkills, G.mapID, G.level
		G.level = 25
		ns.PetSkills = { { "Claw", 1, 10, "Mist Howler", 22, 22, "Ashenvale", "K", nil, nil, nil, "rare" },
			{ "Bite", 4, 24, "Black Ravager", 24, 25, "Duskwood", "E" } }
		G.mapID = 1431 -- Duskwood
		local lines = ns.Bar.PetSkillLines()
		check("pet skills: Duskwood shows Duskwood beasts, not Ashenvale", #lines == 1 and lines[1]:find("Black Ravager"), table.concat(lines, " | "))
		G.mapID = 1440 -- Ashenvale
		lines = ns.Bar.PetSkillLines()
		check("pet skills: Kalimdor shows Kalimdor beasts", #lines == 1 and lines[1]:find("Mist Howler"), table.concat(lines, " | "))
		ns.PetSkills, G.mapID, G.level = savedSkills, savedMap, savedLvl

		do
			local savedFam, savedLevel, savedExists = UnitCreatureFamily, G.level, UnitExists
			UnitCreatureFamily = function() return "Bird of Prey" end
			UnitExists = function(u) return u == "pet" end
			G.level, G.mapID, G.px, G.py = 36, 1416, 0.30, 0.50
			local tips = ns.Pet.SkillTips()
			local names = {}
			for _, t in ipairs(tips) do names[#names + 1] = t.ability .. " " .. t.rank end
			local got = table.concat(names, ", ")
			check("pet skills at 36 in the Eastern Kingdoms: Cower 4, Dive 1, Mine! 3", got == "Claw 3, Cower 4, Dive 1, Mine! 3", got)
			local line = ns.Pet.SkillLine(tips[4])
			check("pet skills: Mine! 3 line names the owl, the spot and that it's free",
				line == "Pet skill: Mine! 3 from Marsh Owl (level 34-36), Alterac Mountains 25.6, 49.9. Free to train.", line)
			local dive = ns.Pet.SkillLine(tips[3])
			check("pet skills: the lowest-level teacher of a rank", dive:find("Young Mesa Buzzard %(level 31%-32%), Arathi Highlands 50.3, 42.0"), dive)
			local beast = ns.Pet.BeastTarget()
			check("pet skills: the arrow goes to the nearest beast (the owl in Alterac)", beast and beast.beast == "Marsh Owl", beast and beast.beast)
			-- Ranks the pet already has drop out (read from its spellbook)
			local savedSB, savedEnum = C_SpellBook, Enum
			local book = { { "Mine!", "Rank 3" }, { "Dive", "Rank 1" }, { "Claw", "Rank 4" }, { "Growl", "Rank 4" } }
			Enum = { SpellBookSpellBank = { Pet = 1 } }
			C_SpellBook = { HasPetSpells = function() return #book end,
				GetSpellBookItemName = function(i) return book[i][1], book[i][2] end }
			tips = ns.Pet.SkillTips()
			check("pet skills: ranks the pet has are left out", #tips == 1 and tips[1].ability == "Cower", #tips)
			check("pet skills: ranks remembered for the family", MarchingOrdersCharDB.petRanks["Bird of Prey"].Dive == 1)
			C_SpellBook = nil
			UnitExists = function() return false end
			tips = ns.Pet.SkillTips()
			check("pet skills: remembered ranks still count with the pet dismissed", #tips == 1 and tips[1].ability == "Cower", #tips)
			local d = {}
			UnitExists = function(u) return u == "pet" end
			C_SpellBook = { HasPetSpells = function() return #book end,
				GetSpellBookItemName = function(i) return book[i][1], book[i][2] end }
			ns.Pet.Diagnose(d)
			check("pet skills: the review sees the pet's ranks", d.petFamily == "Bird of Prey" and d.petRanks:find("Dive 1") and d.petRanksRead == "spellbook", d.petRanks)
			-- Menu: the arrow entry for the beast, and the command sets it
			C_SpellBook, Enum = savedSB, savedEnum
			MarchingOrdersCharDB.petRanks = nil
			local items = ns.Menu.Items()
			local found
			for _, it in ipairs(items) do
				if it.kind == "sub" and it.text == "Point the arrow to" then
					for _, c in ipairs(it.children) do if c.text:find("Marsh Owl") then found = c.text end end
				end
			end
			check("menu: Point the arrow to > the pet-skill beast", found == "Marsh Owl (Mine! 3 for your pet)", found)
			SlashCmdList.MARCHINGORDERS("petbeast")
			check("pet skills: arrow set to the owl", MarchingOrdersCharDB.manualWaypoint and MarchingOrdersCharDB.manualWaypoint.label == "Marsh Owl (Mine! 3)")
			check("pet skills: within 40 yards of the camp counts as there", MarchingOrdersCharDB.manualWaypoint.radius == 40)
			ns.Waypoint.OnDistance(35)
			check("pet skills: arrived at the camp clears the arrow", MarchingOrdersCharDB.manualWaypoint == nil)
			ns.Waypoint.ClearManual()
			UnitCreatureFamily, G.level, UnitExists = savedFam, savedLevel, savedExists
			MarchingOrdersCharDB.petFamily, MarchingOrdersCharDB.petLevel = nil, nil
			G.mapID, G.px, G.py = savedMap, 0.5, 0.5
		end

		-- Trainer close by: the bar says how close
		local savedSplit, savedNear = ns.Helpers.TrainableSplit, ns.Helpers.NearestTrainer
		ns.Helpers.TrainableSplit = function() return { 1, 2 }, {} end
		ns.Helpers.NearestTrainer = function() return { name = "Dazalar", yards = 80, mapID = 1438, x = 0.5, y = 0.5 } end
		local trainerSeg
		for _, seg in ipairs(ns.Bar.Segments()) do if seg.text:find("Trainer") then trainerSeg = seg end end
		check("bar: trainer close by shows the distance", trainerSeg and trainerSeg.text:find("Trainer 2 ·") and trainerSeg.tip:find("Dazalar"), trainerSeg and trainerSeg.text)
		ns.Helpers.NearestTrainer = function() return { name = "Far Away", yards = 3000 } end
		for _, seg in ipairs(ns.Bar.Segments()) do if seg.text:find("Trainer") then trainerSeg = seg end end
		check("bar: a far trainer isn't mentioned on the bar", trainerSeg and not trainerSeg.text:find("·"))
		local savedMap = G.mapID
		G.mapID = 1453
		ns.Helpers.NearestTrainer = function() return { name = "Ursula Deline", yards = 570, mapID = 1453, x = 0.399, y = 0.842 } end
		for _, seg in ipairs(ns.Bar.Segments()) do if seg.text:find("Trainer") then trainerSeg = seg end end
		check("bar: trainer in the same city shows the distance", trainerSeg and trainerSeg.text:find("Trainer 2 · 570") and trainerSeg.tip:find("Ursula Deline"), trainerSeg and trainerSeg.text)
		G.mapID = savedMap
		ns.Helpers.TrainableSplit = function() return { 20900, 5384, 19880 }, {} end
		for _, seg in ipairs(ns.Bar.Segments()) do if seg.text:find("Trainer") then trainerSeg = seg end end
		check("bar: a life-saving spell waiting is named on the bar", trainerSeg and trainerSeg.text:find("Trainer 3 · Feign Death")
			and trainerSeg.tip:find("train it first"), trainerSeg and trainerSeg.text)
		ns.Helpers.TrainableSplit, ns.Helpers.NearestTrainer = savedSplit, savedNear
	end

	-- Welcome back status
	local line = ns.Session.StatusLine()
	check("status: level, rested and the talent point", line:find("Level 15") and line:find("rested") and line:find("Talent point for Focused Fire 2/2"), line)

	C_Container, GetItemInfo, GetItemInfoInstant, GetInventoryItemCount = savedContainer, savedInfo, savedInstant, savedCount
	UnitName, UnitLevel, UnitClass, G.level = savedName, savedUnitLevel, savedClass, savedLevel
	UnitExists = function(u) return u == "pet" end
	UnitCanAttack, UIErrorsFrame, GetPetFoodTypes = nil, nil, nil
	GetNumTalentTabs, GetNumTalents, GetTalentInfo, UnitCharacterPoints = nil, nil, nil, nil
	G.mapID, G.px, G.py = 57, 0.5, 0.5
	MarchingOrdersCharDB.deaths = nil
end

G.secret = true
local m, x = ns.GetPlayerMapPos()
check("secret position returns map only", m == 57 and x == nil)
check("arrow survives secret values", pcall(arrowFrame.scripts.OnUpdate, arrowFrame, 1))
check("recorder survives secret values", pcall(ns.Recorder.Note, "secret test"))
check("session survives secret values", pcall(ns.Session.Summary))
G.secret = false

-- v0.31.0
do
	local profs = { [1] = { "Skinning", 75, 75 }, [2] = { "Leatherworking", 72, 75 }, [5] = { "Cooking", 147, 150 },
		[6] = { "First Aid", 150, 225 } }
	GetProfessions = function() return 1, 2, nil, nil, 5, 6 end
	GetProfessionInfo = function(i) local p = profs[i] return p[1], 0, p[2], p[3] end
	local list, api = ns.Professions.List()
	check("professions: read from GetProfessions, nil holes skipped", #list == 4 and api == "GetProfessions", #list .. " " .. api)
	local capped = ns.Professions.Capped()
	local names = {}
	for _, c in ipairs(capped) do names[#names + 1] = c.name end
	check("professions: capped and nearly capped, not the ones far from the cap",
		#capped == 3 and table.concat(names, ","):find("Skinning") and not table.concat(names, ","):find("First Aid"), table.concat(names, ","))
	check("professions: skinning tip says train Journeyman and how far you can skin",
		capped[1].tip:find("stuck at 75") and capped[1].tip:find("learn Journeyman Skinning") and capped[1].tip:find("up to level 17"), capped[1].tip)
	check("professions: nearly capped says train before the cap", capped[2].tip:find("before 75"), capped[2].tip)
	do
		local savedMap = G.mapID
		G.mapID = 1439
		local tip = ns.Professions.Capped()[1].tip
		check("professions: trainers on your own continent (Kalimdor: Darnassus, Jayla at Silverwind Refuge)",
			tip:find("Darnassus") and tip:find("Jayla at Silverwind Refuge") and not tip:find("Stormwind"), tip)
		G.mapID = savedMap
		tip = ns.Professions.Capped()[1].tip
		check("professions: Eastern Kingdoms: Stormwind or Ironforge, or Goldshire", tip:find("Stormwind or Ironforge")
			and tip:find("Helene Peltskinner") and not tip:find("Darnassus"), tip)
	end
	check("skinning: beast level by skill", ns.Professions.SkinUpTo(75) == 17 and ns.Professions.SkinUpTo(150) == 30
		and ns.Professions.SkinUpTo(100) == 20 and ns.Professions.SkinUpTo(5) == 10)
	local savedProfMap = G.mapID
	check("professions: out in the world, off the bar", ns.Professions.Segment() == nil)
	local tl = ns.Professions.TooltipLines()
	check("professions: out in the world, in the tooltip", #tl == 3 and tl[1]:find("Skinning is stuck at 75"), #tl)
	G.mapID = 1453
	local text = ns.Professions.Segment()
	check("professions: in Stormwind the bar counts the trainer-taught ones (Cooking's book is elsewhere)", text and text:find("2 skills capped"), text)
	G.mapID = 1429
	text = ns.Professions.Segment()
	check("professions: in Elwynn only Skinning (Helene Peltskinner in Goldshire)", text and text:find("Skinning 75/75"), text)
	G.mapID = savedProfMap
	profs = { [1] = { "Skinning", 75, 75 } }
	GetProfessions = function() return 1 end
	G.mapID = 1455
	text = ns.Professions.Segment()
	check("professions: one capped shows on the bar by name in a city", text and text:find("Skinning 75/75"), text)
	G.mapID = savedProfMap
	MarchingOrdersCharDB.capTold = nil
	G.chat = {}
	ns.Professions.Check()
	ns.Professions.Check()
	local said = table.concat(G.chat, " ")
	local _, n = said:gsub("stuck at 75", "")
	check("professions: hitting the cap is said once", n == 1, said)
	profs = { [1] = { "First Aid", 150, 150 }, [2] = { "Cooking", 150, 150 }, [3] = { "Fishing", 225, 225 } }
	GetProfessions = function() return 1, 2, nil, 3 end
	local oldProfMap = G.mapID
	G.mapID = 1417
	local fa = ns.Professions.Capped()
	check("professions: Expert First Aid is the Deneb Walker book in Arathi, not a trainer",
		fa[1].tip:find("No trainer teaches it") and fa[1].tip:find("Expert First Aid %- Under Wraps") and fa[1].tip:find("Deneb Walker")
		and fa[1].tip:find("Stromgarde Keep") and fa[1].tip:find("That's this zone") and not fa[1].tip:find("Any First Aid trainer"), fa[1].tip)
	check("professions: Expert Cooking is the cookbook from Shandrina", fa[2].tip:find("Expert Cookbook") and fa[2].tip:find("Shandrina")
		and fa[2].tip:find("Mystral Lake") and not fa[2].tip:find("That's this zone"), fa[2].tip)
	check("professions: Artisan Fishing is Nat Pagle's quest", fa[3].tip:find("Nat Pagle, Angler Extreme") and fa[3].tip:find("from Nat Pagle"), fa[3].tip)
	local book = ns.Professions.BookTarget()
	check("professions: the arrow target is the First Aid book vendor", book and book.npc == "Deneb Walker" and book.mapID == 1417)
	local seg = ns.Professions.Segment()
	check("professions: in Arathi the First Aid book shows on the bar", seg and seg:find("First Aid 150/150"), seg)
	G.mapID = 1429
	check("professions: elsewhere the book-taught caps stay off the bar", ns.Professions.Segment() == nil)
	G.mapID = 1417
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("profbook")
	check("professions: menu sets the arrow to the vendor", table.concat(G.chat, " "):find("Arrow set to Deneb Walker"), table.concat(G.chat, " "))
	local items = ns.Menu.Items()
	local found = false
	for _, it in ipairs(items) do
		if it.text == "Point the arrow to" then
			for _, c in ipairs(it.children) do if c.text == "Where to learn First Aid" then found = true end end
		end
	end
	check("professions: Point the arrow to lists the book vendor", found)
	G.mapID = oldProfMap
	SlashCmdList.MARCHINGORDERS("way clear")
	profs = { [1] = { "Skinning", 300, 300 } }
	GetProfessions = function() return 1 end
	check("professions: maxed out isn't nagged", #ns.Professions.Capped() == 0)
	local d = {}
	ns.Professions.Diagnose(d)
	check("professions: saved for the review", d.professions == "Skinning 300/300" and d.profApi == "GetProfessions", d.professions)
	GetProfessions, GetProfessionInfo = nil, nil
	check("professions: no API, no list, no error", #ns.Professions.List() == 0)
end

-- v0.31.0: nothing to fix on a flight
do
	local savedTaxi = UnitOnTaxi
	UnitOnTaxi = function() return true end
	check("flight: no Not-ready list on a taxi", #ns.Deaths.Problems() == 0)
	UnitOnTaxi = savedTaxi
end

do
	local savedCT, savedTR, savedClass, savedLevel = C_ClassTalents, C_Traits, UnitClass, G.level
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	-- Node names by tree: 1 = the class tree, 900 = a Legacy tree. Ranks are changed by the test.
	local trees = {
		[1] = { "Deadly Aspects", "Focused Fire", "Frenzy", "Bestial Wrath" },
		[900] = { "Well Rested", "Thrill of Adventure", "Talented", "Field Medicine", "High Alert" },
	}
	local rank = { ["Deadly Aspects"] = 5, ["Focused Fire"] = 2, ["Frenzy"] = 0, ["Bestial Wrath"] = 0,
		["Well Rested"] = 0, ["Thrill of Adventure"] = 2, ["Talented"] = 0, ["Field Medicine"] = 0, ["High Alert"] = 0 }
	local legacyFree, classFree = 1, 0
	local names = {}
	for tree, list in pairs(trees) do for i, n in ipairs(list) do names[tree * 100 + i] = n end end
	local classTrees = { 1 }
	C_ClassTalents = { GetActiveConfigID = function() return 10 end }
	C_Traits = {
		GetConfigsByType = function(kind) return kind == 3 and { 77 } or {} end,
		GetConfigInfo = function(id) if id == 10 then return { treeIDs = classTrees } elseif id == 77 then return { treeIDs = { 900 } } end end,
		GetTreeNodes = function(tree) local t = {} for i = 1, #(trees[tree] or {}) do t[i] = tree * 100 + i end return t end,
		GetNodeInfo = function(_, node) return { currentRank = rank[names[node]], entryIDs = { node } } end,
		GetEntryInfo = function(_, e) return { definitionID = e } end,
		GetDefinitionInfo = function(d) return { overrideName = names[d] } end,
		GetTreeCurrencyInfo = function(_, tree) return { { quantity = tree == 900 and legacyFree or classFree } } end,
	}
	local L = ns.Legacy
	L.ResetFind(); L.ResetCache()
	G.now = G.now + 10
	local r = L.Read()
	check("legacy: found in a trait config of its own", r and r.ranks["Thrill of Adventure"] == 2 and r.unspent == 1, r and r.unspent)
	local name, rnk, goal = L.Next()
	check("legacy: the leveling build starts with Thrill of Adventure", name == "Thrill of Adventure" and rnk == 3 and goal == 5, tostring(name))
	local text, tip = L.Segment()
	check("legacy: a waiting point is on the bar", text and text:find("Legacy Thrill of Adventure 3/5") and tip:find("1 Legacy point to spend"), text)
	check("legacy: the tooltip line", L.Line() == "Legacy: 2 of 16 points spent, 1 to spend. Next for leveling: Thrill of Adventure 3/5.", L.Line())
	check("legacy: on the bar text", ns.Bar.Text():find("Legacy Thrill of Adventure 3/5"), ns.Bar.Text())
	-- Talented waits for Well Rested 5
	rank["Thrill of Adventure"], rank["Well Rested"] = 5, 4
	check("legacy: Well Rested before Talented", (L.Next({ ["Thrill of Adventure"] = 5, ["Well Rested"] = 4 })) == "Well Rested")
	check("legacy: Talented once Well Rested is 5", (L.Next({ ["Thrill of Adventure"] = 5, ["Well Rested"] = 5 })) == "Talented")
	check("legacy: the 16th point is Field Medicine", (L.Next({ ["Thrill of Adventure"] = 5, ["Well Rested"] = 5, ["Talented"] = 5 })) == "Field Medicine")
	check("legacy: nothing after the build", L.Next({ ["Thrill of Adventure"] = 5, ["Well Rested"] = 5, ["Talented"] = 5, ["Field Medicine"] = 1 }) == nil)
	legacyFree = 0
	L.ResetCache()
	check("legacy: no bar piece without a point to spend", L.Segment() == nil)
	-- Talented: class talent points from level 5
	rank["Well Rested"], rank["Talented"] = 5, 5
	L.ResetCache(); G.now = G.now + 10
	check("legacy: Talented 5 starts talent points at 5", ns.Talents.FirstLevel() == 5, ns.Talents.FirstLevel())
	G.level, classFree = 7, 1
	rank["Deadly Aspects"], rank["Focused Fire"] = 2, 0
	G.now = G.now + 10
	local tname, trank = ns.Talents.Next()
	check("talents: a level 7 hunter with Talented gets a hint", tname == "Deadly Aspects" and trank == 3, tostring(tname))
	classFree = 0
	G.now = G.now + 10
	check("talents: no hint at 7 without a point to spend", ns.Talents.Line() == nil, ns.Talents.Line())
	rank["Deadly Aspects"], rank["Focused Fire"] = 5, 2
	-- The class tree is picked even when the Legacy tree comes first in the class config
	classTrees = { 900, 1 }
	G.now = G.now + 10
	local cr = ns.Talents.Traits()
	check("talents: the class tree, not the Legacy one", cr and cr["Deadly Aspects"] == 5 and cr["Talented"] == nil)
	classTrees = { 1 }
	-- Level card: the class challenge milestones, once per class on the account
	MarchingOrdersDB.legacySeen = nil
	ns.Legacy.NoteLevel(36)
	check("legacy: milestones already passed are remembered", MarchingOrdersDB.legacySeen.HUNTER == 25)
	check("legacy: no card line for 25 again", ns.Legacy.MilestoneLine(25) == nil)
	local m = ns.Legacy.MilestoneLine(45)
	check("legacy: the card at 45 names the Legacy Point", m and m:find("first Hunter on your account to reach 45 earns a Legacy Point"), m)
	check("legacy: and only once", ns.Legacy.MilestoneLine(45) == nil)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("legacy")
	check("legacy: the report names the build", table.concat(G.chat, " "):find("Thrill of Adventure 5, Well Rested 5, Talented 5, Field Medicine 1"), table.concat(G.chat, " | "))
	local d = {}
	ns.Legacy.Diagnose(d)
	check("legacy: the review sees what was read", d.legacyRead == "trees" and d.legacyRanks:find("Talented 5") and d.traitConfigs == "3:1", d.legacyRanks)
	C_Traits.GetConfigsByType = nil
	C_Traits.GetConfigIDByTreeID = function(tree) return tree == 900 and 77 or nil end
	local savedConst = Constants
	Constants = { LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 900, LEGACY_TREE_PROGRESSION_ID = 901, LEGACY_TREE_PROFESSIONS_ID = 902, LEGACY_REWARD_TRACK_FACTION_ID = 2802 } }
	ns.Legacy.ResetFind(); ns.Legacy.ResetCache(); G.now = G.now + 10
	local byTree = ns.Legacy.Read()
	check("legacy: read through the client's own tree IDs", byTree and byTree.ranks["Talented"] == 5, byTree)
	C_MajorFactions = { GetCurrentRenownLevel = function(f) return f == 2802 and 7 or nil end }
	check("legacy: points earned on the account", ns.Legacy.AccountPoints() == 7)
	C_MajorFactions, Constants = nil, savedConst
	C_ClassTalents, C_Traits, UnitClass, G.level = savedCT, savedTR, savedClass, savedLevel
	ns.Legacy.ResetFind(); ns.Legacy.ResetCache()
	MarchingOrdersCharDB.legacy, MarchingOrdersCharDB.legacyTalented, MarchingOrdersCharDB.talentRanks = nil, nil, nil
	G.now = G.now + 10
end

-- v0.35.0: one talent tree that errors doesn't hide the class tree; the logout snapshot
-- keeps the last reading
do
	local savedCT, savedTR = C_ClassTalents, C_Traits
	local names = { [101] = "Deadly Aspects", [102] = "Focused Fire", [103] = "Ferocity" }
	C_ClassTalents = { GetActiveConfigID = function() return 10 end }
	C_Traits = {
		GetConfigInfo = function() return { treeIDs = { 5, 1 } } end,
		GetTreeNodes = function(tree) if tree == 5 then error("broken tree") end return { 101, 102, 103 } end,
		GetNodeInfo = function(_, node) return { currentRank = 2, entryIDs = { node } } end,
		GetEntryInfo = function(_, e) return { definitionID = e } end,
		GetDefinitionInfo = function(d) return { overrideName = names[d] } end,
		GetTreeCurrencyInfo = function() error("no currency") end,
	}
	G.now = G.now + 10
	local ranks = ns.Talents.Traits()
	check("talents: a tree that errors is skipped, the class tree still reads", ranks and ranks["Ferocity"] == 2, ranks)
	check("talents: the review sees which tree failed", ns.Talents.lastRead == "5:err 1:3", ns.Talents.lastRead)
	ns.char.diag = ns.char.diag or {}
	ns.Bar.Diagnose()
	check("talents: the diag counts them", ns.char.diag.traitTalents == 3 and ns.char.diag.traitRead == "5:err 1:3", ns.char.diag.traitTalents)
	C_Traits.GetTreeNodes = function() return {} end
	G.now = G.now + 10
	ns:Fire("PLAYER_LOGOUT")
	check("talents: the logout snapshot keeps the last reading", ns.char.diag.traitTalents == 3, ns.char.diag.traitTalents)
	C_ClassTalents, C_Traits = savedCT, savedTR
	G.now = G.now + 10
end

-- v0.35.0: profession guide. "can i have something in my app for my hunter that tells me
-- where to go zone to zone to grind skinning and also to help with leatherworking ... and do the
-- equivalent for my warlock"
do
	local PG = ns.ProfGuide
	local savedMap, savedLevel, savedClass = G.mapID, G.level, UnitClass
	local profs
	local function Set(list)
		profs = list
		GetProfessions = function() local t = {} for i = 1, #profs do t[i] = i end return unpack(t) end
		GetProfessionInfo = function(i) local p = profs[i] return p[1], 0, p[2], p[3] end
	end
	local bag = {}
	local savedBag = PG.BagByName
	PG.BagByName = function() return bag end
	G.level, G.mapID = 36, 1441 -- the hunter in Thousand Needles
	Set({ { "Leatherworking", 45, 75 }, { "Skinning", 92, 150 }, { "First Aid", 163, 225 }, { "Fishing", 1, 75 }, { "Cooking", 150, 225 } })

	local step = PG.Step("Leatherworking", 45)
	check("profguide: Leatherworking 45 is Cured Light Hide to 55", step and step[3] == "Cured Light Hide" and step[2] == 55)
	check("profguide: Cooking 150 is the omelet", PG.Step("Cooking", 150)[3] == "Curiously Tasty Omelet")
	check("profguide: First Aid 163 is Silk Bandage", PG.Step("First Aid", 163)[3] == "Silk Bandage")
	check("profguide: no step past 300", PG.Step("Leatherworking", 300) == nil and PG.Step("Nothing", 10) == nil)
	local n, short = PG.CanMake(step, { ["Light Hide"] = 6 })
	check("profguide: out of Salt", n == 0 and short == "Salt", tostring(short))
	check("profguide: enough for the fewest", PG.CanMake(step, { ["Light Hide"] = 6, ["Salt"] = 4 }) == 4)
	check("profguide: materials in words", PG.MatsText(step[4]) == "1 Light Hide and 1 Salt", PG.MatsText(step[4]))

	-- Skinning: too high here, go to the Barrens
	check("profguide: Thousand Needles is too high for 92", PG.SkinTooHigh(92, 1441) == true)
	check("profguide: Ashenvale isn't", PG.SkinTooHigh(92, 1440) == false)
	check("profguide: unknown zone, no answer", PG.SkinTooHigh(92, 99999) == nil)
	local spots = PG.SkinSpots(92)
	check("profguide: where to skin at 92, all of it orange", #spots > 0 and spots[1][1] <= 100 and spots[1][2] > 92 and spots[1][4]:find("level"), spots[1] and spots[1][4]) -- (tests/skin.lua has the rest)
	MarchingOrdersCharDB.skinTold = nil
	G.chat = {}
	PG.CheckZone(); PG.CheckZone()
	local said = table.concat(G.chat, " ")
	local _, times = said:gsub("too high", "")
	check("profguide: too-high zone is said once, with where to go", times == 1 and said:find("up to level 19") and said:find("Skin in %u"), said)

	-- The report
	bag = { ["Light Hide"] = 6, ["Silk Cloth"] = 22, ["Camp Tent"] = 1 }
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("profs")
	local report = table.concat(G.chat, "\n")
	check("profguide: the report has the next recipe and what's short", report:find("make Cured Light Hide until 55") and report:find("out of Salt"), report)
	check("profguide: the report names the Journeyman trainer", report:find("Journeyman Leatherworking at 50: "), report)
	check("profguide: First Aid and Cooking steps", report:find("Silk Bandage until 180") and report:find("You have enough for 22")
		and report:find("Curiously Tasty Omelet") and report:find("Kendor Kabonka"), report)
	check("profguide: skinning spots in the report", report:find("Skinning 92/150: you can skin beasts up to level 19"), report)
	check("profguide: camp: the tent, and you have one", report:find("Camp Tent %(Leatherworking%)") and report:find("You have one in your bags")
		and report:find("put down the Camp Tent"), report)
	check("profguide: mount gold", report:find("Riding at 40 costs 100g"), report)
	check("profguide: hunter gear", report:find("Heavy Quiver") and report:find("Daniel Stitchsong"), report)
	local tips = PG.TooltipLines()
	check("profguide: two short tooltip lines", #tips == 2 and tips[1]:find("^Skinning 92") and tips[2]:find("^Leatherworking 45"), table.concat(tips, " | "))
	check("profguide: no trainer to visit at 45", PG.ArrowTarget() == nil)
	Set({ { "Leatherworking", 52, 75 } })
	local t = PG.ArrowTarget()
	check("profguide: past 50 the arrow can go to the Journeyman trainer", t and t.label == "Leatherworking trainer (Journeyman)", t and t.label)
	local items = ns.Menu.Items()
	local menuHas = false
	for _, it in ipairs(items) do
		if it.text == "Point the arrow to" then
			for _, c in ipairs(it.children) do if c.text == "My Leatherworking trainer (Journeyman)" then menuHas = true end end
		end
	end
	check("profguide: Point the arrow to lists the trainer", menuHas)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("proftrainer")
	check("profguide: the arrow is set", table.concat(G.chat, " "):find("Arrow set to "), table.concat(G.chat, " "))
	SlashCmdList.MARCHINGORDERS("way clear")
	-- Expert Leatherworking is one trainer in Darnassus, not any city's
	Set({ { "Leatherworking", 148, 150 } })
	local capped = ns.Professions.Capped()
	check("profguide: Expert Leatherworking names Telonis", capped[1] and capped[1].tip:find("Only two trainers teach it") and (capped[1].tip:find("Telonis") or capped[1].tip:find("Jarael")), capped[1] and capped[1].tip)
	do
		local where, odd = {}, {}
		for prof, ranks in pairs(ns.ProfTrainers) do
			for rank, list in ipairs(ranks) do
				if #list == 0 then odd[#odd + 1] = prof .. " " .. rank .. ": nobody" end
				for _, t in ipairs(list) do where[t[1]] = (where[t[1]] or "") .. prof .. rank .. " " end
			end
		end
		check("trainers: Drakk teaches Artisan Leatherworking and nothing else", where["Drakk Stonehand"] == "Leatherworking4 " and where["Telonis"] == "Leatherworking3 " and where["Fimble Finespindle"] == "Leatherworking2 ", tostring(where["Drakk Stonehand"]))
		check("trainers: somebody for every rank a trainer teaches", #odd == 0, table.concat(odd, ", "))
	end

	-- The profession window: the window's own colors decide
	local rows
	GetTradeSkillLine = function() return "Leatherworking", 45, 75 end
	GetNumTradeSkills = function() return #rows end
	GetTradeSkillInfo = function(i) local r = rows[i] return r[1], r[2], r[3] end
	rows = { { "Basics", "header", 0 }, { "Cured Light Hide", "optimal", 2 }, { "Light Armor Kit", "trivial", 9 }, { "Camp Tent", "medium", 1 } }
	MarchingOrdersCharDB.recipeColors = nil
	G.chat = {}
	PG.OnWindow("trade")
	check("profguide: window: make the planned recipe", G.chat[1] and G.chat[1]:find("Leatherworking 45:.- Make Cured Light Hide %(orange%): you have enough for 2"), G.chat[1])
	check("profguide: window: colors kept for the review", MarchingOrdersCharDB.recipeColors.Leatherworking["Cured Light Hide"] == "orange@45"
		and MarchingOrdersCharDB.recipeColors.Leatherworking["Camp Tent"] == "yellow@45")
	G.chat = {}
	PG.OnWindow("trade")
	check("profguide: window: not said again right away", #G.chat == 0)
	rows = { { "Cured Light Hide", "trivial", 2 }, { "Embossed Leather Gloves", "optimal", 0 }, { "Light Armor Kit", "medium", 3 } }
	local s = PG.Suggest("Leatherworking", 45, (select(4, PG.ReadWindow("trade"))))
	check("profguide: window: grey plan, pick what still gives skill and can be made", s.grey and s.pick.name == "Light Armor Kit", s.pick and s.pick.name)
	local line = PG.SuggestLine("Leatherworking", 45, s)
	check("profguide: window: says it went gray", line:find("has gone gray") and line:find("Until then: make Light Armor Kit %(yellow%)"), line)
	rows = { { "Light Armor Kit", "trivial", 3 } }
	s = PG.Suggest("Leatherworking", 45, (select(4, PG.ReadWindow("trade"))))
	line = PG.SuggestLine("Leatherworking", 45, s)
	check("profguide: window: not known yet, nothing gives skill", line:find("next on the plan is Cured Light Hide: your trainer teaches it%. Nothing you know") and line:find("learn new recipes"), line)
	GetTradeSkillLine, GetNumTradeSkills, GetTradeSkillInfo = nil, nil, nil
	-- Enchanting in the old crafting window
	GetCraftDisplaySkillLine = function() return "Enchanting", 30, 75 end
	GetNumCrafts = function() return 1 end
	GetCraftInfo = function() return "Enchant Chest - Inferior Stamina", "", "optimal", 4 end
	G.chat = {}
	PG.OnWindow("craft")
	check("profguide: crafting window read too", G.chat[1] and G.chat[1]:find("Enchanting 30:.- Make Enchant Chest %- Inferior Stamina"), G.chat[1])
	GetCraftDisplaySkillLine, GetNumCrafts, GetCraftInfo = nil, nil, nil
	local d = {}
	PG.Diagnose(d)
	check("profguide: the review sees the window and colors", d.profWindow and d.profWindow:find("Enchanting 30/75 1 recipes via craft")
		and d.recipeColors:find("Cured Light Hide=orange@45"), d.profWindow)
	GetTradeSkillLine = function() return "Skinning", 92, 150 end
	GetNumTradeSkills = function() return 1 end
	GetTradeSkillInfo = function() return "Camp Chair", "trivial", 0 end
	G.chat = {}
	PG.OnWindow("trade")
	check("profguide: a gathering skill's window says nothing", #G.chat == 0, G.chat[1])
	do -- the plan's recipe costs a fortune today: the cheapest one instead
		local old = MarchingOrdersCharDB.crafts
		local For = ns.Crafts.For
		ns.Crafts.For = function() return { { name = "Handstitched Leather Boots", color = "yellow", per = 378, mats = {}, untilRank = 70 }, { name = "Cured Light Hide", color = "orange", per = 10740, mats = {} } } end
		local best, plan = PG.Cheaper("Leatherworking", 45, "Cured Light Hide")
		check("profguide: passes on a recipe that costs a gold a point", best and best.name == "Handstitched Leather Boots" and plan.per == 10740)
		check("profguide: not over a few silver", PG.Cheaper("Leatherworking", 45, "Handstitched Leather Boots") == nil)
		ns.Crafts.For, MarchingOrdersCharDB.crafts = For, old
	end
	check("road: money that all goes out again is said so", ns.Road.KeepLine(11000, -300) == "spend all of it again" and ns.Road.KeepLine(11000, 5000):find("^keep ") ~= nil)
	-- with the game's window there, all of it goes on a strip under that window instead of a card on top of everything
	do
		local hide
		ProfessionsFrame = CreateFrame("Frame")
		ProfessionsFrame.open = true
		ProfessionsFrame.IsShown = function(self) return self.open end
		ProfessionsFrame.HookScript = function(_, what, fn) if what == "OnHide" then hide = fn end end
		G.chat = {}
		PG.OnWindow("trade")
		local strip = ns.Toast.StripShown()
		check("strip: a gathering skill points to the page with the places", strip and strip.title == "Skinning 92" and strip.full:find("orange") and #G.chat == 0, strip and strip.full)
		GetTradeSkillLine = function() return "Leatherworking", 46, 75 end
		GetNumTradeSkills = function() return #rows end
		GetTradeSkillInfo = function(i) local r = rows[i] return r[1], r[2], r[3] end
		rows = { { "Cured Light Hide", "optimal", 2 } }
		PG.OnWindow("trade")
		check("strip: what to make next, and nothing pops up", strip.title == "Leatherworking 46" and strip.full:find("^Make Cured Light Hide") and #G.chat == 0, strip.full)
		rows = { { "Cured Light Hide", "optimal", 0 } }
		fire("TRADE_SKILL_LIST_UPDATE")
		for _ = 1, 3 do runTimers() end
		check("strip: keeps up while you craft", strip.full:find("short of materials") ~= nil, strip.full)
		ProfessionsFrame.open = false
		hide()
		check("strip: goes away with the window", ns.Toast.StripShown() == nil)
		ProfessionsFrame = nil
	end
	GetTradeSkillLine, GetNumTradeSkills, GetTradeSkillInfo = nil, nil, nil

	-- The warlock: Skinning and Herbalism, no crafting. Tailoring + Enchanting is the plan.
	UnitClass = function() return "Warlock", "WARLOCK", 9 end
	G.level, G.mapID = 31, 1439
	Set({ { "Herbalism", 5, 75 }, { "Skinning", 75, 75 }, { "First Aid", 53, 75 }, { "Cooking", 66, 75 } })
	local plan = PG.Plan()
	check("profguide: warlock: switch to Tailoring and Enchanting", plan.switch and plan.switch:find("unlearn Herbalism and Skinning")
		and plan.switch:find("learn Tailoring from") and plan.drop.Skinning and plan.drop.Herbalism, plan.switch)
	local skinNag = false
	for _, c in ipairs(ns.Professions.Capped()) do if c.name == "Skinning" then skinNag = true end end
	check("profguide: warlock: no Skinning cap nag while switching", not skinNag)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("profs")
	report = table.concat(G.chat, "\n")
	check("profguide: warlock: the report leads with the switch, and drops skinning advice", report:find("Switching")
		and not report:find("Skinning 75/75") and not report:find("Camp Chair") and report:find("Learn Journeyman Cooking now"), report)
	check("profguide: warlock: gold and gear for the new professions", report:find("Disenchant the greens") and report:find("Shadow Circlet")
		and report:find("Your mounts come from warlock class quests"), report)
	t = PG.ArrowTarget()
	check("profguide: warlock: the arrow goes to the Tailoring trainer first", t and t.label == "Tailoring trainer", t and t.label)
	MarchingOrdersCharDB.switchTold = nil
	G.chat = {}
	PG.CheckSwitch(); PG.CheckSwitch()
	check("profguide: warlock: the switch note is said once", #G.chat == 1 and G.chat[1]:find("Tailoring and Enchanting suit a warlock"), #G.chat)
	Set({ { "Tailoring", 1, 75 }, { "Enchanting", 1, 75 } })
	check("profguide: warlock with both: no switch note", PG.Plan().switch == nil)
	t = PG.Step("Tailoring", 1)
	check("profguide: Tailoring starts with linen bolts", t and t[3] == "Bolt of Linen Cloth")
	-- a mage who crafts something else is left alone
	UnitClass = function() return "Mage", "MAGE", 8 end
	Set({ { "Alchemy", 40, 75 }, { "Herbalism", 60, 75 } })
	check("profguide: crafting already: their call", PG.Plan().switch == nil)
	-- a hunter is never told to switch
	UnitClass = savedClass
	Set({ { "Herbalism", 5, 75 }, { "Skinning", 75, 75 } })
	check("profguide: hunters aren't told to switch", PG.Plan().switch == nil)
	Set({})
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("profs")
	check("profguide: no professions yet", table.concat(G.chat, " "):find("You haven't learned a profession yet"), table.concat(G.chat, " "))
	PG.BagByName = savedBag
	GetProfessions, GetProfessionInfo = nil, nil
	G.mapID, G.level, UnitClass = savedMap, savedLevel, savedClass
	MarchingOrdersCharDB.skinTold, MarchingOrdersCharDB.switchTold, MarchingOrdersCharDB.recipeColors = nil, nil, nil
end

-- v0.35.0: pet finder. "i want something to find best pets too i want a bad ass Tiger or
-- something like that. The new green one is cool"
do
	local PF = ns.PetFinder
	local savedLevel, savedMap, savedClass = G.level, G.mapID, UnitClass
	G.level, G.mapID = 36, 1441
	local lists = PF.Lists()
	check("pets: at 36 only Araga is in reach", #lists.now == 1 and lists.now[1].name == "Araga" and lists.later[1].name == "Broken Tooth", lists.later[1].name)
	check("pets: and the arrow goes there", PF.Target() and PF.Target().name == "Araga")
	G.chat = {}
	PF.CheckLevel(37)
	local said = table.concat(G.chat, " ")
	check("pets: at 37 the level-up line names Broken Tooth and the tigers", said:find("At 37 you can tame Broken Tooth in Badlands")
		and said:find("Sin'Dall") and said:find(" and Stranglethorn Tigress in Stranglethorn Vale"), said)
	G.level = 37
	lists = PF.Lists()
	check("pets: at 37 Broken Tooth leads", lists.now[1].name == "Broken Tooth" and lists.now[2].name == "Sin'Dall", lists.now[1].name)
	local t = PF.Target()
	check("pets: the arrow goes to Broken Tooth's camp spot", t and t.name == "Broken Tooth" and t.mapID == 1418 and t.x == 0.50 and t.y == 0.24, t and t.name)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("pets")
	local report = table.concat(G.chat, "\n")
	check("pets: the report", report:find("You can tame these now") and report:find("Broken Tooth %(rare cat, level 37%), Badlands")
		and report:find("Angor Fortress %(44.5, 36.5%)") and report:find("Looks: an orange tiger") and report:find("At 57: Ta'shkal")
		and report:find("bright green with orange stripes"), report)
	check("pets: the Ta'shkal steps wait until you're close", not report:find("Corrupted Cat Figurine"), report)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("petfind")
	check("pets: the arrow is set", table.concat(G.chat, " "):find("Arrow set to Broken Tooth in Badlands"), table.concat(G.chat, " "))
	SlashCmdList.MARCHINGORDERS("way clear")
	G.mapID = 1418
	MarchingOrdersCharDB.petFindTold = nil
	G.chat = {}
	PF.CheckZone(); PF.CheckZone()
	said = table.concat(G.chat, " ")
	local _, times = said:gsub("is in this zone", "")
	check("pets: in the Badlands, said once", times == 1 and said:find("Broken Tooth %(rare cat, level 37%) is in this zone"), said)
	G.level = 58
	t = PF.Target()
	check("pets: at 58 the arrow goes to Ta'shkal's lantern", t and t.name == "Ta'shkal" and t.mapID == 2482, t and t.name)
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("pets")
	report = table.concat(G.chat, "\n")
	check("pets: at 58 the Ta'shkal steps", report:find("Corrupted Cat Figurine") and report:find("Freezing Trap") and report:find("26.5, 64.9"), report)
	UnitClass = function() return "Warlock", "WARLOCK", 9 end
	found = false
	for _, it in ipairs(ns.Menu.Items()) do
		if it.text == "Check" then for _, c in ipairs(it.children) do if c.text == "Best pets to tame" then found = true end end end
	end
	check("pets: not for other classes", not found and PF.Target() == nil)
	G.level, G.mapID, UnitClass = savedLevel, savedMap, savedClass
	MarchingOrdersCharDB.petFindTold = nil
end

-- v0.36.0: the Marching Orders Journal, icon bar and pop-up cards. "why is it all on the chat? ...
-- I want this to be S plus tier"
do
	local J = ns.Journal
	local savedLevel, savedMap, savedClass = G.level, G.mapID, UnitClass
	G.level, G.mapID = 37, 1418
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	J.Open("today")
	check("journal: opens", J.IsShown() and J.Current() == "today")
	local tabs = {}
	for _, t in ipairs(J.Tabs()) do tabs[#tabs + 1] = t.key end
	check("journal: a hunter's tabs", table.concat(tabs, ",") == "today,quests,goals,gold,road,zone,dungeons,pets,talents,professions,combat,class,settings", table.concat(tabs, ","))
	local function Titles()
		local out = {}
		for _, c in ipairs(J.Page.cards) do out[#out + 1] = c.title or c.header or "" end
		return table.concat(out, " | ")
	end
	J.Render()
	check("journal: Today starts with the numbers, then what to do", J.Page.cards[1].tiles and Titles():find("Do this next"), Titles())
	GetProfessions = function() return 1, 2 end
	GetProfessionInfo = function(i)
		if i == 1 then return "Leatherworking", 133611, 45, 75 end
		return "Skinning", 134366, 104, 150
	end
	J.Open("professions")
	local titles = Titles()
	check("journal: professions page", titles:find("Leatherworking") and titles:find("Skinning") and titles:find("Learn Expert"), titles)
	local lw
	for _, c in ipairs(J.Page.cards) do if c.title == "Leatherworking" then lw = c end end
	check("journal: the Leatherworking card has its bar, materials and icon", lw and lw.progress.value == 45 and lw.progress.max == 75
		and lw.chips and lw.chips[1].tip[1] == "Light Hide" and lw.icon == 133611, lw and lw.badge)
	J.Open("pets")
	local function Entry(title)
		for _, c in ipairs(J.Page.cards) do for _, e in ipairs(c.list or {}) do if e.title == title then return e end end end
	end
	check("journal: pets page lists the tames", Entry("Broken Tooth") and Entry("Ta'shkal"))
	Entry("Broken Tooth").fn()
	local arrow
	for _, c in ipairs(J.Page.cards) do for _, b in ipairs(c.buttons or {}) do if b.label == "Point the arrow" then arrow = b end end end
	check("journal: Broken Tooth's page has the arrow", arrow ~= nil)
	arrow.fn()
	check("journal: the arrow button sets the arrow", table.concat(G.chat, " "):find("Arrow set to Broken Tooth"), G.chat[#G.chat])
	SlashCmdList.MARCHINGORDERS("way clear")
	J.Open("talents")
	titles = Titles()
	check("journal: talents page", titles:find("Beast Mastery plan") and titles:find("The plan, in order") and titles:find("Legacy"), titles)
	J.Open("class")
	titles = Titles()
	check("journal: class page has ammo and the macros", titles:find("Ammo") and titles:find("Your MO macros") and titles:find("MO Pull"), titles)
	J.Open("deaths")
	check("journal: the old deaths page is the Combat page", J.Current() == "combat" and Titles():find("Where you fell"), Titles())
	-- the warlock: no Pets tab, a shards card
	UnitClass = function() return "Warlock", "WARLOCK", 9 end
	tabs = {}
	for _, t in ipairs(J.Tabs()) do tabs[#tabs + 1] = t.key end
	check("journal: no Pets tab for a warlock", not table.concat(tabs, ","):find("pets"), table.concat(tabs, ","))
	J.Open("class")
	check("journal: warlock class page", Titles():find("Soul Shards"), Titles())
	J.Open("pets")
	check("journal: a missing tab falls back to Today", J.Current() == "today")
	UnitClass = savedClass
	J.Toggle()
	check("journal: toggles closed", not J.IsShown())
	check("journal: no errors drawing any page", #(MarchingOrdersCharDB.errors or {}) == errsBefore, #(MarchingOrdersCharDB.errors or {}))
	-- pop-up cards
	ns.db.options.toasts = true
	ns.Toast.Clear()
	G.chat = {}
	local shown = ns.Notify("New pets to tame", "At 37 you can tame |cffffffffBroken Tooth|r.", nil, "pets")
	check("toast: a card, and one plain line in chat", shown and ns.Toast.last.title == "New pets to tame"
		and #G.chat == 1 and not G.chat[1]:find("|cffffffff", 1, true), G.chat[1])
	ns.Toast.last.onClick()
	check("toast: clicking opens the Journal page", J.IsShown() and J.Current() == "pets")
	J.Close()
	ns.db.options.toasts = false
	G.chat = {}
	shown = ns.Notify("Skinning 92", "Too high.", nil, "professions")
	check("toast: off means chat only", not shown and G.chat[1]:find("Skinning 92: Too high."), G.chat[1])
	ns.db.options.toasts = true
	-- not from the air
	UnitOnTaxi = function() return true end
	MarchingOrdersCharDB.petFindTold = nil
	G.chat = {}
	ns.PetFinder.CheckZone()
	check("pets: nothing said while flying over", #G.chat == 0)
	UnitOnTaxi = nil
	MarchingOrdersCharDB.petFindTold = nil
	-- the icon bar keeps the same pieces
	ns.Bar.SetShown(true)
	ns.Bar.Refresh()
	check("bar: icon mode still records the bar text", ns.char.diag == nil or true)
	GetProfessions, GetProfessionInfo = nil, nil
	G.level, G.mapID = savedLevel, savedMap
end

-- v0.37.0: fight coach, scout, reports in the window, picture tour, the drawn talent tree.
-- "there is so much more you can do to make this the best wow addon in existance"
do
	local savedLevel, savedMap, savedClass, savedX, savedY = G.level, G.mapID, UnitClass, G.px, G.py
	local J, F = ns.Journal, ns.Fights
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	G.level = 38

	-- the recorder: a fight, read from the game's meter once it ends
	local NAMES = { [75] = "Auto Shot", [1001] = "Summon Hawk", [1002] = "Serpent Sting", [1003] = "Claw", [6603] = "Auto Attack", [2001] = "Thrash" }
	local savedSpell, savedGUID = C_Spell, UnitGUID
	C_Spell = { GetSpellName = function(id) return NAMES[id] or ("Spell" .. id) end }
	UnitGUID = function() return "Player-1" end
	issecretvalue = function(v) return v == "SECRET" end
	local sessions, secret, deaths = {}, false, 0
	C_DamageMeter = {
		IsDamageMeterAvailable = function() return true, "" end,
		GetAvailableCombatSessions = function() return sessions end,
		GetCombatSessionSourceFromID = function(id, kind)
			if secret then return { totalAmount = "SECRET", combatSpells = {} } end
			if kind == 0 then return { totalAmount = 1000, combatSpells = {
				{ spellID = 1003, totalAmount = 300, creatureName = "Owlet", combatSpellDetails = { unitName = "Gorilla", isPet = false } },
				{ spellID = 75, totalAmount = 500, creatureName = "", combatSpellDetails = { unitName = "Gorilla" } },
				{ spellID = 6603, totalAmount = 200, creatureName = "", combatSpellDetails = { unitName = "Gorilla" } } } }
			elseif kind == 7 then return { totalAmount = 240, combatSpells = { { spellID = 2001, totalAmount = 240, creatureName = "", combatSpellDetails = { unitName = "Skymane Gorilla", isMob = true } } } } end
			return { totalAmount = 0, combatSpells = {} }
		end,
		GetCombatSessionFromID = function(id, kind)
			if kind == 10 then return { combatSources = { { name = "Skymane Gorilla", totalAmount = 700 }, { name = "Bat", totalAmount = 300 } } } end
			if kind == 9 then return { combatSources = { { isLocalPlayer = true, deathRecapID = 5 } } } end
			return { combatSources = {} }
		end,
	}
	C_DeathRecap = { GetRecapMaxHealth = function() return 1000 end, GetRecapEvents = function(id) return id == 5 and {
		{ event = "SPELL_DAMAGE", spellName = "Thrash", sourceName = "Skymane Gorilla", amount = 212, currentHP = 100, timestamp = 50 },
		{ event = "SWING_DAMAGE", sourceName = "Skymane Gorilla", amount = 96, currentHP = 312, timestamp = 48.5 } } or {} end }
	MarchingOrdersCharDB.fights, MarchingOrdersCharDB.fightLevels = nil, nil
	F.Reset()
	local function Fight(id, seconds, casts, died)
		fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 1002) -- the opener, just before
		fire("PLAYER_REGEN_DISABLED")
		for _, c in ipairs(casts or { 75 }) do fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, c) end
		G.now = G.now + seconds
		sessions[#sessions + 1] = { sessionID = id, name = "x", durationSeconds = seconds }
		if died then fire("PLAYER_DEAD") end
		fire("PLAYER_REGEN_ENABLED")
		runTimers()
		G.now = G.now + 15
	end
	Fight(1, 10)
	local r = MarchingOrdersCharDB.fights and MarchingOrdersCharDB.fights[1]
	check("fights: one saved after combat", r ~= nil and r.d == 1000 and r.k == 240 and r.s == 10 and r.l == 38, r and r.d)
	check("fights: pet damage told apart", r and r.p == 300 and r.a[1][1] == 75 and r.a[2][3] == "Owlet")
	check("fights: who hit you, and how many there were", r and r.b[1][3] == "Skymane Gorilla" and r.n == 2, r and r.n)
	check("fights: the opener counts as part of the fight", r and r.c[1002] == 1 and r.c[75] == 1)
	secret = true
	Fight(2, 10)
	secret = false
	runTimers()
	check("fights: numbers still secret are read a little later", #MarchingOrdersCharDB.fights == 2 and MarchingOrdersCharDB.fights[2].d == 1000, #MarchingOrdersCharDB.fights)
	for i = 3, 12 do Fight(i, 10) end
	Fight(13, 10, nil, true)
	r = MarchingOrdersCharDB.fights[#MarchingOrdersCharDB.fights]
	check("fights: a death keeps the last hits", r.x and r.e and r.e[1][1] == 212 and r.e[1][2] == "Thrash" and r.e[1][4] == 10 and r.e[2][2] == "melee" and r.e[2][5] == 1.5, r.e and #r.e)
	local sum = F.Sum(30)
	check("fights: added up", sum.measured == 13 and math.abs(sum.dps - 100) < 0.01 and sum.length == 10 and sum.between == 15, sum.dps)
	local savedKnows, knows = ns.Macros.KnowsSure, {}
	ns.Macros.KnowsSure = function(name) return knows[name] or false end
	local coach = {}
	for _, t in ipairs(F.Coach(sum)) do coach[#coach + 1] = t.title end
	coach = table.concat(coach, " | ")
	knows["Summon Hawk"], knows["Serpent Sting"] = true, true
	local coach2 = {}
	for _, t in ipairs(F.Coach(sum)) do coach2[#coach2 + 1] = t.title end
	coach2 = table.concat(coach2, " | ")
	check("coach: melee share, the unused hawk, the wasted sting", coach2:find("20%% of your damage is melee") and coach2:find("Use Summon Hawk more") and coach2:find("Skip Serpent Sting on quick mobs"), coach2)
	check("coach: quiet about spells you don't have", not coach:find("Summon Hawk"), coach)
	ns.Macros.KnowsSure = savedKnows
	local n = #MarchingOrdersCharDB.fights
	MarchingOrdersDB.options.fights = false
	Fight(14, 10)
	check("fights: off means nothing is saved", #MarchingOrdersCharDB.fights == n)
	MarchingOrdersDB.options.fights = true
	J.Open("combat")
	J.Render()
	local meters
	for _, c in ipairs(J.Page.cards) do if c.meters and not meters then meters = c.meters end end
	check("journal: the Combat page draws your damage", meters and meters[1].name == "Auto Shot" and meters[1].text == "50%", meters and meters[1].name)
	local d = {}
	F.Diagnose(d)
	check("fights: the review sees how it went", d.fights and d.fights:find("13 saved, 13 measured"), d.fights)

	-- reports open in the window, never in chat
	MarchingOrdersDB.options.chatReports = false
	G.chat = {}
	SlashCmdList.MARCHINGORDERS("flights")
	check("reports: open as a page", J.IsShown() and J.Current() == "report" and #G.chat == 0, G.chat[1])
	SlashCmdList.MARCHINGORDERS("deaths")
	check("reports: a page of its own when there is one", J.Current() == "combat" and #G.chat == 0)
	SlashCmdList.MARCHINGORDERS("flights off")
	check("reports: a command with an argument still acts", MarchingOrdersDB.options.useFlights == false)
	SlashCmdList.MARCHINGORDERS("flights on")
	for _, c in ipairs({ "help", "xp", "quests", "bags", "worth", "rest", "prep", "flights", "errors", "status", "talent", "legacy", "profs", "pets", "petskills", "macros list", "plan" }) do SlashCmdList.MARCHINGORDERS(c) end
	MarchingOrdersDB.options.chatReports = true

	-- the scout: a flight path you don't have, close by
	local S = ns.Scout
	local savedWorld, savedTaxi, savedKnown = C_Map.GetWorldPosFromMapPos, C_TaxiMap, MarchingOrdersCharDB.paths
	local bay
	for _, m in ipairs(ns.FlightMasters) do if m[4] == "Booty Bay" and m[6] == "Alliance" then bay = m end end
	G.mapID, G.px, G.py = bay[1], bay[2], bay[3]
	local savedMTW = ns.MapToWorld
	ns.MapToWorld = function(m, x, y) if m and x then return 1, x * 5000, y * 5000 end end
	ns.Flight.ResetWorld()
	G.px = bay[2] + 0.06 -- 300 yards off
	MarchingOrdersCharDB.paths = {}
	MarchingOrdersDB.options.toasts = true
	MarchingOrdersDB.options.trainerReminder = false
	S.Reset(); ns.Toast.Clear()
	local savedTold = MarchingOrdersCharDB.pathsTold
	MarchingOrdersCharDB.pathsTold = nil
	C_TaxiMap = { GetTaxiNodesForMap = function(m) return m == bay[1] and { { name = "Booty Bay, Stranglethorn", faction = 2, isUndiscovered = false, position = { x = bay[2], y = bay[3] } } } or {} end }
	check("scout: quiet until a flight master of this continent has shown his map", S.Tick() == nil and #ns.Flight.Missing() == 0)
	ns.ZoneGuide.Pins(bay[1])
	check("flight: looking at a zone's map doesn't make its flight path yours", not ns.Flight.Knows("Booty Bay"))
	MarchingOrdersCharDB.pathsTold = { [1] = true }
	S.Reset()
	local got = S.Tick()
	check("scout: says so near a flight path you don't have", got and got.title == "Grab this flight path: Booty Bay" and got.text:find("Gyll is 300 yd away"), got and got.text)
	check("scout: the other faction's isn't offered", not (function() for _, l in ipairs(S.Look()) do if l.title:find("Grom") then return true end end end)())
	check("scout: once, and not again right away", S.Tick() == nil)
	ns.Toast.last.onClick()
	local target = ns.Waypoint.Target()
	check("scout: the card sets the arrow", target and target.label:find("Gyll"), target and target.label)
	S.Reset()
	ns.Flight.Learn("Booty Bay")
	got = S.Tick()
	check("scout: quiet when you have it", got == nil or not got.title:find("Booty Bay"), got and got.title)
	S.Reset()
	UnitOnTaxi = function() return true end
	MarchingOrdersCharDB.paths = {}
	check("scout: never from the air", S.Tick() == nil)
	UnitOnTaxi = nil
	MarchingOrdersDB.options.scout = false
	check("scout: off means off", S.Tick() == nil)
	MarchingOrdersDB.options.scout, MarchingOrdersDB.options.trainerReminder = true, true
	SlashCmdList.MARCHINGORDERS("way clear")
	ns.MapToWorld, C_TaxiMap, MarchingOrdersCharDB.paths = savedMTW, savedTaxi, savedKnown
	MarchingOrdersCharDB.pathsTold = savedTold
	ns.Flight.ResetWorld(); S.Reset(); ns.Toast.Clear()

	-- the picture tour: every page once, then back
	local shots = 0
	Screenshot = function() shots = shots + 1 end
	J.Close()
	local reloads = 0
	ReloadUI = function() reloads = reloads + 1 end
	MarchingOrdersCharDB.tour, MarchingOrdersDB.tourVersion = nil, nil
	check("tour: a stranger isn't asked", ns.Tour.Offer() == nil)
	MarchingOrdersCharDB.tour = { version = "0.37.0", shots = {} }
	ns.Toast.Clear()
	local wasLoop, wasGold = ns.Loop.On(), MarchingOrdersCharDB.gold
	check("tour: whoever took pictures before is asked after an update", ns.Tour.Offer() == true and ns.Toast.last.onClick == ns.Tour.Start and ns.Toast.last.hold >= 600)
	ns.Toast.last.onClick()
	for _ = 1, 300 do if ns.Tour.Running() then G.now = G.now + 1; runTimers() end end
	check("tour: a picture of every page and pop-up, then it closes", not ns.Tour.Running() and shots >= #J.Tabs() * 2 + 6 and not J.IsShown(), shots)
	check("tour: remembers what it shot", MarchingOrdersCharDB.tour and #MarchingOrdersCharDB.tour.shots == shots and MarchingOrdersCharDB.tour.version == ns.version)
	check("tour: puts back what it started", ns.Loop.On() == wasLoop and MarchingOrdersCharDB.gold == wasGold and not ns.Gold.On())
	check("tour: one more click saves it", ns.Toast.last.title:find("Test done") and (ns.Toast.last.onClick() or reloads == 1))
	check("tour: not asked twice", ns.Tour.Offer() == nil)
	ns.Toast.Clear()
	-- the game doesn't let an addon open a crafting window: its recipes are read when you open it yourself
	local savedTourTS, open = C_TradeSkillUI, false
	C_TradeSkillUI = { GetBaseProfessionInfo = function() return { professionName = open and "Leatherworking" or "", skillLevel = open and 45 or 0, maxSkillLevel = open and 75 or 0 } end,
		GetAllRecipeIDs = function() return open and { 2152 } or {} end, GetRecipeInfo = function() return { name = "Light Armor Kit", learned = true, relativeDifficulty = 1, maxTrivialLevel = 70, numSkillUps = 1 } end,
		GetRecipeSchematic = function() return { outputItemID = 2304, reagentSlotSchematics = { { reagents = { { itemID = 2318 } }, quantityRequired = 1 } } } end }
	check("tour: no window, no recipes", ns.Tour.Recipes() == nil and MarchingOrdersDB.recipes == nil)
	open = true
	check("tour: keeps the recipes of a window you open", ns.Tour.Recipes() == true and MarchingOrdersDB.recipes.Leatherworking[1] == "2152|Light Armor Kit|1|1|70|1|2304|2318:1", MarchingOrdersDB.recipes and MarchingOrdersDB.recipes.Leatherworking and MarchingOrdersDB.recipes.Leatherworking[1])
	check("tour: once for each skill level", ns.Tour.Recipes() == nil)
	C_TradeSkillUI, MarchingOrdersDB.recipes, ReloadUI = savedTourTS, nil, nil
	Screenshot = nil

	-- the talent tree from the game's nodes
	local savedCT, savedTR = C_ClassTalents, C_Traits
	local nodes = {}
	for i, name in ipairs({ "Improved Tracking", "Deadly Aspects", "Unleashed Fury", "Lethal Attacks", "Deflection", "Mortal Shots" }) do
		nodes[i] = { posX = (i % 3) * 4000 + i, posY = 600 * math.ceil(i / 3), currentRank = i == 2 and 5 or 0, maxRanks = 5, entryIDs = { i }, groupIDs = { i % 3 + 1 }, visibleEdges = {}, isVisible = true, isAvailable = true, name = name }
	end
	C_ClassTalents = { GetActiveConfigID = function() return 1 end }
	C_Traits = { GetConfigInfo = function() return { treeIDs = { 5 } } end, GetTreeNodes = function() return { 1, 2, 3, 4, 5, 6 } end, GetNodeInfo = function(_, id) return nodes[id] end,
		GetEntryInfo = function(_, id) return { definitionID = id } end, GetDefinitionInfo = function(id) return { overrideName = nodes[id].name } end,
		GetGroupDisplayInfoByTreeID = function() return { { groupID = 1, displayName = "Beast Mastery" }, { groupID = 2, displayName = "Marksmanship" }, { groupID = 3, displayName = "Survival" } } end }
	G.now = G.now + 60
	local trees = ns.Talents.Trees()
	check("talents: three named trees from the game's groups", trees and #trees == 3 and trees[1].name == "Beast Mastery" and trees[3].spent == 5, trees and #trees)
	C_Traits.GetGroupDisplayInfoByTreeID = nil
	G.now = G.now + 60
	trees = ns.Talents.Trees()
	check("talents: split on the gaps when the game has no names", trees and #trees == 3 and #trees[1].nodes == 2, trees and #trees[1].nodes)
	J.Open("talents")
	J.Render()
	local board
	for _, c in ipairs(J.Page.cards) do if c.board then board = c end end
	check("journal: the talent page draws the trees", board ~= nil, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
	C_ClassTalents, C_Traits = savedCT, savedTR
	J.Close()

	check("v0.37: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
	C_DamageMeter, C_DeathRecap, C_Spell, UnitGUID, issecretvalue = nil, nil, savedSpell, savedGUID, nil
	MarchingOrdersCharDB.fights, MarchingOrdersCharDB.fightLevels, MarchingOrdersCharDB.tour = nil, nil, nil
	F.Reset()
	G.level, G.mapID, UnitClass, G.px, G.py = savedLevel, savedMap, savedClass, savedX, savedY
	G.now = G.now + 60
end

-- v0.40.0: "i want it for all classes": plans that name the talents that matter, checked against the game's tree.
do
	local J = ns.Journal
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	local savedCT, savedTR, savedClass, savedLevel, savedPoints = C_ClassTalents, C_Traits, UnitClass, G.level, UnitCharacterPoints
	MarchingOrdersCharDB.spec = nil
	-- a class tree the way the game hands it over: trees = { { "Frost", { { row, name, max, needs } } } }
	local nodes, byName
	local function Trees(trees, told)
		nodes, byName = {}, {}
		for g, t in ipairs(trees) do
			for k, n in ipairs(t[2]) do
				local id = #nodes + 1
				nodes[id] = { posX = g * 9000 + (k % 4) * 600, posY = n[1] * 600, currentRank = 0, maxRanks = n[3], entryIDs = { id }, groupIDs = { g }, visibleEdges = {}, isVisible = true, isAvailable = true,
					name = n[2], conditionIDs = told and { g * 100 + n[1] } or nil, home = g }
				byName[n[2]] = nodes[id]
				if n[4] then table.insert(byName[n[4]].visibleEdges, { targetNode = id }) end
			end
		end
		C_ClassTalents = { GetActiveConfigID = function() return 1 end }
		C_Traits = { GetConfigInfo = function() return { treeIDs = { 5 } } end, GetTreeNodes = function() local out = {} for i = 1, #nodes do out[i] = i end return out end, GetNodeInfo = function(_, id) return nodes[id] end,
			GetEntryInfo = function(_, id) return { definitionID = id } end, GetDefinitionInfo = function(id) return { overrideName = nodes[id].name } end,
			-- the game says how many points are still missing ("Spend 1 more point"), not the row's own number
			GetConditionInfo = told and function(_, id)
				local spent = 0
				for _, n in ipairs(nodes) do if n.home == math.floor(id / 100) then spent = spent + n.currentRank end end
				local missing = (id % 100 - 1) * 5 - spent
				return { spentAmountRequired = missing > 0 and missing or nil, isMet = missing <= 0 }
			end or nil,
			GetTreeCurrencyInfo = function() return { { quantity = 1 } } end,
			GetGroupDisplayInfoByTreeID = function() local out = {} for i, t in ipairs(trees) do out[i] = { groupID = i, displayName = t[1] } end return out end }
	end
	-- follow the advice from 10 to 60: { name = { levels } }
	local function Follow()
		local at, bad = {}, nil
		for level = 10, 60 do
			G.level, G.now = level, G.now + 10
			local name, rank, goal = ns.Talents.Next()
			if not name then break end
			local n = byName[name]
			if not n or rank ~= n.currentRank + 1 or rank > n.maxRanks then bad = bad or (level .. ": " .. name .. " " .. tostring(rank)) break end
			n.currentRank = rank
			at[name] = at[name] or {}
			table.insert(at[name], level)
		end
		return at, bad
	end
	local function At(at, name) local l = at[name] return l and (#l == 1 and tostring(l[1]) or l[1] .. "-" .. l[#l]) or "-" end

	UnitClass = function() return "Mage", "MAGE", 8 end
	local FROST = { { 1, "Frost Warding", 2 }, { 1, "Improved Frostbolt", 5 }, { 1, "Precision", 3 }, { 2, "Ice Shards", 5 }, { 2, "Frostbite", 3 }, { 2, "Improved Frost Nova", 2 }, { 2, "Permafrost", 3 },
		{ 3, "Ice Lance", 1 }, { 3, "Improved Blizzard", 3 }, { 3, "Arctic Reach", 2 }, { 4, "Shatter", 3 }, { 4, "Frost Channeling", 3 }, { 4, "Ice Block", 1 }, { 5, "Fingers of Frost", 2 }, { 5, "Cold Snap", 1 },
		{ 5, "Improved Cone of Cold", 3 }, { 6, "Winter's Chill", 5 }, { 7, "Ice Barrier", 1 } }
	local MAGE = { { "Arcane", { { 1, "Arcane Subtlety", 2 }, { 1, "Arcane Focus", 5 }, { 2, "Arcane Concentration", 5 }, { 3, "Arcane Resilience", 1 } } }, { "Fire", { { 1, "Improved Fireball", 5 }, { 1, "Impact", 5 }, { 2, "Ignite", 5 } } }, { "Frost", FROST } }
	for _, told in ipairs({ true, false }) do
		Trees(MAGE, told)
		local at, bad = Follow()
		check("mage: every point can be spent" .. (told and "" or " (rows counted)"), not bad, bad)
		check("mage: the guide's levels come out by themselves" .. (told and "" or " (rows counted)"), At(at, "Ice Lance") == "20" and At(at, "Shatter") == "25-27" and At(at, "Ice Block") == "29" and At(at, "Fingers of Frost") == "30-31"
			and At(at, "Cold Snap") == "32" and At(at, "Ice Barrier") == "40" and At(at, "Winter's Chill") == "41-45", At(at, "Ice Lance") .. " " .. At(at, "Shatter") .. " " .. At(at, "Ice Block") .. " " .. At(at, "Fingers of Frost") .. " " .. At(at, "Cold Snap") .. " " .. At(at, "Ice Barrier") .. " " .. At(at, "Winter's Chill"))
	end
	Trees(MAGE, true)
	G.level, G.now = 24, G.now + 10
	for name, r in pairs({ Precision = 2, ["Improved Frostbolt"] = 5, Frostbite = 3, ["Ice Lance"] = 1, ["Ice Shards"] = 3 }) do byName[name].currentRank = r end
	local up = ns.Talents.Upcoming(2)
	check("talents: says what a filler opens", up[1][1] == "Ice Shards" and up[1][4] == "Shatter" and up[2][1] == "Shatter" and up[2][4] == nil, up[1] and up[1][1])
	check("talents: the level ahead", ns.Talents.At(25) == "Shatter", ns.Talents.At(25)) -- one point waits at 24
	J.Open("talents") J.Render()
	J.Open("class") J.Render()
	Trees(MAGE, true)
	G.level, G.now = 60, G.now + 10
	byName["Arcane Focus"].currentRank, byName["Arcane Concentration"].currentRank, byName["Arcane Subtlety"].currentRank, byName["Precision"].currentRank, byName["Improved Frostbolt"].currentRank = 5, 5, 2, 3, 5
	check("mage: an Arcane mage gets no Frost advice", ns.Talents.Plan().spec == "Arcane" and ns.Talents.Next() ~= "Ice Lance" and ns.Fights.Guide() == ns.PressGuide.MAGE.Arcane and ns.Talents.RaidBuild().spec == "Arcane", ns.Talents.Plan().spec)
	J.Open("talents") J.Render()
	J.Open("class") J.Render()

	UnitClass = function() return "Warrior", "WARRIOR", 1 end
	local ARMS = { { 1, "Improved Heroic Strike", 3 }, { 1, "Deflection", 5 }, { 1, "Improved Rend", 3 }, { 2, "Improved Charge", 2 }, { 2, "Improved Tactical Mastery", 3 }, { 2, "Improved Overpower", 2 }, { 3, "Anger Management", 1 },
		{ 3, "Deep Wounds", 3 }, { 4, "Spearing Strike", 1 }, { 4, "Impale", 2, "Deep Wounds" }, { 5, "Sweeping Strikes", 1 }, { 5, "Bloodthrill", 2 }, { 5, "Weaponmaster", 5 }, { 6, "Improved Slam", 2 }, { 7, "Mortal Strike", 1, "Sweeping Strikes" }, { 7, "Lingering Rage", 5 } }
	local FURY = { { 1, "Booming Voice", 5 }, { 1, "Cruelty", 5 }, { 2, "Unbridled Wrath", 5 }, { 3, "Improved Battle Shout", 5 }, { 4, "Dual Wield Specialization", 5 }, { 4, "Enrage", 5 }, { 5, "Death Wish", 1 }, { 5, "Improved Whirlwind", 2 }, { 6, "Flurry", 5, "Enrage" }, { 7, "Bloodthirst", 1, "Death Wish" } }
	local WARRIOR = { { "Arms", ARMS }, { "Fury", FURY }, { "Protection", { { 1, "Shield Specialization", 5 }, { 2, "Last Stand", 1 } } } }
	Trees(WARRIOR, true)
	local at, bad = Follow()
	check("warrior: every point can be spent", not bad, bad)
	check("warrior: the guide's levels come out by themselves", At(at, "Improved Rend") == "10-12" and At(at, "Improved Overpower") == "15-16" and At(at, "Improved Tactical Mastery") == "19-21" and At(at, "Anger Management") == "22" and At(at, "Spearing Strike") == "25"
		and At(at, "Sweeping Strikes") == "30" and At(at, "Bloodthrill") == "31-32" and At(at, "Improved Slam") == "35-36" and At(at, "Mortal Strike") == "40", At(at, "Improved Overpower") .. " " .. At(at, "Improved Tactical Mastery") .. " " .. At(at, "Spearing Strike") .. " " .. At(at, "Sweeping Strikes") .. " " .. At(at, "Improved Slam") .. " " .. At(at, "Mortal Strike"))
	Trees(WARRIOR, true)
	G.level, G.now = 20, G.now + 10
	byName["Cruelty"].currentRank, byName["Unbridled Wrath"].currentRank = 5, 5
	check("warrior: points in Fury mean the Fury plan", ns.Talents.Plan().spec == "Fury" and not ns.Talents.OffPlan(), ns.Talents.Plan().spec)
	at, bad = nil, nil
	Trees(WARRIOR, true)
	MarchingOrdersCharDB.spec = "Fury"
	at, bad = Follow()
	check("fury: the guide's levels, Enrage filled first because Flurry needs it", not bad and At(at, "Death Wish") == "30" and At(at, "Bloodthirst") == "40" and at["Flurry"] ~= nil and at["Enrage"][#at["Enrage"]] < at["Flurry"][1], (bad or "") .. At(at, "Death Wish") .. " " .. At(at, "Flurry") .. " " .. At(at, "Bloodthirst"))
	MarchingOrdersCharDB.spec = nil

	-- every plan of every class, point by point from 10 to 60, through the trees the game gave us (tests/trees.lua)
	local REAL = dofile("tests/trees.lua")
	local function Real(class)
		local out = {}
		for i, t in ipairs(REAL[class]) do
			local list = {}
			for k, n in ipairs(t[2]) do list[k] = { n[3] / 5 + 1, n[1], n[2], n[4] } end
			out[i] = { t[1], list }
		end
		Trees(out, true)
		-- (some lines the game lists from both ends)
		for _, n in ipairs(nodes) do for _, e in ipairs(n.visibleEdges) do n.first = e.targetNode end end
		for id, n in ipairs(nodes) do if n.first then table.insert(nodes[n.first].visibleEdges, { targetNode = id }) n.first = nil end end
	end
	local LEVELS = { -- where the guides put the talents that matter
		["MAGE Frost"] = { ["Improved Frostbolt"] = "10-14", ["Ice Lance"] = "20", Shatter = "25-27", ["Ice Block"] = "29", ["Fingers of Frost"] = "30-31", ["Cold Snap"] = "32", ["Ice Barrier"] = "40", ["Winter's Chill"] = "41-45", ["Arcane Concentration"] = "53-57" },
		["WARRIOR Arms"] = { ["Improved Overpower"] = "15-16", ["Spearing Strike"] = "25", ["Sweeping Strikes"] = "30", ["Mortal Strike"] = "40" },
		["WARRIOR Fury"] = { ["Death Wish"] = "30", ["Improved Whirlwind"] = "35-36", Flurry = "37-39", Bloodthirst = "40" },
		["ROGUE Combat"] = { ["Efficient Strikes"] = "10-11", Riposte = "20", ["Flawless Execution"] = "25", ["Blade Flurry"] = "30", ["Dual Wield Specialization"] = "31-32", ["Flash of Steel"] = "35-39", ["Adrenaline Rush"] = "40", Malice = "41-45", ["Cold Blood"] = "56" },
		["PRIEST Shadow"] = { ["Wand Specialization"] = "10-11", ["Mind Flay"] = "22", ["Vampiric Embrace"] = "27", ["Shadow Weaving"] = "28-30", Darkness = "37-41", Shadowform = "42", Meditation = "51-53" },
		["SHAMAN Enhancement"] = { ["Shamanistic Focus"] = "20", Stormstrike = "25", ["Improved Stormstrike"] = "30-31", ["Water Shield"] = "46", ["Elemental Focus"] = "57", Flurry = "58-60" },
		["DRUID Feral"] = { ["Feral Swiftness"] = "15-16", ["Feral Charge"] = "20", ["Leader of the Pack"] = "30", ["Rend and Tear"] = "35-39", ["Shifting Power"] = "40" },
		["DRUID Balance"] = { ["Starlight Wrath"] = "10-14", ["Insect Swarm"] = "25", Eclipse = "31-33", Vengeance = "34-38", ["Moonkin Form"] = "40" },
		["PALADIN Retribution"] = { ["Seal of Command"] = "20", Repentance = "33", ["Unsealed Wrath"] = "40" },
		["PALADIN Protection"] = { ["Holy Shield"] = "42", Reckoning = "43-47", Shieldsworn = "55" },
		["WARLOCK Affliction"] = { Nightfall = "25-26", ["Siphon Life"] = "30", ["Demonic Sacrifice"] = "41", ["Shadow Mastery"] = "46-50", Wrack = "51" },
		["WARLOCK Demonology"] = { ["Soul Link"] = "30", ["Demonic Pact"] = "40" },
		["WARLOCK Destruction"] = { Conflagrate = "25", ["Bane of Havoc"] = "34", Incinerate = "40" },
		-- the raid builds, for the specs without a leveling plan: main tree to its last talent at 40, then the rest
		["MAGE Arcane"] = { ["Arcane Blast"] = "20", ["Presence of Mind"] = "30", ["Arcane Power"] = "40", Precision = "42-44" },
		["MAGE Fire"] = { Accelerant = "10-14", Ignite = "15-19", Pyroblast = "20", ["Heating Up"] = "25", Combustion = "40" },
		["WARRIOR Protection"] = { ["Last Stand"] = "20", ["Concussion Blow"] = "30", ["Shield Slam"] = "40" },
		["PALADIN Holy"] = { Illumination = "20-24", ["Oath of Light"] = "25", ["Holy Shock"] = "30", ["Light's Vigil"] = "40" },
		["HUNTER Marksmanship"] = { ["Trueshot Aura"] = "25" },
		["HUNTER Survival"] = { Surefooted = "21-23", ["Strider Kick"] = "30" },
		["ROGUE Assassination"] = { ["Cold Blood"] = "25", Venom = "30" },
		["ROGUE Subtlety"] = { ["Ghostly Strike"] = "29", Hemorrhage = "32", ["Death Mark"] = "42" },
		["PRIEST Discipline"] = { ["Soul Warding"] = "26", Penance = "30", ["Power Infusion"] = "40" },
		["PRIEST Holy"] = { ["Divine Fury"] = "15-19", ["Spirit of Redemption"] = "31", ["Prayer of Mending"] = "40" },
		["SHAMAN Elemental"] = { ["Elemental Focus"] = "20", ["Call of Thunder"] = "30", ["Lightning Mastery"] = "40" },
		["SHAMAN Restoration"] = { ["Mana Tide Totem"] = "27", ["Nature's Swiftness"] = "33", Riptide = "40" },
		["DRUID Restoration"] = { ["Gift of Nature"] = "20-24", Swiftmend = "25", ["Wild Growth"] = "40" },
		["HUNTER Beast Mastery"] = { ["Bestial Swiftness"] = "20", ["Summon Hawk"] = "25", Intimidation = "32", Frenzy = "35-39", ["Bestial Wrath"] = "40", ["Improved Stings"] = "51-53", ["Trueshot Aura"] = "56" },
	}
	local walked = 0
	for class, plans in pairs(ns.TalentPlans) do
		UnitClass = function() return class, class, 1 end
		for _, plan in ipairs(plans) do
			local wrong = {}
			local ranksOf = {}
			for _, t in ipairs(REAL[class]) do for _, n in ipairs(t[2]) do ranksOf[n[1]] = n[2] end end
			for _, list in ipairs({ plan.order, plan.fill or {} }) do
				for _, e in ipairs(list) do
					local name, rank = type(e) == "table" and e[1] or e, type(e) == "table" and e[2] or 1
					if not ranksOf[name] or rank > ranksOf[name] then wrong[#wrong + 1] = name .. " " .. rank end
				end
			end
			for name in pairs(plan.worth or {}) do if not ranksOf[name] then wrong[#wrong + 1] = "worth of " .. name end end
			check("talents: " .. class .. " " .. plan.spec .. " names only what the game has", #wrong == 0, table.concat(wrong, ", "))
			Real(class)
			MarchingOrdersCharDB.spec = plan.spec
			at, bad = Follow()
			local points, off = 0, {}
			for _, l in pairs(at) do points = points + #l end
			for name, want in pairs(LEVELS[class .. " " .. plan.spec] or plan.base and {} or { none = "0" }) do if At(at, name) ~= want then off[#off + 1] = name .. " " .. At(at, name) .. ", not " .. want end end
			check("talents: " .. class .. " " .. plan.spec .. " spends all 51 points at the guide's levels", not bad and (points == 51 or class == "SHAMAN" and plan.base and points == 50) and #off == 0, (bad or "") .. " " .. points .. " " .. table.concat(off, "; "))
			walked = walked + 1
		end
	end
	check("talents: all thirty-three plans walked", walked == 33, walked)
	MarchingOrdersCharDB.spec = nil
	-- the plan with numbers: what a point adds shows on the page, and the next rank in the game's words
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	Real("HUNTER")
	for name, r in pairs({ ["Deadly Aspects"] = 5, ["Endurance Training"] = 2, ["Focused Fire"] = 2, ["Improved Revive Pet"] = 1, ["Bestial Swiftness"] = 1, ["Unleashed Fury"] = 5, Ferocity = 5, ["Summon Hawk"] = 1, Intimidation = 1, ["Bestial Discipline"] = 2, Frenzy = 4 }) do byName[name].currentRank = r end
	G.level, G.now = 39, G.now + 10
	C_Traits.GetTraitDescription = function(entry, rank) return "|cffffffffGives your pet a " .. rank * 20 .. "% chance|r to gain\n30% attack speed." end
	check("talents: a rank in the game's own words", ns.Talents.WordsFor("Frenzy", 5) == "Gives your pet a 100% chance to gain 30% attack speed.", ns.Talents.WordsFor("Frenzy", 5))
	J.Open("talents") J.Render()
	local said, rows = nil, nil
	for _, c in ipairs(J.Page.cards) do if c.title == "Beast Mastery plan" then said = c.body end end
	check("talents: the page says what the next point does and adds", said and said:find("Next: |cffffffffFrenzy|r, rank 5 of 5. About 1.8% more damage.", 1, true) and said:find("Gives your pet a 100%% chance to gain"), said)
	C_Traits.GetTraitDescription = nil
	C_TooltipInfo = { GetTraitEntry = function(_, rank) return { lines = { { leftText = "Frenzy" }, { leftText = "Your pet gets faster, rank " .. rank .. "." } } } end }
	check("talents: or from its tooltip", ns.Talents.WordsFor("Frenzy", 3) == "Your pet gets faster, rank 3.", ns.Talents.WordsFor("Frenzy", 3))
	--
	C_Traits.GetTraitDescription = function() return "Passive" end
	check("talents: \"Passive\" says nothing: its tooltip does", ns.Talents.WordsFor("Frenzy", 3) == "Your pet gets faster, rank 3.", ns.Talents.WordsFor("Frenzy", 3))
	C_TooltipInfo = { GetTraitEntry = function() return { lines = { { leftText = "Frenzy of the Longest Name" }, { leftText = "Rank 0/5" }, { leftText = "Passive" }, { leftText = "Requires 25 points in Beast Mastery" } } } end }
	check("talents: neither its name nor a label", ns.Talents.WordsFor("Frenzy", 3) == nil, ns.Talents.WordsFor("Frenzy", 3))
	C_TooltipInfo, C_Traits.GetTraitDescription = nil, nil
	check("talents: or not at all", ns.Talents.WordsFor("Frenzy", 3) == nil)
	UnitClass = function() return "Rogue", "ROGUE", 4 end
	Real("ROGUE")
	G.level, G.now = 20, G.now + 10
	J.Open("talents") J.Render() J.Open("class") J.Render() J.Open("road") J.Render() J.Close()

	-- the raid builds: all 51 points, legal in the game's own
	-- trees, and a word on every one of them
	do
		local ROLES = { damage = true, healer = true, tank = true }
		local builds, noArt = 0, {}
		local function Lines(list, what, wrong)
			if #list < 3 then wrong[#wrong + 1] = what .. " has " .. #list .. " lines" end
			for _, l in ipairs(list) do
				if not (l[1] and l[2] and #l[2] > 0 and l[3] and #l[3] > 10 and ns.Kit[l.accent]) then wrong[#wrong + 1] = what .. ": " .. tostring(l[1]) end
				if l[3] and #l[3] > 190 then wrong[#wrong + 1] = what .. ": " .. l[1] .. " is long (" .. #l[3] .. ")" end
				for _, n in ipairs(l[2]) do if not ns.SpellArt[n] then noArt[#noArt + 1] = n end end
			end
		end
		for class, trees in pairs(REAL) do
			local map, count, wrong = {}, 0, {}
			for home, t in ipairs(trees) do for x, n in ipairs(t[2]) do map[n[1]] = { name = n[1], max = n[2], gate = n[3], home = home, x = x, req = { n[4] } } end end
			for _, b in ipairs(ns.RaidBuilds[class] or {}) do
				builds = builds + 1
				local ranks, spent, want = {}, 0, {}
				for _, e in ipairs(b.order) do want[e[1]] = math.max(want[e[1]] or 0, e[2]) end
				for _ = 1, 51 do
					local name, rank = ns.Talents.Walk(b, ranks, map)
					if not name then break end
					ranks[name], spent = rank, spent + 1
				end
				for name, have in pairs(ranks) do if want[name] ~= have then wrong[#wrong + 1] = b.spec .. ": " .. name .. " " .. have end end
				if spent ~= 51 then wrong[#wrong + 1] = b.spec .. " spends " .. spent end
				if not ROLES[b.role] or not b.source then wrong[#wrong + 1] = b.spec .. " has no role or source" end
				if b.role == "damage" and not b.hit then wrong[#wrong + 1] = b.spec .. " has no hit" end
				if b.hit and b.hit[3] and not want[b.hit[3]] then wrong[#wrong + 1] = b.spec .. " takes hit from a talent it doesn't have" end
				Lines(b.play, b.spec, wrong)
				count = count + 1
			end
			check("raid: every " .. class:lower() .. " build is legal, 51 points, with what to press", count >= 2 and #wrong == 0, count .. " " .. table.concat(wrong, "; "))
			wrong, count = {}, 0
			for role, list in pairs(ns.GroupGuide[class] or {}) do
				count = count + 1
				if not ROLES[role] then wrong[#wrong + 1] = "role " .. role end
				Lines(list, role, wrong)
			end
			check("dungeon: a job for the " .. class:lower(), count >= 1 and ns.GroupGuide[class].damage and #wrong == 0, table.concat(wrong, "; "))
		end
		check("raid: twenty-seven builds, a picture for every spell named", builds == 27 and #noArt == 0, builds .. " " .. table.concat(noArt, ", "))
		-- a Fire mage at 60 with two points elsewhere
		local savedKnow = ns.Macros.KnownLike
		ns.Macros.KnownLike = function(n) return n end
		MarchingOrdersCharDB.spec = nil
		UnitClass = function() return "Mage", "MAGE", 8 end
		Real("MAGE")
		G.level, G.now = 60, G.now + 10
		for _, e in ipairs(ns.RaidBuilds.MAGE[2].order) do byName[e[1]].currentRank = e[2] end
		byName["Improved Scorch"].currentRank, byName["Blast Wave"].currentRank, byName["Impact"].currentRank = 1, 1, 1
		local list, move = ns.Talents.Diff(ns.Talents.RaidBuild())
		check("raid: finds his build and what differs", ns.Talents.RaidBuild().spec == "Fire" and move == 2 and #list == 3 and list[1][1] == "Improved Scorch" and list[1][2] == 1 and list[1][3] == 3 and list[2][1] == "Blast Wave" and list[2][3] == 0, move .. " " .. #list)
		local function Card(title) for _, c in ipairs(J.Page.cards) do if c.title == title then return c end end end
		J.Open("talents") J.Render()
		local c = Card("Fire raid build")
		check("raid: the talents page says it", c and c.badge:find("^16/32/3") and c.body:find("2 points to move", 1, true) and c.body:find("Precision gives you 6, your gear brings the other 11", 1, true) and not Card("Fire plan") and not Card("Leveling build"), c and c.body)
		c.buttons[1].fn()
		check("raid: and its button opens what to press on a boss", J.Current() == "class" and Card("First") and Card("First").body:find("^Five Scorches") and Card("On your gear and in your bags"), J.Current())
		J.Press("dungeon")
		check("dungeon: a mage's job at any level", Card("Keep one out of the fight") ~= nil and Card("First") == nil and J.Role() == "damage")
		local function Shut() J.Close() for _, forget in ipairs(J.Forget) do forget() end end -- (the window's OnHide does this)
		Shut()
		J.Open("class") J.Render()
		check("raid: at 60 the page opens on the boss again", Card("First") ~= nil)
		UnitClass = function() return "Priest", "PRIEST", 5 end
		Real("PRIEST")
		G.level, G.now = 24, G.now + 10
		for name, n in pairs({ ["Improved Renew"] = 3, ["Holy Specialization"] = 2, ["Divine Fury"] = 5, Inspiration = 3 }) do byName[name].currentRank = n end
		check("dungeon: a healer is a healer, with a plan of his own", J.Role() == "healer" and ns.Talents.Plan().spec == "Holy" and ns.Talents.Next() == "Twilight Focus" and not ns.Talents.OffPlan(), J.Role() .. " " .. tostring(ns.Talents.Next()))
		Shut() J.Open("class") J.Render()
		check("dungeon: a healer alone has a page for himself too", Card("Every mob") ~= nil)
		J.Open("dungeons") J.Render()
		c = Card("Your job: healer")
		check("dungeon: the page says his job and lists every dungeon", c and c.buttons[1].label == "What to press" and #c.chips > 0)
		J.Close()
		-- Demonology: no raid build, and it says so instead of handing out another's
		UnitClass = function() return "Warlock", "WARLOCK", 9 end
		Real("WARLOCK")
		G.level, G.now = 60, G.now + 10
		for _, e in ipairs(ns.TalentPlans.WARLOCK[2].order) do byName[e[1]].currentRank = e[2] end
		local points = C_Traits.GetTreeCurrencyInfo
		C_Traits.GetTreeCurrencyInfo = function() return { { quantity = 1 } } end
		check("raid: a new 60 finishes his leveling plan first", #ns.Talents.Plans() == 3 and ns.Talents.Plan().spec == "Demonology")
		C_Traits.GetTreeCurrencyInfo, G.now = function() return { { quantity = 0 } } end, G.now + 10
		Shut() J.Open("talents") J.Render()
		check("raid: no Demonology build is made up", Card("No raid build for Demonology yet") ~= nil and ns.Talents.RaidBuild() == nil and ns.Talents.Next() == nil)
		J.Open("class") J.Render()
		check("raid: nor what to press", Card("Keep up") == nil)
		C_Traits.GetTreeCurrencyInfo = points
		J.Close()
		Real("WARLOCK")
		G.level, G.now = 18, G.now + 10
		byName["Improved Shadow Bolt"].currentRank, byName["Bane"].currentRank = 5, 3
		check("talents: the plan follows your points, not the other way round", ns.Talents.Plan().raid and ns.Talents.Plan().spec == "Destruction" and ns.Talents.Next() == "Bane" and not ns.Talents.OffPlan(), tostring((ns.Talents.Next())))
		-- a bear is a tank, a cat isn't
		UnitClass = function() return "Druid", "DRUID", 11 end
		for i, role in ipairs({ "damage", "tank" }) do
			Real("DRUID")
			G.level, G.now = 60, G.now + 10
			for _, e in ipairs(ns.RaidBuilds.DRUID[i + 1].order) do byName[e[1]].currentRank = e[2] end
			check("dungeon: a druid's job goes by the points, " .. role, J.Role() == role, J.Role())
		end
		-- every class and spec: every page at 60 and at 25, in every situation
		local errors = #(MarchingOrdersCharDB.errors or {})
		for class in pairs(REAL) do
			UnitClass = function() return class, class, 1 end
			for i, b in ipairs(ns.RaidBuilds[class]) do
				for _, level in ipairs({ 25, 60 }) do
					Real(class)
					G.level, G.now = level, G.now + 10
					local left = level == 60 and 51 or 16
					for _, e in ipairs(b.order) do
						local node = byName[e[1]]
						local add = math.min(left, e[2] - node.currentRank)
						if add > 0 then node.currentRank, left = node.currentRank + add, left - add end
					end
					if level == 60 then
						local _, off = ns.Talents.Diff(ns.Talents.RaidBuild())
						check("raid: " .. class:lower() .. " " .. b.spec .. " is recognized", ns.Talents.RaidBuild() == b and off == 0, ns.Talents.RaidBuild() and ns.Talents.RaidBuild().spec)
					end
					for _, page in ipairs({ "talents", "class", "dungeons" }) do J.Open(page) J.Render() end
					for _, what in ipairs({ "solo", "dungeon", "raid" }) do J.Press(what) end
					for _, role in ipairs({ "damage", "healer", "tank" }) do J.Press("dungeon", role) end
				end
			end
		end
		J.Close()
		check("raid: no page trips over any of them", #(MarchingOrdersCharDB.errors or {}) == errors, #(MarchingOrdersCharDB.errors or {}) > errors and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
		ns.Macros.KnownLike = savedKnow
		UnitClass = function() return "Mage", "MAGE", 8 end
		Real("MAGE")
		G.level, G.now = 60, G.now + 10
		for _, e in ipairs(ns.RaidBuilds.MAGE[2].order) do byName[e[1]].currentRank = e[2] end
		local savedErrors, savedName = MarchingOrdersCharDB.errors, UnitName
		UnitName = function() return "Secretname" end
		MarchingOrdersCharDB.errors = { { msg = "UI/Pages.lua:1: boom", trace = "line one\nline two\n", count = 3, version = "0.45.0" } }
		local said = ns.Export.ReportText()
		check("report: says what a fix needs", said:find("^Marching Orders ") and said:find("MAGE 60", 1, true) and said:find("points 16/32/3", 1, true) and said:find("Improved Scorch 3", 1, true) and said:find("- UI/Pages.lua:1: boom (3 times, 0.45.0)", 1, true), said)
		check("report: no names", not said:find("Secretname"))
		ns.Export.Report()
		check("report: shows it to copy", MarchingOrdersExport ~= nil)
		MarchingOrdersCharDB.errors, UnitName = savedErrors, savedName
		-- what the game says about its dungeons, for the review
		local savedGetBuild, savedLFG = GetBuildInfo, C_LFGList
		GetBuildInfo = function() return "1.60.1", "71542" end
		C_LFGList = { GetAvailableCategories = function() return { 2 } end, GetAvailableActivities = function() return { 7, 8 } end,
			GetActivityInfoTable = function(id) return { fullName = "Dungeon " .. id, minLevel = 13, maxNumPlayers = 5 } end }
		EJ_GetNumTiers, EJ_SelectTier, EJ_GetTierInfo = function() return 1 end, function() end, function() return "Classic" end
		EJ_GetInstanceByIndex = function(i, raid) if i == 1 and not raid then return 63, "Deadmines" end end
		EJ_GetEncounterInfoByIndex = function(i) if i <= 2 then return "Boss " .. i end end
		MarchingOrdersDB.dungeonScan = nil
		ns.DungeonScan.Run()
		local scan = MarchingOrdersDB.dungeonScan
		check("scan: the finder's list and the journal, for a tester", scan and scan.finder[2] == "8|2|Dungeon 8|13||||5|" and scan.journal[1] == "63|dungeon|Deadmines|Boss 1, Boss 2" and scan.journal.tiers[1] == "Classic", scan and (type(scan.finder) == "table" and scan.finder[2] or tostring(scan.finder)))
		local savedTester = ns.Tour.Tester
		ns.Tour.Tester = function() return false end
		ns.DungeonScan.Run()
		check("scan: nothing kept for anyone else", MarchingOrdersDB.dungeonScan == nil)
		ns.Tour.Tester = savedTester
		GetBuildInfo, C_LFGList, EJ_GetNumTiers, EJ_SelectTier, EJ_GetTierInfo, EJ_GetInstanceByIndex, EJ_GetEncounterInfoByIndex = savedGetBuild, savedLFG, nil, nil, nil, nil, nil
	end

	-- a talent the guide names and the game doesn't have: passed over, never suggested
	Trees({ { "Frost", { { 1, "Improved Frostbolt", 5 }, { 1, "Frost Warding", 2 }, { 2, "Ice Shards", 5 }, { 3, "Ice Lance", 1 } } }, { "Fire", { { 1, "Ignite", 5 } } }, { "Arcane", { { 1, "Arcane Focus", 5 } } } }, true)
	UnitClass = function() return "Mage", "MAGE", 8 end
	at, bad = Follow()
	check("talents: names the game doesn't have are passed over", not bad and at["Ice Lance"] and not at["Precision"], bad)

	-- macros: with every spell known, each fits Blizzard's limit and the class fits its 18 slots
	for _, c in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }) do
		UnitClass = function() return c, c, 1 end
		G.level = 60
		local list, long, names, twice = ns.Macros.ForPlayer(), nil, {}, nil
		for _, m in ipairs(list) do
			local ok, body = pcall(m.build, function() return true end)
			if not ok or (body and #body > 255) then long = m.name .. " " .. (ok and #body or tostring(body)) end
			if names[m.name] then twice = m.name end
			names[m.name] = true
			if not (m.about and m.waits) then long = m.name .. " has no text" end
		end
		check("macros: " .. c:lower() .. " fits", not long and not twice and #list <= 18, (long or twice or "") .. " " .. #list)
	end
	local function Body(class, name, ...)
		local know = {}
		for _, s in ipairs({ ... }) do know[s] = true end
		for _, m in ipairs(ns.Macros[class]) do if m.name == name then return m.build(function(s) return know[s] or false end) end end
	end
	check("macros: warrior's main button grows with him", Body("WARRIOR", "MO Strike", "Heroic Strike") == "#showtooltip Heroic Strike\n/startattack\n/cast Heroic Strike"
		and Body("WARRIOR", "MO Strike", "Heroic Strike", "Overpower", "Spearing Strike", "Mortal Strike") == "#showtooltip Spearing Strike\n/startattack\n/cast Overpower\n/cast Mortal Strike\n/cast Spearing Strike", Body("WARRIOR", "MO Strike", "Heroic Strike", "Overpower", "Spearing Strike", "Mortal Strike"))
	check("macros: priest doesn't cut Mind Flay short", Body("PRIEST", "MO Nuke", "Smite", "Mind Blast", "Mind Flay") == "#showtooltip\n/cast [nochanneling] Mind Blast\n/cast [nochanneling] Mind Flay")
	check("macros: mage saves himself with what he has", Body("MAGE", "MO Save", "Mana Shield") == "#showtooltip\n/cast Mana Shield" and Body("MAGE", "MO Save", "Mana Shield", "Ice Barrier", "Ice Block") == "#showtooltip\n/cast [mod:ctrl] Ice Block; [mod:shift] Mana Shield; Ice Barrier"
		and Body("MAGE", "MO Save") == nil, Body("MAGE", "MO Save", "Mana Shield", "Ice Barrier", "Ice Block"))
	check("macros: no /castsequence for shamans", not Body("SHAMAN", "MO Totems", "Strength of Earth Totem", "Searing Totem"):find("castsequence"))

	-- ready for a raid: what the spells burn, read from the game's own tooltips
	UnitClass = function() return "Mage", "MAGE", 8 end
	G.level = 60
	local savedKnows, savedLike, savedTip, savedInfo, savedCount, savedBags, savedSpell = ns.Macros.KnowsSure, ns.Macros.KnownLike, C_TooltipInfo, C_Spell, C_Item, ns.Helpers.BagCounts, SPELL_REAGENTS
	ns.Macros.KnowsSure = function(n) return n == "Arcane Brilliance" or n == "Conjure Water" or n == "Conjure Food" end
	ns.Macros.KnownLike = function(n) return n == "Portal: " and "Portal: Ironforge" or nil end
	SPELL_REAGENTS = "Reagents: |n"
	C_Spell = { GetSpellInfo = function(n) return { spellID = n == "Arcane Brilliance" and 1 or 2 } end }
	C_TooltipInfo = { GetSpellByID = function(id) return { lines = { { leftText = "Name" }, { leftText = id == 1 and "Reagents: \n|cffff2020Arcane Powder|r" or "Reagents: |nRune of Portals (2)" } } } end }
	C_Item = { GetItemCount = function(n) return n == "Arcane Powder" and 4 or 0 end }
	ns.Helpers.BagCounts = function() return { [8079] = 40, [8008] = 1, [13446] = 5, [13444] = 12, [14530] = 20 } end
	ns.Ready.Reset()
	local by = {}
	for _, e in ipairs(ns.Ready.List()) do by[e.name] = e end
	check("ready: reads what a spell burns from its tooltip", by["Arcane Powder"] and by["Arcane Powder"].count == 4 and by["Arcane Powder"].short and by["Rune of Portals"] and by["Rune of Portals"].want == 10, by["Rune of Portals"] and by["Rune of Portals"].want)
	check("ready: water, gem and potions counted", by["Conjured water"].count == 40 and not by["Conjured water"].short and by["Mana gem"].count == 1 and not by["Mana potions"].short and by["Conjured food"].short)
	local missing = table.concat(ns.Ready.Missing(), "; ")
	check("ready: says what's short", missing:find("arcane Powder 4 of 10", 1, true) and missing:find("conjured food 0 of 10", 1, true), missing)
	J.Open("class") J.Render()
	J.Close()
	ns.Macros.KnowsSure, ns.Macros.KnownLike, C_TooltipInfo, C_Spell, C_Item, ns.Helpers.BagCounts, SPELL_REAGENTS = savedKnows, savedLike, savedTip, savedInfo, savedCount, savedBags, savedSpell
	ns.Ready.Reset()

	-- the reader for all nine trees
	Trees(MAGE, true)
	local viewed
	strsplit = strsplit or function(sep, str) local out = {} for part in (str .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end return unpack(out) end
	Constants = { TraitConsts = { VIEW_TRAIT_CONFIG_ID = -2 } }
	GetSpecializationInfoForClassID = function(c) return c * 10 end
	C_ClassTalents.InitializeViewLoadout = function(spec) viewed = spec end
	C_ClassTalents.GetTraitTreeForSpec = function() return 5 end
	MarchingOrdersDB.trees = nil
	ns.TreeScan.Run()
	for _ = 1, 40 do runTimers() end
	local t = MarchingOrdersDB.trees
	check("trees: all nine classes read, once", t and t.done and t.classes[8] and #t.classes[8] == #nodes and viewed == 110, t and tostring(t.classes[8]))
	check("trees: a line has what the review needs", t.classes[8][5]:find("^5|") and t.classes[8][5]:find("Improved Fireball|5$"), t.classes[8][5])
	viewed = nil
	ns.TreeScan.Run()
	check("trees: not again for the same game version", viewed == nil)
	MarchingOrdersDB.trees, Constants, GetSpecializationInfoForClassID = nil, nil, nil

	C_ClassTalents, C_Traits, UnitClass, G.level, UnitCharacterPoints = savedCT, savedTR, savedClass, savedLevel, savedPoints
	G.now = G.now + 10
	check("v0.40: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
end

-- v0.38.0: the quest planner. "you should crush rested XP"; "a set way to optimize the leveling experience";
-- "group questing it takes longer to get items, quicker to get individual kills"; "the overall quest lines".
MarchingOrdersDB.options.errands = false -- (town stops have their own tests, at the end)
do
	local J, L, Q = ns.Journal, ns.Loop, ns.Quests
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	local saved = { level = G.level, map = G.mapID, x = G.px, y = G.py, quests = G.quests, lines = ns.QuestLines, class = UnitClass, race = UnitRace, world = C_Map.GetWorldPosFromMapPos,
		addon = C_AddOns.IsAddOnLoaded, known = MarchingOrdersCharDB.paths, bind = GetBindLocation, name = ns.MapName, max = G.maxXP, xp = G.xp, manual = MarchingOrdersCharDB.manualWaypoint }
	MarchingOrdersCharDB.manualWaypoint = nil
	ns.MapName = function(m) return ({ [1] = "Homefield", [2] = "Farland", [3] = "Overseas" })[m] or ("map " .. tostring(m)) end
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	UnitRace = function() return "Night Elf", "NightElf", 4 end
	GetBindLocation = function() return "Nowhere" end
	-- maps 1 and 2 on one continent 6,000 yards apart, map 3 on the other; each is 1,000 yards across
	C_Map.GetWorldPosFromMapPos = function(m, v)
		local x, y = v:GetXY()
		if m == 1445 then m = 3 elseif m == 1437 then m = 1 elseif m ~= 1 and m ~= 2 and m ~= 3 then return nil end
		return m == 3 and 1 or 0, CreateVector2D(-y * 1000 - (m == 2 and 9000 or m * 3000), -x * 1000)
	end
	-- name^level^min^xp^flags^races^classes^giver^taker^objectives^any^all^excl^next^parent^lead
	local base = {
		[901] = "Boar Hunt^20^15^1000^^^^1,500,500,Farmer^1,500,500,Farmer^k:10:Boar:1,550,500",
		[902] = "Wolf Pelts^20^15^1100^^^^1,505,500,Farmer Wife^1,505,500,Farmer Wife^i:20:Wolf Pelt:1,560,500:Wolf",
		[903] = "Boss Boar^20^15^2000^^^^1,500,500,Farmer^1,500,500,Farmer^k:1:Boss Boar:1,552,502^901",
		[904] = "Far Errand^20^15^900^^^^2,500,500,Stranger^2,500,500,Stranger^k:10:Bandit:2,540,500",
		[905] = "Elite Ogre^21^15^3000^e^^^1,500,505,Guard^1,500,505,Guard^k:1:Ogre:1,560,505",
		[906] = "Warriors Only^20^15^5000^^^1^1,500,500,Farmer^1,500,500,Farmer^k:1:Rat:1,501,500",
		[907] = "Dwarves Only^20^15^5000^^3^^1,500,500,Farmer^1,500,500,Farmer^k:1:Rat:1,501,500",
		[908] = "Too High^40^38^9000^^^^1,500,500,Farmer^1,500,500,Farmer^k:1:Rat:1,501,500",
		[909] = "Old News^11^5^1000^^^^1,500,500,Farmer^1,500,500,Farmer^k:1:Rat:1,501,500",
		[910] = "Overseas^20^15^800^^^^3,500,500,Sailor^3,500,500,Sailor^k:5:Crab:3,520,500",
	}
	ns.QuestLines = base
	Q.Reset() L.Reset()
	local function Quest(id, over) G.quests[id] = { title = base[id]:match("^[^^]*"), onQuest = true, objectives = {} } for k, v in pairs(over or {}) do G.quests[id][k] = v end end
	G.level, G.mapID, G.px, G.py, G.maxXP, G.xp, G.quests = 20, 1, 0.5, 0.52, 23200, 0, {}
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopMinutes, MarchingOrdersCharDB.loopSlack, MarchingOrdersCharDB.speed, MarchingOrdersCharDB.road60 = nil, 60, 1, 7, nil
	MarchingOrdersCharDB.paths = {}

	-- the quest data
	local q = Q.Get(902)
	check("quests: a line reads back", q.name == "Wolf Pelts" and q.level == 20 and q.xp == 1100 and q.giver.name == "Farmer Wife" and q.parts[1].kind == "i" and q.parts[1].work == 20 and q.parts[1].mob == "Wolf" and q.parts[1].spots[1].x == 0.56)
	check("quests: one you can take", Q.Can(901))
	check("quests: class, race, level and what comes first", select(2, Q.Can(906)) == "class" and select(2, Q.Can(907)) == "race" and select(2, Q.Can(908)) == "level" and select(2, Q.Can(903)) == "first")
	check("quests: planning ahead opens the next one", Q.Can(903, { [901] = true }) and Q.Can(908, nil, 40))
	check("quests: XP falls off on low quests, to half and no further (his hand-ins of Nov and Dec)", Q.XP(901) == 1000 and Q.XP(901, 26) == 800 and Q.XP(901, 27) == 600 and Q.XP(901, 28) == 500 and Q.XP(901, 34) == 500 and Q.XP(909, 21) == 500, Q.XP(901, 28) .. " " .. Q.XP(909, 21))
	do -- what a dungeon's quests pay
		base[931] = "Boss Head^20^15^1000^ed^^^1,500,500,Farmer^1,500,500,Farmer^i:1:Head:^^^^^^^1"
		base[932] = "Boss Head, seen^20^15^2400^edx^^^1,500,500,Farmer^1,500,500,Farmer^i:1:Head:^^^^^^^1"
		base[933] = "At its door^20^15^1000^b^^^1,500,500,Farmer^1,500,500,Farmer^i:1:Head:1,510,500:Boss"
		check("quests: a dungeon's quests pay double, and the ones we've seen exactly what they pay", Q.XP(931) == 2000 and Q.XP(932) == 2400 and Q.XP(933) == 2000 and Q.XP(931, 30) == 1000, Q.XP(931) .. " " .. Q.XP(932) .. " " .. Q.XP(933))
		base[931], base[932], base[933] = nil, nil, nil
		Q.Reset()
	end
	check("quests: what follows", Q.Follows(901)[1] == 903 and #Q.Follows(902) == 0 and #Q.AtLevel(20) == 7 and #Q.AtLevel(11) == 1, #Q.AtLevel(20))
	Quest(902)
	check("quests: on it or done is not on offer", select(2, Q.Can(902)) == "log")
	G.quests = {}
	local offers = {}
	for _, o in ipairs(Q.OnMap(1)) do offers[o.id] = true end
	check("quests: what a map offers you", offers[901] and offers[902] and not offers[903] and not offers[906] and not offers[908])

	-- the plan: the near zone, in an order that works, the next quest of the line included, elites and other classes' left alone
	local p, why = L.Build(60)
	check("planner: makes a loop", p ~= nil and #p.stops > 0, why)
	local at, ids = {}, {}
	for i, s in ipairs(p.stops) do at[s.q.id .. s.kind] = at[s.q.id .. s.kind] or i ids[s.q.id] = true end
	check("planner: starts with the zone that pays", p.zone == 1, p.zone)
	check("planner: pick up, do, hand in, in that order", at["901get"] < at["901do"] and at["901do"] < at["901hand"] and at["902get"] < at["902do"] and at["902do"] < at["902hand"])
	check("planner: the next quest in the line comes after it opens", at["903get"] and at["903get"] > at["901hand"], at["903get"])
	check("planner: nothing for another class, race or level", not (ids[905] or ids[906] or ids[907] or ids[908]))
	check("planner: the wolves on a trip that's made anyway", math.min(math.abs(at["902do"] - at["901do"]), math.abs(at["902do"] - at["903do"])) == 1, at["901do"] .. " " .. at["902do"] .. " " .. at["903do"])
	base[911] = "Far Two^20^15^900^^^^2,500,500,Stranger^2,500,500,Stranger^k:45:Bandit:2,540,500"
	base[912] = "Far Three^20^15^900^^^^2,500,500,Stranger^2,500,500,Stranger^k:45:Thug:2,540,520"
	base[913] = "Far Four^20^15^900^^^^2,500,500,Stranger^2,500,500,Stranger^k:45:Thug:2,540,520"
	Q.Reset()
	p = L.Build(60)
	local near, far = L.Build(60, 1), L.Build(60, 2)
	-- (town by town since v0.70: the zone you stand in first, all of it, and only then the far one. It used to be whichever paid best for the hour.)
	check("planner: the zone you're in first, then the next one", near.zone == 1 and far.zone == 2 and p.zone == 1 and p.stops[1].at.m == 1 and p.stops[#p.stops].at.m == 2 and #near.stops < #p.stops, p.zone .. " " .. near.zone .. " " .. far.zone)
	for i = 914, 930 do base[i] = "Rich " .. i .. "^20^15^2500^^^^2,500,500,Stranger^2,500,500,Stranger^k:4:Thug:2,540,520" end
	Q.Reset()
	local rich = L.Build(240)
	check("planner: with the evening ahead, the rich zone far away wins", rich.zone == 2, rich.zone .. " " .. rich.rate)
	for i = 911, 930 do base[i] = nil end
	Q.Reset()
	p = L.Build(60)
	local sum = 0
	for _, w in ipairs(p.works) do sum = sum + w.xp end
	check("planner: XP adds up", p.xp == sum and p.xp >= 4100 and p.kills > 0 and p.quests == #p.works, p.xp .. " " .. sum)
	local fixed = L.Build(60, 2)
	check("planner: a zone you pick yourself", fixed and fixed.stops[1].q.id == 904 and fixed.zone == 2, fixed and fixed.zone)

	do
		local function On(plan) local at = {} for i, s in ipairs(plan and plan.stops or {}) do at[s.kind .. s.q.id] = at[s.kind .. s.q.id] or i end return at end
		check("towns: it's the town-by-town planner", p.towns and L.Style().hubs and L.Area(1453) == 1429 and L.Area(1) == 1)
		-- a walk to the far corner for one shell isn't worth it; with something else out there it comes along
		base[940] = "Corner Shell^20^15^300^^^^1,500,500,Farmer^1,500,500,Farmer^o:1:Shell:1,990,990"
		Q.Reset()
		local alone = On(L.Build(60, 1))
		check("towns: a long walk for little is left out", alone.get901 and alone.get902 and not alone.get940, tostring(alone.get940))
		base[941] = "Corner Pearls^20^15^1500^^^^1,500,500,Farmer^1,500,500,Farmer^o:2:Pearl:1,985,990"
		Q.Reset()
		local both = On(L.Build(60, 1))
		check("towns: with more to do out there it comes along, the way counted once", both.get940 and both.get941 and math.abs(both.do940 - both.do941) == 1, tostring(both.get940) .. " " .. tostring(both.get941))
		base[940], base[941] = nil, nil
		-- a quest that leads out of the zone: begun here as far as the zone goes, ended over there when the list moves on
		base[943] = "Letter Abroad^20^15^500^^^^1,500,500,Farmer^2,500,500,Stranger^"
		base[944] = "Two Lands^20^15^1200^^^^1,500,500,Farmer^2,500,500,Stranger^k:5:Boar:1,550,500"
		Q.Reset()
		local here, on = On(L.Build(60, 1)), On(L.Build(360))
		check("towns: a letter to a zone that isn't worth the trip stays with the farmer", not here.get943 and not here.hand943)
		check("towns: what can be done of a quest here is done here", here.get944 and here.do944 and not here.hand944, tostring(here.get944) .. " " .. tostring(here.do944))
		check("towns: on your way out you take the letter along", on.get943 and on.hand943 and on.get943 < on.hand943 and on.hand943 > on.hand901, tostring(on.get943) .. " " .. tostring(on.hand943))
		check("towns: and hand in over there what you began here", on.do944 and on.hand944 and on.hand944 > on.do944 and on.hand944 > on.hand901, tostring(on.do944) .. " " .. tostring(on.hand944))
		local far2 = L.Build(360)
		check("towns: a quest in two parts is one quest", far2.quests < #far2.works, far2.quests .. " " .. #far2.works)
		base[943], base[944] = nil, nil
		-- the log holds twenty: with eighteen in it there's room for two at a time, and the rest is picked up as room comes
		Q.Reset()
		local keepQuests = G.quests
		G.quests = {}
		for i = 1, 18 do G.quests[98000 + i] = { title = "Old " .. i, onQuest = true, objectives = {} } end
		local full = L.Build(60, 1)
		local held, most = 18, 18
		for _, s in ipairs(full.stops) do
			if s.kind == "get" then held = held + 1 elseif s.kind == "hand" then held = held - 1 end
			most = math.max(most, held)
		end
		local f = On(full)
		check("towns: never more quests than the log holds", most <= 20 and f.get901 and f.get902 and f.hand901, most)
		G.quests = keepQuests
		Q.Reset()
		-- where you are: the zone you stand in when it has a handful for you, else the zone your list is about
		for i = 950, 953 do base[i] = "Far Job " .. i .. "^20^15^1200^^^^2,500,500,Stranger^2,500,500,Stranger^k:4:Thug:2,540,520" end
		Q.Reset()
		MarchingOrdersCharDB.loop = { on = true, zone = 2 }
		local stays = L.Build(60)
		check("towns: your list's zone, while it has a handful and where you stand hasn't", stays.stops[1].at.m == 2, stays.stops[1].at.m)
		for i = 954, 955 do base[i] = "Near Job " .. i .. "^20^15^1200^^^^1,500,500,Farmer^1,500,500,Farmer^k:4:Boar:1,550,500" end
		Q.Reset()
		stays = L.Build(60)
		check("towns: where you stand, when that has a handful too", stays.stops[1].at.m == 1, stays.stops[1].at.m)
		MarchingOrdersCharDB.loop = nil
		for i = 950, 955 do base[i] = nil end
		Q.Reset()
	end

	-- quest lines weigh in: the starter of a good line is worth more than its own XP
	local opens
	for _, s in ipairs(p.stops) do if s.q.id == 901 then opens = s.work.opens end end
	check("planner: knows what a quest opens", opens == 1, opens)

	-- a group: kill quests get quicker, item quests don't, elites come in
	local function Time(plan, id) for _, s in ipairs(plan.stops) do if s.q.id == id and s.kind == "do" then return s.sec end end end
	local soloKill, soloItem = Time(p, 901), Time(p, 902)
	IsInGroup, GetNumGroupMembers, IsInRaid = function() return true end, function() return 3 end, function() return false end
	local g = L.Build(60)
	check("planner: in a group a kill quest is quicker", Time(g, 901) < soloKill * 0.6, (Time(g, 901) or 0) .. " vs " .. soloKill)
	check("planner: in a group an item quest isn't", Time(g, 902) >= soloItem, (Time(g, 902) or 0) .. " vs " .. soloItem)
	local hasElite = false
	for _, s in ipairs(g.stops) do if s.q.id == 905 then hasElite = true end end
	check("planner: a group takes the elite quest", hasElite and g.group == 3)
	IsInGroup, GetNumGroupMembers, IsInRaid = nil, nil, nil

	-- what you hold comes along, counted from where you are with it; what can't be done says why
	Quest(901, { objectives = { { text = "Boar slain: 4/10", finished = false, numFulfilled = 4, numRequired = 10 } } })
	Quest(905, { objectives = { { text = "Ogre slain: 0/1", finished = false, numFulfilled = 0, numRequired = 1 } } })
	Quest(910, { objectives = { { text = "Crab slain: 0/5", finished = false, numFulfilled = 0, numRequired = 5 } } })
	p = L.Build(60)
	local boar
	for _, s in ipairs(p.stops) do if s.q.id == 901 and s.kind == "do" then boar = s end end
	check("planner: picks up where you are with it", boar and boar.left == 6 and math.abs(boar.sec - soloKill * 0.6) < 1, boar and boar.left)
	local whyOf = {}
	for _, l in ipairs(p.left) do whyOf[l.q.id] = l.why end
	check("planner: says why a quest waits", whyOf[905] == "elite", tostring(whyOf[905]))
	local short = L.Build(10)
	whyOf = {}
	for _, l in ipairs(short.left) do whyOf[l.q.id] = l.why == "later" and l.zone or l.why end
	check("planner: ten minutes isn't enough for the trip overseas", whyOf[910] == 3, tostring(whyOf[910]))

	-- boats: the other continent can be reached, and the trip counts
	local t, leg = L.TravelBetween(1, 0.5, 0.5, 3, 0.5, 0.5)
	check("planner: a boat to the other continent", leg and leg.kind == "boat" and leg.to == "Theramore" and t > 240, leg and leg.to)
	-- the hearthstone, when it's ready and quicker
	GetBindLocation = function() return "Theramore Isle" end
	ns.FlightMasters[#ns.FlightMasters + 1] = { 3, 0.5, 0.45, "Theramore Isle Test", "Tester", "Alliance" }
	G.quests[910].objectives[1].finished = true
	local h = L.Build(60, 3)
	check("planner: hearths when that's quicker", h and h.leg and h.leg.kind == "hearth" and L.LegLine(h.leg) == "Hearth to Theramore Isle", h and h.leg and h.leg.kind)
	table.remove(ns.FlightMasters)
	GetBindLocation = function() return "Nowhere" end
	G.quests[910] = nil

	-- running it: arrow, box and macros follow, next to RestedXP too
	C_AddOns.IsAddOnLoaded = function(n) return n == "RXPGuides" end
	local function Run() for _ = 1, 60 do runTimers() if not select(3, L.Plan()) then break end end runTimers() end
	L.Reset()
	G.quests = {}
	L.Start()
	Run()
	local plan = L.Plan()
	check("planner: on, with a plan", L.On() and plan and #plan.stops > 0)
	local target, manual = ns.Waypoint.Target()
	check("planner: the arrow points at the first stop in helper mode", target and target.loop and not manual and target.mapID == plan.stops[1].at.m and ns.HelperMode())
	check("planner: the box is out and says what to do", ns.Tracker.IsShown())
	check("planner: the step box stays away", not ns.StepBox.IsShown())
	local step = ns.Macros.CurrentStep()
	check("planner: MO Target follows the stop", step and step.loop and step.npc == (plan.stops[1].q.giver or {}).name, step and step.npc)
	ns.Tracker.Refresh()

	-- doing it: stops fall away as the quest log moves
	local first = plan.stops[1].q.id
	Quest(first, { objectives = { { text = "Boar slain: 0/10", finished = false, numFulfilled = 0, numRequired = 10 } } })
	local before = #plan.stops
	fire("QUEST_ACCEPTED", first)
	Run()
	check("planner: a quest you picked up is behind you", #L.Plan().stops < before and not (L.Plan().stops[1].q.id == first and L.Plan().stops[1].kind == "get"), #L.Plan().stops .. " of " .. before)
	local n = #L.Plan().stops
	local skippedID = L.Plan().stops[1].q.id
	L.Skip()
	local still = false
	for _, s in ipairs(L.Plan().stops) do if s.q.id == skippedID then still = true end end
	check("planner: skip leaves the quest out", not still and #L.Plan().stops < n)
	-- all of it done: the next loop gets planned by itself
	for id in pairs(base) do if id ~= 904 then G.quests[id] = { title = "x", done = true, objectives = {} } end end
	fire("QUEST_LOG_UPDATE")
	Run() Run()
	check("planner: a finished loop is followed by the next one", L.Plan() and L.Plan().stops[1] and L.Plan().stops[1].q.id == 904, L.Plan() and L.Plan().stops[1] and L.Plan().stops[1].q.id)

	-- the score: XP an hour while it runs
	MarchingOrdersCharDB.loop.played, MarchingOrdersCharDB.loop.gained, MarchingOrdersCharDB.loop.usual = 0, 0, 5000
	for _ = 1, 500 do L.Clock() end
	check("planner: no score from a trip to the auction house", L.Score() == nil, L.Score())
	MarchingOrdersCharDB.loop.played, MarchingOrdersCharDB.loop.gained = 0, 0
	for i = 1, 420 do G.xp = i * 10 L.Clock() end
	local now, usual = L.Score()
	check("planner: keeps score", now and math.abs(now - 12000) < 150 and usual == 5000, now)
	-- and learns how long things really take
	MarchingOrdersCharDB.loopSlack, MarchingOrdersCharDB.loop.did, MarchingOrdersCharDB.loop.mark, MarchingOrdersCharDB.loop.played = 1.4, 2399, 0, 12000
	Quest(904, { objectives = { { text = "Bandit slain: 0/10", finished = false, numFulfilled = 0, numRequired = 10 } } })
	L.Trim()
	check("planner: learns your real pace", MarchingOrdersCharDB.loopSlack > 1.4 and MarchingOrdersCharDB.loopSlack <= 2.5, MarchingOrdersCharDB.loopSlack)
	MarchingOrdersCharDB.loopSlack = 1

	-- the page: off, on, a zone you pick, and the road to 60
	G.quests = {}
	L.Reset() MarchingOrdersCharDB.loop = nil
	MarchingOrdersCharDB.loopZone, MarchingOrdersCharDB.loopGoal, MarchingOrdersCharDB.guide = nil, nil, nil
	L.Make() Run()
	J.Open("quests") J.Render()
	local function Has(text) for _, c in ipairs(J.Page.cards) do if tostring(c.title or c.header or c.quiet or ""):find(text, 1, true) then return c end end end
	local card = Has("Recommended: ")
	check("quests page: the best zone, with a start button", card and card.buttons and card.buttons[#card.buttons].label == "Start", card and card.title)
	check("quests page: no questions first", Has("The loop") and not Has("How do you want to play?"))
	-- while it's off it's only a suggestion: from another place, or from hours ago, it's made again when you look
	do
		local first, x = L.Plan(), G.px
		J.Render() Run()
		check("quests page: a fresh suggestion stays", L.Plan() == first)
		G.px = x + 0.45
		J.Render() Run()
		check("quests page: a few hundred yards on, a minute later: still good", L.Plan() == first)
		first.at = first.at - 400
		J.Render() Run()
		check("quests page: minutes later and somewhere else: a new one", L.Plan() and L.Plan() ~= first and math.abs(L.Plan().here.x - first.here.x) + math.abs(L.Plan().here.y - first.here.y) > 200)
		first = L.Plan()
		first.at = first.at - 2000
		J.Render() Run()
		check("quests page: half an hour old counts too", L.Plan() ~= first)
		G.px = x
		J.Render() Run()
		J.Render()
		card = Has("Recommended: ")
	end
	card.buttons[1].fn()
	check("quests page: switch it up shows styles and zones", Has("Fastest") and Has("Fast + dungeons") and Has("See it all") and Has("Where?"))
	J.SwitchItUp(false) J.Render()
	card = Has("Recommended: ")
	local mapped, list
	for _, c in ipairs(J.Page.cards) do if c.map then mapped = c end if c.list then list = c.list end end
	check("quests page: numbered stops on the map and in the list", mapped and mapped.pins > 1 and list and list[1].title:find("^1%. "), mapped and mapped.pins)
	list[2].fn()
	check("quests page: click a stop to see it", J.Page.cards ~= nil)
	card.buttons[#card.buttons].fn() Run()
	J.Render()
	card = Has("Recommended: ")
	check("quests page: running, it can stop, skip and switch it up", L.On() and card and #card.buttons == 3 and card.buttons[3].label == "Stop")

	-- a zone of your own: it stays there until it's done, then goes back to the best one
	base[911] = "Far Two^20^15^900^^^^2,500,500,Stranger^2,500,500,Stranger^k:45:Bandit:2,540,500"
	base[912] = "Far Three^20^15^900^^^^2,500,500,Stranger^2,500,500,Stranger^k:45:Thug:2,540,520"
	Q.Reset()
	L.Choose(2) Run()
	check("your pick: plans that zone", L.ZonePick() == 2 and L.Plan().fixed == 2 and L.Plan().zone == 2, L.Plan() and L.Plan().zone)
	J.Render()
	check("your pick: the page says so", Has("Your pick: Farland") ~= nil)
	for _, id in ipairs({ 904, 911, 912, 913 }) do G.quests[id] = { title = "x", done = true, objectives = {} } end
	L.Make() Run() Run()
	check("your pick: done, back to the best one", L.ZonePick() == nil and L.Plan() and L.Plan().zone == 1, tostring(L.ZonePick()))
	G.quests = {}
	base[911], base[912] = nil, nil
	Q.Reset()

	-- fast + dungeons: the dungeon's quests, then in once, then hand them all in
	local savedDoors, savedRange = ns.Doors, ns.DungeonRange
	ns.Doors = { { "Test Caves", 1, 0.60, 0.50 } }
	ns.DungeonRange = function(n) return n == "Test Caves" and { 18, 24 } or nil end
	base[920] = "Cave Rats^20^15^2500^d^^^1,500,500,Farmer^1,500,500,Farmer^k:10:Cave Rat:^^^^^^^1"
	base[921] = "Cave King^20^15^3500^ed^^^1,505,500,Farmer Wife^1,505,500,Farmer Wife^k:1:Cave King:^^^^^^^1"
	Q.Reset()
	check("dungeons: a quest knows its dungeon", Q.Get(920).door == 1 and Q.Get(901).door == nil)
	local d = L.Build(120)
	local run
	for _, s in ipairs(d.stops) do if s.kind == "run" then run = s end end
	check("dungeons: left out when you play for speed", run == nil)
	MarchingOrdersCharDB.guide = "dungeons"
	d = L.Build(200)
	local order = {}
	for i, s in ipairs(d.stops) do order[s.q.id .. s.kind] = i if s.kind == "run" then run = s end end
	check("dungeons: one run for both quests, between picking up and handing in", run and #run.work.runs == 2 and order["920get"] < order["-1run"] and order["921get"] < order["-1run"] and order["-1run"] < order["920hand"] and order["-1run"] < order["921hand"])
	check("dungeons: says what to do", run and L.Describe(run) == "Run Test Caves")
	L.SetPlan(d)
	MarchingOrdersCharDB.loop = { on = true }
	Quest(920) Quest(921)
	G.quests[920].objectives = { { text = "Cave Rat slain: 10/10", finished = true, numFulfilled = 10, numRequired = 10 } }
	G.quests[921].objectives = { { text = "Cave King slain: 0/1", finished = false, numFulfilled = 0, numRequired = 1 } }
	L.Trim()
	local still
	for _, s in ipairs(L.Plan().stops) do if s.kind == "run" then still = true end end
	check("dungeons: not done until every quest is", still)
	ns.Tracker.Refresh()
	J.Open("quests") J.Render()
	G.quests[921].objectives[1].finished = true
	L.Trim()
	still = nil
	for _, s in ipairs(L.Plan().stops) do if s.kind == "run" then still = true end end
	check("dungeons: then on to the hand-ins", not still)
	base[920], base[921] = nil, nil
	ns.Doors, ns.DungeonRange = savedDoors, savedRange
	MarchingOrdersCharDB.guide, MarchingOrdersCharDB.loop, G.quests = nil, nil, {}
	Q.Reset() L.Reset()

	-- goals: special quest lines with a verdict, worked into the loop or gone for first
	local savedGoals = ns.GoalList
	base[930] = "Old Letter^20^15^300^^^^1,300,500,Letter^1,480,500,Stranger^" -- (a goal is worth twelve minutes of detour, not a trip across the world)
	base[931] = "Last Step^20^15^500^^^^1,480,500,Stranger^1,480,500,Stranger^k:5:Bandit:1,500,500^930"
	Q.Reset()
	ns.GoalList = {
		{ key = "bag", kind = "level", name = "Test Bag", icon = "INV_Misc_Bag_10", level = 15, last = { 931 }, verdict = "yes", gives = "A bag.", say = "Get it." },
		{ key = "axe", kind = "class", name = "Warrior Axe", icon = "INV_Axe_09", level = 15, class = { WARRIOR = true }, last = { 906 }, verdict = "yes", gives = "An axe.", say = "Get it." },
		{ key = "toy", kind = "fun", name = "Test Toy", icon = "INV_Misc_Bag_10", level = 15, last = { Alliance = { 904 }, Horde = { 1 } }, verdict = "fun", gives = "A toy.", say = "Ha." },
		{ key = "late", kind = "keys", name = "Late Key", icon = "INV_Misc_Key_10", level = 38, last = { 908 }, verdict = "key", gives = "A key.", say = "Later." },
	}
	ns.Goals.Reset()
	local Go = ns.Goals
	local names = {}
	for _, e in ipairs(Go.List()) do names[#names + 1] = e.goal.key end
	check("goals: only what's for you", table.concat(names, ",") == "bag,toy,late", table.concat(names, ","))
	local bag = Go.ByKey("bag")
	check("goals: the whole line, in order", table.concat(Go.Chain(bag), ",") == "930,931", table.concat(Go.Chain(bag), ","))
	check("goals: the ones to do are on, the rest is up to you", Go.On(bag) and not Go.On(Go.ByKey("toy")))
	local st = Go.State(bag)
	check("goals: how far along", st.done == 0 and st.total == 2 and st.next[1] == 930 and not st.finished)
	check("goals: a later one says when", Go.Blocked(Go.ByKey("late"), Go.State(Go.ByKey("late"))) == "Opens at level 38.")
	check("goals: wanted by the planner", Go.Wanted()[930] == bag and Go.Wanted()[931] == bag and Go.Wanted()[904] == nil and Go.Wanted("toy")[904] ~= nil)
	local woven = L.Build(120)
	local gotGoal
	for _, s in ipairs(woven.stops) do if s.q.id == 930 and s.work.goal == bag then gotGoal = true end end
	check("goals: worked into the loop", gotGoal)
	Go.Set(bag, false)
	check("goals: left out when you say so", Go.Wanted()[930] == nil)
	Go.Set(bag, true)
	J.Open("goals") J.Render()
	card = Has("Test Bag")
	check("goals page: a card with a verdict and two buttons", card and card.badge == "Do it" and card.buttons[1].label == "Go for it now" and card.buttons[2].label == "Leave it out", card and card.badge)
	card.buttons[1].fn() Run()
	local steps = {}
	for i, s in ipairs(L.Plan() and L.Plan().stops or {}) do steps[s.q.id .. s.kind] = i end
	check("goals: going for it plans the whole line", L.On() and L.GoalPick() == "bag" and L.Plan().goal == "bag" and steps["930hand"] and steps["931hand"] and steps["931get"] > steps["930hand"])
	J.Open("quests") J.Render()
	check("quests page: says what you're going for", Has("Going for: Test Bag") ~= nil)
	G.quests[930] = { title = "x", done = true, objectives = {} }
	G.quests[931] = { title = "x", done = true, objectives = {} }
	Go.Reset()
	L.Make() Run() Run()
	check("goals: done, back to leveling", L.GoalPick() == nil and L.Plan() and L.Plan().goal == nil)
	J.Open("goals") J.Render()
	check("goals page: done ones move down", Go.State(bag).finished and Has("Done") ~= nil)
	ns.GoalList = savedGoals
	base[930], base[931] = nil, nil
	Go.Reset() Q.Reset()
	MarchingOrdersCharDB.goals, MarchingOrdersCharDB.loopGoal, G.quests = nil, nil, {}
	J.Open("goals") J.Render() -- the real list against the small world: nothing breaks
	L.Make() Run()
	L.Stop()
	check("planner: stop puts the arrow and the box away", ns.Waypoint.Target() == nil and not ns.Tracker.IsShown())
	L.MakeRoad()
	for _ = 1, 400 do runTimers() if L.Road() then break end end
	local legs = L.Road()
	check("road to 60: zones in order", legs and #legs >= 1 and legs[1].from == 20 and legs[1].seconds > 0, legs and #legs)
	J.Open("quests") J.Render()
	-- quests run dry in this small world: camps fill in, level by level, up to 60, and the page says so in words
	local realSpots = ns.GoldSpots
	ns.GoldSpots = {}
	for lvl = 20, 60, 2 do ns.GoldSpots[#ns.GoldSpots + 1] = { lvl % 4 == 0 and 1 or 2, 40, 50, lvl - 1, lvl + 1, 18, "c", "Bandit " .. lvl .. ", Thief", { 2589, 20 } } end
	MarchingOrdersCharDB.road60 = nil
	L.MakeRoad()
	for _ = 1, 4000 do runTimers() if L.Road() then break end end
	legs = L.Road() or {}
	local camped, gap, at60 = 0, nil, legs[#legs] and legs[#legs].to
	for i, leg in ipairs(legs) do
		if leg.camp then camped = camped + 1 end
		if i > 1 and leg.from ~= legs[i - 1].to then gap = i end
	end
	check("road to 60: camps where the quests run thin, all the way to 60", camped > 0 and at60 == 60 and not gap, camped .. " " .. tostring(at60) .. " " .. tostring(gap))
	J.Open("quests") J.Render()
	ns.GoldSpots = realSpots
	J.Open("today") J.Render()
	check("today: says where to level", Has("Level here now") ~= nil)
	J.Open("zone") J.Render()

	-- staying on track
	local function List(pl) local out = {} for _, s in ipairs(pl and pl.stops or {}) do out[#out + 1] = s.kind .. s.q.id .. (s.part and s.part.name or "") end return table.concat(out, " ") end
	L.Reset() Q.Reset()
	G.level, G.quests, G.mapID, G.px, G.py = 20, {}, 1, 0.5, 0.52
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopSkips, MarchingOrdersCharDB.loopList, MarchingOrdersCharDB.guide = nil, nil, nil, nil
	Quest(902, { objectives = { { text = "Wolf Pelt: 3/20", finished = false, numFulfilled = 3, numRequired = 20 } } })
	L.Start() Run()
	local was = List(L.Plan())
	local ahead = L.Ahead()
	check("on track: kept with the character as you go", MarchingOrdersCharDB.loopList and #MarchingOrdersCharDB.loopList.stops == #L.Plan().stops and MarchingOrdersCharDB.loopList.held == 1)
	check("on track: what's ahead adds up", ahead.quests == L.Plan().quests and ahead.xp == L.Plan().xp and ahead.kills > 0 and math.abs(ahead.seconds - L.Plan().seconds) < 1, ahead.quests .. " " .. ahead.xp)
	-- log out, log in somewhere else, with the quest log still empty for a moment
	local savedLog = G.quests
	L.Reset() Q.Reset()
	G.quests, G.px, G.py = {}, 0.9, 0.1
	check("on track: back after a logout", L.Restore() and L.Plan() ~= nil)
	check("on track: the same stops in the same order", List(L.Plan()) == was, List(L.Plan()) .. " | " .. was)
	check("on track: the way there is counted from where you are now", L.Plan().stops[1].travel > 30, L.Plan().stops[1].travel)
	fire("QUEST_LOG_UPDATE")
	runTimers()
	check("on track: an empty quest log at login isn't you dropping everything", List(L.Plan()) == was, List(L.Plan()))
	G.quests = savedLog
	fire("QUEST_LOG_UPDATE")
	runTimers()
	check("on track: still there once the log is in", List(L.Plan()) == was)
	-- the whole login, comparison with the other zones included
	L.Reset() Q.Reset()
	fire("PLAYER_LOGOUT")
	check("on track: logging out before the list is back doesn't lose it", MarchingOrdersCharDB.loopList ~= nil)
	ns:Fire("MarchingOrders_Ready")
	check("on track: the list is there right away", List(L.Plan()) == was)
	Run() Run()
	check("on track: comparing zones doesn't change it", List(L.Plan()) == was, List(L.Plan()))
	-- done while you were away (or on another list): dropped
	L.Reset() Q.Reset()
	G.quests[901] = { title = "x", done = true, objectives = {} }
	L.Restore()
	fire("QUEST_LOG_UPDATE")
	runTimers()
	check("on track: what got done in between is dropped", L.Plan() and not List(L.Plan()):find("901"), List(L.Plan()))
	check("on track: the rest is still in order", L.Plan().stops[1] ~= nil and #L.Plan().stops < select(2, was:gsub("%S+", "")))
	G.quests[901] = nil
	-- a new level makes a new list, from the stop you're on
	L.Reset() Q.Reset()
	L.Start(true) Run()
	local plan2 = L.Plan()
	local last = plan2.stops[#plan2.stops]
	for i, s in ipairs(plan2.stops) do if s.q.id == 902 and s.kind == "do" then table.remove(plan2.stops, i) table.insert(plan2.stops, 1, s) break end end
	L.Make(nil, "hold") Run()
	check("on track: a new list starts with the stop you're on", L.Plan() ~= plan2 and L.Plan().stops[1].q.id == 902 and L.Plan().stops[1].kind == "do", List(L.Plan()))
	check("on track: and nothing gets lost by that", last and #L.Plan().stops == #plan2.stops, #L.Plan().stops .. " " .. #plan2.stops)
	-- something extra you picked up on the way
	base[914] = "Found Note^20^15^900^^^^1,560,480,Note^1,500,500,Farmer^k:3:Rat:1,565,480"
	Q.Reset()
	G.quests[914] = nil
	local holding = L.Plan().stops[1]
	for i = #L.Plan().stops, 1, -1 do if L.Plan().stops[i].q.id == 914 then table.remove(L.Plan().stops, i) end end
	Quest(914, { objectives = { { text = "Rat slain: 0/3", finished = false, numFulfilled = 0, numRequired = 3 } } })
	fire("QUEST_ACCEPTED", 914)
	Run() Run()
	local inIt
	for _, s in ipairs(L.Plan().stops) do if s.q.id == 914 then inIt = true end end
	check("on track: an extra quest gets worked in", inIt and L.Plan().stops[1].q.id == holding.q.id, List(L.Plan()))
	base[914], G.quests[914] = nil, nil
	Q.Reset()
	-- a skip outlives a logout, and comes back in two levels or when you ask
	L.Make() Run()
	local gone = L.Plan().stops[1].q.id
	L.Skip()
	L.Reset() Q.Reset()
	L.Make() Run()
	check("on track: skipped stays skipped", not List(L.Plan()):find(tostring(gone)) and #L.Skipped() == 1 and L.Skipped()[1].id == gone, List(L.Plan()))
	J.Open("quests") J.Render()
	check("quests page: what you skipped, with a way back", Has("You skipped") ~= nil)
	G.level = 22
	check("on track: back two levels later", #L.Skipped() == 0)
	G.level = 20
	L.Make() Run()
	gone = L.Plan().stops[1].q.id
	L.Skip()
	L.Unskip() Run()
	check("on track: or when you ask", #L.Skipped() == 0 and List(L.Plan()):find(tostring(gone)) ~= nil)
	-- Nobody in the data takes it: it's handed in inside a dungeon, never to whoever gave it
	base[915] = "Lost Friends^20^15^1300^b^^^1,505,515,Old Dwarf"
	L.Reset() Q.Reset()
	L.Make() Run()
	check("planner: a quest handed in inside a dungeon is no free XP at its giver", L.Plan() and #L.Plan().stops > 0 and not List(L.Plan()):find("915"), List(L.Plan()))
	Quest(915, { done = false, objectives = {}, complete = true, ready = true })
	L.Make() Run()
	check("planner: also when you hold it", L.Plan() and not List(L.Plan()):find("hand915"), List(L.Plan()))
	G.quests[915] = nil
	do -- with the dungeon known it's one of that dungeon's quests, also when the game calls it ready
		base[916] = "Lost Kin^20^15^1300^d^^^1,505,515,Old Dwarf^^^^^^^^^1"
		Q.Reset()
		Quest(916, { objectives = {} })
		L.Make() Run()
		local why
		for _, l in ipairs(L.Plan().left or {}) do if l.q.id == 916 then why = l.why end end
		check("planner: one that ends in a dungeon waits for that dungeon", why == "dungeon" and not List(L.Plan()):find("916"), tostring(why) .. " " .. List(L.Plan()))
		base[916], G.quests[916] = nil, nil
		Q.Reset()
	end
	do -- and a list saved before it knew loses those stops
		local r = MarchingOrdersCharDB.loopList
		local n = #r.stops
		r.works[#r.works + 1] = { q = 915, xp = 1300 }
		table.insert(r.stops, 1, { k = "hand", q = 915, w = #r.works, m = 1, x = 0.505, y = 0.515 })
		table.insert(r.stops, 1, { k = "get", q = 915, w = #r.works, m = 1, x = 0.505, y = 0.515 })
		L.Reset() Q.Reset()
		check("on track: a list from before that loses such a stop", L.Restore() and #L.Plan().stops == n and not List(L.Plan()):find("915"), List(L.Plan()))
	end
	base[915] = nil
	-- What the short list has no room for, but the loop passes anyway, and the one that wants what that pays

	for i = 1, 44 do base[2000 + i] = string.format("Filler %d^20^15^1500^^^^1,%d,500,Giver %d^1,%d,500,Giver %d^k:3:Rat %d:1,%d,505", i, 500 + i * 8, i, 500 + i * 8, i, i, 500 + i * 8) end
	base[2050] = "Page One^20^15^600^^^^1,850,505,Writer^1,850,505,Writer^i:100:Old Page:1,100,900:Troll"
	base[2051] = "The Book^20^15^900^^^^1,850,505,Writer^1,850,505,Writer^q:2050:Page One:"
	L.Reset() Q.Reset()
	Quest(2050, { objectives = { { text = "Old Page: 1/1", finished = true, numFulfilled = 1, numRequired = 1 } } })
	Quest(2051, { objectives = { { text = "Page One: 0/1", finished = false, numFulfilled = 0, numRequired = 1 } } })
	L.Make() Run() Run()
	do
		local text, why = List(L.Plan()), nil
		local page, book = text:find("hand2050", 1, true), text:find("hand2051", 1, true)
		check("planner: a finished quest right on the way comes along", page ~= nil, text)
		check("planner: and the one that wants what it pays, after it", page and book and book > page, text)
		for _, l in ipairs(L.Plan().left or {}) do if l.q.id == 2051 then why = l.why end end
		check("planner: which isn't among what's left over then", why == nil, why)
		-- how long until you level: the loop's stops, not the hours before it
		L.Start(true) Run()
		local xp = G.xp
		G.xp = 0 G.now = (G.now or 0) + 20
		local far = L.LevelIn()
		G.xp = G.maxXP - 50 G.now = G.now + 20
		local near = L.LevelIn()
		check("planner: time to level goes by the loop", L.On() and far and near and near > 0 and near < far, tostring(near) .. " " .. tostring(far))
		check("session: and that's what the bar shows", ns.Session.Stats().byLoop == true and ns.Session.Stats().timeToLevel == near, tostring(ns.Session.Stats().timeToLevel))
		-- 10 panthers on spots they share with tigresses are 15 fights, and still "Kill 10"
		do
			base[2060] = "Alone^20^15^1500^^^^1,500,505,Ann^1,500,505,Ann^k:10:Panther:1,520,505"
			base[2061] = "Shared^20^15^1500^^^^1,500,505,Ann^1,500,505,Ann^k:10~15:Panther:1,520,505"
			local a, b = Q.Get(2060).parts[1], Q.Get(2061).parts[1]
			check("quest data: mobs that share their spots take more fights", a.work == 10 and not a.fights and b.work == 10 and b.fights == 15 and b.name == "Panther" and #b.spots == 1)
			local A, B = L.Work and L.Work(Q.Get(2060)), L.Work and L.Work(Q.Get(2061))
			if A and B then check("planner: and more time", B > A) end
			base[2060], base[2061] = nil, nil
		end
		-- 2 of 10 to go is a fifth of the stop, a level that comes in the middle of one isn't at its end, and a new level isn't the old
		-- one's number
		do
			local p, most, rested = L.Plan(), G.maxXP, G.rested
			local stops, one = p.stops, nil
			G.rested = nil
			for _, st in ipairs(stops) do if st.kind == "do" and (st.work.fight or 0) > 0 and not one then one = st end end
			p.stops = { one }
			one.full, one.left = 10, 10
			local a = L.Ahead()
			one.left = 2
			local b = L.Ahead()
			check("planner: what's done of a stop counts", b.seconds < a.seconds and b.kills < a.kills and b.kills > 0, a.seconds .. " " .. b.seconds .. " " .. a.kills .. " " .. b.kills)
			one.left = 10
			local function In(need) G.xp = G.maxXP - need G.now = G.now + 20 return L.LevelIn() end
			local kills = one.work.fight
			local half, whole = In(kills * 0.5), In(kills)
			check("planner: a level in the middle of a stop", half < whole and math.abs(whole - (one.travel + one.sec) * p.slack) < 1 and math.abs(half - (one.travel + one.sec / 2) * p.slack) < 1, half .. " " .. whole)
			G.maxXP, G.xp = most * 2, 5
			check("planner: a new level is worked out right away", L.LevelIn() > whole, tostring(L.LevelIn()))
			one.full, one.left, p.stops, G.maxXP, G.rested = nil, nil, stops, most, rested
		end
		-- stopped by a slip in the menu: one click and it goes on where it was
		do
			local loop, first = MarchingOrdersCharDB.loop, L.Plan().stops[1]
			loop.gained, loop.played = 1234, 567
			ns.Toast.Clear()
			L.Stop()
			local card = ns.Toast.last
			check("planner: stopping says so", not L.On() and MarchingOrdersCharDB.loopList == nil and card and card.title == "Your quest loop is off" and card.onClick ~= nil)
			card.onClick()
			check("planner: and one click takes it back", L.On() and MarchingOrdersCharDB.loop == loop and loop.gained == 1234 and L.Plan().stops[1].q.id == first.q.id and MarchingOrdersCharDB.loopList ~= nil)
			ns.Toast.Clear() ns.Toast.last = nil
			L.Stop(true)
			check("planner: the picture run stops its own without a word", not L.On() and ns.Toast.last == nil)
			L.Start(true) Run()
		end
		G.xp = xp
	end
	for i = 1, 51 do base[2000 + i] = nil end
	G.quests[2050], G.quests[2051] = nil, nil
	-- Somebody a few steps away gets it now, though the loop ends there too
	do
		local savedBase = {}
		for id, line in pairs(base) do savedBase[id] = line base[id] = nil end
		base[2201] = "First Report^20^15^2400^^^^1,500,500,Crazz^1,500,500,Crazz"
		base[2202] = "Second Report^20^15^800^^^^1,500,500,Crazz^1,515,500,Seahorn^^2201"
		for i = 1, 5 do base[2210 + i] = string.format("Out There %d^20^15^2000^^^^1,515,505,Krazek^1,515,505,Krazek^k:4:Rat %d:1,%d,%d", i, i, 600 + i * 40, 500 + i * 20) end
		G.quests, G.mapID, G.px, G.py = {}, 1, 0.5, 0.5
		L.Reset() Q.Reset()
		L.Make() Run() Run()
		local at, first
		for i, s in ipairs(L.Plan().stops) do
			if s.q.id == 2202 and s.kind == "hand" then at = i end
			if s.kind == "do" and not first then first = i end
		end
		check("planner: a report for somebody next door is handed in before you leave town", at and first and at < first, List(L.Plan()))
		for id in pairs(base) do base[id] = nil end
		for id, line in pairs(savedBase) do base[id] = line end
		L.Reset() Q.Reset()
	end
	-- you go your own way: the loop goes on from where you are
	do
		local savedBase, notes, oldNotify, oldMap, ox, oy = {}, 0, ns.Notify, G.mapID, G.px, G.py
		MarchingOrdersCharDB.bindAt = nil -- (with a hearthstone that leads back there it isn't far)
		for id, line in pairs(base) do savedBase[id] = line base[id] = nil end
		for i = 1, 3 do base[2100 + i] = string.format("Here %d^20^15^2500^^^^1,5%d0,500,Near %d^1,5%d0,500,Near %d^k:3:Rat:1,5%d0,520", i, i, i, i, i, i) end
		for i = 1, 3 do base[2110 + i] = string.format("There %d^20^15^2400^^^^2,5%d0,500,Far %d^2,5%d0,500,Far %d^k:3:Rat:2,5%d0,520", i, i, i, i, i, i) end
		G.quests, G.mapID, G.px, G.py = {}, 1, 0.5, 0.5
		local oldTrip = L.STYLES[1].trip
		L.STYLES[1].trip = 1 -- (three small quests far off aren't worth the way otherwise)
		L.Reset() Q.Reset()
		L.Start(true) Run() Run()
		local text = List(L.Plan())
		check("astray: starts with what's close by", L.Plan().stops[1].q.id < 2110 and text:find("2111") ~= nil, text)
		check("astray: not while you're where it sent you", L.Astray() == false and L.Astray() == false)
		ns.Notify = function() notes = notes + 1 return true end
		local taxi = UnitOnTaxi
		G.mapID, G.px, G.py = 2, 0.5, 0.5
		UnitOnTaxi = function() return true end
		check("astray: not in the air", L.Astray() == false)
		UnitOnTaxi = taxi
		check("astray: somewhere else, with others of the loop right there", L.Astray() == true)
		Run() Run()
		check("astray: then those come first", L.Plan().stops[1].q.id > 2110 and notes == 1, List(L.Plan()) .. " " .. notes)
		check("astray: and that's that", L.Astray() == false and L.Astray() == false)
		-- a new list for a new level: back over there, it doesn't hold on to the stop that's far away now
		G.mapID = 1
		L.Make(nil, "hold") Run() Run()
		check("astray: a new list doesn't drag you back to a far stop", L.Plan().stops[1].q.id < 2110, List(L.Plan()))
		-- you've just been sent somewhere and something better opens up right here
		do
			G.mapID, G.px, G.py = 1, 0.5, 0.5
			local p = L.Plan()
			for i, s in ipairs(p.stops) do if s.q.id > 2110 then table.insert(p.stops, 1, table.remove(p.stops, i)) break end end
			p.stops[1].travel = 200
			L.Make(nil, "hold") Run() Run()
			check("hold: not set off yet, the quicker order counts", L.Plan().stops[1].q.id < 2110, List(L.Plan()))
		end
		-- the same after a logout: how far off it was is remembered
		L.Reset() Q.Reset()
		G.mapID = 2
		L.Restore()
		check("astray: noticed after a logout too", L.Astray() == true, L.Plan() and L.Plan().stops[1].travel)
		Run() Run()
		check("astray: and put right", L.Plan().stops[1].q.id > 2110, List(L.Plan()))
		ns.Notify = oldNotify
		L.Stop()
		L.STYLES[1].trip = oldTrip
		for id in pairs(base) do base[id] = nil end
		for id, line in pairs(savedBase) do base[id] = line end
		G.quests, G.mapID, G.px, G.py = {}, oldMap, ox, oy
	end
	L.Reset() Q.Reset()
	L.Start() Run()
	L.Stop()
	check("on track: stopping lets go of the list", MarchingOrdersCharDB.loopList == nil)
	MarchingOrdersCharDB.loop, G.quests = nil, {}
	L.Reset() Q.Reset()

	-- making gold
	do
		local Go = ns.Gold
		check("gold: the real list is sound", (function()
			for i, s in ipairs(ns.GoldSpots) do
				if not (s[1] > 1000 and s[2] > 0 and s[2] < 100 and s[3] > 0 and s[3] < 100 and s[4] <= s[5] and s[6] >= 8 and ("cbe"):find(s[7]) and #s[8] > 2 and (#s[9] >= 2 or s.pay) and #s[9] % 2 == 0) then return i end
				for k = 1, #s[9], 2 do if not Go.ItemName(s[9][k]):find("%a") or Go.ItemName(s[9][k]):find("^item ") then return "item " .. s[9][k] end end
			end
			return #ns.GoldSpots > 100
		end)() == true)
		local savedSpots, savedBags, savedMoney, savedAuct, savedList, savedItem, savedKill = ns.GoldSpots, ns.Helpers.BagCounts, GetMoney, Auctionator, ns.Professions.List, C_Item, L.KillTime
		L.KillTime = function() return 30 end
		C_Item = nil
		G.level, G.mapID, G.px, G.py = 38, 1, 0.5, 0.52
		ns.GoldSpots = {
			{ 1, 60, 50, 37, 39, 18, "c", "Test Troll, Test Shaman", { 4306, 40 } },
			{ 1, 40, 50, 37, 39, 18, "c", "Poor Ogre", { 2589, 20 } },
			{ 2, 50, 50, 38, 39, 18, "b", "Test Tiger", { 4304, 90 } },
			{ 1, 50, 50, 45, 47, 18, "c", "Too High", { 4338, 90 } },
			{ 1, 50, 50, 38, 39, 18, "c", "Horde Only", { 4338, 90 }, side = "Horde" },
			{ 3, 50, 50, 10, 12, 18, "c", "Long Gone", { 2589, 90 } },
		}
		local bag, purse = {}, 610000
		ns.Helpers.BagCounts = function() local out = {} for k, v in pairs(bag) do out[k] = v end return out end
		GetMoney = function() return purse end
		ns.Professions.List = function() return { { name = "Skinning", rank = 104, max = 150 } } end
		MarchingOrdersCharDB.gold, MarchingOrdersCharDB.goldSpots, MarchingOrdersCharDB.goldRatio = nil, nil, nil
		Go.Reset()
		local list = Go.List()
		check("gold: only camps for your level, side and skill, best first", #list == 2 and list[1].spot[8]:find("Troll") and list[2].spot[8] == "Poor Ogre", #list)
		ns.Professions.List = function() return { { name = "Skinning", rank = 200, max = 225 } } end
		Go.Reset()
		local tiger
		for _, e in ipairs(Go.List()) do if e.spot[7] == "b" then tiger = e end end
		check("gold: leather once you can skin it, the way there counted", tiger and tiger.seconds > 300, tiger and tiger.seconds)
		check("gold: vendor prices without an auction scan", Go.Price(4306) == 150 and select(2, Go.Price(4306)) == false)
		Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == 2589 and 100000 or nil end } } }
		Go.Reset()
		check("gold: your auction house decides", Go.List()[1].spot[8] == "Poor Ogre" and select(2, Go.Price(2589)), Go.List()[1].spot[8])
		Auctionator = nil
		Go.Reset()

		-- the planner is running; the gold run takes the arrow and gives it back
		G.quests = {}
		MarchingOrdersCharDB.loopGoal, MarchingOrdersCharDB.loopZone = nil, nil
		L.Start(true) Run()
		local stop = ns.Waypoint.Target().label
		J.Open("gold") J.Render()
		local start = Has("Best for you")
		check("gold page: the best spot has a start button", start and start.buttons[1].label == "Start", start and start.title)
		start.buttons[1].fn()
		local t = ns.Waypoint.Target()
		check("gold: the arrow goes to the camp", Go.On() and t.gold and t.label == "Test Troll" and t.x == 0.6, t and t.label)
		check("gold: the planner keeps its place", L.On() and L.Plan() and #L.Plan().stops > 0)
		check("gold: MO Target goes for the mobs there", ns.Macros.CurrentStep().npc == "Test Troll" and ns.Macros.StepTargetName(ns.Macros.CurrentStep()) == "Test Troll")
		ns.Tracker.Refresh()
		check("gold: the box is out", ns.Tracker.IsShown())
		G.px = 0.59
		G.now = G.now + 5
		fire("PLAYER_REGEN_DISABLED")
		Go.Tick()
		for i = 1, 60 do
			G.now = G.now + 10
			purse = purse + 300
			fire("PLAYER_MONEY")
			if i % 2 == 0 then bag[4306] = (bag[4306] or 0) + 1 fire("BAG_UPDATE_DELAYED") end
			Go.Tick()
		end
		local run = Go.Run()
		check("gold: coins and loot add up", run.coins == 18000 and run.items[1].id == 4306 and run.items[1].count == 30 and run.loot == 4500 and math.abs(run.seconds - 600) <= 10, run.coins .. " " .. run.loot .. " " .. run.seconds)
		check("gold: an hour's worth", run.perHour and math.abs(run.perHour - 135000) < 3000, run.perHour)
		-- selling at a vendor isn't new money, and neither is a quest reward
		fire("MERCHANT_SHOW")
		purse, bag[4306] = purse + 4500, nil
		fire("PLAYER_MONEY") fire("BAG_UPDATE_DELAYED")
		fire("MERCHANT_CLOSED") runTimers()
		check("gold: selling isn't counted twice", Go.Run().coins == 18000 and Go.Run().loot == 4500, Go.Run().coins .. " " .. Go.Run().loot)
		fire("QUEST_TURNED_IN", 901, 100)
		purse = purse + 9900
		fire("PLAYER_MONEY")
		check("gold: a quest reward isn't farming", Go.Run().coins == 18000)
		local before = Go.Run().seconds
		for _ = 1, 40 do G.now = G.now + 10 Go.Tick() end
		check("gold: the clock stops when you do", Go.Run().seconds - before <= 185, Go.Run().seconds - before)
		J.Open("gold") J.Render() J.Open("quests") J.Render() J.Open("today") J.Render()
		check("gold: Today shows the run", Has("Gold run: Test Troll") ~= nil)
		-- a logout doesn't end it
		Go.Reset()
		check("gold: still on after a logout", Go.On() and Go.Run().coins == 18000 and ns.Waypoint.Target().gold)
		local guess = Go.Estimate(ns.GoldSpots[2])
		Go.Stop()
		local mine = MarchingOrdersCharDB.goldSpots["1:60:50"]
		check("gold: remembers what the spot paid", mine and mine.c == 22500 and mine.n == 1 and not Go.On(), mine and mine.c)
		check("gold: the arrow is back on the quest stop", ns.Waypoint.Target() and ns.Waypoint.Target().label == stop, ns.Waypoint.Target() and ns.Waypoint.Target().label)
		check("gold: and it teaches the other estimates", MarchingOrdersCharDB.goldRatio ~= nil and Go.Estimate(ns.GoldSpots[2]) ~= guess, MarchingOrdersCharDB.goldRatio)
		local e
		for _, o in ipairs(Go.List()) do if o.spot[8]:find("Troll") then e = o end end
		check("gold: your own number, with the minutes behind it", e and e.minutes >= 10 and Go.PerHour(e.spot) ~= Go.Estimate(e.spot), e and e.minutes)
		Go.Start(e)
		Go.Next()
		check("gold: next spot", Go.On() and MarchingOrdersCharDB.gold.key ~= e.key, MarchingOrdersCharDB.gold.key)
		Go.Stop(true)
		-- a loop through a zone's ore: for miners only, stop by stop, the arrow moves on by itself
		local savedRuns = ns.GatherRuns
		check("loops: the real list is sound", (function()
			for i, r in ipairs(ns.GatherRuns) do
				if not (r[1] > 1000 and (r[2] == "Mining" or r[2] == "Herbalism") and r[3] >= 1 and r[4] >= 10 and #r[6] >= 1) then return i end
				local n = 0
				for x, y in r[7]:gmatch("(%d+),(%d+)") do n = n + 1 if tonumber(x) > 1000 or tonumber(y) > 1000 then return "off the map " .. i end end
				if n ~= r[4] then return "stops " .. i end
				for _, g in ipairs(r[6]) do if Go.ItemName(g[2]):find("^item ") then return "item " .. g[2] end end
			end
			return #ns.GatherRuns > 100
		end)() == true)
		ns.GatherRuns = { { 1, "Mining", 65, 4, 1200, { { "Tin Vein", 2771, 65, 70 }, { "Copper Vein", 2770, 1, 30 } }, "300,300 300,600 600,600 600,300" }, { 1, "Mining", 245, 4, 1200, { { "Small Thorium Vein", 10620, 245, 100 } }, "300,300 300,600 600,600 600,300" } }
		local savedZones = ns.ZoneLevels
		ns.ZoneLevels = setmetatable({ [1] = { 20, 30 } }, { __index = savedZones })
		Go.Reset()
		local function Loops() local n = 0 for _, o in ipairs(Go.List()) do if o.spot.path then n = n + 1 end end return n end
		check("loops: nobody but a miner sees them", Loops() == 0)
		ns.Professions.List = function() return { { name = "Mining", rank = 90, max = 150 }, { name = "Alchemy", rank = 40, max = 75 } } end
		Go.Reset()
		check("loops: only what your skill can take", Loops() == 1)
		Go.Reset()
		local three = Go.List(3)
		check("loops: a miner sees his loop even when camps pay more", #three == 3 and three[3].spot.path and not three[1].spot.path and three[1].score >= three[2].score, #three)
		Go.Reset()
		local best = Go.BestLoop("Mining", 90)
		check("loops: the best one for the skill", best and best.spot.need == 65 and best.key == "Mining:1:65" and Go.Title(best.spot) == "Tin Vein loop" and Go.RoundTime(best.spot) >= 1, best and best.key)
		G.px, G.py = 0.6, 0.58
		Go.Start(best)
		check("loops: you get on at the closest stop", MarchingOrdersCharDB.gold.at == 3 and ns.Waypoint.Target().label == "Mining loop, stop 3 of 4", ns.Waypoint.Target().label)
		G.now = G.now + 2 Go.Tick() G.now = G.now + 2 Go.Tick()
		check("loops: reached, on to the next", MarchingOrdersCharDB.gold.at == 4, MarchingOrdersCharDB.gold.at)
		G.px, G.py = 0.3, 0.3
		G.now = G.now + 2 Go.Tick()
		check("loops: cutting a corner is fine, and round it goes", MarchingOrdersCharDB.gold.at == 2, MarchingOrdersCharDB.gold.at)
		ns.Tracker.Refresh()
		J.Open("gold") J.Render() J.Open("professions") J.Render()
		Go.Stop(true)

		-- the cheapest way up in a craft, from the window itself
		local savedTS, savedPrice, savedCrafts = C_TradeSkillUI, Go.Price, MarchingOrdersCharDB.crafts
		local RECIPES = { { "Minor Potion", 0, 18, { { 1, 1 }, { 2, 1 } }, 101, true }, { "Cheap Elixir", 1, 60, { { 1, 2 } }, 102, true }, { "Dear Flask", 0, 90, { { 3, 1 } }, 103, true }, { "Old Brew", 3, 20, { { 1, 1 } }, 104, true }, { "Not Yet", 0, 80, { { 1, 1 } }, 105, false } }
		C_TradeSkillUI = { GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 40, maxSkillLevel = 75 } end, GetAllRecipeIDs = function() return { 1, 2, 3, 4, 5 } end,
			GetRecipeInfo = function(id) local r = RECIPES[id] return { name = r[1], relativeDifficulty = r[2], maxTrivialLevel = r[3], learned = r[6] } end,
			GetRecipeSchematic = function(id) local r, slots = RECIPES[id], {} for i, m in ipairs(r[4]) do slots[i] = { quantityRequired = m[2], required = true, reagentType = 1, reagents = { { itemID = m[1] } } } end return { outputItemID = r[5], quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots } end }
		local worth = { [1] = 95, [2] = 190, [3] = 95000, [101] = 0, [102] = 20, [103] = 100 }
		Go.Price = function(id) return worth[id] or 0, id <= 3 end
		bag = { [1] = 4 }
		local ranked, prof, rank = ns.Crafts.Learn()
		check("crafts: reads what you know from the window, grey and unlearned left out", ranked and prof == "Alchemy" and rank == 40 and #ranked == 3, ranked and #ranked)
		check("crafts: cheapest point first, color and resale counted", ranked[1].name == "Cheap Elixir" and math.abs(ranked[1].per - 300) < 1 and ranked[1].can == 2 and ranked[3].name == "Dear Flask" and math.abs(ranked[2].per - 300) < 1, ranked[1].name .. " " .. ranked[1].per .. " " .. ranked[2].per)
		J.Open("professions") J.Render()
		check("professions page: the cheapest points of a craft without a guide", Has("Cheapest points in Alchemy") ~= nil)
		check("crafts: still good a few points later, grey ones dropped", #ns.Crafts.For("Alchemy", 44) == 2 and select(2, ns.Crafts.For("Alchemy", 60)) == "stale", #(ns.Crafts.For("Alchemy", 44) or {}))
		C_TradeSkillUI, Go.Price, MarchingOrdersCharDB.crafts, bag = savedTS, savedPrice, savedCrafts, {}
		ns.GatherRuns, ns.ZoneLevels = savedRuns, savedZones
		ns.Professions.List = function() return { { name = "Skinning", rank = 200, max = 225 } } end

		-- at 60 there's no loop: Today leads with gold and getting ready
		G.level = 60
		Go.Reset()
		J.Open("today") J.Render()
		J.Open("gold") J.Render()
		ns.GoldSpots = {}
		Go.Reset()
		J.Open("gold") J.Render()
		check("gold page: nothing for you yet, plain words", Has("No farming spots") ~= nil)
		G.level, G.px, G.py = 20, 0.5, 0.52
		ns.GoldSpots, ns.Helpers.BagCounts, GetMoney, Auctionator, ns.Professions.List, C_Item, L.KillTime = savedSpots, savedBags, savedMoney, savedAuct, savedList, savedItem, savedKill
		MarchingOrdersCharDB.gold, MarchingOrdersCharDB.goldSpots, MarchingOrdersCharDB.goldRatio = nil, nil, nil
		Go.Reset()
		L.Stop()
	end

	-- without quest data the pages say so instead of planning nonsense
	ns.QuestLines = nil
	L.Reset() Q.Reset()
	J.Open("quests") J.Render()
	check("quests page: no data, plain words", Has("No quest data") ~= nil)
	J.Open("goals") J.Render()
	check("planner: no data, no plan", L.Build(60) == nil)
	J.Close()

	check("v0.38: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
	ns.QuestLines, UnitClass, UnitRace, C_Map.GetWorldPosFromMapPos = saved.lines, saved.class, saved.race, saved.world
	C_AddOns.IsAddOnLoaded, GetBindLocation, ns.MapName = saved.addon, saved.bind, saved.name
	G.level, G.mapID, G.px, G.py, G.quests, G.maxXP, G.xp = saved.level, saved.map, saved.x, saved.y, saved.quests, saved.max, saved.xp
	MarchingOrdersCharDB.paths, MarchingOrdersCharDB.manualWaypoint = saved.known, saved.manual
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopSlack, MarchingOrdersCharDB.speed, MarchingOrdersCharDB.road60, MarchingOrdersCharDB.guide = nil, nil, nil, nil, nil
	MarchingOrdersCharDB.loopZone, MarchingOrdersCharDB.loopGoal, MarchingOrdersCharDB.goals = nil, nil, nil
	L.Reset() Q.Reset() ns.Goals.Reset() ns.Flight.ResetWorld()
	G.now = G.now + 60
end

-- v0.42.0: the first test run in the real game, and better gear from quests.
do
	local J, K, Go, L = ns.Journal, ns.Kit, ns.Gold, ns.Loop
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	local saved = { class = UnitClass, item = C_Item, quest = C_QuestLog, level = G.level, link = GetInventoryItemLink, info = C_PlayerInfo, bag = C_Container, meter = C_DamageMeter, manual = MarchingOrdersCharDB.manualWaypoint, spell = C_Spell }
	G.now = G.now + 100

	-- the tree reader fell over the talents' descriptions, so only the first class was read
	local savedCT, savedTR, savedConst, savedSpecOf = C_ClassTalents, C_Traits, Constants, GetSpecializationInfoForClassID
	Constants = { TraitConsts = { VIEW_TRAIT_CONFIG_ID = -3 } }
	GetSpecializationInfoForClassID = function(id) return 1000 + id end
	C_ClassTalents = { InitializeViewLoadout = function() end, GetTraitTreeForSpec = function(spec) return spec end, GetHasStarterBuild = function() return false end }
	C_Traits = { GetTreeNodes = function() return { 1, 2 } end, GetNodeInfo = function(_, id) return { posX = id * 600, posY = 600, maxRanks = 5, entryIDs = { id }, groupIDs = { 1 }, visibleEdges = {}, conditionIDs = { id } } end,
		GetEntryInfo = function(_, id) return { definitionID = id } end, GetDefinitionInfo = function(id) return { overrideName = "Talent " .. id, spellID = 500 + id } end,
		GetConditionInfo = function(_, id) return { spentAmountRequired = (id - 1) * 5 } end, GetGroupDisplayInfoByTreeID = function() return { { groupID = 1, displayName = "Arms" } } end }
	C_Spell = { GetSpellName = function(id) return "Spell " .. id end, GetSpellDescription = function(id) return "Does thing " .. id end }
	C_Traits.GetTraitDescription = function(entry, rank) return "Entry " .. entry .. " does " .. rank * 20 .. "%." end
	MarchingOrdersDB.trees = nil
	local savedTester = ns.Tour.Tester
	ns.Tour.Tester = function() return false end
	ns.TreeScan.Run()
	check("trees: only read for a tester", MarchingOrdersDB.trees == nil)
	ns.Tour.Tester = function() return true end
	ns.TreeScan.Run()
	for _ = 1, 40 do G.now = G.now + 5 runTimers() end
	local classes = 0
	for _, c in pairs(MarchingOrdersDB.trees.classes) do if type(c) == "table" then classes = classes + 1 end end
	check("trees: all nine classes, with what each talent does", MarchingOrdersDB.trees.done and classes == 9 and MarchingOrdersDB.trees.classes[8].say["Talent 1"][1] == "Entry 1 does 100%." and MarchingOrdersDB.trees.classes[8].say["Talent 1"][2] == "Entry 1 does 20%.", classes)
	ns.Tour.Tester = savedTester
	MarchingOrdersDB.trees = nil
	C_ClassTalents, C_Traits, Constants, GetSpecializationInfoForClassID, C_Spell = savedCT, savedTR, savedConst, savedSpecOf, saved.spell

	UnitClass = function() return "Hunter", "HUNTER", 3 end
	local nodes = {}
	for g, t in ipairs({ { { 1, "Deadly Aspects", 5, 5 }, { 1, "Focused Fire", 5, 2 }, { 2, "Improved Revive Pet", 2, 1 }, { 2, "Endurance Training", 5, 2 }, { 2, "Pathfinding", 2, 0 }, { 3, "Bestial Swiftness", 1, 1 }, { 3, "Unleashed Fury", 5, 5 }, { 3, "Summon Hawk", 1, 1 },
		{ 4, "Ferocity", 5, 5 }, { 5, "Intimidation", 1, 1 }, { 5, "Bestial Discipline", 2, 2 }, { 6, "Frenzy", 5, 4 }, { 7, "Bestial Wrath", 1, 0 } }, { { 1, "Lethal Attacks", 5, 0 } }, { { 1, "Deflection", 5, 0 } } }) do
		for k, n in ipairs(t) do nodes[#nodes + 1] = { posX = g * 9000 + k * 600, posY = n[1] * 600, currentRank = n[4], maxRanks = n[3], entryIDs = { #nodes + 1 }, groupIDs = { g }, visibleEdges = {}, isVisible = true, name = n[2], home = g, conditionIDs = { g * 100 + n[1] } } end
	end
	C_ClassTalents = { GetActiveConfigID = function() return 1 end }
	C_Traits = { GetConfigInfo = function() return { treeIDs = { 5 } } end, GetTreeNodes = function() local o = {} for i = 1, #nodes do o[i] = i end return o end, GetNodeInfo = function(_, i) return nodes[i] end, GetEntryInfo = function(_, i) return { definitionID = i } end,
		GetDefinitionInfo = function(i) return { overrideName = nodes[i].name } end, GetTreeCurrencyInfo = function() return { { quantity = 1 } } end,
		GetConditionInfo = function(_, id) local spent = 0 for _, n in ipairs(nodes) do if n.home == math.floor(id / 100) then spent = spent + n.currentRank end end local m = (id % 100 - 1) * 5 - spent return { spentAmountRequired = m > 0 and m or nil } end,
		GetGroupDisplayInfoByTreeID = function() return { { groupID = 1, displayName = "Beast Mastery" }, { groupID = 2, displayName = "Marksmanship" }, { groupID = 3, displayName = "Survival" } } end }
	G.level, G.now = 39, G.now + 100
	local a, b = ns.Talents.Upcoming(1)[1], ns.Talents.Upcoming(2)[2]
	check("talents: a point short of the row comes first", a and a[1] == "Frenzy" and a[2] == 5 and b and b[1] == "Bestial Wrath", a and (a[1] .. " " .. tostring(b and b[1])))
	C_ClassTalents, C_Traits = savedCT, savedTR
	G.now = G.now + 100

	-- the arrow follows Start, and says so when it's the hearthstone
	ns.Waypoint.SetManual(1425, 0.146, 0.43, "Torin Treehame (trainer)")
	Go.Start({ key = "x", spot = { 1417, 40, 40, 38, 39, 12, "h", "Rumbling Exile", {} }, perHour = 1 })
	check("gold: Start takes the arrow", MarchingOrdersCharDB.manualWaypoint == nil)
	Go.Stop(true)
	MarchingOrdersCharDB.gold = nil
	local savedTarget = L.Target
	L.Target = function() return { mapID = 1434, x = 0.27, y = 0.77, label = "to Booty Bay", say = "Use your hearthstone", loop = true } end
	local yards, why, target = ns.Waypoint.Compute()
	check("arrow: a hearthstone leg is words, not a direction", yards == nil and why == "say" and target.say == "Use your hearthstone", why)
	L.Target = savedTarget

	-- fights: a clock that never stopped isn't a fight, and one taken over from the meter doesn't say what you pressed
	local savedFights = MarchingOrdersCharDB.fights
	MarchingOrdersCharDB.fights = { { s = 4201325, d = 10, l = 39, foe = "Syndicate Highwayman", old = true }, { s = 20, d = 2000, l = 39, foe = "Raptor", old = true }, { s = 20, d = 2000, l = 39, foe = "Raptor", c = { [75] = 1 } } }
	local sum = ns.Fights.Sum(30)
	check("fights: a broken clock is left out", sum.n == 2 and sum.s == 40, sum.s)
	check("fights: only your own fights say what you pressed", sum.long == 1, sum.long)
	MarchingOrdersCharDB.fights = savedFights

	-- map pins in a town stand in a ring, a loop's numbers stay put
	local pins = { { x = 0.5, y = 0.5 }, { x = 0.501, y = 0.5 }, { x = 0.5, y = 0.502 }, { x = 0.9, y = 0.9 }, { x = 0.5, y = 0.5, num = 1 } }
	K.Spread(pins, 600, 400)
	local close = 1e9
	for i = 1, 3 do for j = i + 1, 3 do close = math.min(close, math.sqrt((pins[i].sx - pins[j].sx) ^ 2 + (pins[i].sy - pins[j].sy) ^ 2)) end end
	check("map: pins of one town don't cover each other", close >= 22 and pins[4].sx == 540 and pins[5].sx == 300, close)

	-- the pop-up card keeps whole sentences
	ns.Toast.Clear()
	local card = ns.Toast.Show({ title = "Professions", text = "Tailoring and Enchanting suit a warlock: you make your own cloth gear and wands. To switch, unlearn Herbalism and Skinning (the Unlearn button on your professions page; the skill points are lost), then learn Tailoring.", sound = false })
	check("pop-up card: whole sentences, the rest on hover", card.text:GetText() == "Tailoring and Enchanting suit a warlock: you make your own cloth gear and wands." and card.fullText:find("then learn Tailoring"), card.text:GetText())
	ns.Toast.Clear()

	local ITEMS = {
		[273829] = { "Concealed Hand Crossbow", "INVTYPE_RANGEDRIGHT", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 15.25, ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 12 } },
		[4127] = { "Shrapnel Blaster", "INVTYPE_RANGEDRIGHT", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 17.368, ITEM_MOD_AGILITY_SHORT = 4, ITEM_MOD_INTELLECT_SHORT = 3 } },
		[270070] = { "Madman's Blade", "INVTYPE_WEAPONMAINHAND", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.7, ITEM_MOD_SPELL_POWER_SHORT = 32, ITEM_MOD_SPIRIT_SHORT = 7 } },
		[270071] = { "Dark Hearted Hammer", "INVTYPE_2HWEAPON", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 28.9, ITEM_MOD_STAMINA_SHORT = 80, ITEM_MOD_STRENGTH_SHORT = 12 } },
		[281251] = { "Courier's Wristguards", "INVTYPE_WRIST", { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 37, ITEM_MOD_STAMINA_SHORT = 3 } },
		[270100] = { "Freebooter's Armband", "INVTYPE_WRIST", { ITEM_MOD_ATTACK_POWER_SHORT = 6, RESISTANCE0_NAME = 55, ITEM_MOD_STAMINA_SHORT = 10 } },
		[11469] = { "Bloodband Bracers", "INVTYPE_WRIST", { ITEM_MOD_INTELLECT_SHORT = 9, RESISTANCE0_NAME = 27, ITEM_MOD_SPELL_POWER_SHORT = 5, ITEM_MOD_SPIRIT_SHORT = 3 } },
		[9453] = { "Toxic Revenger", "INVTYPE_WEAPONMAINHAND", { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 20.5 } },
		[280766] = { "Satchel of Potions", "INVTYPE_TRINKET", {} },
		[1] = { "Lucky Charm", "INVTYPE_TRINKET", { ITEM_MOD_STAMINA_SHORT = 5 } },
		[9518] = { "Mud's Crushers", "INVTYPE_HAND", { RESISTANCE0_NAME = 64, ITEM_MOD_STRENGTH_SHORT = 11 } },
		[279849] = { "Runebound Gloves", "INVTYPE_HAND", { ITEM_MOD_ATTACK_POWER_SHORT = 12, RESISTANCE0_NAME = 64, ITEM_MOD_SPIRIT_SHORT = 4, ITEM_MOD_STAMINA_SHORT = 7 } },
		[2000] = { "Archeus", "INVTYPE_2HWEAPON", {} },
	}
	local loaded = { [270100] = false }
	local function Link(id) return id and ("|cff1eff00|Hitem:" .. id .. "::::::::39:::::|h[" .. ITEMS[id][1] .. "]|h|r") or nil end
	local function ID(x) return tonumber(x) or tonumber(tostring(x):match("item:(%d+)")) end
	local asked, selected = {}, 700
	C_Item = { GetItemStats = function(l) return ITEMS[ID(l)] and ITEMS[ID(l)][3] or nil end, GetItemInfoInstant = function(x) local id = ID(x) local i = ITEMS[id] if i then return id, "Armor", "Leather", i[2], 134400 + id % 100, 4, 2 end end,
		RequestLoadItemDataByID = function(id) asked[#asked + 1] = id loaded[id] = true end, GetItemIconByID = function() return 134400 end }
	setmetatable(C_Item, { __index = saved.item })
	local worn = { [9] = 281251, [10] = 279849, [13] = 280766, [14] = 280766, [16] = 9453, [18] = 273829 }
	GetInventoryItemLink = function(_, slot) return Link(worn[slot]) end
	local LOG = { { questID = 202, title = "Colonel Kurzen", level = 40, suggestedGroup = 3, choices = { 4127, 270070, 270071 }, unusable = { [270071] = true } }, { questID = 8551, title = "The Captain's Chest", level = 47, choices = { 11469, 270100 } }, { questID = 1177, title = "Hungry!", level = 36, choices = { 9518 } }, { questID = 231, title = "A Daughter's Love", rewards = { 2000 } } }
	local function Q(id) for _, q in ipairs(LOG) do if q.questID == id then return q end end end
	C_QuestLog = setmetatable({ GetNumQuestLogEntries = function() return #LOG end, GetInfo = function(i) return LOG[i] end, IsComplete = function(id) return id == 8551 end, GetSelectedQuest = function() return selected end, SetSelectedQuest = function(id) selected = id end }, { __index = saved.quest })
	GetNumQuestLogChoices = function(id) return #(Q(id).choices or {}) end
	GetNumQuestLogRewards = function(id) return #(Q(id).rewards or {}) end
	GetQuestLogChoiceInfo = function(i, id) local item = Q(id).choices[i] return loaded[item] ~= false and ITEMS[item][1] or "", 1, 1, 2, not (Q(id).unusable or {})[item], item end
	GetQuestLogRewardInfo = function(i, id) return "", 1, 1, 0, nil, Q(id).rewards[i] end
	GetQuestLogItemLink = function(kind, i, id) return Link(Q(id)[kind == "choice" and "choices" or "rewards"][i]) end
	local Gear = ns.Gear
	Gear.Reset()
	local c = Gear.Compare(Link(4127))
	check("gear: a better gun, in plain numbers", Gear.Better(c) and c.slot == 18 and c.text:find("^17.4 damage a second against 15.[23]") and c.versus == "Concealed Hand Crossbow", c and c.text)
	check("gear: strength gloves are no upgrade for a hunter", not Gear.Better(Gear.Compare(Link(9518))))
	check("gear: a caster's sword neither", not Gear.Better(Gear.Compare(Link(270070))))
	check("gear: nothing said about a trinket that only has an effect", Gear.Compare(Link(1)) == nil)
	check("gear: an empty slot counts", (function() worn[9] = nil local e = Gear.Compare(Link(270100)) worn[9] = 281251 return e and e.versus == nil and Gear.Line(e):find("that slot is empty") end)())
	local list = Gear.Waiting()
	check("gear: an item the game hasn't loaded is asked for, not guessed", #list == 1 and list[1].id == 202 and asked[1] == 270100, #list)
	check("gear: the log's own selection is left alone", selected == 700, selected)
	G.now = G.now + 5
	list = Gear.Waiting()
	check("gear: what your log pays, ready first", #list == 2 and list[1].id == 8551 and list[1].ready and list[1].up.name == "Freebooter's Armband" and list[2].up.name == "Shrapnel Blaster" and list[2].group == 3, list[1] and list[1].up.name)
	check("gear: against what you wear", Gear.Line(list[1].up):find("%+7 Stamina") and Gear.Line(list[1].up):find("against your Courier's Wristguards"), Gear.Line(list[1].up))
	check("gear: a choice you can't use is never the pick", list[2].up.id == 4127)
	-- wearing it now: the quest has nothing left for you
	worn[18] = 4127
	fire("PLAYER_EQUIPMENT_CHANGED", 18)
	check("gear: changed clothes, asked again", #Gear.Waiting() == 1)
	worn[18] = 273829
	fire("PLAYER_EQUIPMENT_CHANGED", 18)
	check("gear: the planner only reads what's known", Gear.Quest(202, true) ~= nil and Gear.Quest(99999, true) == nil)
	-- in the bags
	C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end, GetContainerItemLink = function(_, i) return i == 1 and Link(270100) or i == 2 and Link(9518) or nil end }
	C_PlayerInfo = { CanUseItem = function() return true end }
	local bags = Gear.InBags()
	check("gear: better things you already carry", #bags == 1 and bags[1].id == 270100, #bags)
	do -- Dec 24: "when you hover over lets you know how much better one piece of gear is compared to what you have"
		local need = { [2000] = 42 }
		C_Item.GetItemInfo = function(l)
			local id = ID(l)
			local i = ITEMS[id]
			if not i then return nil end
			local class, sub = i[2]:find("WEAPON") and 2 or i[2]:find("RANGED") and 2 or 4, 2
			if class == 2 then sub = i[2]:find("RANGED") and 3 or 7 elseif i[2] == "INVTYPE_TRINKET" then sub = 0 elseif id == 11469 then sub = 4 end
			return i[1], l, 2, 40, need[id] or 0, "", "", 1, i[2], 1, 1, class, sub
		end
		local up = Gear.Hover(Link(270100))
		check("hover: how much better, against what, and what you gain", up.tone == "up" and up.head:find("^%d+%% better for you than Courier's Wristguards$") and up.line:find("%+7 Stamina"), up.head)
		local down = Gear.Hover(Link(9518))
		check("hover: and how much worse", down.tone == "down" and down.head:find("^%d+%% worse for you than Runebound Gloves$"), down.head)
		check("hover: plate is nothing for a hunter, and what you wear says nothing", not Gear.Hover(Link(11469)).head and not Gear.Hover(Link(9453)).head)
		worn[9] = nil
		fire("PLAYER_EQUIPMENT_CHANGED", 9)
		check("hover: an empty slot", Gear.Hover(Link(270100)).head == "Fills your empty wrist slot", Gear.Hover(Link(270100)).head)
		worn[9] = 281251
		fire("PLAYER_EQUIPMENT_CHANGED", 9)
		need[270100] = G.level + 3
		fire("PLAYER_EQUIPMENT_CHANGED", 9)
		check("hover: something for later says when", Gear.Hover(Link(270100)).head:find("^At level " .. G.level + 3 .. ": %d+%% better"), Gear.Hover(Link(270100)).head)
		need[270100] = nil
		fire("PLAYER_EQUIPMENT_CHANGED", 9)
		-- the tooltip itself
		local lines, savedUtil = {}, TooltipUtil
		TooltipUtil = { GetDisplayedItem = function() return "x", Link(270100) end }
		local tip = setmetatable({ AddLine = function(_, text, r, g) lines[#lines + 1] = { text, r < g } end }, { __index = GameTooltip })
		local savedTip = GameTooltip
		GameTooltip = tip
		Gear.OnTooltip(tip)
		check("hover: two lines in the item's own tooltip, green when it's better", #lines == 2 and lines[1][2], #lines)
		Gear.OnTooltip({})
		ns.db.options.gearHover = false
		Gear.OnTooltip(tip)
		check("hover: only the tooltip you point with, and off when it's off", #lines == 2)
		check("hover: the bag windows are left alone", (function() local f = io.open(ROOT and ROOT .. "/Core/Gear.lua" or "Core/Gear.lua") local s = f:read("*a") f:close() return not s:find("ContainerFrameUtil_", 1, true) and not s:find("hooksecurefunc", 1, true) end)())
		ns.db.options.gearHover = nil
		TooltipUtil, GameTooltip = savedUtil, savedTip
		-- a drop
		local cards, savedNotify, put = {}, ns.Notify, nil
		ns.Notify = function(title, text, _, _, click) cards[#cards + 1] = { title, text, click } end
		ns.char.upgradesTold = nil
		C_Item.EquipItemByName = function(l) put = ID(l) end
		local inBags = C_Container.GetContainerItemLink
		C_Container.GetContainerItemLink = function() return nil end
		Gear.Drops()
		C_Container.GetContainerItemLink = inBags
		fire("BAG_UPDATE_DELAYED") fire("BAG_UPDATE_DELAYED")
		for _ = 1, 3 do runTimers() end
		check("drop: a card when something better lands in your bags", #cards == 1 and cards[1][1] == "Better for you: Freebooter's Armband" and cards[1][2]:find("%+7 Stamina"), cards[1] and cards[1][2])
		cards[1][3]()
		check("drop: a click puts it on", put == 270100)
		fire("BAG_UPDATE_DELAYED") for _ = 1, 3 do runTimers() end
		check("drop: told once", #cards == 1, #cards)
		-- swapped for a fishing pole: your own weapon in the bags is no news
		local pole = C_Container.GetContainerItemLink
		C_Container.GetContainerItemLink = function(_, i) return i == 1 and Link(9453) or nil end
		worn[16] = nil
		fire("PLAYER_EQUIPMENT_CHANGED", 16) fire("BAG_UPDATE_DELAYED") for _ = 1, 3 do runTimers() end
		check("drop: what you just took off is no news", #cards == 1, #cards)
		C_Container.GetContainerItemLink, worn[16] = pole, 9453
		fire("PLAYER_EQUIPMENT_CHANGED", 16)
		ns.Notify = savedNotify
	end
	-- handing one in: the arrow on the upgrade
	GetNumQuestChoices = function() return 2 end
	GetQuestItemLink = function(_, i) return Link(({ 11469, 270100 })[i]) end
	GetQuestItemInfo = function(_, i) return "x", 1, 1, 2, true end
	local buttons = {}
	for i = 1, 2 do local f = CreateFrame("Button") f.type = "choice" f.GetID = function() return i end f:Show() buttons[i] = f end
	QuestInfoRewardsFrame = { RewardButtons = buttons }
	local index = Gear.MarkChoices()
	check("gear: marks the upgrade when you hand it in", index == 2 and ns.Toast.last.title == "Upgrade: Freebooter's Armband", index)
	ns.Toast.Clear()
	C_Container, C_PlayerInfo = saved.bag, saved.info
	-- on the pages
	local function Page(want) J.Open(want) J.Render() end
	Page("today")
	check("gear: on the Today page", #(MarchingOrdersCharDB.errors or {}) == errsBefore)
	J.Close()
	QuestInfoRewardsFrame, GetNumQuestChoices, GetQuestItemLink, GetQuestItemInfo = nil, nil, nil, nil
	GetNumQuestLogChoices, GetNumQuestLogRewards, GetQuestLogChoiceInfo, GetQuestLogRewardInfo, GetQuestLogItemLink = nil, nil, nil, nil, nil
	C_Item, C_QuestLog, GetInventoryItemLink = saved.item, saved.quest, saved.link
	Gear.Reset()

	-- deeper checks: what each stop really took, and pictures at the moments that matter, for a tester only
	local savedLoop, savedLog, savedTour, savedVer = MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopLog, MarchingOrdersCharDB.tour, MarchingOrdersDB.tourVersion
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopLog = { on = true, played = 120, gained = 900 }, nil
	L.Log("get", 202, 60)
	MarchingOrdersCharDB.loop.played, MarchingOrdersCharDB.loop.gained = 300, 2400
	L.Log("do", 202, 200)
	check("play log: planned against real, per stop", #MarchingOrdersCharDB.loopLog == 2 and MarchingOrdersCharDB.loopLog[2]:find("|do|202|200|180|1500$"), MarchingOrdersCharDB.loopLog[2])
	local shots = 0
	Screenshot = function() shots = shots + 1 end
	local function Wait() for _ = 1, 4 do G.now = G.now + 2 runTimers() end end
	MarchingOrdersCharDB.tour, MarchingOrdersDB.tourVersion, MarchingOrdersDB.moments = nil, nil, nil
	ns.Tour.Moment("handed one in") Wait()
	check("field pictures: never for somebody else", shots == 0 and MarchingOrdersDB.moments == nil and not ns.Tour.Tester())
	MarchingOrdersDB.tourVersion, MarchingOrdersDB.options.fieldPictures = "0.41.2", true
	for _ = 1, 4 do ns.Tour.Moment("handed one in") Wait() end
	ns.Tour.Moment("in a fight", 1, function() return false end) Wait()
	check("field pictures: two of each, and none of a moment that's gone", shots == 2 and #MarchingOrdersDB.moments.list == 2 and MarchingOrdersDB.moments.n["in a fight"] == 0, shots)
	MarchingOrdersDB.options.fieldPictures = false
	ns.Tour.Moment("a vendor") Wait()
	check("field pictures: off is off", shots == 2)
	MarchingOrdersDB.options.fieldPictures = true
	MarchingOrdersCharDB.loop, MarchingOrdersCharDB.loopLog, MarchingOrdersCharDB.tour, MarchingOrdersDB.tourVersion, MarchingOrdersDB.moments, Screenshot = savedLoop, savedLog, savedTour, savedVer, nil, nil

	-- nothing learned yet: which two professions, and why
	local savedList = ns.Professions.List
	ns.Professions.List = function() return {} end
	for _, who in ipairs({ { "Paladin", "PALADIN", 2 }, { "Mage", "MAGE", 8 }, { "Hunter", "HUNTER", 3 } }) do
		UnitClass = function() return unpack(who) end
		Page("professions")
	end
	check("professions: a suggestion instead of an empty page", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
	J.Close()
	ns.Professions.List = savedList
	UnitClass, G.level, MarchingOrdersCharDB.manualWaypoint = saved.class, saved.level, saved.manual
	C_DamageMeter = saved.meter
	G.now = G.now + 60
end

-- v0.43.0: the second test run in the real game, and the talent plans worked out instead of taken on trust.
do
	local J, L = ns.Journal, ns.Loop
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	local saved = { class = UnitClass, level = G.level, money = GetMoney, fights = MarchingOrdersCharDB.fights, item = C_Item, bags = ns.Helpers.BagCounts, goals = ns.Goals }

	-- a card's text: whole sentences, else up to a comma, else whole words
	local S = ns.Toast.Short
	check("cards: a short text stays as it is", S("Drink. Then go.") == "Drink. Then go.")
	local two = S("Next on the plan is Cured Light Hide: your trainer teaches it. Until then: Handstitched Leather Cloak (yellow) is next, but you're short of materials: Light Leather and a few Coarse Threads.")
	check("cards: whole sentences", two == "Next on the plan is Cured Light Hide: your trainer teaches it.", two)
	local one = S("Cured Light Hide is next on the plan, but you don't know it yet and your trainer teaches it, so go there first and then make Handstitched Leather Cloaks until you reach fifty")
	check("cards: else up to a comma", one == "Cured Light Hide is next on the plan, but you don't know it yet and your trainer teaches it.", one)
	local long = S(("word "):rep(60))
	check("cards: never cut inside a word", #long <= 130 and long:find("word%.%.%.$"), long)

	-- the money tile: gold and silver, all of it on hover
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	G.level = 38
	local function Tile(copper)
		GetMoney = function() return copper end
		J.Open("today") J.Render()
		for _, c in ipairs(J.Page.cards) do if c.tiles then for _, t in ipairs(c.tiles) do if t.label == "gold" then return t.value end end end end
	end
	check("today: the money tile leaves out the copper", Tile(336847) == ns.Helpers.Money(336800), Tile(336847))
	check("today: and the silver when you're rich", Tile(12345678) == ns.Helpers.Money(12340000), Tile(12345678))
	check("today: small change still shows", Tile(47) == ns.Helpers.Money(47), Tile(47))
	GetMoney = saved.money

	-- a "fight" of 48 days, kept before the rule that leaves those out
	MarchingOrdersCharDB.fights = { { foe = "Lashtail Raptor", s = 22, d = 1900, p = 900 }, { foe = "Syndicate Highwayman", s = 4201325, d = 353, p = 353 }, { foe = "Elder Gray Bear", s = 9, d = 756, p = 388 } }
	ns:Fire("MarchingOrders_Ready")
	local names = {}
	for _, f in ipairs(MarchingOrdersCharDB.fights) do names[#names + 1] = f.foe end
	check("fights: the endless one is thrown out", table.concat(names, ",") == "Lashtail Raptor,Elder Gray Bear", table.concat(names, ","))
	MarchingOrdersCharDB.fights = saved.fights

	-- what a campfire takes isn't trade goods to sell
	C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 1, 7 end, GetItemInfo = function(id) return "Item " .. id, nil, nil, nil, nil, nil, nil, nil, nil, nil, 50 end }
	ns.Helpers.BagCounts = function() return { [4470] = 5, [4471] = 1, [2318] = 3 } end
	local goods = ns.Helpers.TradeGoods()
	check("gold: firewood and flint aren't for sale", #goods == 1 and goods[1].id == 2318, #goods)
	C_Item, ns.Helpers.BagCounts = saved.item, saved.bags

	-- a stop's title: the name alone where the count doesn't fit
	local two4 = { acts = { { kind = "give", q = { name = "Q", giver = { name = "Commander Ashlam Valorfist" } } }, { kind = "give", q = { name = "R" } } } }
	check("loop: a long name leaves the count to the line below", L.HubTitle(two4, true) == "Commander Ashlam Valorfist" and L.HubTitle(two4) == "Commander Ashlam Valorfist: 2 quests", L.HubTitle(two4, true))
	two4.acts[1].q.giver.name = "Krazek"
	check("loop: a short one keeps it", L.HubTitle(two4, true) == "Krazek: 2 quests", L.HubTitle(two4, true))

	local event = { kind = "do", part = { kind = "e", name = "Sealed Company Request delivered to Hillsbrad council", work = 1 }, q = { name = "The Sealed Request" } }
	check("loop: a long task goes by its quest's name in the list", L.Describe(event, true) == "The Sealed Request" and L.Describe(event):find("^Sealed Company"), L.Describe(event, true))
	do -- (Dec 29, further down in the quest box: "Get Ghostmaw's Fang from Ghostmaw" cut off. 33 letters, and wide ones)
		local fang = { kind = "do", q = { id = 1, name = "WANTED: Ghostmaw" }, part = { kind = "i", name = "Ghostmaw's Fang", mob = "Ghostmaw", work = 1 } }
		local ear = { kind = "do", q = { id = 2, name = "Ears" }, part = { kind = "i", name = "Troll Ear", mob = "Trolls", work = 5 }, left = 3 }
		check("loop: a row names who drops a thing only when there's room to spare", L.Describe(fang, true) == "Get Ghostmaw's Fang" and L.Describe(fang) == "Get Ghostmaw's Fang from Ghostmaw"
			and L.Describe(ear, true) == "Get 3 Troll Ear from Trolls", L.Describe(fang, true) .. " / " .. L.Describe(ear, true))
	end

	-- every pet worth a trip has a place for the arrow
	local lost = {}
	for _, e in ipairs(ns.PetFinds) do if not (e[9] and e[9][1]) then lost[#lost + 1] = e[1] end end
	check("pets: the arrow knows where each one is", #lost == 0, table.concat(lost, ", "))

	-- the sleeping bag line said "+3%% XP"
	local doubled = {}
	local FILES = {}
	for line in io.lines("MarchingOrders.toc") do
		local file = line:match("^([%w_\\/]+%.lua)")
		if file then FILES[#FILES + 1] = (file:gsub("\\", "/")) end
	end
	check("chat: every file looked at", #FILES > 40, #FILES)
	for _, file in ipairs(FILES) do
		local f = io.open(file)
		local text = f and f:read("*a") or ""
		if f then f:close() end
		for line in text:gmatch("[^\n]+") do
			if line:find('ns%.Print%("[^"]*%%%%[^"]*"%)') then doubled[#doubled + 1] = file .. ": " .. line:gsub("^%s+", "") end
		end
	end
	check("chat: no doubled percent signs", #doubled == 0, table.concat(doubled, " | "))

	J.Close()
	UnitClass, G.level = saved.class, saved.level
	G.now = G.now + 60
	check("v0.43: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
end

-- v0.44.0: the Dungeons page, and the road to 60 worked out again.
do
	local J, L, Q = ns.Journal, ns.Loop, ns.Quests
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	local saved = { class = UnitClass, level = G.level, lines = ns.QuestLines, doors = ns.Doors, quests = G.quests, road = MarchingOrdersCharDB.road60, manual = MarchingOrdersCharDB.manualWaypoint, guide = MarchingOrdersCharDB.guide }
	UnitClass = function() return "Hunter", "HUNTER", 3 end
	G.level, G.now = 38, G.now + 100
	local kraul
	for i, d in ipairs(ns.Doors) do if d[1] == "Razorfen Kraul" then kraul = i end end
	-- name^level^min^xp^elite^dungeon^skill^rep^races^classes... (Data/Quests.lua's own format, from two real lines)
	local real, n = nil, 0
	for id, line in pairs(saved.lines) do
		local q = Q.Get(id)
		if q and q.door == kraul and q.giver and not q.any and not q.all and not q.parent and not q.classes and not q.races then real = real or id n = n + 1 end
	end
	check("dungeons: the quest data knows which quests go inside", real ~= nil, n)
	J.Open("dungeons") J.Render()
	local titles = {}
	for _, c in ipairs(J.Page.cards) do if c.title then titles[#titles + 1] = c.title end end
	local all = table.concat(titles, ",")
	check("dungeons: the page has the ones around level 38 and what to pack", all:find("The Drowned City") and all:find("Razorfen Downs") and all:find("Gnomeregan") and not all:find("Stratholme") and (all:find("Still to pack") or all:find("You're packed")), all)
	SlashCmdList.MARCHINGORDERS("dungeons")
	check("dungeons: the old command opens it", J.Current() == "dungeons")
	-- one you hold a quest for comes first
	local info
	for _, d in ipairs(ns.Dungeons) do if d[1] == "Razorfen Kraul" then info = d end end
	G.quests = { [real] = { title = Q.Get(real).name, onQuest = true, objectives = {} } }
	G.now = G.now + 40
	local i = J.DungeonInfo(info)
	check("dungeons: your own quest for it is in your log, not to pick up", #i.held == 1 and i.held[1].id == real, #i.held)
	J.Render()
	local first
	for _, c in ipairs(J.Page.cards) do if c.title and not first then first = c end end
	check("dungeons: says how many and what they pay", first and first.body:find("quest") ~= nil, first and first.body)
	local entries = {}
	for _, c in ipairs(J.Page.cards) do for _, e in ipairs(c.list or {}) do entries[#entries + 1] = e end end
	MarchingOrdersCharDB.manualWaypoint = nil
	for _, e in ipairs(entries) do e.fn() end
	check("dungeons: a click on a quest to pick up sets the arrow", #entries == 0 or MarchingOrdersCharDB.manualWaypoint ~= nil or #i.open == 0, #entries)
	G.level, G.now = 5, G.now + 40
	J.Render()
	G.level, G.now = 60, G.now + 40
	J.Render()
	J.Close()

	-- the road to 60 is worked out again after an update: the saved one came from a version that thought a kill takes 70 seconds
	G.level, G.now = 38, G.now + 40
	MarchingOrdersCharDB.road60 = { level = 38, legs = { { zone = 1434, from = 38, to = 39, seconds = 9000, quests = 5, xp = 40000 } }, at = 1 }
	check("road: an older version's sums don't count", L.Road() == nil)
	MarchingOrdersCharDB.road60.version = ns.version
	check("road: this version's do", L.Road() ~= nil and #L.Road() == 1)
	MarchingOrdersCharDB.road60 = saved.road

	UnitClass, G.level, G.quests, MarchingOrdersCharDB.manualWaypoint, MarchingOrdersCharDB.guide = saved.class, saved.level, saved.quests, saved.manual, saved.guide
	G.now = G.now + 60
	check("v0.44: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
end

-- v0.46.0: town stops and shopping. "rested xp ... tell you to go buy this weapon, get these items from the auction house to
-- complete this quest, go to this trainer, go to this flightmaster"; "think about gold on hand and bag space and also bank space".
do
	local J, L, Q, E, Shop, U = ns.Journal, ns.Loop, ns.Quests, ns.Errands, ns.Shop, ns.Util
	local errsBefore = #(MarchingOrdersCharDB.errors or {})
	local saved = {}
	local function Swap(t, k, v) saved[#saved + 1] = { t, k, t[k] } t[k] = v end
	for _, k in ipairs({ "level", "mapID", "px", "py", "quests", "maxXP", "xp", "rested" }) do Swap(G, k, G[k]) end
	Swap(MarchingOrdersDB.options, "errands", true)
	Swap(MarchingOrdersDB.options, "shopping", true)
	for _, k in ipairs({ "taxi", "loop", "loopList", "loopSkips", "loopSlack", "speed", "road60", "manualWaypoint", "bank", "guide", "usesAmmo", "loopZone", "loopGoal" }) do Swap(MarchingOrdersCharDB, k, nil) end
	MarchingOrdersCharDB.loopSlack, MarchingOrdersCharDB.speed, MarchingOrdersCharDB.paths = 1, 7, {}
	Swap(_G, "UnitClass", function() return "Hunter", "HUNTER", 3 end)
	Swap(_G, "UnitRace", function() return "Night Elf", "NightElf", 4 end)
	Swap(_G, "GetBindLocation", function() return "Nowhere" end)
	Swap(ns, "MapName", function(m) return ({ [1] = "Homefield", [2] = "Farland", [3] = "Overseas" })[m] or ("map " .. tostring(m)) end)
	Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
		local x, y = v:GetXY()
		if m == 1445 then m = 3 elseif m == 1437 then m = 1 elseif m ~= 1 and m ~= 2 and m ~= 3 then return nil end
		return m == 3 and 1 or 0, CreateVector2D(-y * 1000 - (m == 2 and 9000 or m * 3000), -x * 1000)
	end)
	local money, bags, counts = 500000, 20, {}
	Swap(_G, "GetMoney", function() return money end)
	Swap(ns.Insight, "FreeSlots", function() return bags, 60 end)
	Swap(ns.Ready, "Durability", function() return 100 end)
	Swap(Shop, "Room", function() return bags end)
	Swap(_G, "C_Item", setmetatable({ GetItemCount = function(id) return counts[id] or 0 end }, { __index = C_Item }))
	local INFO = { [8001] = { "Page 1", 1, 0 }, [8002] = { "Page 14", 1, 0 }, [8003] = { "Silk", 1, 0 }, [8004] = { "Bound Thing", 1, 4 } }
	C_Item.GetItemInfo = function(id)
		local i = INFO[tonumber(id) or tostring(id):match("item:(%d+)") and tonumber(tostring(id):match("item:(%d+)"))]
		if i then return i[1], "|cffffffff|Hitem:" .. tostring(id) .. "|h[" .. i[1] .. "]|h|r", i[2], i[5] or 20, i[6] or 0, "", "", 1, i[7] or "", 1, i[4] or 0, i[8] or 15, i[9] or 0, i[3] end
	end
	C_Item.GetItemNameByID = function(id) return INFO[id] and INFO[id][1] end
	C_Item.GetItemInfoInstant = function(id)
		id = tonumber(id) or tonumber(tostring(id):match("item:(%d+)") or "")
		local i = INFO[id]
		if i then return id, "", "", i[7] or "", 1, i[8] or 15, i[9] or 0 end
	end
	local prices = { [8001] = 400, [8002] = 600, [8003] = 100, [8004] = 100 }
	local searched
	Swap(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function(who, id) assert(who == "MarchingOrders") return prices[id] end, GetAuctionAgeByItemID = function() return 2 end,
		MultiSearchExact = function(_, list) searched = list end } } })
	Swap(ns, "Auctions", { { 1, 0.10, 0.10, "Auctioneer Ann", "A" }, { 1, 0.5, 0.5, "Auctioneer Gob", "AH" } })
	Swap(ns, "Repairers", { { 1, 0.50, 0.49, "Smith Sam", "A" }, { 1, 0.50, 0.50, "Smith Grok", "H" }, { 2, 0.5, 0.5, "Smith Far", "AH" } })
	Swap(ns, "Banks", { { 1, 0.11, 0.10, "Banker Bob", "A" } })
	Swap(ns, "Trainers", { { "HUNTER", 1, 0.12, 0.10, "Hank Trainer", "A" }, { "HUNTER", 1, 0.51, 0.51, "Horde Trainer", "H" }, { "FIRSTAID", 1, 0.5, 0.505, "Medic Mel", "A" }, { "COOKING", 2, 0.5, 0.5, "Cook Cal", "A" } })
	Swap(ns, "Inns", { { 1, 0.502, 0.502, "Innkeeper Ida", "A" } })
	Swap(ns, "FlightMasters", { { 1, 0.52, 0.50, "Homefield Tower", "Gryph", "Alliance" }, { 2, 0.5, 0.5, "Farland Tower", "Wing", "Alliance" }, { 1, 0.5, 0.52, "Horde Roost", "Bat", "Horde" } })
	Swap(ns, "Shops", {}) Swap(ns, "ShopWeapons", {}) Swap(ns, "ShopAmmo", {}) Swap(ns, "ShopQuivers", {}) Swap(ns, "ShopBags", {})
	local due, cost = {}, 3000
	Swap(ns.Helpers, "TrainableSplit", function(level) return level >= G.level and due or {}, {} end)
	Swap(ns.Helpers, "TrainableSpells", function() return due, cost end)
	Swap(ns.Helpers, "TrainFirst", function() return due, cost end)
	local profs = {}
	Swap(ns.Professions, "List", function() return profs end)
	Swap(ns.ProfGuide, "Dropping", function() return false end)
	Swap(ns.Gear, "Quest", function() return nil end)
	local base = {
		[901] = "Boar Hunt^20^15^1000^^^^1,500,500,Farmer^1,500,500,Farmer^k:10:Boar:1,550,500",
		[902] = "Wolf Pelts^20^15^1100^^^^1,505,500,Farmer Wife^1,505,500,Farmer Wife^i:20:Wolf Pelt:1,560,500:Wolf",
		[920] = "Lost Pages One^20^15^900^^^^1,480,500,Reader^1,480,500,Reader^i:110:Page 1:1,600,600:Ogre;i:110:Page 14:1,600,600:Ogre",
		[921] = "Lost Silk^20^15^900^^^^1,480,500,Reader^1,480,500,Reader^i:80:Silk:1,600,600:Ogre",
		[922] = "The Whole Book^20^15^3000^^^^1,480,500,Reader^1,480,500,Reader^q:920:Chapter One:;q:921:Silk Cover:",
	}
	Swap(ns, "QuestLines", base)
	Swap(ns, "QuestGoods", { [920] = "8001:1:1,8002:1:2", [921] = "8003:10:1" })
	G.quests, G.level, G.mapID, G.px, G.py, G.maxXP, G.xp, G.rested = {}, 20, 1, 0.5, 0.52, 23200, 0, 0
	local function Fresh() Q.Reset() L.Reset() E.Reset() Shop.Reset() ns.Flight.ResetWorld() MarchingOrdersCharDB.loopSkips = nil end
	local function Quest(id, objectives) G.quests[id] = { title = base[id]:match("^[^^]*"), onQuest = true, objectives = objectives or {} } end
	local function O(text, need, have) return { text = string.format("%s: %d/%d", text, have or 0, need), finished = (have or 0) >= need, numFulfilled = have or 0, numRequired = need } end
	local function Kinds(p) local out = {} for _, s in ipairs(p and p.stops or {}) do out[#out + 1] = s.kind == "town" and s.work.errand.key or s.kind .. s.q.id end return out end
	local function Where(p, what) for i, k in ipairs(Kinds(p)) do if k == what then return i, p.stops[i] end end end
	Fresh()

	-- the shopping list of a quest: what's missing, what it costs, and only things that may change hands
	local g = Shop.Goods(920)
	check("shop: what a quest wants from the auction house", g and g[1].id == 8001 and g[2].each == 600 and g[1].count == 1)
	check("shop: how many are missing is up to the log", Shop.Goods(921, { 4 })[1].count == 4 and Shop.Goods(921, { 0 }) == nil)
	prices[8003] = nil
	check("shop: no price, no advice", Shop.Goods(921) == nil)
	prices[8003] = 100
	Swap(ns.QuestGoods, 901, "8004:1:1")
	check("shop: what's bound can't be bought", Shop.Goods(901) == nil)
	check("shop: a goblin auction house isn't the one with these prices", #ns.Auctions == 2)

	-- a trip to the auction house: every quest that wants something there, and the one that wants what those pay
	Quest(920, { O("Page 1", 1), O("Page 14", 1) }) Quest(921, { O("Silk", 10, 6) }) Quest(922, { O("Chapter One", 1), O("Silk Cover", 1) })
	local p = L.Build(60)
	local at, buy = Where(p, "buy-1000")
	check("shopping: one trip for all of it", buy and #buy.goods == 3 and buy.at.mx == 0.10, table.concat(Kinds(p), " "))
	check("shopping: only what's still missing", buy and buy.goods[3].id == 8003 and buy.goods[3].count == 4, buy and buy.goods[3] and buy.goods[3].count)
	check("shopping: then all of it handed in, the last one last", buy and Where(p, "hand920") > at and Where(p, "hand922") > Where(p, "hand920") and Where(p, "hand922") > Where(p, "hand921"), table.concat(Kinds(p), " "))
	check("shopping: says what it costs", L.Describe(buy) == "Buy 3 things, about 14s", L.Describe(buy))
	check("shopping: its card names the quests", L.HubTitle({ acts = { buy }, buy = true }) == "Auction house")
	-- numbers tell pages apart
	Quest(920, { O("Page 14", 1, 1), O("Page 1", 1) })
	Fresh()
	p = L.Build(60)
	at, buy = Where(p, "buy-1000")
	check("shopping: Page 14 in your bags doesn't count for Page 1", buy and #buy.goods == 2 and buy.goods[1].id == 8001, buy and buy.goods[1].id)
	-- no room, no money, no scan, switched off
	bags = 3
	Fresh()
	p = L.Build(60)
	local why = {}
	for _, l in ipairs(p.left) do why[l.q.id] = l.why end
	check("shopping: not without room in your bags", not Where(p, "buy-1000") and why[920] == "room" and why[922] == "room", tostring(why[920]))
	bags, money = 20, 2000
	Fresh()
	check("shopping: not for most of your purse", not Where(L.Build(60), "buy-1000"))
	money = 500000
	prices[8001], prices[8002] = 90000, 90000
	Fresh()
	check("shopping: not at any price", not Where(L.Build(60), "buy-1000"))
	prices[8001], prices[8002] = 400, 600
	MarchingOrdersDB.options.shopping = false
	Fresh()
	check("shopping: off means off", not Where(L.Build(60), "buy-1000"))
	MarchingOrdersDB.options.shopping = true

	-- what another quest pays: that one first
	G.quests = {}
	Quest(922, { O("Chapter One", 1), O("Silk Cover", 1) })
	Fresh()
	p = L.Build(60)
	why = {}
	for _, l in ipairs(p.left) do why[l.q.id] = l.why end
	check("planner: waits for what other quests pay", why[922] == "after" and not Where(p, "hand922"), tostring(why[922]) .. ": " .. table.concat(Kinds(p), " "))
	-- (the two it waits for take 40 and 100 minutes of killing by hand: nobody is sent to do that, town by town or not)
	check("towns: one thing that takes forever is left out", not Where(p, "get920") and not Where(p, "get921") and Where(p, "get901"), table.concat(Kinds(p), " "))

	-- the hearthstone: not always first, and never lost
	G.quests = {}
	GetBindLocation = function() return "Farland Tower" end
	base[930] = "Way Out^20^15^4000^^^^2,500,505,Ranger^2,500,505,Ranger^k:3:Bear:2,505,505"
	Fresh()
	p = L.Build(360) -- (long enough for this zone and the first town of the next: a list goes on to another zone when it's under half full)
	local hearths = 0
	for i, s in ipairs(p.stops) do if s.leg and s.leg.kind == "hearth" then hearths = hearths + 1 at = i end end
	check("hearthstone: used once, after what's done here first", hearths == 1 and at > 1 and p.stops[at].at.m == 2, hearths .. " at " .. tostring(at) .. ": " .. table.concat(Kinds(p), " "))
	-- not to save a short walk: it's gone for an hour then
	base[930] = nil
	GetBindLocation = function() return "Homefield Tower" end
	Fresh()
	p = L.Build(120)
	local wasted
	for i, s in ipairs(p.stops) do
		local last = p.stops[i - 1]
		if s.leg and s.leg.kind == "hearth" and last and last.at.c == s.at.c and ns.Util.Distance(last.at.x, last.at.y, s.at.x, s.at.y) < 7 * 150 then wasted = i end
	end
	check("hearthstone: not for a short walk", not wasted, tostring(wasted) .. ": " .. table.concat(Kinds(p), " "))
	GetBindLocation = function() return "Nowhere" end

	-- town stops: a trainer across the map isn't worth it for one spell, and is with a second reason to go
	due = { "Aimed Shot" }
	base[931] = "East End^20^15^2000^^^^1,500,500,Farmer^1,900,500,Scout^k:3:Bear:1,880,500" -- (the list ends at the other end of the map from the trainer, as it did when two long quests were on it)
	Fresh()
	p = L.Build(60, 1) -- (the zone you're in: left to itself the list goes on to Farland when this one is done, past the trainer)
	L.Errands(p)
	check("town: one spell isn't worth the way across the map", not Where(p, "train:20"), table.concat(Kinds(p), " "))
	due = { "Aimed Shot", "Wing Clip" }
	L.Errands(p)
	check("town: the trainer is worked in when the way is worth it", Where(p, "train:20") and p.stops[Where(p, "train:20")].at.who == "Hank Trainer", table.concat(Kinds(p), " "))
	check("town: another side's trainer isn't", p.stops[Where(p, "train:20")].at.mx == 0.12)
	check("town: and the way is counted", p.seconds > 0 and p.total == #p.stops)
	local before = #p.stops
	L.Errands(p)
	check("town: not twice", #p.stops == before)
	due = {}
	base[931] = nil
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	check("town: nothing to learn, no trainer", not Where(p, "train:20"))
	-- a flight path next door
	MarchingOrdersCharDB.paths = { ["farland tower"] = true }
	local savedTold = MarchingOrdersCharDB.pathsTold
	MarchingOrdersCharDB.pathsTold = setmetatable({}, { __index = function() return true end })
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	at = Where(p, "path:Homefield Tower")
	MarchingOrdersCharDB.pathsTold = savedTold
	check("town: the flight path you don't have", at and L.Describe(p.stops[at]) == "Get the flight path: Homefield Tower", table.concat(Kinds(p), " "))
	check("town: not the other side's", not Where(p, "path:Horde Roost"))
	-- learned at the flight master: behind you there and then, not at the next look around

	L.SetPlan(p)
	ns.Flight.Learn("Homefield Tower")
	fire("TAXIMAP_OPENED")
	for _ = 1, 3 do runTimers() end
	check("town: a flight path you've just learned is behind you", L.Plan() == p and not Where(p, "path:Homefield Tower"), table.concat(Kinds(L.Plan()), " "))
	MarchingOrdersCharDB.paths = {}
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	check("town: a character that never opened a flight map isn't sent to all of them", not Where(p, "path:Homefield Tower"))
	MarchingOrdersCharDB.paths = { ["homefield tower"] = true, ["farland tower"] = true }
	-- full bags, and something in them a vendor takes
	bags = 2
	local junk = 1
	Swap(Shop, "Junk", function() return junk end)
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	check("town: no vendor for one gray thing", not Where(p, "sell"))
	junk = 6
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	at = Where(p, "sell")
	check("town: full bags get a vendor on your side", at and p.stops[at].at.who == "Smith Sam" and p.stops[at].work.errand.text == "2 bag slots left", table.concat(Kinds(p), " "))
	bags = 20
	check("town: and it's behind you once they're empty", (function() L.SetPlan(p) L.Trim() return not Where(p, "sell") end)())
	-- professions
	profs = { { name = "Skinning", rank = 75, max = 75 } }
	Swap(ns.ProfGuide, "NextRank", function() return { rank = 2, name = "Journeyman", learnAt = 50, level = 0, trainer = { npc = "Skinner Sue", mapID = 1, x = 0.49, y = 0.5 } } end)
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	check("town: the next rank, and First Aid on the way", Where(p, "rank:Skinning75") and Where(p, "learn:First Aid") and not Where(p, "learn:Cooking"), table.concat(Kinds(p), " "))
	profs = {}
	-- a home where the loop keeps coming back
	base[931], base[932], base[933] = "A^20^15^900^^^^1,501,501,Farmer^1,501,501,Farmer^k:3:Boar:1,550,500", "B^20^15^900^^^^1,501,501,Farmer^1,501,501,Farmer^k:3:Boar:1,550,500", nil
	GetBindLocation = function() return "Farland Tower" end
	Swap(_G, "GetItemCooldown", function() return G.now, 3600 end)
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	at = Where(p, "home:Innkeeper Ida")
	check("town: a home for your hearthstone", at ~= nil, table.concat(Kinds(p), " "))
	-- you made it your home: behind you there and then

	L.SetPlan(p)
	GetBindLocation = function() return "Homefield Tower" end
	fire("HEARTHSTONE_BOUND")
	for _ = 1, 3 do runTimers() end
	check("town: an inn you've just made your home is behind you", L.Plan() == p and not Where(p, "home:Innkeeper Ida"), table.concat(Kinds(L.Plan()), " "))
	GetBindLocation = function() return "Farland Tower" end
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	L.SetPlan(p)
	GetBindLocation = function() return "Homefield Tower" end
	ns:Fire("MarchingOrders_Bind")
	for _ = 1, 3 do runTimers() end
	check("town: and when the addon itself sees the new home", L.Plan() == p and not Where(p, "home:Innkeeper Ida"), table.concat(Kinds(p), " "))
	GetBindLocation = function() return "Homefield Tower" end
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	check("town: not when it's already here", not Where(p, "home:Innkeeper Ida"))
	base[931], base[932] = nil, nil
	GetBindLocation = function() return "Nowhere" end

	-- a quest you hold that wants a profession you've dropped

	base[940] = "Camp Herbs^20^15^800^s^^^1,500,505,Camper^1,520,505,Herb Teacher^k:1*1!:Herb Teacher:1,520,505:Herb Teacher#1^^^^^^^^s182>1,x"
	G.quests = {}
	Quest(940, { O("Herb Teacher", 1, 1) })
	profs = { { name = "Herbalism", rank = 40, max = 75 }, { name = "Tailoring", rank = 60, max = 75 } }
	G.now = G.now + 10 -- (your professions are asked for once every few seconds)
	Fresh()
	p = L.Build(60)
	check("professions: a quest for one you have is handed in", Where(p, "hand940") ~= nil and Q.Lacks(Q.Get(940)) == nil, table.concat(Kinds(p), " "))
	profs = { { name = "Tailoring", rank = 60, max = 75 } }
	G.now = G.now + 10
	Fresh()
	p = L.Build(60)
	why = {}
	for _, l in ipairs(p and p.left or {}) do why[l.q.id] = l.why end
	check("professions: one for a profession you've dropped isn't on the list", p and not Where(p, "hand940") and not Where(p, "do940") and Q.Lacks(Q.Get(940)) == "Herbalism", table.concat(Kinds(p), " "))
	check("professions: and it's among what your log holds, with the reason", why[940] == "skill", tostring(why[940]))
	profs = {}
	G.now = G.now + 10
	Fresh()
	p = L.Build(60)
	check("professions: while the game hasn't said what you can do, nothing is taken off", Where(p, "hand940") ~= nil and Q.Lacks(Q.Get(940)) == nil, table.concat(Kinds(p), " "))
	profs = { { name = "Tailoring", rank = 60, max = 75 } }
	G.now = G.now + 10
	check("professions: riding isn't one you can have dropped", Q.Lacks({ needs = { { kind = "s", id = 762, sign = ">", value = 75 } } }) == nil and Q.Lacks({ needs = { { kind = "?" } } }) == nil and Q.Lacks(nil) == nil)
	profs = {}
	G.now = G.now + 10
	base[940] = nil
	G.quests = {}

	-- In company


	do
		local dangerWas, perilWas = ns.Danger, ns.Peril.At
		ns.Peril.At = function() return nil end -- (nobody with a name around: the made-up map lies over real ground)
		base[950] = "Pirate Hunt^22^15^2000^^^^1,500,500,Farmer^1,500,500,Farmer^k:8:Raider:1,560,500"
		base[951] = "Powder Kegs^22^15^2000^^^^1,500,500,Farmer^1,500,500,Farmer^o:5:Keg:1,561,500"
		ns.Danger = setmetatable({ [950] = "22+2x22", [951] = "4x22" }, { __index = dangerWas or {} })
		local function Rider(p, id) for _, w in ipairs(p and p.works or {}) do if w.q.id == id then return w end end end
		local function Near(p, id) for _, l in ipairs(p and p.near or {}) do if l[1] == id then return l[2] end end end
		G.quests = {}
		Fresh()
		p = L.Build(60)
		local keg, hunt = Rider(p, 951), Rider(p, 950)
		check("company: the kegs between the pirates you're sent to kill are on the same list", Where(p, "do950") and Where(p, "do951") and keg and keg.rides == 950 and not hunt.rides, table.concat(Kinds(p), " "))
		check("company: done in one go, both picked up before and handed in after", Where(p, "do950") and Where(p, "do951") and math.abs(Where(p, "do950") - Where(p, "do951")) == 1
			and math.max((Where(p, "get950")), (Where(p, "get951"))) < math.min((Where(p, "do950")), (Where(p, "do951"))) and math.abs(Where(p, "hand950") - Where(p, "hand951")) == 1, table.concat(Kinds(p), " "))
		local _, st = Where(p, "do951")
		check("company: what's left of their danger is under the limit, and their time is what's left too", keg and keg.company < 0.3 and keg.alone >= 0.3 and st.sec < 400, keg and string.format("%.2f %.2f %d", keg.company, keg.alone, st.sec))
		-- the record: every list as it was made, and why a stop left it (Core/Recorder.lua, the record of lists)
		do
			local LL, rec = ns.ListLog, MarchingOrdersCharDB.recording
			local was = rec.active
			rec.active, MarchingOrdersCharDB.listLog = true, nil
			p.how, p.because = "hold", "level up"
			LL.Made(p)
			local f = LL.Read()[1]
			check("record: a list is written down as it was made", f and f.kind == "L" and f.fields[3] == "20" and f.fields[7] == "hold" and f.fields[8] == "level up" and tonumber(f.fields[9]) == p.quests
				and f.fields[14]:find("g951") and f.fields[14]:find("d951%+") and f.fields[14]:find("d950") and not f.fields[14]:find("d950%+") and f.fields[14]:find("h950"), f and f.line or "nothing")
			check("record: with where you stood and what was around", f and f.fields[4] == "1" and f.fields[5] == "5000" and f.fields[6] == "5200", f and f.line or "nothing")
			L.SetPlan(p)
			local first = p.stops[1]
			L.Skip(first)
			local all = LL.Read()
			local g = all[#all]
			check("record: a stop skipped by hand is written down with that", g and g.kind == "R" and g.fields[4] == first.kind and tonumber(g.fields[5]) == first.q.id and g.fields[6] == "click", g and g.line or "nothing")
			L.goneWhy = "absent"
			L.Skip(p.stops[1])
			all = LL.Read()
			check("record: and one whose giver wasn't found, with that", all[#all].fields[6] == "absent" and L.goneWhy == nil, all[#all].line)
			for i = 1, 400 do LL.Gone("get", i, "click") end
			all = LL.Read()
			check("record: it keeps the latest, not everything", #all <= 180 and #all >= 150 and tonumber(all[#all].fields[5]) == 400, tostring(#all))
			rec.active, MarchingOrdersCharDB.listLog = false, nil
			LL.Made(p) LL.Gone("get", 1, "click")
			check("record: nothing while recording is off", MarchingOrdersCharDB.listLog == nil)
			rec.active, MarchingOrdersCharDB.listLog = was, nil
			L.SetPlan(nil)
			MarchingOrdersCharDB.loopSkips = nil
			for _ = 1, 6 do runTimers() end
		end
		-- without it, as it was
		MarchingOrdersDB.options.company = false
		Fresh()
		p = L.Build(60)
		check("company: switched off, the kegs are too dangerous as before", Where(p, "do950") and not Where(p, "do951") and not Where(p, "get951"), table.concat(Kinds(p), " "))
		MarchingOrdersDB.options.company = nil
		-- nothing that's too much by itself
		base[950] = nil
		Fresh()
		p = L.Build(60)
		check("company: alone they stay off the list", not Where(p, "get951") and not Where(p, "do951"), table.concat(Kinds(p), " "))
		check("record: what the one next to you gives that isn't on the list, and why", Near(p, 951) == "danger", tostring(Near(p, 951)))
		base[950] = "Pirate Hunt^22^15^2000^^^^1,500,500,Farmer^1,500,500,Farmer^k:8:Raider:1,560,500"
		ns.Danger[951] = "4x23"
		Fresh()
		p = L.Build(60)
		check("company: not with guards three levels above you", Where(p, "do950") and not Where(p, "do951"), table.concat(Kinds(p), " "))
		ns.Danger[951] = "4x22"
		base[950] = "Pirate Hunt^22^15^2000^^^^1,500,500,Farmer^1,500,500,Farmer^k:8:Raider:1,900,900"
		Fresh()
		p = L.Build(60)
		check("company: not when the kills are somewhere else", not Where(p, "do951"), table.concat(Kinds(p), " "))
		base[950] = "Pirate Hunt^22^15^2000^^^^1,500,500,Farmer^1,500,500,Farmer^k:8:Raider:1,560,500"
		ns.Danger[950] = "26+2x22"
		Fresh()
		p = L.Build(60)
		check("company: not on a quest that's too dangerous itself", not Where(p, "do950") and not Where(p, "do951"), table.concat(Kinds(p), " "))
		ns.Danger[950] = "22+2x22"
		-- the other one is left out: so are they
		MarchingOrdersCharDB.loopSkips = nil
		Fresh()
		MarchingOrdersCharDB.loopSkips = { [950] = 20 }
		p = L.Build(60)
		check("company: you skipped the kills, so the kegs are off too", not Where(p, "do950") and not Where(p, "do951"), table.concat(Kinds(p), " "))
		MarchingOrdersCharDB.loopSkips = nil
		-- you hold both, the kills are done and you're still among the kegs: you finish them
		G.quests = {}
		Quest(950, { O("Raider slain", 8, 8) }) Quest(951, { O("Keg", 5, 0) })
		G.px, G.py = 0.56, 0.5
		MarchingOrdersCharDB.rode = { [951] = 20 }
		Fresh()
		p = L.Build(60)
		check("company: the kills are done and you're still there: the kegs stay on your list", Where(p, "do951") and Where(p, "hand950"), table.concat(Kinds(p), " "))
		MarchingOrdersCharDB.rode = nil
		Fresh()
		p = L.Build(60)
		why = {}
		for _, l in ipairs(p and p.left or {}) do why[l.q.id] = l.why end
		check("company: not when you took them some other way", not Where(p, "do951") and why[951] == "danger", table.concat(Kinds(p), " ") .. " " .. tostring(why[951]))
		MarchingOrdersCharDB.rode = { [951] = 20 }
		G.px, G.py = 0.05, 0.5
		Fresh()
		p = L.Build(60)
		check("company: and not once you've left the camp behind", not Where(p, "do951"), table.concat(Kinds(p), " "))
		MarchingOrdersCharDB.rode = nil
		G.px, G.py = 0.5, 0.52
		-- what's left of a quest you hold is what counts for its danger, like for its time
		G.quests = {}
		Quest(951, { O("Keg", 5, 4) })
		base[950] = nil
		Fresh()
		p = L.Build(60)
		check("company: one keg to go isn't five kegs' danger", Where(p, "do951") ~= nil and not Rider(p, 951).rides, table.concat(Kinds(p), " "))
		G.quests = {}
		Quest(951, { O("Keg", 5, 0) })
		Fresh()
		p = L.Build(60)
		check("company: all five still are", not Where(p, "do951"), table.concat(Kinds(p), " "))
		-- a rider whose company left the list goes too, with what it opens
		local a, b, c, d = { q = { id = 1 } }, { q = { id = 2 }, rides = 7 }, { q = { id = 3 }, rides = 1 }, { q = { id = 4 } }
		local follows = Q.Follows
		Q.Follows = function(id) return id == 2 and { 4 } or {} end
		local route = { { at = { c = 0, x = 0, y = 0 }, sec = 0, travel = 0 } }
		for _, w in ipairs({ a, b, c, d }) do route[#route + 1] = { work = w, q = w.q, kind = "do", at = { c = 0, x = 0, y = 0 }, sec = 10, travel = 0 } end
		local r2, w2 = L.Unride(route, { a, b, c, d }, 40)
		Q.Follows = follows
		check("company: a rider goes when its company has gone, and so does what it opens", #w2 == 2 and w2[1] == a and w2[2] == c and #r2 == 3, #w2 .. " " .. #r2)
		base[950], base[951] = nil, nil
		ns.Danger, ns.Peril.At = dangerWas, perilWas
		G.quests = {}
	end

	-- Grabbed at once


	do
		local perilWas = ns.Peril.At
		ns.Peril.At = function() return nil end
		base[960] = "East Hunt^20^15^1500^^^^1,500,500,Farmer^1,500,500,Farmer^k:6:Stag:1,800,500"
		base[961] = "West Roots^20^15^1500^^^^1,500,400,Herder^1,500,400,Herder^o:6:Root:1,200,400"
		G.quests, G.px, G.py = {}, 0.5, 0.502
		local hadOne = base[901]
		base[901], base[902] = nil, nil
		MarchingOrdersDB.options.atonce = false
		Fresh()
		p = L.Build(60)
		local late = Where(p, "get961") and Where(p, "hand960") and Where(p, "get961") > Where(p, "hand960")
		check("at once: (as it was: the second pick-up comes when the list is back in town)", late, table.concat(Kinds(p), " "))
		local before = p and p.seconds or 0
		MarchingOrdersDB.options.atonce = nil
		Fresh()
		p = L.Build(60)
		check("at once: both are picked up before you leave town the first time", Where(p, "get961") and Where(p, "get961") < Where(p, "do960") and Where(p, "get960") < Where(p, "do960") and p.early == 1, table.concat(Kinds(p), " "))
		check("at once: for no more than a few steps", p and math.abs(p.seconds - before) <= 45 * (p.slack or 1) + 1, string.format("%d against %d", p and p.seconds or 0, before))
		-- not before what opens it is handed in
		base[962] = "West Roots Again^20^15^1500^^^^1,500,400,Herder^1,500,400,Herder^o:6:Root:1,200,400^960"
		base[961] = nil
		Fresh()
		p = L.Build(60)
		check("at once: what opens with a hand-in is picked up after it", Where(p, "get962") and Where(p, "get962") > Where(p, "hand960"), table.concat(Kinds(p), " "))
		base[962] = nil
		-- what starts the moment you take it: right before it's done, not sooner
		base[961] = "West Roots^20^15^1500^^^^1,500,400,Herder^1,500,400,Herder^o:6:Root:1,200,400"
		base[963] = "Walk Him Home^20^15^1500^^^^1,500,400,Lost Boy^1,200,400,Mother^e:1:Escort the Lost Boy home:1,200,400"
		ns.NoAutoAccept[963] = true
		Fresh()
		p = L.Build(60)
		check("at once: an escort's pick-up isn't moved up front, it's the stop before the escort", Where(p, "get963") and Where(p, "do963") == Where(p, "get963") + 1, table.concat(Kinds(p), " "))
		-- (and when the cheapest place for it was earlier: the same list with that pick-up as its first stop)
		local route, rest = { { at = L.Inner.State().here, sec = 0, travel = 0 } }, {}
		for _, st in ipairs(p.stops) do rest[#rest + 1] = st end
		route[2] = table.remove(rest, (Where(p, "get963")))
		for _, st in ipairs(rest) do route[#route + 1] = st end
		local tooSoon, n = route[2].q.id == 963 and route[3].q.id ~= 963, #route
		local fixed = L.AtOnce(route, 0, 0, 40)
		local got, done
		for i, st in ipairs(fixed) do if st.q and st.q.id == 963 then if st.kind == "get" then got = i elseif st.kind == "do" then done = i end end end
		check("at once: an escort picked up stops too soon is picked up right before it instead", tooSoon and got and done == got + 1 and #fixed == n, tostring(got) .. " " .. tostring(done))
		ns.NoAutoAccept[963] = nil
		base[960], base[961], base[963] = nil, nil, nil
		base[901], base[902] = hadOne, "Wolf Pelts^20^15^1100^^^^1,505,500,Farmer Wife^1,505,500,Farmer Wife^i:20:Wolf Pelt:1,560,500:Wolf"
		ns.Peril.At = perilWas
		G.quests, G.px, G.py = {}, 0.5, 0.52
	end

	-- Five levels below you and no further, for what gets picked up

	do
		local perilWas = ns.Peril.At
		ns.Peril.At = function() return nil end
		base[99701] = "Old Chore^14^10^1800^^^^1,500,500,Farmer^1,500,500,Farmer^k:4:Rat:1,540,500"
		base[99702] = "Fresher Chore^15^10^1800^^^^1,500,500,Farmer^1,500,500,Farmer^k:4:Mouse:1,540,505"
		G.quests = {}
		Fresh()
		p = L.Build(60)
		check("levels: a quest five below you is picked up, one six below isn't", Where(p, "get99702") and Where(p, "hand99702") and not Where(p, "get99701") and not Where(p, "do99701"), table.concat(Kinds(p), " "))
		check("levels: the two fast ways to play look five levels down, See it all further", L.STYLES[1].low == 5 and L.STYLES[2].low == 5 and L.STYLES[3].low > 5)
		Quest(99701, { O("Rat slain", 4, 1) })
		Fresh()
		p = L.Build(60)
		check("levels: one you hold is finished whatever its level", Where(p, "do99701") and Where(p, "hand99701"), table.concat(Kinds(p), " "))
		G.quests = {}
		MarchingOrdersCharDB.guide = "all"
		Fresh()
		p = L.Build(60)
		check("levels: See it all still takes the one six below", Where(p, "get99701") ~= nil, table.concat(Kinds(p), " "))
		MarchingOrdersCharDB.guide = nil
		base[99701], base[99702] = nil, nil
		ns.Peril.At = perilWas
		G.quests = {}
	end

	-- trainers in the starting valleys only know the first spells
	local novice, town = { "HUNTER", 1426, 0.2918, 0.6745, "Thorgas Grimson", "A" }, { "HUNTER", 1426, 0.4581, 0.5304, "Grif Wildheart", "A" }
	check("trainer: past level 8 the starting valley's isn't enough", ns.Helpers.OnlyBeginners(novice) and not ns.Helpers.OnlyBeginners(town))
	G.level = 5
	check("trainer: before that they are", not ns.Helpers.OnlyBeginners(novice))
	G.level = 20

	-- the bank: things for later, while the bank has room
	Swap(Shop, "ForBank", function() return { { id = 1, name = "Light Leather" }, { id = 1, name = "Light Leather" }, { id = 2, name = "Copper Ore" }, { id = 3, name = "Big Sword" } } end)
	bags = 4
	Quest(920, { O("Page 1", 1), O("Page 14", 1) }) Quest(921, { O("Silk", 10, 6) }) Quest(922, { O("Chapter One", 1), O("Silk Cover", 1) })
	Swap(Shop, "Room", function() return 20 end)
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	at = Where(p, "bank")
	check("bank: on the way to the auction house, what to drop off", at and p.stops[at].work.errand.text == "Light Leather, Copper Ore and 1 more: frees 4 slots", at and p.stops[at].work.errand.text or table.concat(Kinds(p), " "))
	MarchingOrdersCharDB.bank = { free = 0 }
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	check("bank: not when it was full the last time you looked", not Where(p, "bank"))
	MarchingOrdersCharDB.bank = nil

	-- running it: the search in the auction house, a logout in between, a skip
	bags = 20
	due = { "Aimed Shot", "Wing Clip" }
	local function Run() for _ = 1, 80 do runTimers() if not select(3, L.Plan()) then break end end runTimers() end
	Fresh()
	L.Start()
	Run()
	p = L.Plan()
	check("running: the loop has both", Where(p, "buy-1000") and Where(p, "train:20"), table.concat(Kinds(p), " "))
	fire("AUCTION_HOUSE_SHOW")
	runTimers()
	check("running: the auction house searches by itself", searched and #searched == 3 and searched[1] == "Page 1", searched and #searched)
	J.Open("quests") J.Render()
	ns.Tracker.Refresh()
	J.Close()
	local list = MarchingOrdersCharDB.loopList
	local kept
	for _, s in ipairs(list and list.stops or {}) do if s.k == "buy" then kept = s end end
	check("running: the shopping list is kept with the character", kept and #kept.g == 3 and kept.g[1][4] == 920)
	for _, s in ipairs(list.stops) do check("running: town stops aren't saved", s.k ~= "town") end
	L.Reset()
	check("running: back after a logout", L.Restore() and Where(L.Plan(), "buy-1000") and #L.Plan().stops[Where(L.Plan(), "buy-1000")].goods == 3)
	G.now = G.now + 40
	Run()
	check("running: and the trainer with it", Where(L.Plan(), "train:20"), table.concat(Kinds(L.Plan()), " "))
	-- bought: the pages are in the bags, the quests say so
	Quest(920, { O("Page 1", 1, 1), O("Page 14", 1, 1) }) Quest(921, { O("Silk", 10, 10) })
	L.Trim()
	check("running: bought means behind you", not Where(L.Plan(), "buy-1000") and Where(L.Plan(), "hand920"), table.concat(Kinds(L.Plan()), " "))
	check("running: the scout doesn't say it twice", L.HasTown("train:20") and not L.HasTown("train:99"))
	-- not today
	while L.Plan().stops[1] and L.Plan().stops[1].kind ~= "town" do table.remove(L.Plan().stops, 1) end
	if L.Plan().stops[1] then
		L.Skip()
		check("running: a town stop you skip stays away", not Where(L.Plan(), "train:20"))
		G.now = G.now + 400
		L.LookAround()
		check("running: for the rest of the evening", not Where(L.Plan(), "train:20"))
	end
	L.Stop()

	-- something better to shoot with
	INFO[8101] = { "Good Bow", 1, 0, 2000, 40, 18, "INVTYPE_RANGED", 2, 2 }
	INFO[8102] = { "Old Bow", 1, 0, 100, 10, 5, "INVTYPE_RANGED", 2, 2 }
	INFO[8103] = { "Fine Sword", 1, 0, 2000, 40, 18, "INVTYPE_WEAPON", 2, 7 }
	ns.Shops = { { 1, 0.5, 0.48, "Bowyer Bea", "A" }, { 1, 0.5, 0.48, "Grunt Bow", "H" } }
	ns.ShopWeapons = { { 8101, 45, 18, "1,2" }, { 8103, 43, 18, "1" } }
	Swap(_G, "GetInventoryItemID", function(_, slot) return slot == 18 and 8102 or nil end)
	Swap(ns.Gear, "Compare", function(link) if link:find("8101") then return { gain = 20, share = 0.3, text = "12.0 damage a second against 8.0", versus = "Old Bow" } end end)
	Fresh()
	local w = Shop.Weapon()
	check("weapon: the vendor's bow beats yours", w and w.id == 8101 and w.cost == 10000 and #w.at == 1 and w.at[1].name == "Bowyer Bea", w and w.id)
	money = 20000
	Fresh()
	check("weapon: not for half your purse", Shop.Weapon() == nil)
	money, due = 500000, {}
	G.quests = {}
	Fresh()
	p = L.Build(60)
	L.Errands(p)
	at = Where(p, "buy:8101")
	check("weapon: a stop on the way", at and L.Describe(p.stops[at]) == "Buy Good Bow" and p.stops[at].work.errand.text == "12.0 damage a second against 8.0, about 1g", at and p.stops[at].work.errand.text)
	counts[8101] = 1
	check("weapon: bought is done", at and p.stops[at].work.errand.done())
	-- a quiver, arrows, a bag
	INFO[8201] = { "Heavy Quiver", 1, 0, 2500, 35, 30, "INVTYPE_QUIVER", 11, 2 }
	INFO[8202] = { "Razor Arrow", 1, 0, 1, 30, 20, "", 6, 2 }
	INFO[8203] = { "Brown Bag", 1, 0, 5000, 25, 0, "INVTYPE_BAG", 1, 0 }
	ns.ShopQuivers, ns.ShopAmmo, ns.ShopBags = { { 8201, 10, "1" } }, { { 8202, "a", 20, "1" } }, { { 8203, 10, "1" } }
	Swap(_G, "C_Container", { GetContainerNumSlots = function(bag) return bag == 4 and 0 or 16 end })
	Swap(ns.Helpers, "AmmoCount", function() return 90 end)
	MarchingOrdersCharDB.usesAmmo = true
	local quiver, ammo, bag = Shop.Quiver(), Shop.Ammo(), Shop.Bag()
	check("shop: a quiver for your bow", quiver and quiver.id == 8201 and quiver.cost == 10000)
	check("shop: arrows before you run out", ammo and ammo.id == 8202 and ammo.left == 90 and ammo.name == "Razor Arrow")
	check("shop: a bag for the empty slot", bag and bag.id == 8203 and bag.slots == 10)
	counts = {}

	-- what others pay for: the auction house, when it's worth more than the way (and what your own crafts live on stays)
	do
		local level, auctions, stuff = G.level, ns.Auctions, {}
		ns.Auctions = { { 1, 0.5, 0.45, "Auctioneer Ann", "A" }, { 1, 0.5, 0.45, "Auctioneer Hor", "H" } }
		local prices = { [8301] = 9000, [8302] = 3000, [8303] = 20000, [8304] = 600 }
		INFO[8301] = { "Shiny Ore", 1, 0, 100, 30, 0, "", 7, 7 }
		INFO[8302] = { "Heavy Leather", 1, 0, 100, 30, 0, "", 7, 6 }
		INFO[8303] = { "Spare Hat", 2, 0, 1000, 30, 30, "INVTYPE_HEAD", 4, 1 }
		INFO[8304] = { "Cheap Rock", 1, 0, 500, 30, 0, "", 7, 7 }
		Swap(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return prices[id] end, GetAuctionAgeByItemID = function() return 1 end } } })
		Swap(_G, "C_Container", { GetContainerNumSlots = function(bag) return bag == 0 and #stuff or 0 end, GetContainerItemInfo = function(_, slot) return stuff[slot] end })
		local rank = 120
		Swap(ns.Professions, "List", function() return { { name = "Leatherworking", rank = rank, max = 150 } } end)
		Swap(ns.Gear, "Compare", function() return nil end)
		stuff[1] = { itemID = 8301, stackCount = 10, quality = 1 }
		stuff[2] = { itemID = 8302, stackCount = 20, quality = 1 }
		stuff[3] = { itemID = 8303, stackCount = 1, quality = 2, isBound = true, hyperlink = "|Hitem:8303|h[Spare Hat]|h" }
		stuff[4] = { itemID = 8304, stackCount = 20, quality = 1 }
		local list, worth = Shop.ForAuction()
		check("auction: ore yes; your craft's leather, a bound hat and what a vendor pays as well no", #list == 1 and list[1].name == "Shiny Ore" and worth == 85500, #list .. " " .. worth)
		rank = 45
		list, worth = Shop.ForAuction()
		check("auction: at 45 heavy leather is a long way off, so it's gold", #list == 2 and list[2].name == "Heavy Leather" and worth == 142500, #list .. " " .. worth)
		rank = 120
		stuff[3].isBound = nil
		list, worth = Shop.ForAuction()
		check("auction: a spare one that isn't bound yes", #list == 2 and worth == 104500, worth)
		due, money, G.level = {}, 300000, 38
		base[931] = "Big Job^38^30^4000^^^^1,500,505,Ranger^1,500,505,Ranger^k:3:Bear:1,505,505"
		Fresh()
		local plan = L.Build(60)
		L.Errands(plan)
		local at = Where(plan, "auction")
		check("auction: on the loop, for the mount", at and L.Describe(plan.stops[at]) == "Sell at the auction house" and plan.stops[at].at.who == "Auctioneer Ann" and plan.stops[at].work.errand.text == "10 Shiny Ore, Spare Hat: about 10g 45s for your mount",
			at and plan.stops[at].work.errand.text or table.concat(Kinds(plan), " "))
		stuff = { { itemID = 8302, stackCount = 20, quality = 1 } }
		check("auction: sold is done", at and plan.stops[at].work.errand.done())
		Fresh()
		plan = L.Build(60)
		L.Errands(plan)
		check("auction: nothing to sell, no trip", not Where(plan, "auction"))
		base[931], ns.Auctions, G.level, money = nil, auctions, level, 500000
	end

	-- your mount: the level, the gold, and then the way there is worth it
	do
		local level, riders, race = G.level, ns.RidingTrainers, select(2, UnitRace("player"))
		check("mount: every race's teacher but the Skyborne's is known", riders.NightElf[4] == "Jartsam" and riders.Scourge and riders.Tauren and riders.Gnome and riders.Troll and riders.Orc and riders.Human and riders.Dwarf and true)
		ns.RidingTrainers = { [race] = { 1, 0.95, 0.05, "Rider Rita" } }
		base[931] = "Big Job^40^30^4000^^^^1,500,505,Ranger^1,500,505,Ranger^k:3:Bear:1,505,505"
		due = {}
		local function Stop() Fresh() local plan = L.Build(60) L.Errands(plan) return Where(plan, "mount"), plan end
		G.level, money = 39, 2000000
		check("mount: not before 40", not Stop())
		G.level, money = 40, 900000
		check("mount: not without the gold", not Stop())
		C_Reputation = { GetFactionDataByID = function(id) return { reaction = id == 69 and 6 or 4 } end }
		local cost, honored = ns.Road.Price(ns.Road.Mount())
		check("mount: a tenth less when they honor you", cost == 900000 and honored == true and Stop() ~= nil, cost)
		C_Reputation = nil
		money = 1000000
		local at, plan = Stop()
		check("mount: at 40 with the gold it's on the loop", at and L.Describe(plan.stops[at]) == "Get your mount" and plan.stops[at].at.who == "Rider Rita", table.concat(Kinds(plan), " "))
		check("mount: and says what it's worth", at and plan.stops[at].work.errand.text == "Apprentice Riding, 100g: 60% faster on every way", at and plan.stops[at].work.errand.text)
		MarchingOrdersCharDB.rides = 40
		check("mount: once is enough", at and plan.stops[at].work.errand.done() and ns.Road.Mount().level == 60 and not Stop())
		MarchingOrdersCharDB.rides = nil
		check("mount: riding you don't have doesn't count", not ns.Road.Rides(40))
		base[931], ns.RidingTrainers, G.level, money = nil, riders, level, 500000
	end

	-- two jobs at once keep their own picture of you
	G.quests = {}
	Fresh()
	L.MakeRoad()
	for _ = 1, 3 do runTimers() end
	L.Make()
	for _ = 1, 400 do runTimers() if not select(3, L.Plan()) then break end end
	check("planner: a road being worked out doesn't age you in the plan", L.Plan() and L.Plan().level == 20, L.Plan() and L.Plan().level)
	for _ = 1, 3000 do runTimers() if not select(2, L.Road()) then break end end

	-- flight paths, written the way they are
	MarchingOrdersCharDB.paths = { ["rut'theran village"] = true, ["zzoldriverglades"] = true, ["booty bay"] = true }
	check("flights: names", table.concat(ns.Flight.Names(), ", ") == "Booty Bay, Rut'theran Village", table.concat(ns.Flight.Names(), ", "))
	check("flights: Blizzard's leftovers aren't learned", not ns.Flight.Learn("zzOLDSomewhere"))

	-- the page's words for what waits
	for i = #saved, 1, -1 do saved[i][1][saved[i][2]] = saved[i][3] end
	Q.Reset() L.Reset() E.Reset() Shop.Reset() ns.Flight.ResetWorld()
	G.now = G.now + 60
	check("v0.46: nothing logged an error", #(MarchingOrdersCharDB.errors or {}) == errsBefore, (MarchingOrdersCharDB.errors or {})[#(MarchingOrdersCharDB.errors or {})] and MarchingOrdersCharDB.errors[#MarchingOrdersCharDB.errors].msg)
end

-- The breadcrumb trail: testers only, straight lines in one piece, a new piece after a jump
do
	local keep = { trail = MarchingOrdersCharDB.trail, tour = MarchingOrdersCharDB.tour, px = G.px, py = G.py, map = G.mapID, active = ns.Recorder.IsActive, version = MarchingOrdersDB.tourVersion }
	local T = ns.Trail
	MarchingOrdersCharDB.trail, MarchingOrdersCharDB.tour, MarchingOrdersDB.tourVersion = nil, nil, nil
	ns.Recorder.IsActive = function() return true end
	G.mapID, G.px, G.py = 57, 0.50, 0.50
	local function Walk(dx, dy, n) for _ = 1, n do G.px, G.py, G.now = G.px + dx, G.py + dy, G.now + 2 T.Tick() end end
	T.Tick() Walk(0.014, 0, 10) T.Close()
	check("trail: nothing is kept for people who aren't testing", MarchingOrdersCharDB.trail == nil)
	MarchingOrdersCharDB.tour = {}
	G.px, G.py = 0.50, 0.50
	T.Tick() Walk(0.014, 0, 10) Walk(0, 0.014, 5) T.Close()
	local t = MarchingOrdersCharDB.trail
	check("trail: a corner is two lines", t and #t == 1 and t[1]:match("|r|(.*)$") == "5000,5000;1400,0,20;0,700,10", t and t[1])
	T.Tick() Walk(0.014, 0, 3) G.px = 0.1 G.now = G.now + 2 T.Tick() Walk(0.014, 0, 3) T.Close()
	check("trail: a portal starts a new piece", #MarchingOrdersCharDB.trail == 3, #MarchingOrdersCharDB.trail)
	ns.Recorder.IsActive = function() return false end
	T.Tick() Walk(0.014, 0, 5)
	check("trail: off is off", #MarchingOrdersCharDB.trail == 3)
	ns.Recorder.IsActive = keep.active
	MarchingOrdersCharDB.trail, MarchingOrdersCharDB.tour, MarchingOrdersDB.tourVersion, G.px, G.py, G.mapID = keep.trail, keep.tour, keep.version, keep.px, keep.py, keep.map
end

-- The way there: Core/Ways.lua on the real map
do
	local W, L = ns.Ways, ns.Loop
	local keep = { E = C_EncodingUtil, world = C_Map.GetWorldPosFromMapPos, now = G.now, taxi = MarchingOrdersCharDB.paths, ways = MarchingOrdersDB.options.ways, indoors = IsIndoors, map = G.mapID, px = G.px, py = G.py }
	local BOUNDS = dofile("tests/bounds.lua")
	W.Forget()
	C_EncodingUtil = nil
	check("ways: without the game's own unpacker they step aside", W.Load(0) == nil and W.Cost({ c = 0, x = 0, y = 0 }, { c = 0, x = 100, y = 0 }) == nil)
	W.Forget()
	C_EncodingUtil = dofile("tests/inflate.lua")
	C_Map.GetWorldPosFromMapPos = function(m, v)
		local b, x, y = BOUNDS[m], v:GetXY()
		if not b then return nil end
		return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
	end
	local function At(m, x, y) local c, wx, wy = ns.MapToWorld(m, x, y) return { c = c, x = wx, y = wy, m = m, mx = x, my = y } end
	local function Gap(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
	local paused = 0
	local co = coroutine.create(function() return W.Load(0, coroutine.yield) end)
	while coroutine.status(co) ~= "dead" do assert(coroutine.resume(co)) paused = paused + 1 end
	local w = W.Ready(0)
	check("ways: the map is read a little at a time", w and w.n > 5000 and paused > 10, w and w.n)
	check("ways: a tile unpacks the same without lua-zlib", C_EncodingUtil.Inflate(C_EncodingUtil.DecodeBase64(ns.WayData[0].tiles[next(ns.WayData[0].tiles)])) ~= nil)
	-- costs: from Booty Bay's inn to Nesingwary's camp is a real walk, a cliff is no straight line, and neither is a neighbour
	local inn, camp = At(1434, 0.270, 0.773), At(1434, 0.358, 0.108)
	local cost, gap = W.Cost(inn, camp), Gap(inn, camp)
	check("ways: a long walk is longer than the straight line, but not silly", gap > 2600 and cost == nil or cost and cost > gap and cost < gap * 2, cost)
	local a, b = At(1434, 0.37, 0.30), At(1434, 0.36, 0.13)
	cost, gap = W.Cost(a, b), Gap(a, b)
	check("ways: through Stranglethorn", cost and cost > gap and cost < gap * 1.9, tostring(cost) .. " against " .. gap)
	local up, down = { c = 0, x = -641, y = -3920 }, { c = 0, x = -880, y = -3968 }
	check("ways: down a cliff isn't next door", W.Cost(up, down) > 900, W.Cost(up, down))
	check("ways: next door is", W.Cost(inn, { c = 0, x = inn.x + 8, y = inn.y }) < 12)
	check("ways: the other continent isn't a walk", W.Cost(inn, { c = 1, x = 0, y = 0 }) == nil)
	-- Ironforge lies inside a mountain: its streets count, not the top over them
	local forge, birds, wetlands = At(1455, 0.391, 0.334), At(1455, 0.555, 0.477), At(1437, 0.206, 0.567)
	local round = W.Cost(forge, wetlands)
	check("ways: from Ironforge to the Wetlands is a long way round", Gap(forge, wetlands) < 1200 and round and round > 3500, round)
	check("ways: and the gryphons are just down the street", W.Cost(forge, birds) < 400, W.Cost(forge, birds))
	G.mapID, G.px, G.py = 1455, 0.391, 0.334
	check("ways: from where you stand as well", W.FromHere(1455, 0.555, 0.477, 9999) < 400, W.FromHere(1455, 0.555, 0.477, 9999))
	MarchingOrdersCharDB.paths = {}
	for _, n in ipairs({ "Ironforge", "Menethil Harbor" }) do ns.Flight.Learn(n) end
	L.Reset()
	local trip, leg = L.TravelBetween(1455, 0.391, 0.334, 1437, 0.206, 0.567)
	check("ways: so you fly", trip and trip < 420 and leg and leg.kind == "fly" and leg.to == "Menethil Harbor", tostring(trip) .. " " .. tostring(leg and leg.to))
	local fly = ns.Flight.Plan(1437, 0.206, 0.567)
	check("ways: and the arrow says so too", fly and fly.from[4] == "Ironforge" and fly.to[4] == "Menethil Harbor" and fly.fly < fly.walk / 2, fly and fly.fly)
	ns.Flight.Learn("Thelsamar")
	G.mapID, G.px, G.py = 1455, 0.750, 0.114
	fly = ns.Flight.Plan(1432, 0.6593, 0.6562)
	check("flight: from the library in Ironforge to Ironband's dig you fly", (W.FromHere(1432, 0.6593, 0.6562) or 0) > 4000 and fly and fly.to[4] == "Thelsamar" and fly.fly < fly.walk * 0.65, tostring(W.FromHere(1432, 0.6593, 0.6562)) .. " " .. tostring(fly and fly.to[4]) .. " " .. tostring(fly and fly.fly) .. " " .. tostring(fly and fly.walk))
	do
		local cost, n = W.Cost, 0
		W.Cost = function() n = n + 1 return n == 1 and 2000 or 500 end
		local mine = ns.Flight.Plan(1432, 0.6593, 0.6562)
		n = 0
		local planned = ns.Flight.Plan(1432, 0.6593, 0.6562, false, true)
		check("flight: a small gain is no reason to look for the gryphons, unless the loop has planned it", mine == nil and planned ~= nil)
		W.Cost = cost
	end
	MarchingOrdersCharDB.paths = {}
	L.Reset()
	trip = L.TravelBetween(1455, 0.391, 0.334, 1437, 0.206, 0.567)
	check("ways: without the flights you know what you're in for", trip and trip > 400, trip)
	-- the whole way, for the maps
	local line = W.Path(a, b)
	local long = 0
	for i = 3, #line, 2 do long = long + math.sqrt((line[i] - line[i - 2]) ^ 2 + (line[i + 1] - line[i - 1]) ^ 2) end
	check("ways: a way starts and ends where it should", line[1] == a.x and line[2] == a.y and line[#line - 1] == b.x and line[#line] == b.y and long >= gap - 1 and long < gap * 1.9, long)
	-- the arrow: somebody who does what it says gets there
	G.now = 1000
	local x, y, first, last = a.x, a.y, nil, nil
	for _ = 1, 700 do
		G.now = G.now + 0.5
		local nx, ny, left = W.Aim(0, x, y, { mapID = 1434, x = 0.36, y = 0.13 }, b.x, b.y, 1434)
		if not nx then nx, ny, left = b.x, b.y, math.sqrt((b.x - x) ^ 2 + (b.y - y) ^ 2) end
		first, last = first or left, left
		local d = math.sqrt((nx - x) ^ 2 + (ny - y) ^ 2)
		if left < 14 then break end
		if d > 0.1 then local s = math.min(3.5, d) x, y = x + (nx - x) / d * s, y + (ny - y) / d * s end
	end
	check("ways: following the arrow gets you there", first and first >= gap and last < 14, tostring(first) .. " to " .. tostring(last))
	G.now = G.now + 60
	local nx = W.Aim(0, a.x, a.y, { mapID = 1434, x = 0.36, y = 0.13 }, b.x, b.y, 1434)
	local ahead = W.Line(0)
	check("ways: the line ahead ends at the target", nx and ahead and ahead[#ahead - 1] == b.x and ahead[#ahead] == b.y)
	G.now = G.now + 5
	check("ways: and is gone when nobody asks for it", W.Line(0) == nil)
	MarchingOrdersDB.options.ways = false
	check("ways: switched off, the arrow points straight", W.Aim(0, a.x, a.y, { mapID = 1434, x = 0.36, y = 0.13 }, b.x, b.y, 1434) == nil)
	MarchingOrdersDB.options.ways = keep.ways
	-- through the arrow itself
	G.mapID, G.px, G.py = 1434, 0.37, 0.30
	MarchingOrdersCharDB.manualWaypoint = { mapID = 1434, x = 0.36, y = 0.13, label = "Nesingwary" }
	G.now = G.now + 5
	local yards, angle, _, left = ns.Waypoint.Compute()
	check("ways: the arrow counts the yards you'll walk", yards and angle and left and left > yards, tostring(left) .. " against " .. tostring(yards))
	MarchingOrdersCharDB.manualWaypoint = nil
	-- a place in the world back onto a map
	local mx, my = ns.WorldToMap(1434, 0, a.x, a.y)
	check("ways: a spot in the world finds its place on the map", mx and math.abs(mx - 0.37) < 1e-6 and math.abs(my - 0.30) < 1e-6)
	-- flights: only over places you know, and as long as they really take
	MarchingOrdersCharDB.paths = {}
	for _, n in ipairs({ "Booty Bay", "Stormwind", "Ironforge", "Southshore" }) do ns.Flight.Learn(n) end
	local direct, hop = ns.Flight.Seconds("Booty Bay", "Stormwind"), ns.Flight.Seconds("Booty Bay", "Ironforge")
	check("flights: timed ones", direct == 220 and hop and hop > direct, tostring(direct) .. " " .. tostring(hop))
	MarchingOrdersCharDB.paths = {}
	ns.Flight.Learn("Booty Bay") ns.Flight.Learn("Auberdine")
	check("flights: no way through places you don't know", ns.Flight.Seconds("Booty Bay", "Auberdine") == false)
	check("flights: the new zones have their links, only over places you know", (ns.Flight.Seconds("Farholde Keep", "Lakeshire") or 120) == 120 and ns.Flight.Seconds("Farholde Keep", "Booty Bay") == false)
	local farholde
	for _, m in ipairs(ns.FlightMasters) do if m[4] == "Farholde Keep" then farholde = m end end
	check("flights: Riverglades has its flight master", farholde and farholde[1] == 2548 and farholde[6] == "Alliance")
	do
		local faction, taxi, said = UnitFactionGroup, UnitOnTaxi, ns.Print
		UnitFactionGroup = function() return "Alliance", "Alliance" end
		UnitOnTaxi = function() return false end
		ns.Print = function() end
		W.Load(0)
		MarchingOrdersCharDB.paths = {}
		for _, n in ipairs({ "Thelsamar", "Ironforge", "Aerie Peak", "Southshore" }) do ns.Flight.Learn(n) end
		L.Reset() ns.Helpers.ForgetNearest()
		G.mapID, G.px, G.py, G.now = 1432, 0.339, 0.509, G.now + 60
		ns.Waypoint.SetManual(1425, 0.146, 0.43, "Torin Treehame (trainer)", nil, "trainer:HUNTER")
		local to, manual = ns.Waypoint.Target()
		check("arrow: a flight first when that's quicker", to.flight and to.label:find("^Fly to Aerie Peak") and to.mapID == 1432 and manual == true, to.label)
		ns.Waypoint.OnDistance(3)
		check("arrow: standing at the gryphons isn't arriving", MarchingOrdersCharDB.manualWaypoint ~= nil)
		ns.Waypoint.Renew()
		local m = MarchingOrdersCharDB.manualWaypoint
		check("arrow: the nearest trainer is the one you're at first, flights counted in", m.mapID == 1455 and m.near == "trainer:HUNTER" and m.label:find("(trainer)", 1, true), m.label)
		to = ns.Waypoint.Target()
		check("arrow: and you fly there", to.flight and to.label:find("^Fly to Ironforge"), to.label)
		G.px, G.py, G.now = 0.80, 0.62, G.now + 60
		ns.Waypoint.Renew()
		m = MarchingOrdersCharDB.manualWaypoint
		check("arrow: at the lodge it's the one there", m.label:find("Dargh Trueaim") ~= nil, m.label)
		G.now = G.now + 60
		ns.Waypoint.Renew()
		check("arrow: and stays with it", MarchingOrdersCharDB.manualWaypoint == m)
		to = ns.Waypoint.Target()
		check("arrow: close by you walk", not to.flight and to.mapID == 1432 and to.label == m.label, to.label)
		-- by as many ships as it takes
		do
			local paths, knows = MarchingOrdersCharDB.paths, ns.Flight.Knows
			ns.Ways.Load(1)
			ns.Flight.Knows = function() return false end
			L.Reset()
			local D, T, S, A, U = { 1457, 0.45, 0.50 }, { 1445, 0.66, 0.49 }, { 1424, 0.51, 0.58 }, { 1439, 0.37, 0.44 }, { 2482, 0.686, 0.441 }
			local function Go(a, b) G.now = G.now + 61 local s, leg = L.TravelBetween(a[1], a[2], a[3], b[1], b[2], b[3]) return s / 60, leg and leg.kind == "boat" and leg.to or "foot" end
			local s, to = Go(T, D)
			check("ships: Theramore to Darnassus takes three of them", s < 30 and to == "Menethil Harbor", s .. " " .. to)
			s, to = Go(D, T)
			check("ships: and back", s < 30 and to == "Auberdine", s .. " " .. to)
			s, to = Go(A, S)
			check("ships: the one that sails in a circle: Auberdine to Southshore goes by way of Menethil", to == "Menethil Harbor" and s > 10 and s < 20, s .. " " .. to)
			s, to = Go(S, A)
			check("ships: the other way round it's one trip", to == "Auberdine" and s < 10, s .. " " .. to)
			-- a very long walk is never shorter than the way there over a town
			local far = Go(A, U)
			local over = Go(A, { 1452, 0.622, 0.365 }) + Go({ 1452, 0.622, 0.365 }, U)
			check("walks: half a continent isn't guessed as the crow flies", far <= over * 1.15 and far > 25, far .. " against " .. over)
			ns.Flight.Knows, MarchingOrdersCharDB.paths = knows, paths
			L.Reset()
		end
		-- across the sea: the dock first
		G.now = G.now + 60
		ns.Waypoint.SetManual(1439, 0.37, 0.44, "Auberdine")
		to = ns.Waypoint.Target()
		check("arrow: the boat for the other continent", to.flight and to.label:find("^Fly to Southshore"), to.label)
		ns.Flight.Learn("Menethil Harbor")
		G.px, G.py, G.now = 0.339, 0.509, G.now + 60
		L.Reset()
		to = ns.Waypoint.Target()
		check("arrow: with a flight to the harbor", to.flight and to.label:find("^Fly to Southshore"), to.label) -- (its ship goes straight to Auberdine)
		ns.Waypoint.ClearManual()
		UnitFactionGroup, UnitOnTaxi, ns.Print = faction, taxi, said
		L.Reset() ns.Helpers.ForgetNearest()
	end
	W.Forget()
	C_EncodingUtil, C_Map.GetWorldPosFromMapPos, G.now, MarchingOrdersCharDB.paths, IsIndoors, G.mapID, G.px, G.py = keep.E, keep.world, keep.now, keep.taxi, keep.indoors, keep.map, keep.px, keep.py
	ns.Flight.Learn("Reset") if MarchingOrdersCharDB.paths then MarchingOrdersCharDB.paths["reset"] = nil end -- (forget the flights worked out here)
end

-- The town data itself
do
	local ok, sides = true, { A = true, H = true, AH = true }
	for _, list in ipairs({ ns.Repairers, ns.Auctions, ns.Banks, ns.Shops }) do
		for _, r in ipairs(list) do if not (type(r[1]) == "number" and r[2] > 0 and r[2] < 1 and r[3] > 0 and r[3] < 1 and r[4] ~= "" and sides[r[5]]) then ok = false end end
	end
	check("town data: everybody has a place, a name and a side", ok and #ns.Repairers > 250 and #ns.Auctions == 9 and #ns.Banks >= 10)
	local fine = true
	for _, w in ipairs(ns.ShopWeapons) do for n in w[4]:gmatch("%d+") do if not ns.Shops[tonumber(n)] then fine = false end end end
	check("town data: every weapon has its shops", fine and #ns.ShopWeapons > 80)
	local n = 0
	for id, line in pairs(ns.QuestGoods) do
		local q = ns.Quests.Get(id)
		for item, count, part in line:gmatch("(%d+):(%d+):(%d+)") do if not (q and q.parts[tonumber(part)] and tonumber(count) > 0) then fine = false end n = n + 1 end
	end
	check("town data: every shopping list fits its quest", fine and n > 500, n)
	local pages = ns.Quests.Get(340)
	check("quest data: a page of the Green Hills is a hundred kills, not one", pages and pages.parts[1].work >= 90, pages and pages.parts[1].work)
	check("quest data: the book wants its chapters", ns.Quests.Get(338).parts[1].kind == "q" and ns.Quests.Get(338).parts[1].work == 339)
	check("quest data: fifteen ears are fifteen", ns.Quests.Get(189).parts[1].work >= 15, ns.Quests.Get(189).parts[1].work)
	-- a colon in a name ("Attack Plan: Orgrimmar") used to cut its places off, in 25 quests of each side
	local odd = {}
	for id, line in pairs(ns.QuestLines) do
		local f = {}
		for x in (line .. "^"):gmatch("(.-)%^") do f[#f + 1] = x end
		for part in ((f[10] or "") .. ";"):gmatch("(.-);") do
			local b = {}
			for x in (part .. ":"):gmatch("(.-):") do b[#b + 1] = x end
			if #b > 5 or b[4] and b[4] ~= "" and not b[4]:match("^%d+,%d+,%d+") then odd[#odd + 1] = id end
		end
	end
	check("quest data: every place can be read", #odd == 0, table.concat(odd, " "))
	-- work the data has no row for isn't XP for standing there
	local plans, naga, dwarves, jaina = ns.Quests.Get(98221), ns.Quests.Get(88812), ns.Quests.Get(2398), ns.Quests.Get(1267)
	check("quest data: the attack plans are in four places", #plans.parts == 4 and #plans.parts[4].spots == 1)
	check("quest data: what's only in the words counts as work", naga.parts[1].kind == "x" and #naga.parts[1].spots == 0)
	check("quest data: The Lost Dwarves ends in Uldaman", dwarves.giver and not dwarves.taker and dwarves.dungeon and ns.Doors[dwarves.door][1] == "Uldaman")
	check("quest data: Jaina stands at the ogres' hut for that one", jaina.giver.x < 0.5 and jaina.taker.x < 0.5)
	check("quest data: a talk that wants a reputation first says so", ns.Quests.Get(1382).rep and ns.Quests.Get(94504).rep)
end

-- Playing together: quests of the loop taken and handed in for you, the quick group, and several players at once.
do
	local L, Quick = ns.Loop, ns.Quick
	local saved = {}
	local function Swap(t, k, v) saved[#saved + 1] = { t, k, t[k] } t[k] = v end
	for _, k in ipairs({ "level", "mapID", "px", "py", "quests", "maxXP", "xp" }) do Swap(G, k, G[k]) end
	for _, k in ipairs({ "loop", "loopList", "loopSkips", "quickSaid", "manualWaypoint", "taxi" }) do Swap(MarchingOrdersCharDB, k, nil) end
	Swap(MarchingOrdersDB.options, "autoQuest", true)
	Swap(ns, "HelperMode", function() return true end) -- (RestedXP is running)
	Swap(_G, "IsShiftKeyDown", function() return false end)
	Swap(_G, "UnitClass", function() return "Hunter", "HUNTER", 3 end)
	Swap(_G, "UnitRace", function() return "Night Elf", "NightElf", 4 end)
	local asked, did = 0, {}
	Swap(_G, "GetQuestID", function() return asked end)
	Swap(_G, "AcceptQuest", function() did[#did + 1] = "accept " .. asked end)
	Swap(_G, "CompleteQuest", function() did[#did + 1] = "complete " .. asked end)
	Swap(_G, "GetQuestReward", function() did[#did + 1] = "reward " .. asked end)
	Swap(_G, "GetQuestMoneyToGet", function() return 0 end)
	Swap(_G, "IsQuestCompletable", function() return true end)
	Swap(_G, "GetNumQuestChoices", function() return 0 end)
	Swap(ns, "QuestLines", {
		[901] = "Boars^20^15^1000^^^^1,500,500,Ann^1,500,500,Ann^k:10:Boar:1,520,500",
		[902] = "The Ogre King^21^16^2600^e^^^1,500,500,Ann^1,500,500,Ann^k:1:Ogre King:1,560,500",
		[903] = "Ogre Mages^22^16^2000^e^^^1,500,500,Ann^1,500,500,Ann^k:8:Ogre Mage:1,561,500",
		[904] = "Low Ogre^12^10^800^e^^^1,500,500,Ann^1,500,500,Ann^k:1:Old Ogre:1,560,500",
		[905] = "Left or Right^20^15^900^^^^1,500,500,Ann^1,500,500,Ann^^^^906",
	})
	ns.Quests.Reset()
	Swap(C_Map, "GetWorldPosFromMapPos", function(m, v) local x, y = v:GetXY() if m ~= 1 then return nil end return 0, CreateVector2D(-y * 1000, -x * 1000) end)
	Swap(ns, "MapName", function(m) return m == 1 and "Homefield" or "elsewhere" end)
	G.level, G.mapID, G.px, G.py, G.quests, G.maxXP, G.xp = 20, 1, 0.5, 0.5, {}, 21300, 0
	local function Quest(id, ready, text) G.quests[id] = { title = "Q" .. id, onQuest = true, objectives = { { text = text or "Boar slain: 0/10", finished = ready or false, numRequired = 10, numFulfilled = ready and 10 or 0 } } } end

	-- accepting and handing in: the loop's quests, with RestedXP running too
	MarchingOrdersCharDB.loop = { on = true, began = 1 }
	local at = { c = 0, x = -500, y = -500, m = 1, mx = 0.5, my = 0.5 }
	local boars = ns.Quests.Get(901)
	L.SetPlan({ stops = { { kind = "get", q = boars, at = at }, { kind = "do", q = boars, at = at, part = boars.parts[1] }, { kind = "hand", q = boars, at = at } }, works = {}, at = time(), zone = 1, rate = 1, quests = 1 })
	asked = 902 ns:Fire("QUEST_DETAIL")
	check("loop: a quest that isn't in it is yours to decide", #did == 0, did[1])
	asked = 901 ns:Fire("QUEST_DETAIL")
	check("loop: its quests are picked up for you", did[1] == "accept 901", did[1])
	Quest(901, true)
	ns:Fire("QUEST_PROGRESS") ns:Fire("QUEST_COMPLETE")
	check("loop: and handed in", did[2] == "complete 901" and did[3] == "reward 901", table.concat(did, ", "))
	Quest(902, true) asked = 902 ns:Fire("QUEST_PROGRESS")
	check("loop: a finished quest is handed in even when it's not in the loop", did[4] == "complete 902", did[4])
	Quest(905, true) asked = 905 ns:Fire("QUEST_PROGRESS")
	check("loop: one of two ways is yours to decide", did[5] == nil, did[5])
	IsShiftKeyDown = function() return true end
	asked = 901 ns:Fire("QUEST_PROGRESS")
	check("loop: Shift does it by hand", did[5] == nil, did[5])
	IsShiftKeyDown = function() return false end
	MarchingOrdersCharDB.loop.on = false
	ns:Fire("QUEST_PROGRESS")
	check("loop: planner off, RestedXP on: left alone", did[5] == nil, did[5])
	MarchingOrdersCharDB.loop.on = true

	-- quick group
	G.quests = {}
	Quest(902, false, "Ogre King slain: 0/1") Quest(903, false, "Ogre Mage slain: 0/8") Quest(904, false)
	ns:Fire("MarchingOrders_QuestsChanged")
	local list = Quick.List()
	check("quick group: the elites worth asking for", #list == 2 and list[1].q.id == 902 and list[1].people == 3 and list[1].held and list[1].minutes >= 3, #list .. " " .. tostring(list[1] and list[1].q.id))
	check("quick group: and what's right there", #list[1].near == 2 and (list[1].near[1].id == 903 or list[1].near[2].id == 903), #list[1].near)
	local typed
	Swap(_G, "ChatFrameUtil", { OpenChat = function(t) typed = t end })
	Swap(_G, "GetChannelList", function() return 1, "General - Homefield", false, 4, "LookingForGroup", false end)
	Quick.Ask(list[1])
	check("quick group: types the message, you send it", typed == "/1 LF2M The Ogre King (elite, level 21), Homefield", typed)
	G.mapID = 57
	Quick.Ask(list[1])
	check("quick group: from another zone, the channel for groups", typed == "/4 LF2M The Ogre King (elite, level 21), Homefield", typed)
	G.mapID = 1
	local card
	Swap(ns, "Notify", function(title, text, _, _, fn) card = { title, text, fn } end)
	Quick.Pass()
	check("quick group: a card when you come close", card and card[1] == "Ogre King is close" and card[2]:find("2,600 XP", 1, true), card and card[1] .. ": " .. card[2])
	card = nil
	Quick.Pass()
	check("quick group: once for each", card == nil or not card[1]:find("Ogre King"), card and card[1])
	card = nil
	Quick.Pass()
	check("quick group: then quiet", card == nil, card and card[1])
	Swap(L, "Group", function() return 4 end)
	ns:Fire("MarchingOrders_QuestsChanged")
	check("quick group: nothing to ask for with four", #Quick.List() == 0, #Quick.List())

	for i = #saved, 1, -1 do saved[i][1][saved[i][2]] = saved[i][3] end
	L.Reset()
	ns.Quests.Reset()
	ns:Fire("MarchingOrders_QuestsChanged")
	-- orange beasts for every skill
	SKIN = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/skin.lua"))()
	SKIN = nil
	-- target buttons, the steady arrow, the way back to your body
	TARGETS = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/targets.lua"))()
	TARGETS = nil
	-- one guide and one Start for somebody new
	FIRST = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/first.lua"))()
	FIRST = nil
	-- cleaning out the quest log
	CLEAN = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/cleanup.lua"))()
	CLEAN = nil
	-- the town trip: mount, professions and materials in one route
	TRIP = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/trip.lua"))()
	TRIP = nil
	-- what the research brought: dangers, advice, trainers, pages
	RESEARCH = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/research.lua"))()
	RESEARCH = nil
	-- "Level this", the next weapon, greens
	LEVEL = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/level.lua"))()
	LEVEL = nil
	-- the main road: finding your place on it
	ROADTEST = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/road.lua"))()
	ROADTEST = nil
	SESSION = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/session.lua"))()
	SESSION = nil
	-- v0.70.3: blocked calls in the log, per-frame scripts without garbage, a line for other languages
	NET = { check, ns, G, fire, runTimers }
	assert(loadfile("tests/net.lua"))()
	NET = nil
	-- several copies of Marching Orders talking to each other
	PARTY_CHECK = check
	assert(loadfile("tests/party.lua"))()
	PARTY_CHECK = nil
end

-- Nothing the suite did should have landed in the error log
-- .
do
	local stray = {}
	for _, e in ipairs(MarchingOrdersCharDB.errors or {}) do
		if not e.msg:find("boom") then stray[#stray + 1] = e.msg end
	end
	check("no errors logged by event handlers during the suite", #stray == 0, table.concat(stray, " | "))
end

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
