-- Marching Orders: cleaning out your quest log
-- . Every quest you hold gets a yes or a no, with the reason next to it. What's ticked
-- goes in one press, after you've seen the list, and stays out of your loops. Then the quest items no quest of yours wants any more: one
-- press each, that's the game's own rule for throwing something away. Nothing in here ever goes by itself.
local _, ns = ...
local U = ns.Util

local C = {}
ns.Cleanup = C

C.MAX = 40 -- quests a log holds on Forever
local POOR = 0.5 -- pays less than half of what plain killing would, its share of the way there counted
local AHEAD = 4 -- levels of your road to 60 that count as "soon"
local FAR_BELOW = 8 -- levels under you: a quest pays half
local TAKEN = 2 -- levels a quest stays "still to do" after a list made you pick it up
C.GONE = 99 -- (in loopSkips, where a skipped quest has the level you skipped it at: this one doesn't come back by itself)

local function Num(v) return U.AreNumbers(v) and v or nil end

------------------------------------------------------------------------
-- What's in the log
------------------------------------------------------------------------
-- "4 of 12", or "1 of 3 parts" for a quest that wants several things. nil when nothing is done yet.
local function Progress(id)
	local get = C_QuestLog and C_QuestLog.GetQuestObjectives
	local ok, list = pcall(get or error, id)
	if not ok or type(list) ~= "table" or #list == 0 then return nil end
	if #list == 1 then
		local have, need = Num(list[1].numFulfilled) or 0, Num(list[1].numRequired) or 0
		return have > 0 and need > 1 and string.format("%d of %d", have, need) or nil
	end
	local done, some = 0, false
	for _, o in ipairs(list) do
		if o.finished == true then done = done + 1 end
		some = some or (Num(o.numFulfilled) or 0) > 0
	end
	return (done > 0 or some) and string.format("%d of %d parts", done, #list) or nil
end

local function Log()
	local out, Q = {}, C_QuestLog
	if not (Q and Q.GetNumQuestLogEntries and Q.GetInfo) then return out end
	for i = 1, Num(Q.GetNumQuestLogEntries()) or 0 do
		local ok, info = pcall(Q.GetInfo, i)
		if ok and type(info) == "table" and not info.isHeader and not info.isHidden and Num(info.questID) and info.questID > 0 then
			out[#out + 1] = { id = info.questID, name = U.SafeString(info.title) or ns.QuestTitle(info.questID) or "A quest", level = Num(info.level) or 0 }
		end
	end
	return out
end
function C.Count() return #Log() end

-- The game's own "abandon this quest?" window is up, or its quest log: choosing another quest would switch it under your hands.
local function Busy()
	if StaticPopup_Visible and (StaticPopup_Visible("ABANDON_QUEST") or StaticPopup_Visible("ABANDON_QUEST_WITH_ITEMS")) then return true end
	for _, name in ipairs({ "QuestMapFrame", "QuestLogFrame", "QuestFrame", "WorldMapFrame" }) do
		local f = _G[name]
		if type(f) == "table" and f.IsVisible and f:IsVisible() then return true end
	end
	return false
end

local stamp, with = 0, {} -- your bags have changed since; [id] = { stamp, { names } }
-- What goes with a quest when you drop it, by the game's own list: { "Mirefin Head", ... }.
local function With(id)
	local w = with[id]
	if w and w[1] == stamp then return w[2] end
	local Q, out = C_QuestLog, {}
	if not (Q and Q.SetSelectedQuest and Q.SetAbandonQuest and Q.GetAbandonQuestItems) or Busy() then return w and w[2] or out end
	local was = Q.GetSelectedQuest and Num(Q.GetSelectedQuest())
	local ok, list = pcall(function()
		Q.SetSelectedQuest(id)
		Q.SetAbandonQuest()
		return Q.GetAbandonQuestItems()
	end)
	if was and was > 0 then pcall(Q.SetSelectedQuest, was) end
	for _, item in ipairs(ok and type(list) == "table" and list or {}) do
		local name = Num(item) and ns.Shop.Name(item)
		if name then out[#out + 1] = name end
	end
	with[id] = { stamp, out }
	return out
end

-- "a bag: Hunting Satchel" when it pays one; else what it has for you to wear.
local function Pays(id)
	local up = ns.Gear.Quest(id)
	if up then return "an upgrade: " .. up.name end
	local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	for _, how in ipairs({ { GetNumQuestLogRewards, GetQuestLogRewardInfo }, { GetNumQuestLogChoices, GetQuestLogChoiceInfo } }) do
		local ok, n = pcall(how[1] or error, id)
		for i = 1, ok and Num(n) or 0 do
			local fine, name, _, _, _, _, item = pcall(how[2] or error, i, id)
			local seen, _, _, _, _, _, class = pcall(instant or error, fine and item or 0)
			if seen and class == 1 and U.SafeString(name) then return "a bag: " .. name end
		end
	end
end

------------------------------------------------------------------------
-- Yes or no
------------------------------------------------------------------------
local judged, judging -- { quests = L.Judge's list, at, level, log }
local ticks = {} -- what you've changed on the list: [id] = true | false

-- Has the log changed since the last look?
local function Fresh(log)
	if not judged or judged.level ~= ns.PlayerLevel() or time() - judged.at > 600 then return false end
	for _, e in ipairs(log) do if not judged.quests[e.id] then return false end end
	return true
end

-- Look at every quest in the background. The page draws again when it's done.
function C.Look()
	if judging or not ns.QuestLines then return end
	judging = true
	ns.Loop.Judge(function(list)
		judging = nil
		judged = { quests = list or {}, at = time(), level = ns.PlayerLevel() }
		for _, e in ipairs(Log()) do judged.quests[e.id] = judged.quests[e.id] or {} end -- (picked up in the meantime)
		ns:Fire("MarchingOrders_Cleanup")
	end)
	if not ns.Loop.Road() then ns.Loop.MakeRoad() end
end

-- The zones your road goes through in the next levels: { [mapID] = the level you get there }.
local function Soon()
	local out, level = {}, ns.PlayerLevel()
	for _, leg in ipairs(ns.Loop.Road() or {}) do
		if leg.from <= level + AHEAD and not leg.camp and not out[leg.zone] then out[leg.zone] = math.max(level, leg.from) end
	end
	return out
end

-- The quests of the loop you're on: { [id] = true }.
local function InLoop()
	local out, p = {}, ns.Loop.Plan()
	for _, s in ipairs(ns.Loop.On() and p and p.stops or {}) do
		out[s.q.id] = true
		for _, q in ipairs(s.work and s.work.runs or {}) do out[q.id] = true end
	end
	return out
end

local function Minutes(sec) return sec >= 5400 and string.format("%.1f hours", sec / 3600) or string.format("%d min", math.max(1, math.floor(sec / 60 + 0.5))) end

-- Should this one go? true or false, and why. j: Judge's word on it.
local function Verdict(e, j, soon, goals, loop)
	local id, q, level = e.id, ns.Quests.Get(e.id), ns.PlayerLevel()
	local left = ns.Loop.IsSkipped(id)
	if loop[id] then return false, "in your loop" end
	if goals[id] then return false, (left and "you skipped it, but " or "") .. goals[id].name .. " needs it" end
	if q and q.classes then return false, "for your class" end
	if left then return true, "you skipped it" end
	-- A list made you take it, a level ago at most: then it's still to do, whatever it would pay by itself from where you stand now.
	--
	local got = ns.char.loopGot and ns.char.loopGot[id]
	if got and level - got < TAKEN then return false, "your list had you take it: still to do" end
	if not q then return false, "not in the quest data: up to you" end
	local pays = Pays(id)
	if pays then return false, "pays " .. pays end
	if q.skill then return false, "for your profession" end
	local why = j.why
	if why == "dungeon" or q.door then
		local name = q.door and ns.Doors and ns.Doors[q.door] and ns.Doors[q.door][1]
		local range = name and ns.DungeonRange(name)
		if range and level > range[2] then return true, string.format("in %s: you've outgrown it", name) end
		return false, name and "in " .. name .. (range and string.format(", level %d to %d", range[1], range[2]) or "") or "in a dungeon"
	end
	if why == "danger" or why == "elite" then return false, string.format("too hard alone: around level %d, or with company", math.min(60, math.max(level + 1, q.level + (q.elite and 3 or 2)))) end
	if why == "skip" then return true, "not worth its time, say those who did it" end
	if why == "died" then return false, "you died there twice: back at the next level" end
	if why == "high" then return false, string.format("from about level %d", math.max(level + 1, q.level - 3)) end
	if why == "water" then return true, "underwater, and you've nothing to breathe with" end
	if why == "after" then return false, "another quest comes first" end
	if why then
		if level - q.level >= FAR_BELOW then return true, "far below you: it pays half" end
		return false, "nobody has mapped it yet"
	end
	local at = j.where or j.zone -- (where the quest is, not where its things are sold)
	local zone = at and ns.MapName(at)
	if level >= 60 then return false, zone and "pays gold now, in " .. zone or "pays gold now" end -- (nothing left to weigh it by)
	if zone and soon[at] then return false, soon[at] <= level and "your road goes to " .. zone or string.format("your road goes to %s at %d", zone, soon[at]) end
	if (j.pay or 1) < POOR then return true, string.format("%s XP for about %s%s", U.Commas(j.xp or 0), Minutes(j.sec or 0), zone and " in " .. zone or "") end
	return false, zone and "waiting in " .. zone or "for later"
end

-- Every quest in your log: { drop = { e }, keep = { e }, count }, or nil and how many while it's still being looked at.
-- e = { id, name, level, why, ready, on = ticked, progress, with = { item names } }
function C.List()
	local log = Log()
	if not ns.QuestLines then return { drop = {}, keep = {}, count = #log }, #log end
	if not Fresh(log) then
		C.Look()
		if judging then return nil, #log end
	end
	local out = { drop = {}, keep = {}, count = #log }
	local soon, goals, loop = Soon(), ns.Goals.Wanted(), InLoop()
	if ns.Loop.LogLoaded() then -- (handed in or dropped since: forgotten)
		for id in pairs(ns.char.loopGot or {}) do if not ns.OnQuest(id) then ns.char.loopGot[id] = nil end end
	end
	for _, e in ipairs(log) do
		local j, go = judged.quests[e.id] or {}, false
		local lacks = ns.Quests.Lacks(ns.Quests.Get(e.id))
		e.ready = ns.QuestReady(e.id)
		--


		if lacks then go, e.why = not e.ready, "needs " .. lacks .. ", and you don't have it"
		elseif e.ready then
			local xp = ns.Quests.XP(e.id)
			e.why = xp > 0 and string.format("done: hand it in for %s XP", U.Commas(xp)) or "done: hand it in"
		else go, e.why = Verdict(e, j, soon, goals, loop) end
		e.on = not e.ready and (ticks[e.id] == nil and go or ticks[e.id] == true)
		e.progress = not e.ready and Progress(e.id) or nil
		e.with = e.on and With(e.id) or {}
		table.insert(go and out.drop or out.keep, e)
	end
	local function Lowest(a, b) if a.level ~= b.level then return a.level < b.level end return a.id < b.id end
	table.sort(out.drop, Lowest)
	table.sort(out.keep, Lowest)
	return out, #log
end

-- How many of them could go, by what's known already. nil: not looked at yet.
function C.CanGo()
	if not (judged and Fresh(Log())) then return nil end
	return #C.List().drop
end

function C.Tick(id, on) ticks[id] = on and true or false end
function C.Ticked()
	local out, list = {}, C.List()
	for _, part in ipairs(list and { list.drop, list.keep } or {}) do for _, e in ipairs(part) do if e.on then out[#out + 1] = e end end end
	return out
end
function C.Forget() ticks = {} C.result = nil end

------------------------------------------------------------------------
-- Dropping them
------------------------------------------------------------------------
-- What's ticked, out of the log. Only from a press on the button. Returns how many it asked the game to drop.
function C.Drop()
	local Q, list = C_QuestLog, C.Ticked()
	if #list == 0 or not (Q and Q.SetSelectedQuest and Q.SetAbandonQuest and Q.AbandonQuest) then return 0 end
	if StaticPopup_Hide then StaticPopup_Hide("ABANDON_QUEST") StaticPopup_Hide("ABANDON_QUEST_WITH_ITEMS") end -- (the game's question is about another one by now)
	local was, gone = Q.GetSelectedQuest and Num(Q.GetSelectedQuest()), {}
	for _, e in ipairs(list) do
		local ok, can = pcall(Q.CanAbandonQuest or function() return true end, e.id)
		if ok and can and ns.OnQuest(e.id) and not ns.QuestReady(e.id) then
			Q.SetSelectedQuest(e.id)
			Q.SetAbandonQuest()
			if not Q.GetAbandonQuest or Q.GetAbandonQuest() == e.id then -- (never another one than the one on the list)
				Q.AbandonQuest()
				gone[#gone + 1] = e
			end
		end
	end
	if was and was > 0 and ns.OnQuest(was) then pcall(Q.SetSelectedQuest, was) end
	if #gone == 0 then return 0 end
	ns.Kit.Sound("IG_QUEST_LOG_ABANDON_QUEST")
	local ids, notes = {}, ns.char.cleaned or {}
	ns.char.cleaned = notes
	for _, e in ipairs(gone) do
		ids[#ids + 1] = e.id
		notes[#notes + 1] = string.format("%d|%d|%s|%s", time(), e.id, e.name, e.why)
		ticks[e.id] = nil
	end
	while #notes > 60 do table.remove(notes, 1) end
	ns.Loop.LeaveOut(ids)
	C.result = { n = #gone, at = GetTime() }
	ns.After(1.5, function() -- did they really go?
		local still = 0
		for _, id in ipairs(ids) do if ns.OnQuest(id) then still = still + 1 ns.Loop.Unskip(id, true) end end
		if C.result then C.result.n, C.result.still = #ids - still, still > 0 and still or nil end
		ns:Fire("MarchingOrders_Cleanup")
	end)
	return #gone
end

------------------------------------------------------------------------
-- What quests leave in your bags
------------------------------------------------------------------------
-- The quests that want an item, and the ones that hand it out: two lists of numbers, or nil when the data doesn't know it.
local function Tied(item)
	local want, give = (ns.QuestItems or ""):match("|" .. item .. ":([%d,]*)/([%d,]*)|")
	if not want then return nil end
	local function IDs(s) local out = {} for id in s:gmatch("%d+") do out[#out + 1] = tonumber(id) end return out end
	return IDs(want), IDs(give)
end

local function Dropped(id) return ns.char.loopSkips and (ns.char.loopSkips[id] or 0) >= C.GONE end

-- Is an item of no use any more? Why, or nil.
function C.Useless(item)
	local want, give = Tied(item)
	if not want then return nil end
	local reason
	for i, list in ipairs({ want, give }) do
		for _, id in ipairs(list) do
			local q = ns.Quests.Get(id)
			if ns.OnQuest(id) then return nil end
			local name = q and q.name or ns.QuestTitle(id) or "a quest"
			if ns.QuestDone(id) then reason = reason or name .. " is done"
			elseif Dropped(id) then reason = name .. " is out of your log"
			elseif i == 1 then -- you could still pick that one up, today or later
				local _, why = ns.Quests.Can(id)
				if why ~= "race" and why ~= "class" and why ~= "closed" and not (q and ns.PlayerLevel() - q.level >= FAR_BELOW) then return nil end
				reason = reason or name .. (q and (why ~= "race" and why ~= "class" and why ~= "closed") and " is far below you" or " isn't open to you")
			else reason = reason or name .. " isn't in your log" end
		end
	end
	return reason
end

local kept = {} -- [item] = you'd rather have it
function C.Kept(item) return kept[item] == true end
function C.Keep(item, on) kept[item] = on and true or nil end

-- Quest items nobody asks for any more: { { id, bag, slot, count, name, icon, link, why } }.
function C.Leftovers()
	local out, B = {}, C_Container or {}
	if not (B.GetContainerItemInfo and B.GetContainerItemQuestInfo and ns.QuestItems) then return out end
	local asked -- the names in your quest log's own lines: whatever the data says, those stay
	local function Asked(name)
		if not asked then
			local lines = {}
			for _, e in ipairs(Log()) do
				local ok, list = pcall(C_QuestLog.GetQuestObjectives or error, e.id)
				for _, o in ipairs(ok and type(list) == "table" and list or {}) do lines[#lines + 1] = U.SafeString(o.text) end
			end
			asked = table.concat(lines, "\n")
		end
		return asked:find(name, 1, true) ~= nil
	end
	ns.Helpers.ForEachSlot(function(bag, slot, id, count)
		local ok, quest = pcall(B.GetContainerItemQuestInfo, bag, slot)
		if not (ok and type(quest) == "table" and quest.isQuestItem) then return end
		local starts, why = Num(quest.questID) or 0, C.Useless(id)
		if starts > 0 then why = ns.QuestDone(starts) and "starts " .. (ns.QuestTitle(starts) or "a quest") .. ", which you've done" or nil end
		if not why then return end
		local info = B.GetContainerItemInfo(bag, slot)
		local link = info and U.SafeString(info.hyperlink)
		local name = link and link:match("%[(.-)%]") or ns.Shop.Name(id)
		if name and not Asked(name) then out[#out + 1] = { id = id, bag = bag, slot = slot, count = count, name = name, icon = info and info.iconFileID or nil, link = link, why = why } end
	end)
	table.sort(out, function(a, b) if a.name ~= b.name then return a.name < b.name end if a.bag ~= b.bag then return a.bag < b.bag end return a.slot < b.slot end)
	return out
end

-- Throw one of them away. Only from a press: the game wants one for each. true when it went to the game.
function C.Throw(e)
	local B = C_Container or {}
	if InCombatLockdown and InCombatLockdown() or not (e and B.PickupContainerItem and B.GetContainerItemInfo and DeleteCursorItem and GetCursorInfo) then return false end
	local info = B.GetContainerItemInfo(e.bag, e.slot)
	if not info or info.itemID ~= e.id or info.isLocked or not C.Useless(e.id) and not (e.why or ""):find("^starts ") then return false end -- (your bags have moved, or it's wanted again)
	if ClearCursor then ClearCursor() end
	B.PickupContainerItem(e.bag, e.slot)
	local kind, id = GetCursorInfo()
	if kind ~= "item" or id ~= e.id then
		if ClearCursor then ClearCursor() end
		return false
	end
	DeleteCursorItem()
	ns.char.thrown = ns.char.thrown or {}
	table.insert(ns.char.thrown, string.format("%d|%d|%d|%s|%s", time(), e.id, e.count or 1, e.name, e.why))
	while #ns.char.thrown > 60 do table.remove(ns.char.thrown, 1) end
	ns.After(0.8, function()
		local kind_, id_ = GetCursorInfo()
		if kind_ == "item" and id_ == e.id then -- still in your hand: the game wouldn't
			if ClearCursor then ClearCursor() end
			C.stuck = true
		end
		stamp = stamp + 1
		ns:Fire("MarchingOrders_Cleanup")
	end)
	return true
end

-- For the picture run: every quest with its answer, every quest item with what the game says about it.
function C.Notes()
	local out, list = {}, C.List()
	for go, part in pairs(list and { yes = list.drop, no = list.keep } or {}) do
		for _, e in ipairs(part) do
			local j = judged.quests[e.id] or {}
			out[#out + 1] = string.format("%s|%d|%s|%d|%s|%s|%s|%s", go, e.id, e.name, e.level, e.why, e.progress or "", tostring(j.why), j.pay and string.format("%.2f", j.pay) or "")
		end
	end
	table.sort(out)
	ns.Helpers.ForEachSlot(function(bag, slot, id, count)
		local ok, q = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
		if ok and type(q) == "table" and (q.isQuestItem or q.questID) then
			out[#out + 1] = string.format("item|%d|%s|%d|%s|%s|%s", id, ns.Shop.Name(id) or "?", count, tostring(q.isQuestItem), tostring(q.questID), tostring(C.Useless(id)))
		end
	end)
	return out
end

ns:On("BAG_UPDATE_DELAYED", function() stamp = stamp + 1 end)
