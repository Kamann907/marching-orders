-- Marching Orders: session pace (time, XP/hr, time to level, rested XP) and the welcome-back recap.
local _, ns = ...
local U = ns.Util

local Session = {}
ns.Session = Session

local startTime, gained, lastXP, lastMax, lastLevel
local warned -- session timer state lives in ns.char.sessionEnd (epoch seconds), so /reload keeps it
local WARN_MINUTES = 10

local function ReadXP()
	local xp, maxXP = UnitXP("player"), UnitXPMax("player")
	if U.AreNumbers(xp, maxXP) then
		return xp, maxXP
	end
end

function Session.Start()
	startTime, gained = GetTime(), 0
	lastXP, lastMax = ReadXP()
	lastLevel = ns.PlayerLevel()
end

function Session.Stats()
	if not startTime then
		return nil
	end
	local s = { elapsed = GetTime() - startTime, gained = gained }
	if s.elapsed >= 120 and gained > 0 then
		s.xpPerHour = gained / s.elapsed * 3600
	end
	local xp, maxXP = ReadXP()
	if xp and maxXP > 0 then
		s.toLevel = maxXP - xp
		-- Only from a real sample: at least 2% of a level gained, and nothing past 12 hours
-- .
		if s.xpPerHour and gained >= maxXP * 0.02 then
			local eta = s.toLevel / s.xpPerHour * 3600
			if eta <= 12 * 3600 then s.timeToLevel = eta end
		end
		local loop = ns.Loop and ns.Loop.LevelIn() -- on a loop its stops know better than the hours before it
		if loop then s.timeToLevel, s.byLoop = loop, true end
	end
	local rested = GetXPExhaustion()
	if U.AreNumbers(rested) and rested > 0 then
		s.rested = rested
	end
	return s
end

function Session.Summary()
	local s = Session.Stats()
	if not s then
		return ""
	end
	-- Time to the next level: measured from your pace once there's enough of it,
	-- otherwise estimated from the quests ahead on the route.
	local nextLevel = ns.PlayerLevel() + 1
	local parts = {}
	local eta = s.timeToLevel
	local estimated = false
	if not eta and ns.Planner then
		eta, estimated = ns.Planner.TimeToLevel(), true
	end
	if eta then
		parts[1] = string.format("|cffffd100Level %d in %s%s|r", nextLevel, estimated and "about " or "~",
			U.FormatDuration(eta))
	elseif s.toLevel then
		parts[1] = string.format("%s XP to level %d", U.FormatNumber(s.toLevel), nextLevel)
	end
	if s.xpPerHour then
		parts[#parts + 1] = U.FormatNumber(s.xpPerHour) .. " XP/hr"
	end
	if s.rested then
		parts[#parts + 1] = U.FormatNumber(s.rested) .. " rested"
	end
	if ns.Helpers and ns.Helpers.TrainerDue() then
		parts[#parts + 1] = "|cff66ccffnew spells at trainer|r"
	end
	local left = Session.TimeLeft()
	if left then -- only if someone started a timer with /mo session
		table.insert(parts, 1, left > 0 and (U.FormatDuration(left) .. " left") or "|cffff6666time's up|r")
	end
	return table.concat(parts, "  |cff666666·|r  ")
end

------------------------------------------------------------------------
-- Session timer, nearest inn, rested forecast
------------------------------------------------------------------------
function Session.TimeLeft()
	local ends = ns.char and ns.char.sessionEnd
	return ends and math.max(0, ends - time()) or nil
end

-- Nearest inn your faction can use, on your continent: { name, mapID, x, y, yards } or nil.
function Session.NearestInn()
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy = ns.MapToWorld(pMap, px, py)
	if not pc then
		return nil
	end
	local faction = (UnitFactionGroup("player") or ""):sub(1, 1)
	local list = {}
	for _, inn in ipairs(ns.Inns or {}) do
		if inn[5]:find(faction, 1, true) then
			local c, wx, wy = ns.MapToWorld(inn[1], inn[2], inn[3])
			if c == pc then
				list[#list + 1] = { name = inn[4], mapID = inn[1], x = inn[2], y = inn[3], yards = U.Distance(pwx, pwy, wx, wy) }
			end
		end
	end
	return ns.Helpers.Quickest(list)
end

-- Rested XP after logging out for `hours` (in an inn, or out in the world at a quarter rate).
-- Rested builds 5% of a level per 8 hours in an inn, up to 1.5 levels.
function Session.RestedAfter(hours, inInn)
	local _, maxXP = ReadXP()
	local rested = GetXPExhaustion()
	rested = U.AreNumbers(rested) and rested or 0
	if not maxXP or maxXP <= 0 then
		return nil
	end
	local rate = maxXP * 0.05 / 8 * (inInn and 1 or 0.25)
	return math.min(rested + rate * hours, maxXP * 1.5), maxXP
end

local function InnLine()
	local inn = Session.NearestInn()
	if not inn then
		return nil
	end
	return string.format("Nearest inn: %s, %s (%s). Marching Orders menu > Point the arrow to > The nearest inn.",
		inn.name, ns.MapName(inn.mapID), U.FormatDistance(inn.yards))
end

local function RestedLine()
	local inn, maxXP = Session.RestedAfter(16, true)
	local out = Session.RestedAfter(16, false)
	if not inn then
		return nil
	end
	return string.format("Log out in an inn and by this time tomorrow you'll have %s rested XP (%d%% of a level), vs %s out here.",
		U.FormatNumber(inn), math.floor(inn / maxXP * 100 + 0.5), U.FormatNumber(out))
end

local function Alert(msg)
	ns.Print(msg)
	if UIErrorsFrame then
		UIErrorsFrame:AddMessage("Marching Orders: " .. msg, 1, 0.82, 0.3)
	end
	if PlaySound and SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 then
		pcall(PlaySound, SOUNDKIT.ALARM_CLOCK_WARNING_3)
	end
end

function Session.CheckTimer()
	local left = Session.TimeLeft()
	if not left then
		return
	end
	if left <= 0 and warned ~= "up" then
		warned = "up"
		Alert("Time's up. Good place to stop.")
		local inn, rested = InnLine(), RestedLine()
		if inn then ns.Print(inn) end
		if rested then ns.Print(rested) end
	elseif left > 0 and left <= WARN_MINUTES * 60 and not warned then
		warned = "soon"
		Alert(WARN_MINUTES .. " minutes left. Finish up nearby and head to an inn.")
		local plan, steps = ns.char.plan, ns.Route.Steps()
		if plan and not plan.reached and steps and steps[plan.stopIndex] then
			ns.Print("Planned stop: %s", ns.Route.Describe(steps[plan.stopIndex]))
		end
		local line = InnLine()
		if line then
			ns.Print(line)
		end
	end
end

function Session.StartTimer(minutes)
	ns.char.sessionEnd, warned = time() + minutes * 60, nil
	if minutes * 60 <= WARN_MINUTES * 60 then
		warned = "soon"
	end
	ns:Fire("MarchingOrders_Changed")
end

-- A short session: 15-minute timer and its own plan.
function Session.Quick()
	Session.StartTimer(15)
	ns.Print("Quick session: 15 minutes.")
	ns.Planner.Report(15)
end

function Session.StopTimer()
	ns.char.sessionEnd, warned = nil, nil
	ns:Fire("MarchingOrders_Changed")
end

ns:On("PLAYER_XP_UPDATE", function(unit)
	if unit ~= "player" or not startTime then
		return
	end
	local xp, maxXP = ReadXP()
	if not xp then
		return
	end
	local level = ns.PlayerLevel()
	if lastXP and level == lastLevel and xp < lastXP then return end -- (a loading screen says 0 for a moment)
	if lastXP then
		if level > lastLevel then
			gained = gained + (lastMax - lastXP) + xp
		elseif xp > lastXP then
			gained = gained + (xp - lastXP)
		end
	end
	lastXP, lastMax, lastLevel = xp, maxXP, level
	ns:Fire("MarchingOrders_Changed")
end)

-- Quests in your log that are ready to hand in.
function Session.QuestsReady()
	local n = 0
	local QL = C_QuestLog
	if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return 0 end
	local ok, entries = pcall(QL.GetNumQuestLogEntries)
	for i = 1, (ok and U.AreNumbers(entries)) and entries or 0 do
		local okI, info = pcall(QL.GetInfo, i)
		if okI and info and not info.isHeader and info.questID and ns.QuestReady(info.questID) then
			n = n + 1
		end
	end
	return n
end

-- One line on where things stand: level, rested, quests to hand in, trainer, talent, pet.
function Session.StatusLine()
	local parts = {}
	local xp, maxXP = ReadXP()
	if xp and maxXP > 0 then
		parts[#parts + 1] = string.format("Level %d, %d%% in", ns.PlayerLevel(), math.floor(xp / maxXP * 100))
		local rested = GetXPExhaustion()
		if U.AreNumbers(rested) and rested > 0 then
			parts[#parts + 1] = string.format("%d%% of a level rested", math.floor(rested / maxXP * 100))
		end
	end
	local ready = Session.QuestsReady()
	if ready > 0 then
		parts[#parts + 1] = ready .. (ready == 1 and " quest" or " quests") .. " ready to hand in"
	end
	-- Same count as the bar's "Trainer N": optional utility spells (tracking, Beast Lore) apart.
	local due, optional = {}, {}
	if ns.Helpers and ns.Helpers.TrainableSplit then due, optional = ns.Helpers.TrainableSplit(ns.PlayerLevel()) end
	if #due > 0 then
		parts[#parts + 1] = #due .. (#due == 1 and " spell" or " spells") .. " to train"
			.. (#optional > 0 and string.format(" (plus %d optional)", #optional) or "")
	end
	local talent = ns.Talents and ns.Talents.Line()
	if talent then
		parts[#parts + 1] = (talent:find("to spend$") and "Talent: " or "Talent point for ") .. talent
	end
	return #parts > 0 and (table.concat(parts, ". ") .. ".") or ""
end

-- What the session that's ending did: saved at logout, told at the next login.
local sessionStart
local seenLevel, seenMoney -- the last good readings (logout reports 0 money and the old level)
local function Track()
	local level = ns.PlayerLevel()
	if level and level > 0 then seenLevel = math.max(seenLevel or 0, level) end
	local money = GetMoney and GetMoney()
	if U.AreNumbers(money) and (money > 0 or not seenMoney) then seenMoney = money end
end
Session.Track = Track
ns:On("PLAYER_MONEY", Track)
ns:On("PLAYER_LEVEL_UP", function(level)
	if U.AreNumbers(level) then seenLevel = math.max(seenLevel or 0, level) end
end)

local function Snapshot()
	Track()
	return { t = time(), level = seenLevel or ns.PlayerLevel(), money = seenMoney or 0,
		deaths = #(ns.char.deaths or {}), quests = 0 }
end

function Session.Close()
	if not sessionStart then return end
	-- Don't Track() here: at logout the game can report 0 money and the old level.
	local now = { t = time(), level = seenLevel or sessionStart.level, money = seenMoney or sessionStart.money,
		deaths = #(ns.char.deaths or {}) }
	local quests = 0
	for _, l in pairs(ns.char.levels or {}) do
		quests = quests + (l.q or 0)
	end
	local s = { t = now.t, minutes = math.floor((now.t - sessionStart.t) / 60), from = sessionStart.level, to = now.level,
		money = now.money - sessionStart.money, deaths = math.max(0, now.deaths - sessionStart.deaths),
		quests = math.max(0, quests - (sessionStart.questTotal or 0)) }
	if ns.Insight then
		local src = ns.Insight.Sources()
		if src.total > 0 then s.xpQuest, s.xpKill, s.xpTotal = src.quest, src.kill, src.total end
	end
	if s.minutes >= 10 then
		ns.char.lastSession = s
	end
	return s
end

function Session.LastLine()
	local s = ns.char.lastSession
	if not s then return nil end
	local parts = { U.FormatDuration(s.minutes * 60) }
	parts[#parts + 1] = s.to > s.from and string.format("level %d to %d", s.from, s.to) or ("level " .. s.to)
	if s.quests > 0 then parts[#parts + 1] = s.quests .. (s.quests == 1 and " quest" or " quests") end
	parts[#parts + 1] = s.deaths .. (s.deaths == 1 and " death" or " deaths")
	-- Where the XP came from, once there was real XP to split
-- .
	local maxXP = UnitXPMax and tonumber(UnitXPMax("player")) or 0
	if s.xpTotal and s.xpTotal > 0 and s.xpTotal >= math.max(500, maxXP * 0.02) then
		local function Pct(v) return math.floor((v or 0) / s.xpTotal * 100 + 0.5) end
		local other = s.xpTotal - (s.xpQuest or 0) - (s.xpKill or 0)
		parts[#parts + 1] = string.format("XP %d%% quests, %d%% kills%s", Pct(s.xpQuest), Pct(s.xpKill),
			Pct(other) >= 10 and string.format(", %d%% other", Pct(other)) or "")
	end
	if s.money ~= 0 and ns.Helpers then
		parts[#parts + 1] = (s.money > 0 and "+" or "-") .. ns.Helpers.Money(math.abs(s.money))
	end
	return "Last session: " .. table.concat(parts, ", ") .. "."
end

ns:On("PLAYER_LOGOUT", function() Session.Close() end)

-- After 4+ hours away, say where things stand and where the player left off.
local function WelcomeBack()
	local last = ns.char.lastSeen
	if not last or time() - last < 4 * 3600 then
		return
	end
	local away = time() - last
	local days = math.floor(away / 86400)
	-- Two lines at most: where you left off, and where things stand. (The zone's level range is in the
	-- bar's tooltip.)
	local lastLine = Session.LastLine()
	ns.Print("Welcome back (%s away).%s",
		days >= 1 and (days .. (days == 1 and " day" or " days")) or U.FormatDuration(away),
		lastLine and (" " .. lastLine) or "")
	local status = Session.StatusLine()
	if status ~= "" then
		ns.Print(status)
	end
	local step = not ns.HelperMode() and ns.Route.Current()
	if step then
		ns.Print("Next: %s", ns.Route.Describe(step))
		for _, later in ipairs(ns.Route.Upcoming(2)) do
			ns.Print("Then: %s", ns.Route.Describe(later))
		end
	end
end

ns:On("MarchingOrders_Ready", function()
	Session.Start()
	sessionStart = Snapshot()
	local questTotal = 0
	for _, l in pairs(ns.char.levels or {}) do questTotal = questTotal + (l.q or 0) end
	sessionStart.questTotal = questTotal
	-- New play session: start the timer. A /reload or quick relog keeps the running one.
	local ends = ns.char.sessionEnd
	if ends and ends > time() then
		warned = ends - time() <= WARN_MINUTES * 60 and "soon" or nil
	elseif ns.db.options.sessionAlert then
		Session.StartTimer(ns.db.options.sessionMinutes or 45)
	else
		ns.char.sessionEnd = nil
	end
	ns.After(6, WelcomeBack)
	C_Timer.NewTicker(5, ns.Protect(Session.CheckTimer))
	C_Timer.NewTicker(30, ns.Protect(Track))
end)
