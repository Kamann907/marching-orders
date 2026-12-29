-- Marching Orders: quick group. Quests nobody
-- should start alone are left out of a loop for one. This says which of them are worth company: how many people, how many
-- minutes, what it pays, and which of your other quests are right there. One click types the message into your chat line; you
-- press Enter yourself. When somebody joins, the loop is planned again with the two or three of you.
local _, ns = ...
local U = ns.Util

local Quick = {}
ns.Quick = Quick

local CLOSE = 260 -- yards: "right there"
local function Num(v) return U.AreNumbers(v) and v or nil end

-- How many it takes: what the game says, else by level. An elite a bit below you is fine for two.
local function People(q)
	local ok, n = pcall(C_QuestLog and C_QuestLog.GetSuggestedGroupSize or error, q.id)
	n = ok and Num(n) or 0
	if n >= 2 then return math.min(5, n) end
	local above = q.level - ns.PlayerLevel()
	return above <= -1 and 2 or above <= 2 and 3 or 4
end

-- Where it happens: the first spot of its first part, else the one who gives it.
local function Spot(q)
	for _, part in ipairs(q.parts) do if part.spots[1] then return part.spots[1], part.mob or part.kind == "k" and part.name or nil end end
	return q.giver or q.taker
end

-- { { q, xp, people, minutes, spot, mob, held, near = { q }, yards } }, the best XP for the time first. Kept for ten seconds.
local list, listAt
function Quick.List()
	if list and GetTime() - listAt < 10 and GetTime() >= listAt then return list end
	list, listAt = {}, GetTime()
	if not ns.QuestLines or ns.PlayerLevel() >= 60 then return list end
	local level, seen, open = ns.PlayerLevel(), {}, {}
	local held = ns.Loop.LogIDs()
	for _, id in ipairs(held) do
		local q = not ns.QuestReady(id) and ns.Quests.Get(id)
		if q then open[#open + 1] = q end
	end
	local size = ns.Loop.Group()
	local function Look(q, mine)
		if seen[q.id] or not q.elite or q.dungeon or q.level > level + 4 or q.level < level - 4 then return end
		seen[q.id] = true
		local people = People(q)
		local at, mob = Spot(q)
		if people <= size or not at then return end
		local seconds = ns.Loop.Estimate(q, people)
		if not seconds then return end
		local e = { q = q, xp = ns.Quests.XP(q.id), people = people, spot = at, mob = mob, held = mine, near = {} }
		local c, x, y = ns.MapToWorld(at.m, at.x, at.y)
		for _, o in ipairs(open) do
			local s = o ~= q and Spot(o)
			if s and s.m == at.m and #o.parts > 0 then
				local c2, x2, y2 = ns.MapToWorld(s.m, s.x, s.y)
				if c and c == c2 and U.Distance(x, y, x2, y2) <= CLOSE then e.near[#e.near + 1] = o end
			end
		end
		local pc, px, py = ns.MapToWorld(ns.GetPlayerMapPos())
		e.yards = c and pc == c and px and U.Distance(px, py, x, y) or nil
		e.minutes = math.max(3, math.floor(seconds / 60 + 0.5))
		e.score = (e.xp + 0.3 * #e.near * e.xp) / (e.minutes + 6) * (mine and 1.5 or 1) * (e.yards and e.yards < 1500 and 1.3 or 1)
		list[#list + 1] = e
	end
	for _, id in ipairs(held) do
		local q = not ns.QuestReady(id) and ns.Quests.Get(id)
		if q then Look(q, true) end
	end
	local maps = {}
	local p = ns.Loop.Plan()
	if p then maps[p.zone] = true end
	local here = ns.GetPlayerMapPos()
	if here then maps[here] = true end
	for m in pairs(maps) do
		for _, id in ipairs(ns.Quests.ByMap()[m] or {}) do
			local q = ns.Quests.Get(id)
			if q and q.elite and ns.Quests.Can(id) then Look(q, false) end
		end
	end
	table.sort(list, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.q.id < b.q.id end)
	return list
end

-- The chat channel people around you read: the zone's General, when the quest is in this zone; else the one for finding groups.
local function Channel(mapID)
	local all = GetChannelList and { GetChannelList() } or {}
	local general, finder
	for i = 1, #all - 1 do
		local id, name = Num(all[i]), U.SafeString(all[i + 1])
		if id and name and id > 0 and id < 20 then
			if not general and name:find("^General") then general = id end
			if not finder and name:gsub("%s", ""):lower():find("^lookingforgroup") then finder = id end
		end
	end
	if mapID == ns.GetPlayerMapPos() then return general or finder end
	return finder or general
end

-- "LF2M Colonel Kurzen (elite, level 40), Stranglethorn Vale"
function Quick.Message(e)
	local need = math.max(1, e.people - ns.Loop.Group())
	return string.format("LF%dM %s (elite, level %d), %s", need, e.q.name, e.q.level, ns.MapName(e.spot.m))
end

-- Type it into the chat line. The player sends it.
function Quick.Ask(e)
	local open = ChatFrameUtil and ChatFrameUtil.OpenChat or ChatFrame_OpenChat
	if not open then return ns.Notify("Say it in chat", Quick.Message(e), "Interface\\Icons\\INV_Misc_GroupNeedMore", "quests") end
	local channel = Channel(e.spot.m)
	return pcall(open, (channel and "/" .. channel .. " " or "/s ") .. Quick.Message(e))
end

-- You come close to one that's in your log: a card, once a day for each quest.
local function Pass()
	if not (ns.db and ns.db.options.scout ~= false and ns.Loop.On()) or (InCombatLockdown and InCombatLockdown()) or (UnitOnTaxi and UnitOnTaxi("player")) or ns.Party.Shared() then return end
	ns.char.quickSaid = ns.char.quickSaid or {}
	for _, e in ipairs(Quick.List()) do
		local last = ns.char.quickSaid[e.q.id]
		if e.held and e.yards and e.yards <= 330 and not (last and time() - last < 72000) then
			ns.char.quickSaid[e.q.id] = time()
			return ns.Notify((e.mob or e.q.name) .. " is close", string.format("%s: %s XP, about %d minutes for %d of you. Click to ask for company in chat.", e.q.name, U.Commas(e.xp), e.minutes, e.people),
				"Interface\\Icons\\INV_Misc_GroupNeedMore", "quests", function() Quick.Ask(e) end)
		end
	end
end
Quick.Pass = Pass

ns:On("MarchingOrders_Ready", function() C_Timer.NewTicker(7, ns.Protect(Pass)) end)
ns:On("MarchingOrders_QuestsChanged", function() list = nil end)
