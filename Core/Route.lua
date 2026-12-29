-- Marching Orders: route model and engine (current step, auto-advance, building routes from recordings).
local _, ns = ...
local U = ns.Util

local Route = {}
ns.Route = Route

ns.Routes = {} -- shipped routes register here: ns.Routes[id] = route
function ns.RegisterRoute(route)
	ns.Routes[route.id] = route
end

local ARRIVE_YARDS = 20
local PLACEMENT_RULE = 3 -- bump when FindStart changes, to re-place saved characters

local function State()
	return ns.char.route
end

local function Steps()
	local st = State()
	if st.steps then
		return st.steps
	end
	local shipped = st.id and ns.Routes[st.id]
	return shipped and shipped.steps or nil
end

function Route.Name()
	local st = State()
	return st.name or (st.id and ns.Routes[st.id] and ns.Routes[st.id].name)
end

-- For the session planner: the loaded steps, where the route stands, and whether a step was skipped.
function Route.Steps()
	return Steps()
end

function Route.BaseIndex()
	return State().index
end

function Route.IsSkipped(i)
	local sk = State().skipped
	return sk and sk[i] or false
end

function Route.Progress()
	local steps = Steps()
	if not steps then
		return 0, 0
	end
	return math.min(State().index, #steps), #steps
end

------------------------------------------------------------------------
-- Smart mode: instead of strictly following the list, pick the best thing to do from
-- where you're standing right now: turn in finished quests, work on quests you have,
-- or grab nearby pickups, within the next stretch of the route.
------------------------------------------------------------------------
local WINDOW = 40          -- how far ahead in the route smart mode looks
local STICKY = 0.75        -- a new pick must be 25% closer to replace the current one
local pickIndex, pickTime, pickWhy = nil, 0, nil

local function Skipped(i)
	local sk = State().skipped
	return sk and sk[i]
end

local function Located(step)
	return step.mapID and step.x
end

-- Yards from the player to a step, or nil when unknown (other continent, no position).
local function DistanceTo(step)
	if not Located(step) then return nil end
	local pm, px, py = ns.GetPlayerMapPos()
	if not px then return nil end
	local pc, pwx, pwy = ns.MapToWorld(pm, px, py)
	local tc, twx, twy = ns.MapToWorld(step.mapID, step.x, step.y)
	if not (pc and tc) or pc ~= tc then return nil end
	return ns.Util.Distance(pwx, pwy, twx, twy)
end

local QUEST_STEPS = { accept = true, objective = true, complete = true, turnin = true }
local PassedBy -- defined below Route.IsDone's helpers

local function Actionable(step)
	local q, t = step.questID, step.type
	if t == "turnin" then return ns.QuestReady(q) end
	if t == "objective" or t == "complete" then return ns.OnQuest(q) and not ns.QuestReady(q) end
	if t == "accept" then
		return not ns.OnQuest(q) and not ns.QuestDone(q) and Route.NeedsMet(step) and not Route.NotOffered(q)
	end
	return false
end

-- The window starts at the oldest unfinished step and reaches WINDOW past the furthest step
-- you've worked on, so one quest left hanging far behind can't freeze smart mode.
local function WindowEnd(steps, st)
	local reach = math.max(st.index, (st.frontier or st.index) - 10)
	return math.min(#steps, reach + WINDOW, st.index + 3 * WINDOW)
end

local function SmartPick()
	local steps, st = Steps(), State()
	if not steps then return nil end
	local first
	local hi = WindowEnd(steps, st)
	for i = st.index, hi do
		local step = steps[i]
		if not Skipped(i) and not Route.IsDone(step, steps, i) then
			first = first or i
			-- Travel, notes and level gates keep their place in the order.
			if not QUEST_STEPS[step.type] and i == first then
				return i
			end
		end
	end
	if not first then return nil end
	local best, bestCost
	local function consider(i, weight)
		local step = steps[i]
		if Skipped(i) or not Actionable(step) or Route.IsDone(step, steps, i) then return end
		local d = DistanceTo(step)
		if not d then return end
		local cost = d * weight
		if i == pickIndex then cost = cost * STICKY end
		if not bestCost or cost < bestCost then
			best, bestCost = i, cost
		end
	end
	for i = first, hi do
		local t = steps[i].type
		consider(i, t == "turnin" and 0.8 or 1)
	end
	if best then return best, "nearest" end
	-- Nothing reachable: prefer the first step that can actually be done right now.
	for i = first, hi do
		local step = steps[i]
		if not Skipped(i) and not Route.IsDone(step, steps, i) and (not QUEST_STEPS[step.type] or Actionable(step)) then
			return i, "first-doable"
		end
	end
	return first, "first"
end

function Route.CurrentIndex()
	local steps = Steps()
	if not steps then return nil end
	if not ns.db.options.smart then
		return State().index
	end
	local now = GetTime()
	if not pickIndex or now - pickTime > 1 or not steps[pickIndex] or Route.IsDone(steps[pickIndex], steps, pickIndex) then
		local new, why = SmartPick()
		pickWhy = why
		if new ~= pickIndex then
			pickIndex = new
			State().via = nil
			Route.Trace(new, why or "smart")
			if new and new > (State().frontier or 0) then
				State().frontier = new
			end
		end
		pickTime = now
	end
	return pickIndex
end

function Route.Current()
	local steps = Steps()
	local i = Route.CurrentIndex()
	return steps and i and steps[i]
end

function Route.Upcoming(n)
	local steps, out = Steps(), {}
	local cur = Route.CurrentIndex()
	if steps and cur then
		for i = State().index, #steps do
			if #out >= n then break end
			if i ~= cur and not Skipped(i) and not Route.IsDone(steps[i], steps, i) then
				out[#out + 1] = steps[i]
			end
		end
	end
	return out
end

local function ObjectiveDone(questID, index)
	local objectives = C_QuestLog.GetQuestObjectives(questID)
	local obj = objectives and objectives[index]
	return obj and obj.finished and true or false
end

-- Where each quest's accept step sits, cached per route.
local acceptCache = setmetatable({}, { __mode = "k" })
local function AcceptIndex(steps, questID)
	local map = acceptCache[steps]
	if not map then
		map = {}
		for i, s in ipairs(steps) do
			if s.type == "accept" and s.questID and not map[s.questID] and Route.AppliesToPlayer(s) then
				map[s.questID] = i
			end
		end
		acceptCache[steps] = map
	end
	return map[questID]
end

-- Group quests (the route says "elite" and "group"): left out when you play solo, unless you
-- turn them on (/mo group) or you're in a group. Skipping the pickup skips the whole quest.
local groupCache = setmetatable({}, { __mode = "k" })
local function GroupQuest(questID)
	local steps = Steps()
	if not (steps and questID) then return false end
	local set = groupCache[steps]
	if not set then
		set = {}
		for _, st in ipairs(steps) do
			local text = st.questID and type(st.text) == "string" and st.text:lower()
			if text and text:find("elite", 1, true) and text:find("group", 1, true) then
				set[st.questID] = true
			end
		end
		groupCache[steps] = set
	end
	return set[questID] or false
end
Route.GroupQuest = GroupQuest

local function GroupSkipped(questID)
	if not GroupQuest(questID) then return false end
	if not (ns.db and ns.db.options.skipGroupQuests) then return false end -- off by default: a tip, not a skip
	if IsInGroup and IsInGroup() then return false end
	return true
end
Route.GroupSkipped = GroupSkipped

local function QuestSkipped(questID)
	local sq = State().skippedQuests
	return (sq and sq[questID]) or GroupSkipped(questID)
end
Route.QuestSkipped = QuestSkipped

-- Quests the route wants that the NPC didn't offer when you talked to them (a missing
-- prerequisite, a profession, a level). Smart mode leaves them until you level up or hand
-- something in, instead of sending you back to the same NPC again and again.
local notOffered = {}
function Route.NotOffered(questID)
	local level = notOffered[questID]
	return level ~= nil and level == ns.PlayerLevel()
end

-- A quest step for a quest you don't have can't be done if its pickup is behind you
-- (passed, skipped, or not in this route at all). Skip it instead of blocking the route.
local function Abandoned(steps, index, questID)
	if ns.OnQuest(questID) or ns.QuestDone(questID) then
		return false
	end
	if QuestSkipped(questID) then
		return true
	end
	local a = AcceptIndex(steps, questID)
	return not a or a < index
end

-- Prerequisites: each group needs one ("any") or every ("all") listed quest turned in.
function Route.NeedsMet(step)
	for _, group in ipairs(step.needs or {}) do
		local done = 0
		for _, q in ipairs(group.quests) do
			if ns.QuestDone(q) then done = done + 1 end
		end
		if (group.mode == "all" and done < #group.quests) or (group.mode ~= "all" and done == 0) then
			return false
		end
	end
	return true
end

-- Could an unmet prerequisite still happen on this route? (In progress, or its pickup is still ahead.)
local function NeedsPossible(steps, step)
	local base = State().index
	for _, group in ipairs(step.needs or {}) do
		local possible = 0
		for _, q in ipairs(group.quests) do
			local a = AcceptIndex(steps, q)
			if ns.QuestDone(q) or ns.OnQuest(q) or (a and a >= base and not QuestSkipped(q)) then
				possible = possible + 1
			end
		end
		if (group.mode == "all" and possible < #group.quests) or (group.mode ~= "all" and possible == 0) then
			return false
		end
	end
	return true
end

-- Quests the loaded route wants this character to pick up or hand in (for auto accept/turn-in).
local turninCache = setmetatable({}, { __mode = "k" })
function Route.WantsAccept(questID)
	local steps = Steps()
	local i = steps and questID and AcceptIndex(steps, questID)
	return i and not QuestSkipped(questID) and Route.NeedsMet(steps[i]) and true or false
end

function Route.WantsTurnin(questID)
	local steps = Steps()
	if not (steps and questID) then
		return false
	end
	local set = turninCache[steps]
	if not set then
		set = {}
		for _, st in ipairs(steps) do
			if st.type == "turnin" and st.questID and Route.AppliesToPlayer(st) then
				set[st.questID] = true
			end
		end
		turninCache[steps] = set
	end
	return set[questID] or false
end

-- Steps written for other races or classes don't apply to this character.
local playerRace, playerClass
-- Escorts and events start the moment you accept, so they are never auto accepted.
-- Known Classic ones come from Data/NoAutoAccept.lua; route steps that mention an escort
-- catch the rest, including quests new to Forever.
local handCache = setmetatable({}, { __mode = "k" })
function Route.AcceptByHand(questID)
	if not questID then
		return false
	end
	if ns.NoAutoAccept and ns.NoAutoAccept[questID] then
		return true
	end
	local steps = Steps()
	if not steps then
		return false
	end
	local set = handCache[steps]
	if not set then
		set = {}
		for _, st in ipairs(steps) do
			local text = st.questID and type(st.text) == "string" and st.text:lower()
			if text and st.type ~= "accept" and st.type ~= "turnin"
				and (text:find("escort", 1, true) or text:find("accompany", 1, true)) then
				set[st.questID] = true
			end
		end
		handCache[steps] = set
	end
	return set[questID] or false
end

function Route.ResetPlayerCache()
	playerRace, playerClass = nil, nil
	if ns.QDB then ns.QDB.ResetCache() end
	for k in pairs(acceptCache) do acceptCache[k] = nil end
	for k in pairs(turninCache) do turninCache[k] = nil end
end
function Route.AppliesToPlayer(step)
	if not (step.races or step.classes) then
		return not (step.questID and ns.QDB and ns.QDB.FitsPlayer(step.questID) == false)
	end
	if not playerRace then
		playerRace = select(3, UnitRace("player"))
		playerClass = select(3, UnitClass("player"))
	end
	local function has(list, v)
		for _, x in ipairs(list) do
			if x == v then return true end
		end
		return false
	end
	if not ((not step.races or has(step.races, playerRace)) and (not step.classes or has(step.classes, playerClass))) then
		return false
	end
	-- Questie knows race and class limits the route's own tags miss (they're often "any Alliance").
	if step.questID and ns.QDB and ns.QDB.FitsPlayer(step.questID) == false then
		return false
	end
	return true
end

-- Where a character already partway through should start: the latest chapter near their level
-- (minimum level within 7 below to 1 above) where they've already done at least one quest.
-- Falls back to the first chapter in that window.
-- Where a character should start: the latest chapter near their level where they've done a
-- quest. With nothing done yet (a new character), the chapter nearest to where they stand:
-- the three Alliance starter zones all begin at level 1, so level alone can't tell them apart.
function Route.FindStart(steps)
	local level = ns.PlayerLevel()
	local fallback, best, nearest, nearestYards, chapter, score, yards = nil, nil, nil, nil, nil, 0, nil
	local function close()
		if chapter and chapter.min <= level + 1 and chapter.min >= level - 7 then
			fallback = fallback or chapter.start
			if score > 0 then
				best = chapter.start
			end
			if yards and (not nearestYards or yards < nearestYards) then
				nearest, nearestYards = chapter.start, yards
			end
		end
	end
	for i, step in ipairs(steps) do
		if step.chapter then
			close()
			chapter, score, yards = { start = i, min = step.chapterMin or 1 }, 0, nil
		end
		if step.questID and Route.AppliesToPlayer(step) and (step.type == "turnin" or step.type == "accept") then
			if ns.QuestDone(step.questID) or ns.OnQuest(step.questID) then
				score = score + 1
			end
			if step.type == "accept" then
				local d = DistanceTo(step)
				if d and (not yards or d < yards) then
					yards = d
				end
			end
		end
	end
	close()
	return best or nearest or fallback or 1
end

-- Chapter name for the current step, for the step box header.
function Route.Chapter()
	local steps = Steps()
	if not steps then return nil end
	for i = math.min(State().index, #steps), 1, -1 do
		if steps[i].chapter then return steps[i].chapter end
	end
end

-- Chapter name for any step index.
function Route.ChapterAt(i)
	local steps = Steps()
	if not (steps and i) then return nil end
	for j = math.min(i, #steps), 1, -1 do
		if steps[j].chapter then return steps[j].chapter end
	end
end

-- A tip for the current step (Data/StepNotes.lua): for its quest, or for its chapter and your class.
local GROUP_TIP = "Elite quest, made for a group. Solo is doable with care: pull one at a time and "
	.. "rest to full first. Marching Orders menu > Settings > Skip group quests when solo skips these."

function Route.Note(step)
	local notes = ns.StepNotes
	if not (notes and step) then return nil end
	if step.questID and notes.quests[step.questID] then
		return notes.quests[step.questID]
	end
	local ch = notes.chapters[Route.ChapterAt(Route.CurrentIndex()) or ""]
	if ch and (not ch.class or ch.class == select(2, UnitClass("player"))) then
		return ch.text
	end
	if step.questID and GroupQuest(step.questID) and not (IsInGroup and IsInGroup()) then
		return GROUP_TIP
	end
end

-- Is the step already satisfied by game state? (goto/note/train are handled elsewhere.)
-- Quests gone gray (too low to be worth the time) aren't picked up, unless a later quest needs them.
local neededCache = setmetatable({}, { __mode = "k" })
local function NeededLater(steps, questID)
	local set = neededCache[steps]
	if not set then
		set = {}
		for _, s in ipairs(steps) do
			for _, group in ipairs(s.needs or {}) do
				for _, q in ipairs(group.quests) do set[q] = true end
			end
		end
		neededCache[steps] = set
	end
	return set[questID]
end

function Route.QuestGray(questID)
	local info = ns.QuestXP and ns.QuestXP[questID]
	if not info then
		return false
	end
	local range = UnitQuestTrivialLevelRange and UnitQuestTrivialLevelRange("player")
	if not ns.Util.AreNumbers(range) then
		local level = ns.PlayerLevel()
		range = level < 10 and 4 or level < 20 and 5 or level < 30 and 6 or level < 40 and 7 or 8
	end
	return ns.PlayerLevel() - info[2] > range
end

local function Outleveled(steps, step)
	return ns.db.options.skipGray and steps ~= nil and Route.QuestGray(step.questID)
		and not NeededLater(steps, step.questID)
end

-- Is a non-quest step already behind you? Look at the next quest step for you (within a few
-- steps, same chapter): if you've taken or finished that quest, you were here already.
local LOOKAHEAD = 4
PassedBy = function(steps, index)
	for i = index + 1, math.min(#steps, index + LOOKAHEAD) do
		local s = steps[i]
		if s.chapter then
			return false
		end
		if s.questID and QUEST_STEPS[s.type] and Route.AppliesToPlayer(s) then
			local q = s.questID
			if s.type == "accept" then
				return ns.OnQuest(q) or ns.QuestDone(q)
			end
			return ns.QuestDone(q) or ns.QuestReady(q)
		end
	end
	return false
end

function Route.IsDone(step, steps, index)
	if not Route.AppliesToPlayer(step) then
		return true
	end
	local t, q = step.type, step.questID
	if t == "accept" then
		if ns.OnQuest(q) or ns.QuestDone(q) then return true end
		if QuestSkipped(q) or Outleveled(steps, step) then return true end
		-- Can never be offered: a prerequisite was skipped or passed by.
		return steps ~= nil and not Route.NeedsMet(step) and not NeedsPossible(steps, step)
	elseif t == "objective" then
		return ns.QuestDone(q) or ns.QuestReady(q) or (ns.OnQuest(q) and ObjectiveDone(q, step.objective))
			or QuestSkipped(q) or (steps and Abandoned(steps, index, q))
	elseif t == "complete" then
		return ns.QuestReady(q) or ns.QuestDone(q) or QuestSkipped(q) or (steps and Abandoned(steps, index, q))
	elseif t == "turnin" then
		-- A skipped quest's turn-in still counts if you finished it anyway.
		return ns.QuestDone(q) or (QuestSkipped(q) and not ns.QuestReady(q)) or (steps and Abandoned(steps, index, q))
	elseif t == "level" or t == "grind" then
		return ns.PlayerLevel() >= (step.level or 0)
	elseif t == "travel" or t == "boat" then
		if C_Map.GetBestMapForUnit("player") == step.mapID then
			return true
		end
	end
	-- Notes, travel, hearth and the like are behind you once the quest work right after them is
	-- done (a character placed mid-chapter, or a step you did without pressing Skip).
	return steps ~= nil and index ~= nil and PassedBy(steps, index)
end

local VERBS = {
	accept = "Accept", complete = "Complete", objective = "Work on", turnin = "Turn in",
	goto = "Go to", note = "Note", train = "Train", level = "Reach level", travel = "Travel", grind = "Grind",
	hearth = "Hearth", bind = "Set hearthstone", fly = "Fly", boat = "Boat",
}

-- Main line of text for a step.
function Route.Describe(step)
	if step.type == "level" then
		return "Reach level " .. tostring(step.level)
	elseif step.text and step.text ~= "" then
		return step.text
	elseif step.questID then
		return (VERBS[step.type] or "") .. " " .. (step.title or ns.QuestTitle(step.questID))
	end
	return step.text or VERBS[step.type] or "Continue"
end

-- Secondary line: who, where, what.
function Route.Detail(step)
	local parts = {}
	if step.npc then
		parts[#parts + 1] = step.npc
	end
	if step.questID and step.text then
		parts[#parts + 1] = step.text
	end
	if step.mapID then
		local where = ns.MapName(step.mapID)
		if step.x then
			where = string.format("%s %.1f, %.1f", where, step.x * 100, step.y * 100)
		end
		parts[#parts + 1] = where
	end
	return table.concat(parts, "  ·  ")
end

-- Step trace: the last 60 steps shown, saved so problems can be diagnosed from the file.
local lastTraced
local function Trace(i, why)
	local steps = Steps()
	local step = steps and i and steps[i]
	if not step or i == lastTraced or not ns.char then return end
	lastTraced = i
	local list = ns.char.trace or {}
	ns.char.trace = list
	list[#list + 1] = { t = time(), i = i, k = step.type, q = step.questID, why = why,
		on = step.questID and ns.OnQuest(step.questID) or nil,
		done = step.questID and ns.QuestDone(step.questID) or nil,
		ready = step.questID and ns.QuestReady(step.questID) or nil }
	while #list > 60 do table.remove(list, 1) end
end
Route.Trace = Trace

local function Changed()
	State().via = nil
	ns:Fire("MarchingOrders_StepChanged", Route.Current())
end

-- Advance past every step the game already considers done.
function Route.Evaluate()
	local steps = Steps()
	if not steps or not ns.db.options.autoAdvance then
		return
	end
	local st, moved = State(), false
	while steps[st.index] and (Skipped(st.index) or Route.IsDone(steps[st.index], steps, st.index)) do
		st.index = st.index + 1
		moved = true
	end
	if moved then
		if not steps[st.index] then
			ns.Print("Route complete: %s", Route.Name() or "route")
		end
		Changed()
	end
end

function Route.Next()
	local steps = Steps()
	local st = State()
	if not steps then return end
	if ns.db.options.smart then
		local i = Route.CurrentIndex()
		if i then
			st.skipped = st.skipped or {}
			st.skipped[i] = true
			-- Skipping a pickup or the quest's work skips the whole quest (its turn-in too)
			-- and anything that needs it.
			local step = steps[i]
			if (step.type == "accept" or step.type == "objective" or step.type == "complete") and step.questID then
				st.skippedQuests = st.skippedQuests or {}
				st.skippedQuests[step.questID] = true
			end
			Route.Trace(i, "skipped")
			pickIndex = nil
			Route.Evaluate()
			Changed()
		end
	elseif st.index <= #steps then
		st.index = st.index + 1
		Changed()
	end
end

function Route.Prev()
	pickIndex = nil
	if Steps() and State().index > 1 then
		State().index = State().index - 1
		Changed()
	end
end

-- Called by the waypoint module with the player's distance to the current step.
function Route.CheckArrival(yards)
	local step = Route.Current()
	if not step or not ns.db.options.autoAdvance then
		return
	end
	if (step.type == "goto" and yards <= ARRIVE_YARDS)
		or ((step.type == "hearth" or step.type == "fly") and yards <= 150) then
		Route.Next()
	end
end

-- Hearthstone used or new inn set: tick off the matching step.
local function AdvanceIf(kind)
	local step = Route.Current()
	if step and step.type == kind and ns.db.options.autoAdvance then
		Route.Next()
	end
end
ns:On("MarchingOrders_Hearth", function() ns.After(1, function() AdvanceIf("hearth") end) end)
ns:On("MarchingOrders_Bind", function() AdvanceIf("bind") end)
-- Taking off on the flight path counts; the arrow moves on to what's next at the destination.
ns:On("MarchingOrders_Flight", function() AdvanceIf("fly") end)

function Route.Load(route)
	local st = State()
	st.index, st.via, st.skipped, st.skippedQuests, st.frontier = 1, nil, nil, nil, nil
	st.migrated = 9
	pickIndex = nil
	if type(route) == "string" then
		st.id, st.steps, st.name = route, nil, nil
	else
		st.id, st.steps, st.name = route.id, route.steps, route.name
	end
	local steps = Steps()
	if steps and #steps > 400 then
		st.index = Route.FindStart(steps) -- long 1-60 routes: jump to where this character is
		st.placed = PLACEMENT_RULE
	end
	Changed()
	Route.Evaluate()
	-- a list of steps brings its box and the arrow along
	if not ns.NoRoute() and not ns.Loop.On() then
		if ns.db.stepBox.shown then ns.StepBox.SetShown(true) end
		if ns.db.options.arrow then ns.Arrow.SetShown(true) end
	end
end

function Route.Clear()
	local st = State()
	st.id, st.steps, st.name, st.index = nil, nil, nil, 1
	Changed()
	ns.StepBox.Hide()
	ns.Arrow.FollowManual()
end

-- Turn a recording into a playable route (for replaying on another character).
function Route.BuildFromEvents(events)
	local abandoned = {}
	for _, e in ipairs(events) do
		if e.k == "X" then
			abandoned[e.q] = true
		elseif e.k == "T" then
			abandoned[e.q] = nil
		end
	end
	local steps = {}
	local function add(step, e)
		step.mapID, step.x, step.y = e.m, e.x, e.y
		steps[#steps + 1] = step
	end
	for _, e in ipairs(events) do
		local k = e.k
		if (k == "A" or k == "C" or k == "T") and not abandoned[e.q] then
			local typ = (k == "A" and "accept") or (k == "C" and "complete") or "turnin"
			local step = { type = typ, questID = e.q, title = e.n }
			if typ ~= "complete" and type(e.v) == "string" then
				step.npc = e.v
			end
			add(step, e)
		elseif k == "P" then
			add({ type = "goto", text = e.n or "Go here" }, e)
		elseif k == "N" then
			add({ type = "note", text = e.n }, e)
		elseif k == "F" and e.n then
			add({ type = "note", text = "Fly to " .. e.n }, e)
		elseif k == "H" then
			add({ type = "note", text = "Hearth" .. (e.n and (" to " .. e.n) or "") }, e)
		elseif k == "R" then
			add({ type = "train", text = "Visit trainer" .. (e.n and (": " .. e.n) or "") }, e)
		end
	end
	return steps
end

function Route.LoadFromRecording()
	local steps = Route.BuildFromEvents(ns.char.recording.events)
	if #steps == 0 then
		return false
	end
	Route.Load({ id = "recorded", name = "My recording", steps = steps })
	return true
end

-- Shipped routes that fit this character, best match first.
function Route.Suggest()
	local level, faction = ns.PlayerLevel(), UnitFactionGroup("player")
	local fits = {}
	for _, r in pairs(ns.Routes) do
		if (not r.faction or r.faction == faction) and level >= (r.minLevel or 1) - 1 and level < (r.maxLevel or 60) then
			fits[#fits + 1] = r
		end
	end
	table.sort(fits, function(a, b) return (a.minLevel or 1) > (b.minLevel or 1) end)
	return fits
end

function Route.List()
	local out = {}
	for _, r in pairs(ns.Routes) do
		out[#out + 1] = r
	end
	table.sort(out, function(a, b) return (a.minLevel or 1) < (b.minLevel or 1) end)
	return out
end

-- Re-check after anything that can complete a step.
ns:On("MarchingOrders_QuestsChanged", function()
	Route.Evaluate()
end)
ns:On("PLAYER_LEVEL_UP", function()
	ns.After(0.5, Route.Evaluate)
end)
-- Saved data from before v0.9: skipped quest work didn't skip the quest, and there was no frontier.
local function Migrate(st, steps)
	if st.migrated == 9 or not steps then
		return
	end
	for i in pairs(st.skipped or {}) do
		local s = steps[i]
		if s and s.questID and (s.type == "objective" or s.type == "complete" or s.type == "accept") then
			st.skippedQuests = st.skippedQuests or {}
			st.skippedQuests[s.questID] = true
		end
	end
	for _, e in ipairs(ns.char.trace or {}) do
		if e.i and e.i > (st.frontier or 0) then
			st.frontier = e.i
		end
	end
	st.migrated = 9
end
Route.Migrate = function() Migrate(State(), Steps()) end

ns:On("MarchingOrders_Ready", function()
	ns.After(2, function()
		local st = State()
		Migrate(st, Steps())
		if Steps() and #Steps() > 400 and st.placed ~= PLACEMENT_RULE then
			st.index, st.via, st.placed = Route.FindStart(Steps()), nil, PLACEMENT_RULE
			Changed()
		end
		if not Steps() then
			local best = Route.Suggest()[1]
			if best then
				Route.Load(best.id)
				if not (ns.HelperMode and ns.HelperMode()) then -- next to RestedXP the route stays in the background
					ns.Print("Loaded route: %s. Steps you've already done are skipped.", best.name)
				end
				return
			end
		end
		Route.Evaluate()
	end)
end)
ns:On("ZONE_CHANGED_NEW_AREA", function()
	ns.After(1, Route.Evaluate)
end)

-- Self-correction: you picked up a route quest far outside the part of the route Marching Orders is
-- watching, and nothing in that part is reachable from here. You're clearly playing somewhere
-- else on the route (a new character placed in the wrong starter zone, a boat to another
-- continent), so place the route again from what you've done and where you stand.
function Route.CheckPlacement(questID)
	local steps, st = Steps(), State()
	if not (steps and questID and ns.db.options.smart) or #steps < 400 then
		return false
	end
	local i = AcceptIndex(steps, questID)
	if not i or (i >= st.index and i <= WindowEnd(steps, st)) then
		return false
	end
	local cur = Route.CurrentIndex()
	local d = cur and pickWhy == "nearest" and DistanceTo(steps[cur])
	if d and d < 1500 then
		return false -- the watched part still has work close by
	end
	local start = Route.FindStart(steps)
	if not start or start == st.index or start > i then
		return false
	end
	st.index, st.frontier, st.placed = start, nil, PLACEMENT_RULE
	pickIndex = nil
	Route.Trace(start, "re-placed")
	Changed()
	-- Next to RestedXP the route is background only: say nothing
-- .
	if ns.HelperMode and ns.HelperMode() then return true end
	local chapter = Route.Chapter()
	local zone = ns.MapName and ns.MapName((ns.GetPlayerMapPos()))
	if chapter and zone and chapter:find(zone, 1, true) then
		ns.Print("Moved your route to %s, where you're playing.", chapter)
	else
		ns.Print("Moved your route to %s, the next part of it you haven't done.", chapter or "your current zone")
	end
	return true
end

ns:On("QUEST_ACCEPTED", function(questID)
	ns.After(0.5, function()
		Route.CheckPlacement(questID)
	end)
end)

-- What an NPC offered: mark the route pickups at that NPC that weren't on offer.
function Route.NoteOffers(npcName, offered)
	local steps, st = Steps(), State()
	if not (steps and npcName) then return 0 end
	local level, marked = ns.PlayerLevel(), 0
	for i = st.index, WindowEnd(steps, st) do
		local s = steps[i]
		local q = s and s.type == "accept" and s.npc == npcName and s.questID
		if q and not offered[q] and not ns.OnQuest(q) and not ns.QuestDone(q) and Route.AppliesToPlayer(s)
			and notOffered[q] ~= level then
			notOffered[q] = level
			marked = marked + 1
		end
	end
	if marked > 0 then
		pickIndex = nil
		Changed()
	end
	return marked
end

local function NpcName()
	return ns.Util.SafeString(UnitName("npc"))
end

ns:On("GOSSIP_SHOW", function()
	local offered = {}
	for _, q in ipairs(C_GossipInfo and C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}) do
		if type(q.questID) == "number" then offered[q.questID] = true end
	end
	Route.NoteOffers(NpcName(), offered)
end)

ns:On("QUEST_GREETING", function()
	local offered = {}
	for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
		local id = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(i))
		if type(id) == "number" then offered[id] = true end
	end
	Route.NoteOffers(NpcName(), offered)
end)

ns:On("QUEST_DETAIL", function()
	local id = GetQuestID and GetQuestID()
	if type(id) == "number" and id > 0 then
		Route.NoteOffers(NpcName(), { [id] = true })
	end
end)

-- A hand-in can unlock the next quest in a chain: give every NPC another chance.
ns:On("QUEST_TURNED_IN", function()
	notOffered = {}
end)
