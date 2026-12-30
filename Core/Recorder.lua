-- Marching Orders: route recorder. Logs what the player does and where, so real play becomes route data.
local _, ns = ...
local U = ns.Util

local Recorder = {}
ns.Recorder = Recorder

local HEARTHSTONE_SPELL = 8690
local NPC_MEMORY = 20 -- seconds a quest-dialog NPC name stays attached to the next accept/turn-in

local watched = {} -- questID -> { done = {objective flags}, complete = bool }
local turnedIn = {} -- questIDs turned in this session (to tell turn-ins from abandons)
local lastNPC, lastNPCTime
local lastZone

function Recorder.IsActive()
	return ns.char and ns.char.recording.active
end

Recorder.MAX_EVENTS = 3000 -- about 25 levels of play; level history lives apart (char.levels)

function Recorder.Count()
	return ns.char and #ns.char.recording.events or 0
end

local function Log(kind, fields)
	if not Recorder.IsActive() then
		return
	end
	local mapID, x, y = ns.GetPlayerMapPos()
	local e = fields or {}
	e.k, e.t, e.l = kind, time(), ns.PlayerLevel()
	e.m = mapID
	if x then
		e.x, e.y = U.Round(x, 4), U.Round(y, 4)
	end
	local events = ns.char.recording.events
	events[#events + 1] = e
	-- Keep the saved file small: past MAX_EVENTS, the oldest 500 go (in one go, not one by one).
	if #events > Recorder.MAX_EVENTS then
		local keep = {}
		for i = 501, #events do keep[#keep + 1] = events[i] end
		ns.char.recording.events = keep
	end
	ns:Fire("MarchingOrders_Recorded", e)
end

local function RecentNPC()
	if lastNPC and GetTime() - lastNPCTime <= NPC_MEMORY then
		return lastNPC
	end
end

local function CaptureNPC()
	local name = U.SafeString(UnitName("questnpc")) or U.SafeString(UnitName("npc"))
	if name then
		lastNPC, lastNPCTime = name, GetTime()
	end
end

-- Objective state for a quest: list of finished flags, plus overall completion.
local function Snapshot(questID)
	local done = {}
	local objectives = C_QuestLog.GetQuestObjectives(questID)
	if objectives then
		for i, obj in ipairs(objectives) do
			done[i] = obj.finished and true or false
		end
	end
	return { done = done, complete = ns.QuestReady(questID) }
end

local function ScanQuestLog()
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and info.questID and info.questID > 0 then
			if not watched[info.questID] then
				watched[info.questID] = Snapshot(info.questID)
			end
		end
	end
end

-- Compare each watched quest to its last snapshot and log newly finished objectives.
local function CheckProgress()
	ScanQuestLog() -- picks up quests already in the log at login, which loads after PLAYER_LOGIN
	for questID, prev in pairs(watched) do
		if ns.OnQuest(questID) then
			local objectives = C_QuestLog.GetQuestObjectives(questID)
			if objectives then
				for i, obj in ipairs(objectives) do
					if obj.finished and not prev.done[i] then
						prev.done[i] = true
						Log("O", { q = questID, n = U.SafeString(obj.text) or ("Objective " .. i), v = i })
					end
				end
			end
			if not prev.complete and ns.QuestReady(questID) then
				prev.complete = true
				Log("C", { q = questID, n = ns.QuestTitle(questID) })
			end
		end
	end
end

local progressPending = false
local function QueueProgressCheck()
	if progressPending then
		return
	end
	progressPending = true
	ns.After(0.3, function()
		progressPending = false
		CheckProgress()
		ns:Fire("MarchingOrders_QuestsChanged")
	end)
end

------------------------------------------------------------------------
-- Public: manual entries and export
------------------------------------------------------------------------
function Recorder.SetActive(on)
	ns.char.recording.active = on and true or false
	if on then
		Log("S", { n = "Recording resumed" })
	end
	ns:Fire("MarchingOrders_Changed")
end

function Recorder.Note(text)
	Log("N", { n = text })
end

function Recorder.Point(text)
	Log("P", { n = text })
end

function Recorder.Clear()
	ns.char.recording.events = {}
	ns:Fire("MarchingOrders_Changed")
end

local function Pct(v)
	return v and string.format("%.1f", v * 100) or ""
end

-- Text block for copying out of the game. Optional level range filters events.
function Recorder.Export(minLevel, maxLevel)
	local name, realm = UnitFullName("player")
	local _, race = UnitRace("player")
	local _, class = UnitClass("player")
	local lines = {
		string.format("MARCHINGORDERS v1;char=%s-%s;race=%s;class=%s;level=%d;date=%s",
			U.Clean(U.SafeString(name) or "?"), U.Clean(U.SafeString(realm) or GetRealmName() or "?"),
			U.Clean(U.SafeString(race) or "?"), U.Clean(U.SafeString(class) or "?"),
			ns.PlayerLevel(), date("%Y-%m-%d")),
	}
	for _, e in ipairs(ns.char.recording.events) do
		if (not minLevel or e.l >= minLevel) and (not maxLevel or e.l <= maxLevel) then
			lines[#lines + 1] = table.concat({
				e.k, e.t, e.q or "", U.Clean(e.n), e.m or "", Pct(e.x), Pct(e.y), e.l or "", e.v or "",
			}, ";")
		end
	end
	return table.concat(lines, "\n"), #lines - 1
end

------------------------------------------------------------------------
-- Game events
------------------------------------------------------------------------
for _, ev in ipairs({ "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING", "GOSSIP_SHOW" }) do
	ns:On(ev, CaptureNPC)
end

ns:On("QUEST_ACCEPTED", function(questID)
	watched[questID] = Snapshot(questID)
	Log("A", { q = questID, n = ns.QuestTitle(questID), v = RecentNPC() })
	ns:Fire("MarchingOrders_QuestsChanged")
end)

ns:On("QUEST_TURNED_IN", function(questID, xpReward)
	turnedIn[questID] = true
	watched[questID] = nil
	Log("T", { q = questID, n = ns.QuestTitle(questID), v = U.AreNumbers(xpReward) and xpReward or nil })
	ns:Fire("MarchingOrders_QuestsChanged")
end)

ns:On("QUEST_REMOVED", function(questID)
	-- Turn-in events can arrive just after removal; wait before calling it an abandon.
	ns.After(1, function()
		if watched[questID] and not turnedIn[questID] and not ns.QuestDone(questID) and not ns.OnQuest(questID) then
			watched[questID] = nil
			Log("X", { q = questID, n = ns.QuestTitle(questID) })
			ns:Fire("MarchingOrders_Abandoned", questID)
			ns:Fire("MarchingOrders_QuestsChanged")
		end
	end)
end)

ns:On("QUEST_LOG_UPDATE", QueueProgressCheck)
ns:On("UNIT_QUEST_LOG_CHANGED", function(unit)
	if unit == "player" then
		QueueProgressCheck()
	end
end)

ns:On("PLAYER_LEVEL_UP", function(level)
	Log("L", { n = "Reached level " .. tostring(level), v = U.AreNumbers(level) and level or nil })
end)

ns:On("ZONE_CHANGED_NEW_AREA", function()
	local zone = U.SafeString(GetRealZoneText())
	if zone and zone ~= lastZone then
		lastZone = zone
		Log("Z", { n = zone })
	end
end)

ns:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
	if unit == "player" and U.AreNumbers(spellID) and spellID == HEARTHSTONE_SPELL then
		Log("H", { n = U.SafeString(GetBindLocation()) })
		ns:Fire("MarchingOrders_Hearth")
	end
end)

ns:On("TRAINER_SHOW", function()
	Log("R", { n = U.SafeString(UnitName("npc")) })
end)

local function CheckBind()
	local bind = U.SafeString(GetBindLocation())
	if bind and ns.char.bind ~= bind then
		if ns.char.bind then
			Log("B", { n = bind })
			ns:Fire("MarchingOrders_Bind")
			-- (you're standing in front of the innkeeper: that's the place, also in a town without a flight master)
			local m, x, y = ns.GetPlayerMapPos()
			ns.char.bindAt = m and x and { name = bind, m = m, x = x, y = y } or nil
		end
		ns.char.bind = bind
	end
end
ns:On("GOSSIP_CLOSED", function()
	ns.After(0.5, CheckBind)
end)

ns:On("MarchingOrders_Ready", function()
	lastZone = U.SafeString(GetRealZoneText())
	CheckBind()
	ScanQuestLog()
	-- Wait for the zone map to settle so the session start has a real position.
	ns.After(3, function()
		Log("S", { n = "Session start" })
	end)
	if type(TakeTaxiNode) == "function" then
		hooksecurefunc("TakeTaxiNode", ns.Protect(function(slot)
			Log("F", { n = TaxiNodeName and U.SafeString(TaxiNodeName(slot)) or nil })
			ns:Fire("MarchingOrders_Flight", slot)
		end))
	end
end)

------------------------------------------------------------------------
-- The record of lists
------------------------------------------------------------------------
-- Every list as it was made, and every stop that left one for another reason than being done. For the review.

-- One line each in the character's own saved file, the last KEEP of
-- them, and only while "Record my play" is on. Nothing leaves the PC.
--   time|L|level|map|x|y|how|why|quests|minutes|xp|rested|log|stops|left|near
--       how: new, hold (a list remade around the stop you're on), shared (the lead's), trip.  why: what set it off, when known
--       stops: g95122 pick up, d do, h hand in, r run, b buy, t:inn a town stop; a "/" before a way of three minutes and more;
--              a "+" behind a quest that's only on it in company (Core/Loop.lua, In company)
--       left: what you hold that isn't on it, id=why.  near: what the people around you give that isn't on it, id=why
--   time|R|level|what|quest|why      a stop gone: click (skipped by hand), absent (its giver wasn't found), mate (one of the others left it
--                                    out), dropped (it's not in your log any more)
local LL = {}
ns.ListLog = LL

local KEEP = 150
local LETTER = { get = "g", ["do"] = "d", hand = "h", run = "r", buy = "b" }
local LONG = 180

function LL.On() return ns.char and ns.Recorder and ns.Recorder.IsActive() and true or false end

local function Add(line)
	local log = ns.char.listLog or {}
	ns.char.listLog = log
	log[#log + 1] = line
	if #log > KEEP + 30 then -- (in one go, not one by one)
		local keep = {}
		for i = #log - KEEP + 1, #log do keep[#keep + 1] = log[i] end
		ns.char.listLog = keep
	end
end

local function Pairs(list, id, why)
	local out = {}
	for _, l in ipairs(list or {}) do
		local q = id(l)
		if q then out[#out + 1] = q .. "=" .. tostring(why(l) or "?"):gsub("[|,=]", " ") end
	end
	return table.concat(out, ",")
end

-- A list was made (Core/Loop.lua, New).
function LL.Made(p)
	if not (LL.On() and p and p.stops) then return end
	local m, x, y = ns.GetPlayerMapPos()
	local stops = {}
	for _, s in ipairs(p.stops) do
		local id = s.q and s.q.id or 0
		local what = s.kind == "town" and ("t:" .. tostring(s.work and s.work.errand and s.work.errand.key or "?")) or (LETTER[s.kind] or "?") .. id
		if s.work and s.work.rides and s.kind == "do" then what = what .. "+" end
		stops[#stops + 1] = ((s.travel or 0) >= LONG and "/" or "") .. what
	end
	local rested = GetXPExhaustion and GetXPExhaustion()
	Add(table.concat({ time(), "L", ns.PlayerLevel(), m or 0, x and math.floor(x * 10000 + 0.5) or 0, y and math.floor(y * 10000 + 0.5) or 0,
		tostring(p.how or "new"), tostring(p.because or ""):gsub("|", " "), p.quests or 0, math.floor((p.seconds or 0) / 60), math.floor((p.xp or 0) + (p.kills or 0)),
		ns.Util.AreNumbers(rested) and rested or 0, p.here and p.here.log or 0, table.concat(stops, ","),
		Pairs(p.left, function(l) return l.q and l.q.id end, function(l) return l.why end),
		Pairs(p.near, function(l) return l[1] end, function(l) return l[2] end) }, "|"))
end

-- A stop left the list unfinished.
function LL.Gone(what, id, why)
	if not LL.On() then return end
	Add(table.concat({ time(), "R", ns.PlayerLevel(), tostring(what or "?"), tonumber(id) or 0, tostring(why or "?") }, "|"))
end

-- The lines since `since`, as { t, kind, fields = { ... } }, the latest last (tools and tests).
function LL.Read(since)
	local out = {}
	for _, line in ipairs(ns.char and ns.char.listLog or {}) do
		local f = {}
		for part in (line .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
		local t = tonumber(f[1])
		if t and t >= (since or 0) then out[#out + 1] = { t = t, kind = f[2], fields = f, line = line } end
	end
	return out
end
