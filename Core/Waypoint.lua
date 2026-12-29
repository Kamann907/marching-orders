-- Marching Orders: the current navigation target (route step or manual /mo way point) and the map pin.
local _, ns = ...
local U = ns.Util

local Waypoint = {}
ns.Waypoint = Waypoint

local function Plain(v)
	if type(v) == "number" and not (issecretvalue and issecretvalue(v)) then
		return v
	end
end

-- The game's own marker for a quest in the log: its next-zone waypoint, else the nearest
-- objective or turn-in blob on the player's or the step's map. Cached for a second.
local pinCache = {}
function Waypoint.QuestPin(questID, stepMap)
	local now = GetTime()
	local c = pinCache[questID]
	if c and now - c.t < 1 then
		return c.pin
	end
	local pin
	local QL = C_QuestLog
	if QL.GetNextWaypoint then
		local ok, m, x, y = pcall(QL.GetNextWaypoint, questID)
		if ok and Plain(m) and m > 0 and Plain(x) and Plain(y) then
			pin = { mapID = m, x = x, y = y }
		end
	end
	if not pin and QL.GetQuestsOnMap then
		local pMap, px, py = ns.GetPlayerMapPos()
		local best, bestD
		for _, mapID in ipairs({ pMap, stepMap }) do
			local ok, list = pcall(QL.GetQuestsOnMap, mapID)
			if ok and type(list) == "table" then
				for _, info in ipairs(list) do
					if info.questID == questID and not info.isMapIndicatorQuest and Plain(info.x) and Plain(info.y) then
						local d = 0
						if px and mapID == pMap then
							d = (info.x - px) ^ 2 + (info.y - py) ^ 2
						elseif px then
							d = 10 -- other map: only if nothing on this one
						end
						if not bestD or d < bestD then
							best, bestD = { mapID = mapID, x = info.x, y = info.y }, d
						end
					end
				end
			end
		end
		pin = best
	end
	pinCache[questID] = { t = now, pin = pin }
	return pin
end

-- Should this step point at the game's quest marker instead of the route's coordinates?
local function UseQuestPin(step)
	local q = step.questID
	if not q or not ns.OnQuest(q) then
		return false
	end
	if step.type == "turnin" then
		return (step.pin or not step.x) and ns.QuestReady(q)
	end
	if step.type == "objective" or step.type == "complete" then
		return step.pin or not step.x
	end
	return false
end

-- Yards between two map points on the same continent, or nil.
local function Yards(m1, x1, y1, m2, x2, y2)
	local c1, wx1, wy1 = ns.MapToWorld(m1, x1, y1)
	local c2, wx2, wy2 = ns.MapToWorld(m2, x2, y2)
	if c1 and c1 == c2 then
		return U.Distance(wx1, wy1, wx2, wy2)
	end
end

-- Where the route says to go for this step: the next walking leg, the game's quest marker, or the step.
local function RouteTarget(step)
	if not (step.mapID and step.x) then
		local pin = UseQuestPin(step) and Waypoint.QuestPin(step.questID, step.mapID)
		if pin then
			return { mapID = pin.mapID, x = pin.x, y = pin.y, label = ns.Route.Describe(step), quest = true }
		end
		return nil
	end
	-- Multi-leg directions (flight master, dock, road): point at the next leg not yet reached.
	if step.via then
		local route = ns.char.route
		local from = route.via or 1
		local here = C_Map.GetBestMapForUnit("player")
		-- Left the current leg's map (took the flight or boat)? Jump to the first leg on this map.
		local cur = step.via[from]
		if cur and cur.mapID ~= here then
			local jumped = false
			for i = from + 1, #step.via do
				if step.via[i].mapID == here then
					from, jumped = i, true
					break
				end
			end
			if not jumped and here == step.mapID then
				from = #step.via + 1
			end
		end
		-- Well past a leg already (took a flight or a shortcut)? Skip it: you're much closer to the
		-- point after it than the leg itself is.
		local pMap, px, py = ns.GetPlayerMapPos()
		while px and step.via[from] do
			local leg, nxt = step.via[from], step.via[from + 1] or step
			local mine = Yards(pMap, px, py, nxt.mapID, nxt.x, nxt.y)
			local legs = Yards(leg.mapID, leg.x, leg.y, nxt.mapID, nxt.x, nxt.y)
			-- ...or you're already closer to the destination than the next leg is.
			local meGoal = Yards(pMap, px, py, step.mapID, step.x, step.y)
			local nextGoal = Yards(nxt.mapID, nxt.x, nxt.y, step.mapID, step.x, step.y)
			if (mine and legs and mine < legs * 0.5 - 50)
				or (meGoal and nextGoal and nxt ~= step and meGoal < nextGoal * 0.5) then
				from = from + 1
			else
				break
			end
		end
		route.via = from
		local leg = step.via[from]
		if leg then
			return { mapID = leg.mapID, x = leg.x, y = leg.y, label = leg.label or ns.Route.Describe(step), leg = from }
		end
	end
	local pin = UseQuestPin(step) and Waypoint.QuestPin(step.questID, step.mapID)
	if pin then
		return { mapID = pin.mapID, x = pin.x, y = pin.y, label = ns.Route.Describe(step), quest = true }
	end
	return { mapID = step.mapID, x = step.x, y = step.y, label = ns.Route.Describe(step) }
end

-- How to get to a place: the flight master first when flying is clearly quicker, the dock when it's across the sea, else straight
-- there.
local dock = {}
local function Way(t)
	if t.boat then return ns.Flight.LegFor(t) or t end
	local now, key = GetTime(), t.mapID .. ":" .. t.x .. ":" .. t.y
	if dock.key ~= key or now - dock.t > 1 or now < dock.t then dock.key, dock.t, dock.to = key, now, ns.Loop.Crossing(t.mapID, t.x, t.y) end
	if dock.to then return ns.Flight.LegFor(dock.to) or dock.to end
	return ns.Flight.LegFor(t) or t
end

-- You died: your body comes before everything
-- else, and when you're up again the arrow is back where it was. The game knows where it lies; where it happened is the spare.
local died
local function Is(fn)
	local ok, v = pcall(fn or error, "player")
	return ok and not U.IsSecret(v) and v and true or false
end
function Waypoint.Corpse()
	if Is(UnitIsGhost) then
		for _, m in ipairs({ C_Map.GetBestMapForUnit("player") or 0, died and died.mapID or 0 }) do
			local ok, pos = pcall(C_DeathInfo and C_DeathInfo.GetCorpseMapPosition or error, m)
			if ok and pos then
				local x, y = pos:GetXY()
				if Plain(x) and Plain(y) and (x > 0 or y > 0) then return { mapID = m, x = x, y = y, label = "Back to your body", corpse = true } end
			end
		end
		return died and { mapID = died.mapID, x = died.x, y = died.y, label = "Back to your body", corpse = true } or nil
	end
	if Is(UnitIsDead) and not Is(UnitIsFeignDeath) then return { say = "You died", label = "Release: the arrow takes you back", corpse = true } end
end
ns:On("PLAYER_DEAD", function()
	local m, x, y = ns.GetPlayerMapPos()
	died = x and { mapID = m, x = x, y = y } or nil
end)
for _, e in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
	ns:On(e, function() ns.After(0.2, function()
		Waypoint.UpdateMapPin()
		ns:Fire("MarchingOrders_TargetChanged")
	end) end)
end

-- Manual waypoint wins over the route step until it is reached or cleared. Next to RestedXP
-- (helper mode) Marching Orders only points where you asked it to: never at its own background route.
-- Second value: true when it's a spot you asked for.
function Waypoint.Target()
	local body = Waypoint.Corpse()
	if body then return body, false end
	local where, left = ns.Flight.Air()
	if where ~= nil then -- nothing to walk to up there
		local next_ = ns.Loop.On() and not ns.Gold.On() and ns.Loop.Hubs(1)[1]
		return { say = not where and "In the air" or left and left > 2 and string.format("%s in %d:%02d", where, math.floor(left / 60), math.floor(left % 60)) or left and "Landing at " .. where or "On the way to " .. where,
			label = next_ and "Then " .. ns.Loop.HubTitle(next_, true) or "Sit back", air = true, left = left, where = where }, false
	end
	local manual = ns.char and ns.char.manualWaypoint
	if manual then
		return Way(manual), true
	end
	-- the quest planner, when it's running: next to RestedXP too, because you started it
	-- (a gold run comes first: the planner waits for you on the stop you left it at)
	local loop = ns.Gold and ns.Gold.Target() or ns.Loop and ns.Loop.Target()
	if loop then
		return loop.say and loop or Way(loop), false
	end
	if ns.HelperMode() then
		return nil
	end
	local step = ns.Route.Current()
	if not step then
		return nil
	end
	local target = RouteTarget(step)
	-- A learned flight path that's clearly faster than walking there beats the walking directions.
	if target and step.type ~= "hearth" and step.type ~= "fly" and step.type ~= "boat" then
		local flight = ns.Flight.LegFor(target)
		if flight then
			return flight, false
		end
	end
	return target, false
end

-- Close enough that an arrow would only spin: where the mobs are (target.area = how far their camp reaches), or in front of who
-- you're here for. In at one distance and out again only a good bit further off, so it doesn't change its mind on the edge.
local there = {}
function Waypoint.There(target, yards)
	if target.rest ~= nil then return target.rest end -- (the loop knows every place they stand at: Core/Loop.lua, Hunt)
	local key = target.mapID .. ":" .. target.x .. ":" .. target.y
	if there.key ~= key then there.key, there.on = key, false end
	local near = target.area or target.corpse and 30 or 6
	there.on = yards <= (there.on and near * 1.4 + 6 or near)
	return there.on
end

-- distance (yards, straight) and arrow angle relative to facing, or nil plus a reason; the target; the yards left on foot when
-- the arrow follows a way; where it points and where you are, in the world.
function Waypoint.Compute()
	local target = Waypoint.Target()
	if not target then
		return nil, "none"
	end
	if target.say then return nil, "say", target end -- nothing to walk to: "Use your hearthstone"
	local pMap, px, py = ns.GetPlayerMapPos()
	if not px then
		return nil, "nopos"
	end
	local pc, pwx, pwy = ns.MapToWorld(pMap, px, py)
	local tc, twx, twy = ns.MapToWorld(target.mapID, target.x, target.y)
	if not (pc and tc) then
		return nil, "nopos"
	end
	if pc ~= tc then
		return nil, "continent", target
	end
	local yards = U.Distance(pwx, pwy, twx, twy)
	-- where to turn next on the way there, and how far that way still is (Core/Ways.lua); nil: straight at it
	local nx, ny, left
	if ns.Ways then nx, ny, left = ns.Ways.Aim(pc, pwx, pwy, target, twx, twy, pMap) end
	local facing = GetPlayerFacing()
	local angle
	if U.AreNumbers(facing) then
		angle = U.WrapAngle(U.Bearing(pwx, pwy, nx or twx, ny or twy) - facing)
	end
	return yards, angle, target, left, nx or twx, ny or twy, pwx, pwy
end

-- radius: how close counts as arrived (10 yards for an NPC; a wandering beast's camp needs more). near: you asked for the nearest
-- one ("trainer:HUNTER", "inn"), so the arrow goes over to another when that one's quicker to get to by then.
function Waypoint.SetManual(mapID, x, y, label, radius, near)
	ns.char.manualWaypoint = { mapID = mapID, x = x, y = y, label = label or "Waypoint", radius = radius, near = near }
	Waypoint.UpdateMapPin()
	ns:Fire("MarchingOrders_TargetChanged")
end

function Waypoint.Renew()
	local m = ns.char and ns.char.manualWaypoint
	if not (m and m.near) or (UnitOnTaxi and UnitOnTaxi("player")) or (InCombatLockdown and InCombatLockdown()) then return end
	local kind = m.near:match("^trainer:(.+)$")
	local t = kind and ns.Helpers.NearestTrainer(kind) or m.near == "inn" and ns.Session.NearestInn() or nil
	if not t or t.mapID == m.mapID and math.abs(t.x - m.x) < 0.002 and math.abs(t.y - m.y) < 0.002 then return end
	local map, x, y = ns.GetPlayerMapPos()
	local there = map and ns.Loop.TravelBetween(map, x, y, m.mapID, m.x, m.y)
	if not there or not t.seconds or t.seconds > there * 0.75 - 10 then return end
	Waypoint.SetManual(t.mapID, t.x, t.y, t.name .. (kind and " (trainer)" or " (inn)"), m.radius, m.near)
	ns.Print("%s in %s is quicker to get to from here: the arrow goes there now.", t.name, ns.MapName(t.mapID))
end
ns:On("MarchingOrders_Ready", function() C_Timer.NewTicker(6, ns.Protect(Waypoint.Renew)) end)

function Waypoint.ClearManual()
	if ns.char.manualWaypoint then
		ns.char.manualWaypoint = nil
		Waypoint.UpdateMapPin()
		ns:Fire("MarchingOrders_TargetChanged")
	end
end

-- Mirror the target as Blizzard's map pin, so it also shows on the world map and minimap.
-- Next to RestedXP only a spot you asked for gets the pin, and only that pin is cleared again
--.
local pinnedManual, pinned = false, nil
local function Spot(t) return t and t.mapID and t.mapID .. ":" .. t.x .. ":" .. t.y or nil end
function Waypoint.UpdateMapPin()
	if not C_Map.SetUserWaypoint then return end
	local asked = select(2, Waypoint.Target())
	if not ns.db.options.mapPin and not asked then -- (a spot you asked the arrow for yourself still gets the pin: nothing else marks it)
		-- Off: and the one we set goes.


		if (pinned or not ns.db.pinOff) and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then pcall(C_Map.ClearUserWaypoint) end
		pinned, pinnedManual, ns.db.pinOff = nil, false, true
		return
	end
	local target = Waypoint.Target()
	if target and (target.corpse or target.air) then target = nil end -- (the game marks your body itself; in the air there's nothing to mark)
	pinned = Spot(target)
	if ns.NoRoute() then -- (and never a pin you put on the map yourself)
		if target and C_Map.CanSetUserWaypointOnMap(target.mapID) then
			pinnedManual = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(target.mapID, target.x, target.y))
		elseif pinnedManual then -- cleared, or a new spot on a map that takes no pin: don't leave the old one
			pinnedManual = false
			if C_Map.HasUserWaypoint() then pcall(C_Map.ClearUserWaypoint) end
		end
		return
	end
	if target and C_Map.CanSetUserWaypointOnMap(target.mapID) then
		pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(target.mapID, target.x, target.y))
	elseif C_Map.HasUserWaypoint() then
		pcall(C_Map.ClearUserWaypoint)
	end
end

-- Called from the arrow's update loop with the latest distance.
function Waypoint.OnDistance(yards)
	local target, manual = Waypoint.Target()
	if Spot(target) ~= pinned and not (target and target.corpse) then Waypoint.UpdateMapPin() end -- (landed, or off to the gryphons: the pin comes along)
	if target and (target.flight or target.boat or target.corpse) then
		return -- standing at the flight master, the dock or your body isn't arriving
	elseif manual and yards <= (ns.char.manualWaypoint.radius or 10) then
		ns.Print("Arrived at %s.", ns.char.manualWaypoint.label)
		Waypoint.ClearManual()
	elseif not manual then
		if target and target.loop then
			return -- (the planner watches the quest log)
		elseif target and target.leg then
			if yards <= 25 then
				ns.char.route.via = target.leg + 1 -- reached this leg; next one
				Waypoint.UpdateMapPin()
			end
		else
			ns.Route.CheckArrival(yards)
		end
	end
end

ns:On("MarchingOrders_StepChanged", function()
	Waypoint.UpdateMapPin()
	ns:Fire("MarchingOrders_TargetChanged")
end)
ns:On("MarchingOrders_Ready", function()
	ns.After(3, Waypoint.UpdateMapPin)
end)
-- Objectives finishing can move the game's quest marker (objective area -> turn-in NPC).
ns:On("MarchingOrders_QuestsChanged", function()
	pinCache = {}
	Waypoint.UpdateMapPin()
end)
