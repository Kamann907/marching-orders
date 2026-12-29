-- Smoke test: every command, bar, tooltip, level card for each class x level, with real and empty data.
-- usage, from the repo or a copy of it: [STEP=11] lua5.1 tools/smoke.lua <repo> <hunterSV> <warlockSV> <accountSV>
-- SIDE=Horde: as an orc, a tauren or a troll, in their zones, on their quests.
-- CLASS=HUNTER,MAGE: only those. STEP: every so many levels (a full run takes an hour, every eleventh level about ten minutes).
local repo, hunterSV, lockSV, acctSV = ...
SHIPPED = true -- without the old lists of steps
local STEP, ONLY = tonumber(os.getenv("STEP") or "") or 1, os.getenv("CLASS")
local src = assert(io.open(repo .. "/tests/run.lua")):read("*a")
local HORDE = os.getenv("SIDE") == "Horde"
if HORDE then
	local n
	src, n = src:gsub('UnitFactionGroup = function%(%) return "Alliance" end', 'UnitFactionGroup = function() return "Horde", "Horde" end', 1)
	assert(n == 1)
end
local cut = src:find("\n%-%- Util\n")
local H = assert(loadstring(src:sub(1, cut) .. "\nreturn { G = G, ns = ns, fire = fire, runTimers = runTimers }"))()
local G, ns, fire, runTimers = H.G, H.ns, H.fire, H.runTimers
-- the zones where they really are, and the walking map (Core/Ways.lua)
C_EncodingUtil = dofile(repo .. "/tests/inflate.lua")
local BOUNDS, Flat = dofile(repo .. "/tests/bounds.lua"), C_Map.GetWorldPosFromMapPos
C_Map.GetWorldPosFromMapPos = function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return Flat(m, v) end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end
local function loadSV(path, key)
	local env = {}
	local c = assert(loadfile(path)); setfenv(c, env); c()
	return env[key]
end
local function deepcopy(t, seen)
	if type(t) ~= "table" then return t end
	seen = seen or {}
	if seen[t] then return seen[t] end
	local o = {}; seen[t] = o
	for k, v in pairs(t) do o[k] = deepcopy(v, seen) end
	return o
end
local hunterDB, lockDB = loadSV(hunterSV, "MarchingOrdersCharDB"), loadSV(lockSV, "MarchingOrdersCharDB")
MarchingOrdersDB = loadSV(acctSV, "MarchingOrdersDB")
MarchingOrdersCharDB = deepcopy(hunterDB)
C_AddOns.IsAddOnLoaded = function(n) return n == "RXPGuides" end
G.clock = 1797393411
fire("ADDON_LOADED", "MarchingOrders"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD", true, false)
for _ = 1, 4 do runTimers() end

local CLASSES = { HUNTER = { "Hunter", 3 }, WARLOCK = { "Warlock", 9 }, PALADIN = { "Paladin", 2 }, DRUID = { "Druid", 11 },
	MAGE = { "Mage", 8 }, PRIEST = { "Priest", 5 }, ROGUE = { "Rogue", 4 }, WARRIOR = { "Warrior", 1 }, SHAMAN = { "Shaman", 7 } }
local CMDS = { "help", "show", "session", "inn", "profbook", "legacy", "petbeast", "quick", "macros", "trainer", "plan", "flights",
	"errors", "bar", "worth", "level", "dungeons", "quests", "rest", "xp", "bags", "prep", "talent", "spec", "status", "deaths",
	"petskills", "way clear", "route", "profs", "proftrainer", "pets", "petfind", "journal", "journal pets" }
-- Professions per data set, and a trade window.
local PROFS = {
	hunter = { { "Leatherworking", 45, 75 }, { "Skinning", 92, 150 }, { "First Aid", 163, 225 }, { "Fishing", 1, 75 }, { "Cooking", 150, 225 } },
	warlock = { { "Herbalism", 5, 75 }, { "Skinning", 75, 75 }, { "First Aid", 53, 75 }, { "Fishing", 1, 75 }, { "Cooking", 66, 75 } },
	empty = {},
}
local profs = {}
GetProfessions = function() local t = {} for i = 1, #profs do t[i] = i end return unpack(t) end
GetProfessionInfo = function(i) local p = profs[i] return p[1], 0, p[2], p[3] end
GetTradeSkillLine = function() local p = profs[1] return p and p[1] or "UNKNOWN", p and p[2] or 0, p and p[3] or 0 end
GetNumTradeSkills = function() return 2 end
GetTradeSkillInfo = function(i) return i == 1 and "Cured Light Hide" or "Linen Belt", i == 1 and "optimal" or "trivial", i end
local failures, seenFail = 0, {}
local function Try(label, f, ...)
	local ok, err = pcall(f, ...)
	if not ok then
		local key = tostring(err):gsub("^.-:%d+: ", "")
		if not seenFail[key] then
			seenFail[key] = true
			failures = failures + 1
			print("ERROR [" .. label .. "] " .. tostring(err))
		end
	end
end
local maps = HORDE and { 1454, 1411, 1413, 1421, 1434, 1412, 1458 } or { 1453, 1416, 1417, 1439, 1440, 57, 1429 }
if HORDE then
	UnitRace = function()
		local c = select(2, UnitClass("player"))
		if c == "DRUID" then return "Tauren", "Tauren", 6 elseif c == "MAGE" or c == "PRIEST" then return "Troll", "Troll", 8 end
		return "Orc", "Orc", 2
	end
	GetBindLocation = function() return "Orgrimmar" end
end
for _, dbName in ipairs({ "hunter", "warlock", "empty" }) do
	for class, info in pairs(CLASSES) do
		UnitClass = function() return info[1], class, info[2] end
		profs = PROFS[dbName]
		for level = STEP == 1 and 1 or 5, (not ONLY or ("," .. ONLY .. ","):find("," .. class .. ",", 1, true)) and 60 or 0, STEP do
			MarchingOrdersCharDB = dbName == "hunter" and deepcopy(hunterDB) or dbName == "warlock" and deepcopy(lockDB) or {}
			ns.char = nil
			fire("ADDON_LOADED", "MarchingOrders")
			G.level = level; G.maxXP = 1000 + level * 1000; G.xp = (level * 37) % G.maxXP
			G.mapID = maps[(level % #maps) + 1]; G.px, G.py = 0.4, 0.5
			G.clock = G.clock + 61; G.now = G.now + 61
			local errsBefore = #(MarchingOrdersCharDB.errors or {})
			local label = dbName .. " " .. class .. " " .. level
			Try(label .. " bar", ns.Bar.Text)
			Try(label .. " tooltip", ns.Bar.TooltipSections)
			Try(label .. " card", ns.UI and ns.UI.LevelUp and ns.UI.LevelUp.Lines or (ns.LevelUp and ns.LevelUp.Lines) or function() end, level)
			Try(label .. " menu", ns.Menu.Items)
			Try(label .. " diag", ns.Bar.Diagnose)
			MarchingOrdersCharDB.road60 = { level = level, legs = {} } -- (the road to 60 takes seconds each time: it's tried once below)
			-- every Journal page, and the bar drawn as icons
			for _, tab in ipairs({ "today", "quests", "goals", "road", "zone", "professions", "pets", "demons", "talents", "combat", "class", "settings", "deaths" }) do
				Try(label .. " journal " .. tab, function(t) ns.Journal.Open(t) ns.Journal.Render() end, tab)
			end
			MarchingOrdersDB.options.chatReports = false
			for _, c in ipairs(CMDS) do Try(label .. " report " .. c, SlashCmdList.MARCHINGORDERS, c) end
			MarchingOrdersDB.options.chatReports = true
			Try(label .. " scout", ns.Scout.Look)
			Try(label .. " level this", function() -- its page for every profession, and what's worth getting next
				local keep = profs
				for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Fishing", "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring" }) do
					local rank = math.min(299, level * 5)
					profs = { { prof, rank, math.min(300, math.floor(rank / 75) * 75 + 75) } }
					ns.Journal.OpenLevel(prof) ns.Journal.Render()
				end
				profs = keep
				ns.GearAhead.Weapons() ns.GearAhead.List(3) ns.GearAhead.Warm() ns.Greens.List() ns.LevelThis.CheckPack()
			end)
			Try(label .. " climb", function() -- a run for the points: the page, the box, a few looks around, the next spot, the end
				ns.Climb.Reset()
				for _, prof in ipairs({ "Skinning", "Mining", "Herbalism" }) do
					local keep = profs
					if #profs > 0 and not ns.Climb.Mine(prof) then profs = { { prof, math.min(299, level * 5), 300 } } end
					ns.Climb.Start(prof)
					ns.Tracker.Update() ns.Tracker.Refresh()
					ns.Journal.Open("professions") ns.Journal.Render()
					for _ = 1, 3 do G.now = G.now + 40 ns.Climb.Check() ns.Waypoint.Compute() end
					ns.Gold.Next()
					ns.Tracker.Refresh()
					ns.Gold.Stop()
					ns.Climb.Here(1424, 120)
					ns.ZoneGuide.Facts(G.mapID)
					profs = keep
				end
				ns.Journal.Close()
			end)
			if level % 10 == 6 or STEP > 1 then
				Try(label .. " planner", function()
					ns.Loop.Reset()
					ns.Loop.Start()
					for _ = 1, 200 do runTimers() if not select(3, ns.Loop.Plan()) then break end end
					ns.Tracker.Refresh()
					ns.Ways.Load(0) ns.Ways.Load(1)
					ns.Loop.LookAround() ns.Loop.TownStop() ns.Loop.ShoppingList()
					for _, e in ipairs({ "TRAINER_CLOSED", "MERCHANT_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "AUCTION_HOUSE_SHOW" }) do fire(e) end
					for i = 1, 12 do -- walk a bit, with the arrow and the maps looking on
						G.px, G.py, G.now = G.px + 0.004, G.py - 0.002 * (i % 3), G.now + 1
						ns.Waypoint.Compute() ns.Markers.RefreshDots() ns.Markers.RefreshWay() ns.Markers.RefreshSpots() ns.Markers.RefreshMapSpots()
					end
					ns.Journal.Open("quests") ns.Journal.Render()
					ns.Loop.Skip()
					-- with a friend in the party who doesn't have Marching Orders
					local keep = {}
					local function Fake(k, v) keep[#keep + 1] = { k, _G[k] } _G[k] = v end
					local ue, un, ul, uc, ug = UnitExists, UnitName, UnitLevel, UnitClass, UnitGUID
					Fake("IsInGroup", function() return true end) Fake("IsInRaid", function() return false end) Fake("GetNumGroupMembers", function() return 2 end)
					Fake("UnitExists", function(u) return u == "party1" or (ue and ue(u)) or false end) Fake("UnitName", function(u) if u == "party1" then return "Friend" end return un(u) end)
					Fake("UnitLevel", function(u) if u == "party1" then return G.level end return ul(u) end) Fake("UnitClass", function(u) if u == "party1" then return "Mage", "MAGE", 8 end return uc(u) end)
					Fake("UnitGUID", function(u) return u == "party1" and "Player-1-00ABCDEF" or ug and ug(u) or "Player-1-00000001" end)
					Fake("UnitDistanceSquared", function() return 400, true end)
					ns.Party.Roster(true)
					ns.Quick.List()
					ns.Loop.Make()
					for _ = 1, 200 do runTimers() if not select(3, ns.Loop.Plan()) then break end end
					ns.Journal.Open("quests") ns.Journal.Render() ns.Tracker.Update() ns.Tracker.Refresh() ns.Party.ToShare(true)
					for i = #keep, 1, -1 do _G[keep[i][1]] = keep[i][2] end
					ns.Party.Reset()
					ns.Loop.Stop()
				end)
			end
			Try(label .. " clean-up", function() -- a quest log full of what's around this level, every fourth one done, and all that's ticked dropped
				local old, n, Q = {}, 0, C_QuestLog
				for id, q in pairs(G.quests) do old[id] = q end
				for lv = math.max(1, level - 12), math.min(60, level + 5) do
					for i, id in ipairs(ns.Quests.AtLevel(lv)) do
						if i % 9 == level % 9 and n < 34 then
							n = n + 1
							G.quests[id] = { title = ns.Quests.Get(id).name, onQuest = true, objectives = { { text = "0/8 things", finished = n % 4 == 0, numFulfilled = n % 4 == 0 and 8 or n % 5, numRequired = 8 } } }
						end
					end
				end
				local chosen, target
				Q.SetSelectedQuest, Q.GetSelectedQuest = function(id) chosen = id end, function() return chosen or 0 end
				Q.SetAbandonQuest, Q.GetAbandonQuest, Q.AbandonQuest = function() target = chosen end, function() return target end, function() assert(not Q.IsComplete(target), "dropped one that's done") G.quests[target].onQuest = false end
				ns.Cleanup.List()
				for _ = 1, 900 do if ns.Cleanup.CanGo() then break end runTimers() end
				local list = assert(ns.Cleanup.List(), "the clean-up never came to an end")
				for _, part in ipairs({ list.drop, list.keep }) do
					for _, e in ipairs(part) do assert(type(e.why) == "string" and #e.why > 4 and not e.why:find("%f[%a]nil%f[%A]") and not e.why:find("%%"), "no reason for " .. e.name .. ": " .. tostring(e.why)) end
				end
				ns.Journal.Open("cleanup") ns.Journal.Render()
				local go, before = #ns.Cleanup.Ticked(), ns.Cleanup.Count()
				assert(ns.Cleanup.Drop() == go and ns.Cleanup.Count() == before - go, "dropped something else than what was ticked")
				for _ = 1, 6 do runTimers() end
				ns.Journal.Render() ns.Cleanup.Leftovers() ns.Cleanup.Notes() ns.Cleanup.Forget() ns.Journal.Close()
				for id in pairs(G.quests) do if old[id] == nil then G.quests[id] = nil end end
				for id, q in pairs(old) do G.quests[id] = q end
				Q.SetSelectedQuest, Q.GetSelectedQuest, Q.SetAbandonQuest, Q.GetAbandonQuest, Q.AbandonQuest = nil, nil, nil, nil, nil
				MarchingOrdersCharDB.loopSkips = nil
			end)
			Try(label .. " level card", ns.LevelUp.Show, true)
			Try(label .. " tour", function() for _, s in ipairs(ns.Tour.Stops()) do s.show() if s.hide then s.hide() end end end)
			Try(label .. " journal close", ns.Journal.Close)
			Try(label .. " icon bar", function() ns.Bar.SetShown(true); ns.Bar.Refresh() end)
			Try(label .. " toast", ns.Notify, "Smoke", "A card.", nil, "today")
			Try(label .. " toast clear", ns.Toast.Clear)
			if level % 10 == 6 then
				for _, c in ipairs(CMDS) do Try(label .. " /mo " .. c, SlashCmdList.MARCHINGORDERS, c) end
				fire("PLAYER_LEVEL_UP", level + 1)
				fire("ZONE_CHANGED_NEW_AREA"); fire("TRADE_SKILL_SHOW"); fire("CRAFT_SHOW")
				fire("PLAYER_REGEN_DISABLED"); fire("PLAYER_DEAD"); fire("PLAYER_REGEN_ENABLED")
			end
			Try(label .. " timers", runTimers)
			local errs = MarchingOrdersCharDB.errors or {}
			for i = errsBefore + 1, #errs do
				local e = errs[i]
				local msg = tostring(e.msg or e.err or e[1] or e)
				local key = msg:gsub("^.-:%d+: ", "")
				if not seenFail[key] then
					seenFail[key] = true
					failures = failures + 1
					print("LOGGED [" .. label .. "] " .. msg .. " @ " .. tostring(e.where or e.event or ""))
				end
			end
		end
	end
end
UnitClass = function() return "Hunter", "HUNTER", 3 end
G.level = 48
Try("road to 60", function() assert(#(ns.Loop.BuildRoad() or {}) >= 0) end)
print("distinct failures: " .. failures)
