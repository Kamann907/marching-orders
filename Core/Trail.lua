-- Marching Orders: a breadcrumb trail. Where you ran and how long it
-- took, so walking times and the ways through the hills come from real runs instead of straight lines, and a shortcut you
-- know isn't lost. Kept with the character on this PC; for testers, and only while "Record my play" is on.
-- MarchingOrdersCharDB.trail = { "map|when|how|x,y;dx,dy,dt;..." }: how = r on foot, m mounted, s swimming, g as a ghost;
-- coordinates in ten-thousandths of the map, dt in seconds. Points on a straight line are left out.
local _, ns = ...

local T = {}
ns.Trail = T

local EVERY, STEP, SEGMENT, KEPT = 2, 6, 6000, 160000 -- seconds between looks, yards that count, characters a piece and in all
local seg -- { map, how, x, y, t, wx, wy, dx, dy, parts, size }

local function On()
	return ns.char and ns.Recorder and ns.Recorder.IsActive() and ns.Tour and ns.Tour.Tester()
end

local function How()
	if UnitIsGhost and UnitIsGhost("player") then return "g" end
	if IsMounted and IsMounted() then return "m" end
	if IsSwimming and IsSwimming() then return "s" end
	return "r"
end

local function Total(list)
	local n = 0
	for _, s in ipairs(list) do n = n + #s end
	return n
end

-- The piece you're on goes to the end of the list; the oldest ones make room.
local function Close()
	local s = seg
	seg = nil
	if not s or #s.parts < 2 then return end
	local list = ns.char.trail or {}
	ns.char.trail = list
	list[#list + 1] = table.concat({ s.map, s.at, s.how, table.concat(s.parts, ";") }, "|")
	while #list > 1 and Total(list) > KEPT do table.remove(list, 1) end
end
T.Close = Close

function T.Tick()
	if not On() then return Close() end
	if (UnitOnTaxi and UnitOnTaxi("player")) or (IsInInstance and IsInInstance()) then return Close() end
	local map, x, y = ns.GetPlayerMapPos()
	local c, wx, wy = ns.MapToWorld(map, x, y)
	if not (c and x) then return Close() end
	local how, now = How(), GetTime()
	local px, py = math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5)
	if seg and (seg.map ~= map or seg.how ~= how or seg.size > SEGMENT) then Close() end
	if not seg then
		seg = { map = map, at = time(), how = how, x = px, y = py, t = now, wx = wx, wy = wy, parts = { px .. "," .. py }, size = 0 }
		return
	end
	local dx, dy = wx - seg.wx, wy - seg.wy
	local d = math.sqrt(dx * dx + dy * dy)
	if d < STEP then return end -- standing, or turning on the spot
	if d > 60 * math.max(1, (now - seg.t) / EVERY) then return Close() end -- a portal, a hearthstone
	local last = #seg.parts
	-- still the same way: move the last point along instead of adding one
	local straight = seg.dx and (dx * seg.dx + dy * seg.dy) / (d * math.sqrt(seg.dx * seg.dx + seg.dy * seg.dy)) > 0.992
	if straight and last > 1 and now - seg.t < 2.5 * EVERY then
		seg.px, seg.py, seg.pt = seg.px + px - seg.x, seg.py + py - seg.y, seg.pt + now - seg.t
	else
		last = last + 1
		seg.px, seg.py, seg.pt = px - seg.x, py - seg.y, now - seg.t
	end
	local old = seg.parts[last]
	seg.parts[last] = string.format("%d,%d,%d", seg.px, seg.py, math.floor(seg.pt + 0.5))
	seg.size = seg.size + #seg.parts[last] - (old and #old or -1)
	seg.x, seg.y, seg.t, seg.wx, seg.wy, seg.dx, seg.dy = px, py, now, wx, wy, dx, dy
end

ns:On("MarchingOrders_Ready", function() C_Timer.NewTicker(EVERY, ns.Protect(T.Tick)) end)
ns:On("PLAYER_LOGOUT", function() ns.Safe(Close) end)
