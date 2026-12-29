-- Marching Orders: session planner. "You have 45 minutes: here's how far you'll get, and where to stop."
-- Walks the route ahead with rough time costs, stops when the time runs out, and finds an inn there.
local _, ns = ...
local U = ns.Util

local Planner = {}
ns.Planner = Planner

-- Rough seconds per step, from playtests. Travel is added on top from the distance between steps.
local COST = { accept = 25, turnin = 25, objective = 240, complete = 300, note = 30, grind = 600,
	goto = 5, travel = 60, hearth = 30, bind = 20, fly = 120, boat = 240, level = 0, train = 60 }
local LONG_TRIP = 420 -- a walk longer than this is assumed to use a flight, hearth or mount

local function Speed()
	return ns.PlayerLevel() >= 40 and 11 or 7
end

local function World(mapID, x, y)
	if mapID and x then
		return ns.MapToWorld(mapID, x, y)
	end
end

-- XP a quest is worth to this character: full at its level, less once outleveled.
function Planner.QuestXP(questID)
	local info = ns.QuestXP and ns.QuestXP[questID]
	if not info then
		return 0
	end
	return math.floor(info[1] * ns.Quests.Share(ns.PlayerLevel() - info[2]))
end

-- Nearest usable inn to a world position on a continent.
local function InnNear(c, x, y)
	local faction = (UnitFactionGroup("player") or ""):sub(1, 1)
	local best, bestD
	for _, inn in ipairs(ns.Inns or {}) do
		if inn[5]:find(faction, 1, true) then
			local ic, ix, iy = World(inn[1], inn[2], inn[3])
			if ic == c then
				local d = U.Distance(x, y, ix, iy)
				if not bestD or d < bestD then
					best, bestD = inn, d
				end
			end
		end
	end
	return best, bestD
end

-- Plan the next `minutes`. Returns { steps, turnins, xp, seconds, stopIndex, stopStep, inn, innYards } or nil.
-- xpGoal: stop as soon as the plan earns this much XP (used for "time to level").
function Planner.Plan(minutes, xpGoal)
	local R = ns.Route
	local steps = R.Steps()
	if not steps then
		return nil
	end
	local budget = minutes * 60
	local pMap, px, py = ns.GetPlayerMapPos()
	local c, x, y = World(pMap, px, py)
	local plan = { steps = 0, turnins = 0, xp = 0, seconds = 0 }
	local accepted = {} -- quests the plan picks up along the way
	local speed = Speed()
	local atTurnin -- the plan as it stood after its last turn-in (a cleaner place to stop)
	for i = R.BaseIndex(), #steps do
		local step = steps[i]
		local q = step.questID
		local counts
		if R.IsSkipped(i) or not R.AppliesToPlayer(step) or (q and R.QuestSkipped(q)) then
			counts = false
		elseif step.type == "accept" then
			counts = not ns.QuestDone(q) and not ns.OnQuest(q) and not accepted[q]
			if counts then accepted[q] = true end
		elseif step.type == "objective" or step.type == "complete" then
			counts = (ns.OnQuest(q) and not ns.QuestReady(q)) or accepted[q]
		elseif step.type == "turnin" then
			counts = not ns.QuestDone(q) and (ns.OnQuest(q) or accepted[q])
		else
			counts = not R.IsDone(step, steps, i)
		end
		if counts then
			local cost = COST[step.type] or 30
			local sc, sx, sy = World(step.mapID, step.x, step.y)
			if sc and c then
				local trip = sc == c and U.Distance(x, y, sx, sy) / speed or LONG_TRIP * 1.5
				cost = cost + math.min(trip, LONG_TRIP)
			end
			if (plan.seconds + cost > budget and plan.steps > 0) or (xpGoal and plan.xp >= xpGoal) then
				break
			end
			plan.seconds = plan.seconds + cost
			plan.steps = plan.steps + 1
			plan.stopIndex, plan.stopStep = i, step
			if step.type == "turnin" then
				plan.turnins = plan.turnins + 1
				plan.xp = plan.xp + Planner.QuestXP(q)
			end
			if sc then
				c, x, y = sc, sx, sy
			end
			if step.type == "turnin" then
				atTurnin = { steps = plan.steps, turnins = plan.turnins, xp = plan.xp, seconds = plan.seconds,
					stopIndex = i, stopStep = step, c = c, x = x, y = y }
			end
		end
	end
	if not plan.stopStep then
		return nil
	end
	-- Don't stop halfway through a quest if a turn-in lands late enough in the session.
	if not xpGoal and plan.stopStep.type ~= "turnin" and atTurnin and atTurnin.seconds >= budget * 0.6 then
		c, x, y = atTurnin.c, atTurnin.x, atTurnin.y
		atTurnin.c, atTurnin.x, atTurnin.y = nil, nil, nil
		plan = atTurnin
	end
	if c then
		plan.inn, plan.innYards = InnNear(c, x, y)
	end
	return plan
end

-- Seconds until the next level from quest XP along the route ahead, or nil if the route
-- doesn't get there within a few hours. Cached for 30 seconds.
local ttlCache = { t = -100 }
function Planner.TimeToLevel()
	local now = GetTime()
	if now - ttlCache.t < 30 then
		return ttlCache.v
	end
	ttlCache.t = now
	ttlCache.v = nil
	local xp, maxXP = UnitXP("player"), UnitXPMax("player")
	if not (U.AreNumbers(xp, maxXP) and maxXP > 0) then
		return nil
	end
	local plan = Planner.Plan(240, maxXP - xp)
	if plan and plan.xp >= maxXP - xp then
		ttlCache.v = plan.seconds
	end
	return ttlCache.v
end

function Planner.Report(minutes)
	minutes = minutes or ns.db.options.sessionMinutes or 45
	local plan = Planner.Plan(minutes)
	if not plan then
		ns.Print("This plans a list of steps, and you have none loaded. Your loop is on the Quests page.")
		return nil
	end
	local xp, maxXP = UnitXP("player"), UnitXPMax("player")
	local share = ""
	if plan.xp > 0 and U.AreNumbers(xp, maxXP) and maxXP > 0 then
		share = string.format(" (%d%% of a level)", math.floor(plan.xp / maxXP * 100 + 0.5))
	end
	ns.Print("|cffffffff%d-minute plan:|r about %d steps and %d turn-ins, ~%s XP%s.", minutes, plan.steps,
		plan.turnins, U.FormatNumber(plan.xp), share)
	ns.Print("Stop after: %s", ns.Route.Describe(plan.stopStep))
	if plan.inn then
		ns.Print("Nearest inn to your stop: %s, %s (%s from there).", plan.inn[4], ns.MapName(plan.inn[1]),
			U.FormatDistance(plan.innYards))
	end
	ns.char.plan = { stopIndex = plan.stopIndex, made = time(), reached = false }
	return plan
end

-- Tell the player once when the route reaches the planned stop.
function Planner.Check()
	local p = ns.char.plan
	if not p or p.reached or not ns.Route.Steps() then
		return
	end
	local steps = ns.Route.Steps()
	local stop = steps[p.stopIndex]
	if ns.Route.BaseIndex() > p.stopIndex or (stop and ns.Route.IsDone(stop, steps, p.stopIndex)) then
		p.reached = true
		ns.Print("|cff66dd66You've reached tonight's planned stop.|r Marching Orders menu > Point the arrow to > The nearest inn.")
	end
end

ns:On("MarchingOrders_StepChanged", Planner.Check)
ns:On("MarchingOrders_QuestsChanged", Planner.Check)

ns:On("MarchingOrders_Ready", function()
	-- A fresh session (timer just started) gets a plan after the welcome-back recap.
	ns.After(9, function()
		local ends = ns.char.sessionEnd
		local minutes = ends and math.floor((ends - time()) / 60 + 0.5)
		if ns.Route.Steps() and ns.db.setupDone and ns.db.options.sessionAlert and minutes and minutes >= (ns.db.options.sessionMinutes or 45) - 1 then
			Planner.Report(minutes)
		end
	end)
end)
