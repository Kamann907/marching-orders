-- Marching Orders: startup, event bus, saved data, and game-state helpers.
local addonName, ns = ...
local U = ns.Util

ns.name = addonName
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")) or "dev"

local ACCOUNT_DEFAULTS = {
	schema = 1,
	options = {
		autoAdvance = true, mapPin = false, arrow = true, locked = false, smart = true,
		autoQuest = true, fadeInCombat = true, scale = 1, opacity = 0.9,
		sessionMinutes = 45, sessionAlert = false, -- session timer off by default: play as long as you like
		useFlights = true, autoFly = true, skipTalk = true, skipGray = true, skipGroupQuests = false, helperMode = true,
		bar = true, deathSense = true, talentHints = true, buyAmmo = true, upkeep = true, levelCard = true,
		sellJunk = true, autoRepair = true, supplyWarn = true, trainerReminder = true, mapMarkers = true,
		profTips = true, barIcons = true, toasts = true, toastSound = true, journalScale = 1,
		fights = true, scout = true, chatReports = false, gearTips = true, gearHover = true, packTips = true, lure = true, fieldPictures = false, errands = true, shopping = true, ways = true, together = true, targets = true, mark = true, spots = true,
		road = false, -- the main road (Data/Roads.lua; only Night Elves have one). Off for new installs since v0.70.4, the first public build with it: nobody has played it yet. Whoever had it on keeps it (Settings turns it on).
	},
	stepBox = { shown = true, width = 320, height = 170, listOpen = false },
	arrowPos = {},
	bar = {},
}

local CHAR_DEFAULTS = {
	schema = 1,
	recording = { active = false, events = {} },
	route = { steps = nil, name = nil, index = 1 },
	manualWaypoint = nil,
	lastSeen = nil,
}

------------------------------------------------------------------------
-- Messages
------------------------------------------------------------------------
ns.GOLD = "|cffffd100"

-- While a report runs for the Journal (ns.Capture), its lines go to the page instead of chat.
local sink

function ns.Print(fmt, ...)
	local msg = select("#", ...) > 0 and string.format(fmt, ...) or fmt
	if sink then
		sink[#sink + 1] = { msg, true }
		return
	end
	DEFAULT_CHAT_FRAME:AddMessage(ns.GOLD .. "Marching Orders:|r " .. msg)
end

-- A detail line under a printed one.
function ns.Line(text)
	if sink then
		sink[#sink + 1] = { text }
		return
	end
	DEFAULT_CHAT_FRAME:AddMessage("   " .. text)
end

-- Run fn and return what it would have printed: { { text, isMain } }.
function ns.Capture(fn)
	local outer, mine = sink, {}
	sink = mine
	ns.Safe(fn)
	sink = outer
	return mine
end

------------------------------------------------------------------------
-- Event bus. Game events and internal "MarchingOrders_*" messages share one dispatcher.
------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns:On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		if not event:find("^MarchingOrders_") then
			-- An event this client doesn't have would throw; skip it instead.
			pcall(eventFrame.RegisterEvent, eventFrame, event)
		end
	end
	local list = handlers[event]
	list[#list + 1] = fn
end

------------------------------------------------------------------------
-- Error log: errors are caught, counted and saved to MarchingOrdersCharDB.errors so they can be
-- read from the saved file after logout. Each distinct error is printed once per session.
------------------------------------------------------------------------
local printed = {}
local function Report(err)
	err = tostring(err)
	local trace = debugstack and debugstack(2, 6, 0) or ""
	if ns.char then
		local list = ns.char.errors or {}
		ns.char.errors = list
		for _, e in ipairs(list) do
			if e.msg == err then
				e.count, e.last = e.count + 1, time()
				return err
			end
		end
		list[#list + 1] = { msg = err, trace = trace, count = 1, first = time(), last = time(), version = ns.version }
		while #list > 30 do table.remove(list, 1) end
	end
	if not printed[err] then
		printed[err] = true
		DEFAULT_CHAT_FRAME:AddMessage(ns.GOLD .. "Marching Orders|r: |cffff6666hit a problem and kept going." .. (ns.Tour and ns.db and ns.Tour.Tester() and " It's saved for Claude to fix." or " Settings > Report a problem shows what it was.") .. "|r")
	end
	return err
end
ns.Report = Report

-- Run fn safely; errors go to the log instead of breaking the addon.
-- (Plain Lua 5.1 xpcall takes no arguments, so they travel in a closure.)
function ns.Safe(fn, ...)
	local n, args = select("#", ...), { ... }
	return xpcall(function() return fn(unpack(args, 1, n)) end, Report)
end

-- Wrap a function so every call is protected (for OnUpdate scripts and timers).
function ns.Protect(fn)
	return function(...)
		local ok, a, b, c = ns.Safe(fn, ...)
		if ok then return a, b, c end
	end
end

-- The same for what runs every frame (the arrow, the box, the dots on the map), without a table and a closure made for each call:
-- ns.Safe leaves 264 bytes behind, which is 186 KB a second for three of them at 240 frames. Up to three arguments, as frame scripts get.
function ns.Steady(fn)
	local a, b, c
	local function call() return fn(a, b, c) end
	return function(x, y, z)
		a, b, c = x, y, z
		local ok, r1, r2 = xpcall(call, Report)
		if ok then return r1, r2 end
	end
end

function ns.After(delay, fn)
	C_Timer.After(delay, ns.Protect(fn))
end

-- What the game itself stops (something protected touched in a fight, a call an addon may not make) raises no error: it only fires these
-- two, and nobody saw them. They go to the same log now, so "Report a problem" has them.
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
	ns:On(event, function(who, what)
		if who == addonName then Report("The game stopped a call (" .. (event == "ADDON_ACTION_BLOCKED" and "blocked" or "forbidden") .. "): " .. tostring(what)) end
	end)
end

function ns:Fire(event, ...)
	local list = handlers[event]
	if list then
		for i = 1, #list do
			ns.Safe(list[i], ...)
		end
	end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	ns:Fire(event, ...)
end)

------------------------------------------------------------------------
-- Game-state helpers (all guarded against secret or missing values)
------------------------------------------------------------------------

-- mapID, x, y in 0-1 map coordinates; mapID alone if the position is unavailable.
function ns.GetPlayerMapPos()
	local mapID = C_Map.GetBestMapForUnit("player")
	if not U.AreNumbers(mapID) then
		return nil
	end
	local pos = C_Map.GetPlayerMapPosition(mapID, "player")
	if not pos then
		return mapID
	end
	local x, y = pos:GetXY()
	if not U.AreNumbers(x, y) or (x == 0 and y == 0) then
		return mapID
	end
	return mapID, x, y
end

-- continentID, worldX, worldY (yards) for a map position, or nil.
function ns.MapToWorld(mapID, x, y)
	if not (mapID and x and y and CreateVector2D) then
		return nil
	end
	local ok, continentID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
	if not ok or not U.AreNumbers(continentID) or not worldPos then
		return nil
	end
	local wx, wy = worldPos:GetXY()
	if not U.AreNumbers(wx, wy) then
		return nil
	end
	return continentID, wx, wy
end

-- The other way round: a spot in the world on a map, 0 to 1 across and down (a bit outside when it's off the map), or nil.
local frames = {}
function ns.WorldToMap(mapID, continent, wx, wy)
	local f = frames[mapID]
	if f == nil then
		local c, x0, y0 = ns.MapToWorld(mapID, 0, 0)
		local c1, x1, y1 = ns.MapToWorld(mapID, 1, 1)
		f = c and c == c1 and x0 ~= x1 and y0 ~= y1 and { c = c, x = x0, y = y0, w = x1 - x0, h = y1 - y0 } or false
		if c then frames[mapID] = f end
	end
	if not f or f.c ~= continent then return nil end
	return (wy - f.y) / f.h, (wx - f.x) / f.w
end

-- Are you on Kalimdor? (zone map IDs; the rest of the old world is the Eastern Kingdoms.)
function ns.OnKalimdor()
	local mapID = ns.GetPlayerMapPos()
	return mapID and ((mapID >= 1411 and mapID <= 1414) or (mapID >= 1438 and mapID <= 1452)
		or mapID == 1454 or mapID == 1456 or mapID == 1457) or false
end

function ns.MapName(mapID)
	local info = mapID and C_Map.GetMapInfo(mapID)
	return info and U.SafeString(info.name) or "Unknown"
end

function ns.QuestTitle(questID)
	local title = questID and C_QuestLog.GetTitleForQuestID(questID)
	return U.SafeString(title) or (questID and ("Quest " .. questID)) or "Unknown quest"
end

function ns.PlayerLevel()
	local level = UnitLevel("player")
	return U.AreNumbers(level) and level or 0
end

function ns.QuestDone(questID)
	return questID and C_QuestLog.IsQuestFlaggedCompleted(questID) and true or false
end

function ns.OnQuest(questID)
	return questID and C_QuestLog.IsOnQuest(questID) and true or false
end

function ns.QuestReady(questID)
	return ns.OnQuest(questID) and C_QuestLog.IsComplete(questID) and true or false
end

------------------------------------------------------------------------
-- Startup
------------------------------------------------------------------------
ns:On("ADDON_LOADED", function(loaded)
	if loaded ~= addonName then
		return
	end
	MarchingOrdersDB = U.CopyDefaults(MarchingOrdersDB, ACCOUNT_DEFAULTS)
	MarchingOrdersCharDB = U.CopyDefaults(MarchingOrdersCharDB, CHAR_DEFAULTS)
	ns.db, ns.char = MarchingOrdersDB, MarchingOrdersCharDB
	-- v0.70.1: the game's own map pin on every stop is off for everybody, once (it was on by default and sat on top of the spot). Whoever
	if not ns.db.pin701 then
		ns.db.pin701 = true
		if ns.db.options.mapPin then ns.db.options.mapPin = false else ns.db.pinOff = true end
	end
	-- v0.10.1: the session timer went from on to off by default.
	if (ns.db.schema or 1) < 2 then
		ns.db.options.sessionAlert = false
		ns.db.schema = 2
	end
	if not ns.db.options.sessionAlert then
		ns.char.sessionEnd, ns.char.plan = nil, nil
	end
	ns:Fire("MarchingOrders_Loaded")
end)

ns:On("PLAYER_LOGIN", function()
	ns:Fire("MarchingOrders_Ready")
end)

------------------------------------------------------------------------
-- What's new: one short chat note the first time a new version loads, so you know what to look for.
------------------------------------------------------------------------
ns.WHATS_NEW = {
	["0.71.1"] = {
		all = "Your list now picks up quests down to five levels below you, not seven: the game pays a quest in full down to five below, 80% at six and 60% at seven. A quest already in your log is still finished whatever its level, and \"See it all\" looks as far down as before.",
	},
	["0.71.0"] = {
		all = "Less back and forth. Whatever a town gives for your list, you now pick up the first time you're there: a pick-up used to stand wherever it cost the least, and that was often the second or third time through the same town. What lies between creatures another quest on your list has you kill anyway is on that list too, in one go (powder kegs between the pirates you're sent to kill), as long as nobody there is more than two levels above you. A quest left out as not worth the walk gets a second look when the list is done: if the way there is on it by then, so is the quest. An escort is picked up right before you walk it, not stops earlier. A quest in your log that's nearly done counts as that for its danger, not as if you hadn't started. With \"Record my play\" on, every list is written into your own saved file as it was made, so a problem with one can be traced: it stays on your PC. And a line in the quest box that was cut off (\"Get Ghostmaw's Fang...\") fits now.",
	},
	["0.70.5"] = {
		all = "Fixes from an afternoon of two friends on one list. A stop for an inn or a flight path is behind you the moment you've made the inn your home or learned the path: it could stand in your quest box for minutes. A quest that wants a profession you've dropped is no longer on your list to hand in: the clean-up page has it now, with the reason. \"Somebody isn't here\" asks before it does anything: in a tower or a house the one you're looking for may be a floor above you, so a click takes your list on, and it only goes on by itself after three minutes of looking. And two of you on one list get a new list when only a few far-away things are left, the way one alone does.",
	},
	["0.70.4"] = {
		all = "A line in the quest box that was cut off (\"There's only one...\") fits now.",
	},
	["0.70.3"] = {
		all = "Fixes only. Problems in a window, a tooltip or a button are written down now, and so is anything the game itself stops, so Report a problem has them. Less work every frame for the arrow, the quest box and the map dots. A new Horde Skyborne is no longer sent off Zephras Isle to Mulgore after five stops. The XP an hour on a Night Elf's first lists is what the list really pays. A Sign of Hope pays 4,800 XP, not 2,750. On a game client in another language it says once what works and what doesn't yet.",
	},
	["0.70.2"] = {
		all = "Fixes from one evening of play. A hearthstone, a ship or a dungeon door could empty your quest list: behind the loading screen the quest log reads as empty for a moment, and the list took that for you dropping every quest. Skipping a quest now takes the rest of its line off the list too (you had to skip each part by hand, and the last one stayed on). The clean-up page no longer offers a quest your list made you pick up a moment ago, and it names the zone the quest is in, not the city of the auction house. Long names fit their line in the quest box, and Today counts the same quests as the Quests page.",
	},
	["0.70.1"] = {
		all = "The game's gold map pin is no longer put on every stop: it sat on top of the spot and hid what's under it. Our own badge marks the stop (Settings, \"Map pin\", brings the diamond back). The arrow is drawn new. Where you died is a small mark on the map now, not a badge. And the Night Elf main road is only for a character who starts on it: anybody further along gets the list town by town from where he stands, instead of what's left of the road in five zones.",
	},
	["0.70.0"] = {
		all = "Your quest list is made like a guide now, town by town: it stays in a zone that fits your level, picks up everything a town gives, does all of it out there in one round and hands it in, then goes on to the next town. Left out are only the real exceptions: group and dungeon quests, what's too dangerous or under water, one thing that takes forever, and a long walk for little. It no longer drops a quest for paying a bit less than plain killing, and it never takes more quests than your log holds. The Night Elf main road is made new the same way: about a third fewer zone changes and more quests. New pins on the map and minimap: a gold badge where the arrow points, with what's done there on it, numbered ones for the stops after it. Quit the game once and start it again after this update: there are new files.",
	},
	["0.69.0"] = {
		all = "Your quest list stays put in a fight now, a little see-through, instead of vanishing. The map is easier to read: fewer and smaller dots on the minimap, none on top of you, and on the big map ours sit under the game's own icons instead of over them. Night Elves can try the main road: one fixed way from 1 to 60, zone after zone (Settings, \"Main road\").",
	},
	["0.68.1"] = {
		all = "Long trips: it plans with as many ships in a row as it takes. Theramore to Darnassus is three of them, 25 minutes, not a walk of 48. Very long walks count the real way around the mountains instead of a guess, so Mount Hyjal isn't \"close\" any more.",
	},
	["0.68.0"] = {
		all = "\"Level this\": a new button on every profession. Its page says what to do right now, what it takes and whether buying or gathering is cheaper today, the best things to make for your class and level, and what sells for more than it costs. Alchemy, Blacksmithing and Engineering have a full plan from 1 to 300. Your class page names your next weapon, the Goals page gear worth going for, and point at a green in your bags to see: keep, auction, disenchant or vendor. Open each profession window once, so it knows what you know. Quit the game once and start it again after this update: there are new files.",
	},
	["0.67.1"] = {
		all = "Flowers and crates in the middle of a camp: the arrow takes you to the ones outside it first, the line under the quest says who stands there, and the fights count in your list. Died twice at the same stop? Your list goes on without it by itself, until you're a level up. Nearly dead, the warning names your Healthstone or potion before Fear. The dungeon check only speaks up with three or more of you, not every time you log in with a friend.",
	},
	["0.67.0"] = {
		all = "It knows a lot more now: advice from people who did it on 649 quests, 750 elites and rares and every enemy town. Something too strong for you ahead? A warning across the middle of your screen, with the key that gets you out, and the arrow goes around. Group quests wait until you're enough people or enough levels. The Zone page has the ways in and out, mailboxes, stables and drops that start a quest; the Dungeons page has the bosses, how long it takes and the gear for you. The Horde has all its profession trainers. Quit the game once and start it again after this update: there are new files.",
	},
	["0.66.3"] = {
		all = "The town trip: one button for your mount, your new spells and your professions. It's on the Professions page, with every material it takes: what's in your bags, what's in the bank, what's still to buy. One click searches the auction house by exact name, one takes your materials out of the bank, one buys the thread. Say how far you want each profession and it finds the quickest way through all of it. Your quests go on by themselves afterwards.",
	},
	["0.65.0"] = {
		all = "Fewer trips across the world: a far-off zone has to pay half as much again as staying put before your list sends you there. When only far-off leftovers remain, you get a fresh list instead. Somebody your list wants isn't there? Look around for half a minute and it moves on by itself. Time spent standing still no longer counts as slow questing.",
	},
	["0.64.0"] = {
		all = "The first public beta. Press Start on the Quests page and follow the arrow. Something wrong, missing or odd? Tell me in the comments on CurseForge, best with your class, your level and a screenshot.",
	},
}

-- The update note: the part for everyone once per account, the class part once per character
--.
-- "0.34.1" -> comparable number; nil for anything else ("dev").
local function VersionNumber(v)
	local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.?(%d*)$")
	if not a then return nil end
	return tonumber(a) * 1000000 + tonumber(b) * 1000 + (tonumber(c) or 0)
end
ns.VersionNumber = VersionNumber

-- The notes for versions after `since` up to this one, the two newest, oldest first
-- .
local function NotesSince(since)
	local now, from = VersionNumber(ns.version), VersionNumber(since) or 0
	local list = {}
	for v, note in pairs(ns.WHATS_NEW) do
		local n = VersionNumber(v)
		if n and now and n > from and n <= now then list[#list + 1] = { n = n, v = v, note = note } end
	end
	table.sort(list, function(x, y) return x.n > y.n end)
	while #list > 2 do table.remove(list) end
	table.sort(list, function(x, y) return x.n < y.n end) -- read in order: the bigger release usually came first
	return list
end
ns.NotesSince = NotesSince

function ns.WhatsNew()
	if not ns.db or ns.version == "dev" then return end
	local seen = ns.db.seenVersion
	-- the version the account had before this update, for characters that log in later
	if seen ~= ns.version then ns.db.prevVersion = seen end
	ns.db.seenVersion = ns.version
	local charSeen = ns.char and ns.char.seenVersion
	if ns.char then ns.char.seenVersion = ns.version end
	-- A brand-new install has nothing to compare against; a character with history is an update.
	local history = ns.char and ns.char.levels and next(ns.char.levels)
	if not history and not seen then return end
	-- Not a wall of chat: the notes wait on the Journal's Today page until you've read them.
	local news = {}
	if seen ~= ns.version then
		for _, e in ipairs(NotesSince(seen)) do
			local all = type(e.note) == "table" and e.note.all or (type(e.note) == "string" and e.note) or nil
			if all then news[#news + 1] = { v = e.v, text = all } end
		end
	end
	if charSeen ~= ns.version and history then
		local class = select(2, UnitClass("player"))
		-- a character from before per-character notes counts from the account's version before the update
		for _, e in ipairs(NotesSince(charSeen or ns.db.prevVersion)) do
			if type(e.note) == "table" and e.note[class] then news[#news + 1] = { text = e.note[class] } end
		end
	end
	if #news == 0 then return end
	ns.char.news = news
	if ns.Notify then ns.Notify("Marching Orders " .. ns.version, "What's new is on the Today page. Click to read it.", "Interface\\Icons\\INV_Misc_Note_02", "today") end
end

ns:On("MarchingOrders_Ready", function() ns.After(6, ns.WhatsNew) end)

-- Problems logged by an older version were fixed by the update: keep only this version's.
function ns.PruneErrors()
	local list = ns.char and ns.char.errors
	if not list then return 0 end
	local kept = {}
	for _, e in ipairs(list) do
		if e.version == ns.version then kept[#kept + 1] = e end
	end
	ns.char.errors = #kept > 0 and kept or nil
	return #list - #kept
end
ns:On("MarchingOrders_Ready", function() ns.PruneErrors() end)

ns:On("PLAYER_LOGOUT", function()
	if ns.char then
		ns.char.lastSeen = time()
	end
end)
