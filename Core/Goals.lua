-- Marching Orders: goals. Each one is the last quest
-- of a line; the steps before it, how far you are and what's next are read from the quest data and the game's own
-- record of what you've done. Goals that are switched on get worked into the quest planner's loops.
local _, ns = ...

local G = {}
ns.Goals = G

local MAX = 24 -- steps back

local function Last(goal)
	if goal.byClass then return goal.byClass[select(2, UnitClass("player")) or ""] end
	local l = goal.last
	if l and (l.Alliance or l.Horde) then return l[UnitFactionGroup("player") or "Alliance"] end
	return l
end

-- Is this goal for you at all?
function G.Fits(goal)
	local class = select(2, UnitClass("player"))
	if goal.class and not goal.class[class] then return false end
	if goal.side and goal.side ~= (UnitFactionGroup("player") or "Alliance") then return false end
	local last = Last(goal)
	if not last then return false end
	for _, id in ipairs(last) do
		local q = ns.Quests.Get(id)
		if q or ns.QuestDone(id) or ns.OnQuest(id) then return true end
	end
	return false
end

-- The steps of a line, first to last. Where one of several quests will do, the one you did, else the first that's for you.
local chains = {}
function G.Chain(goal)
	local c = chains[goal.key]
	if c then return c end
	local out, seen = {}, {}
	local function Walk(id, depth)
		if seen[id] or depth > MAX then return end
		seen[id] = true
		local q = ns.Quests.Get(id)
		if q then
			if q.any then
				local pick
				for _, p in ipairs(q.any) do if ns.QuestDone(p) or ns.OnQuest(p) then pick = p break end end
				if not pick then
					for _, p in ipairs(q.any) do
						local pq = ns.Quests.Get(p)
						if pq and (not pq.races or ns.Quests.Fits(pq)) then pick = p break end
					end
				end
				if pick then Walk(pick, depth + 1) end
			end
			for _, p in ipairs(q.all or {}) do Walk(p, depth + 1) end
		end
		out[#out + 1] = id
	end
	for _, id in ipairs(goal.before or {}) do Walk(id, 0) end
	local last = Last(goal) or {}
	local pick = last[1]
	for _, id in ipairs(last) do if ns.QuestDone(id) or ns.OnQuest(id) then pick = id break end end
	if pick then Walk(pick, 0) end
	chains[goal.key] = out
	return out
end

-- How far along: { done, total, finished, next = { questID }, started }. next: every step you could work on now.
function G.State(goal)
	local steps = G.Chain(goal)
	local s = { total = #steps, done = 0, next = {}, steps = steps }
	local last = Last(goal) or {}
	for _, id in ipairs(last) do if ns.QuestDone(id) then s.finished = true end end
	for _, id in ipairs(steps) do
		if ns.QuestDone(id) then s.done = s.done + 1
		elseif ns.OnQuest(id) then s.next[#s.next + 1] = id
		elseif ns.Quests.Get(id) and ns.Quests.Can(id) then s.next[#s.next + 1] = id end
	end
	if s.finished then s.done = s.total end
	s.started = s.done > 0 or (s.next[1] ~= nil and ns.OnQuest(s.next[1]))
	return s
end

-- Worth doing by default: what every guide says to get. The rest you switch on yourself.
function G.On(goal)
	local set = ns.char and ns.char.goals and ns.char.goals[goal.key]
	if set ~= nil then return set end
	return goal.verdict == "yes"
end

function G.Set(goal, on)
	ns.char.goals = ns.char.goals or {}
	ns.char.goals[goal.key] = on and true or false
	ns:Fire("MarchingOrders_Changed")
end

function G.ByKey(key)
	for _, g in ipairs(ns.GoalList or {}) do if g.key == key then return g end end
end

-- Everything for this character: { goal, state }, in the list's order. What you've outgrown only shows if it's done.
function G.List()
	local out, level = {}, ns.PlayerLevel()
	for _, g in ipairs(ns.GoalList or {}) do
		if G.Fits(g) then
			local state = G.State(g)
			if state.finished or level <= (g.upto or 60) or state.done >= state.total - 2 and state.done > 0 then out[#out + 1] = { goal = g, state = state } end
		end
	end
	return out
end

-- For the planner: quest ID -> goal, for every open step of the goals that are on (or of `only`).
function G.Wanted(only, level)
	local out = {}
	level = level or ns.PlayerLevel()
	for _, g in ipairs(ns.GoalList or {}) do
		if (only and g.key == only) or (not only and G.On(g) and level >= g.level and level <= (g.upto or 60)) then
			if G.Fits(g) then
				local s = G.State(g)
				if not s.finished then for _, id in ipairs(s.steps) do if not ns.QuestDone(id) then out[id] = g end end end
			end
		end
	end
	return out
end

-- What stops you from taking the next step: a line for the card, or nil when nothing does.
function G.Blocked(goal, state)
	if state.finished then return nil end
	local level = ns.PlayerLevel()
	if state.next[1] then return nil end
	if level < goal.level then return "Opens at level " .. goal.level .. "." end
	for _, id in ipairs(state.steps) do
		if not ns.QuestDone(id) then
			local q = ns.Quests.Get(id)
			if not q then return "Nobody has mapped the next step yet: " .. (ns.QuestTitle(id) or "a quest") .. "." end
			local ok, why = ns.Quests.Can(id)
			if not ok and why == "level" then return string.format("The next step, %s, needs level %d.", q.name, q.min) end
			if not q.giver then return q.name .. " starts from something you find or loot." end
			return "Next: " .. q.name .. "."
		end
	end
end

function G.Reset() chains = {} end
ns:On("QUEST_TURNED_IN", G.Reset)
ns:On("QUEST_ACCEPTED", G.Reset)
