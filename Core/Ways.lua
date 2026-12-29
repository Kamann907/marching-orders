-- Marching Orders: the way there on foot. A walking map of
-- the world, baked offline (tools/ways) from the open walking maps of Shortest Path Forever: about 13,000 points with the best
-- way between neighbours (around cliffs, over bridges, through caves, off a ledge that's safe to jump, past the camps instead
-- of through them), and which ground is open enough to run straight across. From it:
--   * W.Cost(a, b): what a walk between two places really costs, for the planner (it used to be a straight line plus a third);
--   * W.Aim(...): where the arrow should point right now, so it leads around the hill instead of into it.
-- Everything is worked out on this PC while you play; without the data, or on a map it doesn't know, all of it steps aside.
local _, ns = ...

local W = {}
ns.Ways = W

local TILE, C, H = 1600 / 3, 67, 34 -- yards a tile, cells a tile, blocks of two cells a tile
local CELL = TILE / C
local BIT = { [0] = 1, 2, 4, 8, 16, 32, 64, 128 }
local floor, sqrt, abs, max, min, byte = math.floor, math.sqrt, math.abs, math.max, math.min, string.byte
-- What a way costs you on foot, for the arrow: its yards, half as much again through water, and a fifth more at most past mobs. (The
--
local WET, MOBS = 3, 1.2

------------------------------------------------------------------------
-- Reading the map
------------------------------------------------------------------------
local function Inflate(text)
	local E = C_EncodingUtil
	if not (text and E and E.DecodeBase64 and E.DecompressString) then return nil end
	local ok, raw = pcall(E.DecodeBase64, text)
	if not ok or not raw then return nil end
	ok, raw = pcall(E.DecompressString, raw, Enum and Enum.CompressionMethod and Enum.CompressionMethod.Zlib or 1)
	return ok and raw or nil
end

local world = {} -- [continent] = the map, or false
local loading = {}

local function Reader(s, at)
	return function()
		local v, step = 0, 1
		while true do
			local b = byte(s, at)
			at = at + 1
			if b < 128 then return v + b * step end
			v, step = v + (b - 128) * step, step * 128
		end
	end, function() return at end
end

-- Around the ones that are too much for you (Core/Perils.lua): every way from or to a point in their reach costs more, for the planner and
-- the arrow alike. Not forbidden: sometimes it's the only way, and what you want may stand next to them.
local DREAD = 260 -- yards of detour somebody like that is worth
local function Avoid(w, c)
	local near = ns.Peril and ns.Peril.On(c)
	if not near then return end
	local level, bad = ns.PlayerLevel(), {}
	for _, e in ipairs(near.all) do
		if ns.Peril.Threat(e, level) >= ns.Peril.TOOMUCH then
			local r = e.reach + 45
			for tx = max(0, floor((e.x - r - w.x0) / TILE)), min(w.nx - 1, floor((e.x + r - w.x0) / TILE)) do
				for ty = max(0, floor((e.y - r - w.y0) / TILE)), min(w.ny - 1, floor((e.y + r - w.y0) / TILE)) do
					local k = tx * w.ny + ty
					for n = w.first[k], w.first[k + 1] - 1 do
						if (w.px[n] - e.x) ^ 2 + (w.py[n] - e.y) ^ 2 < r * r then bad[n] = true end
					end
				end
			end
		end
	end
	local done = {}
	for n in pairs(bad) do
		for _, list in ipairs({ w.out[n], w.back[n] or {} }) do
			for i = 1, #list, 3 do
				local v, r = list[i], abs(list[i + 2])
				if not done[r] then done[r] = true w.foot[r] = w.foot[r] + DREAD end
				list[i + 1] = list[i + 1] + DREAD
				-- the same way as seen from its other end
				if not bad[v] then for _, l in ipairs({ w.out[v], w.back[v] or {} }) do for j = 1, #l, 3 do if abs(l[j + 2]) == r then l[j + 1] = l[j + 1] + DREAD end end end end
			end
		end
	end
	w.dread = bad
end

-- Past the herbs and the ore: what the arrow counts for a way with a place on
-- it where something you can take grows is a twentieth less, so of two ways that are as good as each other it takes that one. Only the arrow: the
-- order of your quests doesn't change for it.
local LURE, BESIDE = 0.95, 45
local function LureKey()
	if not ns.db or ns.db.options.lure == false then return "" end
	local out = {}
	for _, p in ipairs(ns.Professions and (ns.Professions.List()) or {}) do if (p.name == "Herbalism" or p.name == "Mining") and p.rank > 0 then out[#out + 1] = p.name .. math.floor(p.rank / 25) end end
	table.sort(out)
	return table.concat(out, ",")
end
local function Lure(w, c)
	local key = LureKey()
	if w.lureKey == key then return end
	for r, was in pairs(w.lured or {}) do w.foot[r] = was end
	w.lured, w.lureKey = {}, key
	if key == "" then return end
	local skill = {}
	for _, p in ipairs((ns.Professions.List())) do skill[p.name] = p.rank end
	local near = {}
	for _, run in ipairs(ns.GatherRuns or {}) do
		if (skill[run[2]] or 0) >= run[3] then
			for sx, sy in run[7]:gmatch("(%d+),(%d+)") do
				local mc, x, y = ns.MapToWorld(run[1], tonumber(sx) / 1000, tonumber(sy) / 1000)
				if mc == c then
					local tx, ty = floor((x - w.x0) / TILE), floor((y - w.y0) / TILE)
					if tx >= 0 and ty >= 0 and tx < w.nx and ty < w.ny then
						local k = tx * w.ny + ty
						for n = w.first[k], w.first[k + 1] - 1 do if (w.px[n] - x) ^ 2 + (w.py[n] - y) ^ 2 < BESIDE * BESIDE then near[n] = true end end
					end
				end
			end
		end
	end
	for n in pairs(near) do
		for _, list in ipairs({ w.out[n], w.back[n] or {} }) do
			for i = 1, #list, 3 do
				local r = abs(list[i + 2])
				if not w.lured[r] then w.lured[r] = w.foot[r] w.foot[r] = w.foot[r] * LURE end
			end
		end
	end
end
local function Decode(d, s, pause)
	local at = {} -- where each column starts: points a tile, x, y, ways a point, goes to, cost, flags, bends x, bends y, off the ground
	do
		local pos = 1
		for i = 1, 10 do
			local Size, Where = Reader(s, pos)
			local n = Size()
			at[i] = Where()
			pos = at[i] + n
		end
	end
	local w = { x0 = d.x0, y0 = d.y0, nx = d.nx, ny = d.ny, tiles = d.tiles, tile = {}, s = s, bx = at[8], by = at[9], fl = at[7],
		px = {}, py = {}, first = {}, out = {}, back = {}, bend = {}, from = {}, yards = {}, foot = {}, rows = {}, rowCount = 0, wanted = {}, pairs = {}, pairCount = 0,
		inside = {}, place = {}, low = {}, under = at[10], ground = d.ground, steps = {} }
	for key in (d.inside or ""):gmatch("%S+") do w.inside[key] = true end
	for key, n in (d.places or ""):gmatch("(%S-)=(%d+)") do w.place[key] = tonumber(n) end
	local px, py, first, low = w.px, w.py, w.first, w.low
	local Count = Reader(s, at[1])
	local n = 0
	for k = 0, d.nx * d.ny - 1 do
		first[k] = n + 1
		local tx, ty = d.x0 + floor(k / d.ny) * TILE, d.y0 + k % d.ny * TILE
		for _ = 1, Count() do
			local x = byte(s, at[2] + n)
			if x >= 128 then x, low[n + 1] = x - 128, true end -- (in a cave, under a bridge: not on the ground you see from above)
			px[n + 1] = tx + (x + 0.5) * CELL
			py[n + 1] = ty + (byte(s, at[3] + n) + 0.5) * CELL
			n = n + 1
		end
	end
	first[d.nx * d.ny] = n + 1
	w.n = n
	local out, back = w.out, w.back
	for i = 1, n do out[i] = {} end
	-- the other side's towns have guards: go around, unless there's no other way
	local side = UnitFactionGroup and UnitFactionGroup("player")
	local bad = side == "Horde" and 1 or 2
	local Ways, To, Cost = Reader(s, at[4]), Reader(s, at[5]), Reader(s, at[6])
	local r, bends = 0, 0
	for i = 1, n do
		if pause and i % 400 == 0 then pause() end
		for _ = 1, Ways() do
			r = r + 1
			local v = To()
			local to = i + (v % 2 == 0 and v / 2 or -(v - 1) / 2)
			local cost = Cost() * 2
			local flags = byte(s, at[7] + r - 1)
			w.bend[r], w.from[r] = bends, i
			do
				local x, y, sum = px[i], py[i], 0
				for k = bends, bends + flags % 32 - 1 do
					local dx, dy = byte(s, at[8] + k), byte(s, at[9] + k)
					dx, dy = (dx > 127 and dx - 256 or dx) * CELL, (dy > 127 and dy - 256 or dy) * CELL
					x, y, sum = x + dx, y + dy, sum + sqrt(dx * dx + dy * dy)
				end
				sum = sum + sqrt((px[to] - x) ^ 2 + (py[to] - y) ^ 2)
				w.yards[r] = sum
				local wet = byte(s, at[10] + r - 1) >= 2
				w.foot[r] = wet and sum * WET or max(sum, min(cost, sum * MOBS))
				if wet then cost = max(cost, w.foot[r]) end -- (the planner counts it the way the arrow will go)
			end
			bends = bends + flags % 32
			if floor(flags / 64 / bad) % 2 == 1 then cost, w.foot[r] = cost + 500, w.foot[r] + 500 end
			local o = out[i]
			local e = #o
			o[e + 1], o[e + 2], o[e + 3] = to, cost, r
			if floor(flags / 32) % 2 == 1 then
				o = out[to]
				e = #o
				o[e + 1], o[e + 2], o[e + 3] = i, cost, -r
			else -- one way: a ledge you can jump off
				o = back[to] or {}
				back[to] = o
				e = #o
				o[e + 1], o[e + 2], o[e + 3] = i, cost, r
			end
		end
	end
	Avoid(w, d.c)
	Lure(w, d.c)
	return w
end

-- The map of a continent, or nil. pause: called now and then while it's read the first time (about a tenth of a second in all).
function W.Load(c, pause)
	local w = world[c]
	if w ~= nil then return w or nil end
	if ns.db and ns.db.options.ways == false then return nil end
	if loading[c] then -- someone else is reading it
		if not pause then return nil end
		for _ = 1, 400 do if not loading[c] then break end pause() end
		return world[c] or nil
	end
	local d = ns.WayData and ns.WayData[c]
	if not d then world[c] = false return nil end
	loading[c] = true
	local s = Inflate(d.graph)
	if pause then pause() end
	d.c = c
	local got = s and Decode(d, s, pause) -- (no pcall around it: Lua 5.1 can't pause through one)
	loading[c] = nil
	world[c] = got or false
	return got or nil
end
function W.Ready(c) return world[c] or nil end
function W.Lure() for c, w in pairs(world) do if w then Lure(w, c) end end end -- your skill went up, or the option changed
ns:On("SKILL_LINES_CHANGED", function() ns.After(3, function() ns.Safe(W.Lure) end) end)
function W.Forget() world, loading = {}, {} end -- tests, and when the option changes

-- One tile: its open ground (a bit a cell) and where the points of its blocks are listed.
local function Tile(w, k)
	local t = w.tile[k]
	if t == nil then
		local s = Inflate(w.tiles[k])
		t = s and { s = s } or false
		if t then
			local bits = floor((C * C + 7) / 8)
			t.pal, t.n = bits + 1, byte(s, bits + 1)
			local Size, Where = Reader(s, bits + 2 + t.n * 2)
			local n = Size()
			t.out = Where()
			t.into = t.out + n
		end
		w.tile[k] = t
	end
	return t or nil
end

-- The point listed for a block, or nil when the nearest one in a straight line will do.
local function Listed(t, from, to, block)
	local s = t.s
	while from < to do
		local p = byte(s, from)
		from = from + 1
		local n, step = 0, 1
		while true do
			local b = byte(s, from)
			from = from + 1
			if b < 128 then n = n + b * step break end
			n, step = n + (b - 128) * step, step * 128
		end
		if block < n then
			if p == 0 then return nil end
			local at = t.pal + 1 + (p - 1) * 2
			return byte(s, at) + 256 * byte(s, at + 1) + 1
		end
		block = block - n
	end
end

-- The point nearest to a spot, on foot, and how far away it is in a straight line.
local function Node(w, x, y, inside)
	local tx, ty = floor((x - w.x0) / TILE), floor((y - w.y0) / TILE)
	if tx < 0 or ty < 0 or tx >= w.nx or ty >= w.ny then return nil end
	local px, py = w.px, w.py
	local t = Tile(w, tx * w.ny + ty)
	if t then
		local lx = min(C - 1, floor(((x - w.x0) / TILE - tx) * C))
		local ly = min(C - 1, floor(((y - w.y0) / TILE - ty) * C))
		local block = floor(lx / 2) * H + floor(ly / 2)
		local n = inside and Listed(t, t.into, #t.s + 1, block) or Listed(t, t.out, t.into, block)
		if n then return n, sqrt((px[n] - x) ^ 2 + (py[n] - y) ^ 2) end
	end
	local best, bestD
	for a = max(0, tx - 1), min(w.nx - 1, tx + 1) do
		for b = max(0, ty - 1), min(w.ny - 1, ty + 1) do
			local k = a * w.ny + b
			for i = w.first[k], w.first[k + 1] - 1 do
				local d = (px[i] - x) ^ 2 + (py[i] - y) ^ 2
				if not bestD or d < bestD then best, bestD = i, d end
			end
		end
	end
	return best, best and sqrt(bestD)
end

-- How much of the straight line between two spots is open ground: 1 = run straight there.
local function Open(w, x1, y1, x2, y2)
	local ax, ay, bx, by = (x1 - w.x0) / CELL, (y1 - w.y0) / CELL, (x2 - w.x0) / CELL, (y2 - w.y0) / CELL
	local m = max(1, floor(max(abs(floor(bx) - floor(ax)), abs(floor(by) - floor(ay)))))
	local ok, lastK, t = 0, nil, nil
	for i = 0, m do
		local gx, gy = floor(ax + (bx - ax) * i / m), floor(ay + (by - ay) * i / m)
		local tx, ty = floor(gx / C), floor(gy / C)
		if tx >= 0 and ty >= 0 and tx < w.nx and ty < w.ny then
			local k = tx * w.ny + ty
			if k ~= lastK then lastK, t = k, Tile(w, k) end
			if t then
				local cell = (gx - tx * C) * C + gy - ty * C
				if floor(byte(t.s, floor(cell / 8) + 1) / BIT[cell % 8]) % 2 == 1 then ok = ok + 1 end
			end
		end
	end
	return ok / (m + 1)
end

------------------------------------------------------------------------
-- The ground itself, step by step: from anywhere to the nearest points, and the last bit
-- to a spot, around every rock. Only the ground you see from above; caves and floors go by the points alone.
------------------------------------------------------------------------
local S = 8192 -- cells are numbered x * S + y over the whole continent
local STEP = { [0] = S, -S, 1, -1, S + 1, S - 1, 1 - S, -S - 1 } -- the eight steps, in the order of the bits
local DIR = { 7, 1, 6, 3, 0, 2, 5, 0, 4 } -- [(step x + 1) * 3 + step y + 2] = its bit
local UNIT = CELL / 5 -- a straight step counts 5, a slanted one 7; more along a wall, double in water

-- A tile's ground: a byte a cell (which steps you can take from there), then one bit a cell (water).
local function Ground(w, k)
	local s = w.steps[k]
	if s == nil then s = w.ground and w.ground[k] and Inflate(w.ground[k]) or false w.steps[k] = s end
	return s
end

local function CellAt(w, x, y) return floor((x - w.x0) / CELL) * S + floor((y - w.y0) / CELL) end
local function Middle(w, u) return w.x0 + (floor(u / S) + 0.5) * CELL, w.y0 + (u % S + 0.5) * CELL end

local function StepsFrom(w, u) -- 0: nobody stands there
	local gx, gy = floor(u / S), u % S
	local tx, ty = floor(gx / C), floor(gy / C)
	if tx < 0 or ty < 0 or tx >= w.nx or ty >= w.ny then return 0 end
	local s = Ground(w, tx * w.ny + ty)
	return s and byte(s, (gx - tx * C) * C + gy - ty * C + 1) or 0
end

-- Can you walk in a straight line from one cell to another?
local function Straight(w, u, v)
	local x, y = floor(u / S), u % S
	local dx, dy = floor(v / S) - x, v % S - y
	local m = max(abs(dx), abs(dy))
	local px, py = 0, 0
	for i = 1, m do
		local qx, qy = floor(dx * i / m + 0.5), floor(dy * i / m + 0.5)
		if floor(StepsFrom(w, (x + px) * S + y + py) / BIT[DIR[(qx - px + 1) * 3 + qy - py + 2]]) % 2 == 0 then return false end
		px, py = qx, qy
	end
	return true
end

-- The same, and not through a lake either (a stream is fine).
local function Clear(w, u, v, dry)
	if u == v then return true end
	if not Straight(w, u, v) then return false end
	if dry then return true end
	local x, y = floor(u / S), u % S
	local dx, dy = floor(v / S) - x, v % S - y
	local m, wet = max(abs(dx), abs(dy)), 0
	for i = 1, m do
		local gx, gy = x + floor(dx * i / m + 0.5), y + floor(dy * i / m + 0.5)
		local tx, ty = floor(gx / C), floor(gy / C)
		local s = Ground(w, tx * w.ny + ty)
		local c = (gx - tx * C) * C + gy - ty * C
		if s and floor(byte(s, C * C + floor(c / 8) + 1) / BIT[c % 8]) % 2 == 1 then
			wet = wet + 1
			if wet > 3 then return false end
		end
	end
	return true
end

-- Everything you can walk to from a cell, the closest first, until Stop(cell, how far) says so: how far each is, and from where.
local function Look(w, here, reach, Stop)
	local dist, prev = { [here] = 0 }, {}
	local list, top, b = { [0] = { here } }, 0, 0
	local nx, ny = w.nx, w.ny
	local lastK, s, ox, oy
	while b <= top do
		local now = list[b]
		if now then
			local i, u = 1, now[1]
			while u do
				if dist[u] == b then
					if Stop(u, b) then return dist, prev end
					local gx, gy = floor(u / S), u % S
					local tx, ty = floor(gx / C), floor(gy / C)
					local k = tx * ny + ty
					if k ~= lastK then lastK, s, ox, oy = k, tx >= 0 and ty >= 0 and tx < nx and ty < ny and Ground(w, k), tx * C, ty * C end
					if s then
						local c = (gx - ox) * C + gy - oy
						local m = byte(s, c + 1)
						if m > 0 then
							local one, two = 5, 7
							if m < 255 then one, two = 6, 9 end
							if floor(byte(s, C * C + floor(c / 8) + 1) / BIT[c % 8]) % 2 == 1 then one, two = 10, 14 end
							for d = 0, 7 do
								if m % 2 == 1 then
									local v, y = u + STEP[d], b + (d < 4 and one or two)
									local old = dist[v]
									if y <= reach and (not old or y < old) then
										dist[v], prev[v] = y, u
										local l = list[y]
										if l then l[#l + 1] = v else list[y] = { v } end
										if y > top then top = y end
									end
								end
								m = floor(m / 2)
							end
						end
					end
				end
				i = i + 1
				u = now[i]
			end
			list[b] = nil
		end
		b = b + 1
	end
	return dist, prev
end

-- The exact way from one cell to another: its cells and how long it is (in fifths of a cell), or nil when there's none within reach.
--
-- dry: over water as fast as over land (a ghost).
local function Direct(w, here, there, reach, dry)
	local hx, hy = floor(there / S), there % S
	local nx, ny = w.nx, w.ny
	local dist, prev, done = { [here] = 0 }, {}, {}
	local dx, dy = abs(floor(here / S) - hx), abs(here % S - hy)
	local b = dx > dy and 5 * dx + 2 * dy or 5 * dy + 2 * dx
	local list, top, cells = { [b] = { here } }, b, 0
	local lastK, s, ox, oy
	while b <= top and b <= reach do
		local now = list[b]
		if now then
			local i, u = 1, now[1]
			while u do
				if not done[u] then
					done[u] = true
					if u == there then
						local path = {}
						while u do path[#path + 1] = u u = prev[u] end
						local n = #path
						for k = 1, floor(n / 2) do path[k], path[n + 1 - k] = path[n + 1 - k], path[k] end
						return path, dist[there]
					end
					cells = cells + 1
					if cells > 14000 then return nil end
					local gx, gy = floor(u / S), u % S
					local tx, ty = floor(gx / C), floor(gy / C)
					local k = tx * ny + ty
					if k ~= lastK then lastK, s, ox, oy = k, tx >= 0 and ty >= 0 and tx < nx and ty < ny and Ground(w, k), tx * C, ty * C end
					if s then
						local c = (gx - ox) * C + gy - oy
						local m = byte(s, c + 1)
						if m > 0 then
							local one, two = 5, 7
							if m < 255 then one, two = 6, 9 end
							if not dry and floor(byte(s, C * C + floor(c / 8) + 1) / BIT[c % 8]) % 2 == 1 then one, two = 8, 11 end
							local g = dist[u]
							for d = 0, 7 do
								if m % 2 == 1 then
									local v = u + STEP[d]
									if not done[v] then
										local y, old = g + (d < 4 and one or two), dist[v]
										if not old or y < old then
											dist[v], prev[v] = y, u
											local ex, ey = floor(v / S) - hx, v % S - hy
											if ex < 0 then ex = -ex end
											if ey < 0 then ey = -ey end
											local f = y + (ex > ey and 5 * ex + 2 * ey or 5 * ey + 2 * ex)
											if f < b then f = b end
											local l = list[f]
											if l then l[#l + 1] = v else list[f] = { v } end
											if f > top then top = f end
										end
									end
								end
								m = floor(m / 2)
							end
						end
					end
				end
				i = i + 1
				u = now[i]
			end
			list[b] = nil
		end
		b = b + 1
	end
end

------------------------------------------------------------------------
-- Shortest ways through the points
------------------------------------------------------------------------
local hk, hv, hn = {}, {}, 0
local function Push(k, v)
	hn = hn + 1
	local i = hn
	while i > 1 do
		local p = floor(i / 2)
		if hk[p] <= k then break end
		hk[i], hv[i] = hk[p], hv[p]
		i = p
	end
	hk[i], hv[i] = k, v
end
local function Pop()
	local k, v = hk[1], hv[1]
	local lk, lv = hk[hn], hv[hn]
	hn = hn - 1
	local i = 1
	while true do
		local c = i * 2
		if c > hn then break end
		if c < hn and hk[c + 1] < hk[c] then c = c + 1 end
		if lk <= hk[c] then break end
		hk[i], hv[i] = hk[c], hv[c]
		i = c
	end
	hk[i], hv[i] = lk, lv
	return k, v
end

-- From one point outwards, as far as limit. back: the other way round (what it costs to get there from everywhere).
-- found: called for every point it settles, with the cost; true stops it. costs: other costs than the planner's, by way.
-- Returns the costs and, for back, where to go next.
local function Flood(w, from, limit, back, found, costs)
	local d, way = { [from] = 0 }, back and {} or nil
	hn = 0
	Push(0, from)
	while hn > 0 do
		local x, u = Pop()
		if x <= d[u] then
			if x > limit then d[u] = nil break end
			if found and found(u, x) then break end
			for pass = 1, 2 do
				local e = pass == 1 and w.out[u] or (back and w.back[u]) or nil
				if e then
					for i = 1, #e, 3 do
						local r = e[i + 2]
						-- backwards, the one-way ones in `out` don't count (they lead away), those in `back` do
						if not (back and pass == 1 and r > 0 and floor(byte(w.s, w.fl + r - 1) / 32) % 2 == 0) then
							local v, y = e[i], x + (costs and costs[r > 0 and r or -r] or e[i + 1])
							local old = d[v]
							if not old or y < old then
								d[v] = y
								if back then way[v] = pass == 1 and -r or r end -- the way from v to u
								Push(y, v)
							end
						end
					end
				end
			end
		end
	end
	return d, way
end

local function Gap(w, a, b) return sqrt((w.px[a] - w.px[b]) ^ 2 + (w.py[a] - w.py[b]) ^ 2) end

-- One pair far apart: straight for it, looking left and right only as far as needed. from, via: filled in with how it got there.
local function Reach(w, a, b, from, via)
	local px, py, out = w.px, w.py, w.out
	local gx, gy = px[b], py[b]
	local d, done = { [a] = 0 }, {}
	hn = 0
	local first = sqrt((px[a] - gx) ^ 2 + (py[a] - gy) ^ 2)
	local pull = not from and (first > 5000 and 1.6 or first > 2200 and 1.2) or 0.97 -- (across two zones it needn't be the very best way to be worth asking for: three times as quick)
	Push(first * pull, a)
	while hn > 0 do
		local _, u = Pop()
		if u == b then return d[u] end
		if not done[u] then
			done[u] = true
			local x, e = d[u], out[u]
			for i = 1, #e, 3 do
				local v = e[i]
				if not done[v] then
					local y, old = x + e[i + 1], d[v]
					if not old or y < old then
						d[v] = y
						if from then from[v], via[v] = u, e[i + 2] end
						Push(y + sqrt((px[v] - gx) ^ 2 + (py[v] - gy) ^ 2) * pull, v)
					end
				end
			end
		end
	end
end

-- What it costs from one point to another. Close by, one look around `a` answers for every point the planner has asked about so far.
local LOOK = 1300
local function Between(w, a, b)
	if a == b then return 0 end
	local gap = Gap(w, a, b)
	if gap < 800 then
		local row = w.rows[a]
		if row and row[b] then return row[b] end
		if not (row and w.wanted[b]) then -- (a point it was asked about before and isn't in the row is further on foot than the look)
			w.wanted[b] = true
			if not row then
				if w.rowCount > 600 then w.rows, w.rowCount = {}, 0 end
				w.rowCount = w.rowCount + 1
			end
			row = {}
			local wanted = w.wanted
			Flood(w, a, LOOK, false, function(u, x) if wanted[u] then row[u] = x end end)
			w.rows[a] = row
			if row[b] then return row[b] end
		end
	end
	local key = a * 65536 + b
	local far = w.pairs[key]
	if far == nil then
		if w.pairCount > 6000 then w.pairs, w.pairCount = {}, 0 end
		far = Reach(w, a, b) or false
		w.pairs[key], w.pairCount = far, w.pairCount + 1
	end
	return far or nil
end

local UNDER = { [1455] = true, [1458] = true } -- Ironforge lies in a mountain, the Undercity under a ruin

-- A place's own point: { c, x, y } in the world, with m, mx, my (its spot on a map) for the ones in caves.
local function Spot(w, p)
	if p.way == nil then
		local key = p.m and p.mx and (p.m .. ":" .. floor(p.mx * 1000 + 0.5) .. ":" .. floor(p.my * 1000 + 0.5))
		p.inside = p.inside or key and w.inside[key] or UNDER[p.m] or false
		p.way = key and w.place[key] -- (a place whose nearest point isn't the one you get there from)
		if p.way then p.off = sqrt((w.px[p.way] - p.x) ^ 2 + (w.py[p.way] - p.y) ^ 2) else p.way, p.off = Node(w, p.x, p.y, p.inside) end
		p.way = p.way or false
	end
	return p.way or nil
end

-- What the walk from one place to another costs, in yards of easy ground (water counts double, a way through a camp more), or nil
-- when the map can't say. Short legs over open ground are a straight line; long ones come from the points.
local FAR = 5600 -- yards: the longest walks somebody makes (Lakeshire to Farholde Keep, Everlook to Hyjal, Theramore to Gadgetzan by the coast)
W.FAR = FAR
function W.Cost(a, b, pause, any) -- any: however far (that takes a while: only for towns, see Far in Core/Loop.lua)
	local w = a.c == b.c and (world[a.c] or world[a.c] == nil and pause and W.Load(a.c, pause))
	if not w then return nil end
	local st = sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
	if st < 12 then return st end
	if st > FAR and not any then return nil end
	local na, nb = Spot(w, a), Spot(w, b)
	if not (na and nb) then return nil end
	local near, open
	if st < 320 and not a.inside and not b.inside then
		open = Open(w, a.x, a.y, b.x, b.y)
		near = st * (1.05 + 1.1 * (1 - open))
		if open >= 0.95 or st < 100 or na == nb then return near end
	end
	local d = Between(w, na, nb)
	if not d then return near or st * 3 end -- (no way on foot: a boat, or over water)
	local gap = Gap(w, na, nb)
	local k = max(0, min(1, (gap - 150) / 450))
	-- far apart, both ends' little ways to their points cancel out: what counts is how much longer than straight the way is
	local far = max(st, 0.91 * (k * st * d / max(gap, 1) + (1 - k) * (d + (a.off + b.off) * 0.45)))
	if near then
		local mix = min(1, max(0, (st - 100) / 220) + (open < 0.6 and 0.5 or 0))
		return near * (1 - mix) + far * mix
	end
	return far
end

-- A spot on a map as a place for W.Cost and W.Path: with the map it's on, because that says which floor is meant (Ironforge's
-- streets, not the mountain over them).
function W.Place(mapID, x, y)
	local c, wx, wy = ns.MapToWorld(mapID, x, y)
	return c and { c = c, x = wx, y = wy, m = mapID, mx = x, my = y } or nil
end

-- Yards on foot from where you stand to a spot on a map; `straight` when the map can't say.
function W.FromHere(mapID, x, y, straight)
	local here, there = W.Place(ns.GetPlayerMapPos()), W.Place(mapID, x, y)
	if not (here and there) or here.c ~= there.c then return straight end
	return W.Cost(here, there) or straight
end

------------------------------------------------------------------------
-- The arrow: where to point right now
------------------------------------------------------------------------
local guide -- { c, x, y, w, node, cost = {}, way = {}, line = { x, y, ... }, left = { yards from corner i on }, seg, ... }
local SEE, OFF, CLOSE = 450, 70, 420 -- yards: how far ahead it looks for a straight run; off the line; close enough for the exact way

-- The corners of one way, from the point it starts at to the one it ends at (that one left out). start: walked backwards, the
-- point it's walked from too.
local function Corners(w, r, line, start)
	local n = r > 0 and r or -r
	local from = w.from[n]
	local x, y = w.px[from], w.py[from]
	local at, count = w.bend[n], byte(w.s, w.fl + n - 1) % 32
	local pts = { x, y }
	for i = 0, count - 1 do
		local dx, dy = byte(w.s, w.bx + at + i), byte(w.s, w.by + at + i)
		x, y = x + (dx > 127 and dx - 256 or dx) * CELL, y + (dy > 127 and dy - 256 or dy) * CELL
		pts[#pts + 1], pts[#pts + 2] = x, y
	end
	if r > 0 then
		for i = 1, #pts do line[#line + 1] = pts[i] end
	else -- the same way, walked backwards: its own start is left out this time
		if start then
			local out = w.out[from]
			for k = 1, #out, 3 do if out[k + 2] == n then line[#line + 1], line[#line + 2] = w.px[out[k]], w.py[out[k]] end end
		end
		for i = #pts - 1, 3, -2 do line[#line + 1], line[#line + 2] = pts[i], pts[i + 1] end
	end
end

-- From where you stand over real ground to the points around: the one with the shortest way in all (0: straight to the target), the
-- corners on the way there. nil: you're not on the ground you see from above, or there's no point in reach.
local REACH, FARTHER = 126, 260 -- how far it looks, in fifths of a cell: 200 yards, then 410
local function Foot(w, px, py) -- the cell you stand on; squeezed in between: the closest one you can stand on
	local here = CellAt(w, px, py)
	if StepsFrom(w, here) > 0 then return here end
	local best, bestD
	for d = 0, 7 do
		local v = here + STEP[d]
		if StepsFrom(w, v) > 0 then
			local x, y = Middle(w, v)
			local e = (x - px) ^ 2 + (y - py) ^ 2
			if not bestD or e < bestD then best, bestD = v, e end
		end
	end
	return best
end
local function Pull(w, path) -- only the corners of it
	local line, i, n = {}, 1, #path
	while i < n do
		local to, misses = i + 1, 0
		for j = i + 2, n do
			if Straight(w, path[i], path[j]) then to, misses = j, 0 else misses = misses + 1 if misses > 4 then break end end
		end
		line[#line + 1], line[#line + 2] = Middle(w, path[to])
		i = to
	end
	return line
end
local function Near(g, px, py, Cost)
	local w = g.w
	if not w.ground then return nil end
	local here = Foot(w, px, py)
	if not here then return nil end
	for _, reach in ipairs({ REACH, FARTHER }) do
		local at, yards = {}, reach * UNIT
		for tx = max(0, floor((px - yards - w.x0) / TILE)), min(w.nx - 1, floor((px + yards - w.x0) / TILE)) do
			for ty = max(0, floor((py - yards - w.y0) / TILE)), min(w.ny - 1, floor((py + yards - w.y0) / TILE)) do
				local k = tx * w.ny + ty
				for n = w.first[k], w.first[k + 1] - 1 do if not w.low[n] then at[CellAt(w, w.px[n], w.py[n])] = n end end
			end
		end
		if g.there then at[g.there] = 0 end
		local cells, firstAt = {}, nil
		local dist, prev = Look(w, here, reach, function(u, b)
			if at[u] then cells[#cells + 1], firstAt = u, firstAt or b end
			return firstAt and b > firstAt + 70
		end)
		if #cells > 0 then
			local want = {}
			for _, u in ipairs(cells) do if at[u] > 0 then want[at[u]] = true end end
			Cost(want)
			local best, bestCost
			for _, u in ipairs(cells) do
				local n = at[u]
				local rest = n == 0 and 0 or g.cost[n]
				local all = rest and rest + dist[u] * UNIT
				if all and (not bestCost or all < bestCost) then best, bestCost = u, all end
			end
			if best then
				local path, u = {}, best
				while u do table.insert(path, 1, u) u = prev[u] end
				return at[best], Pull(w, path), bestCost
			end
		end
	end
end

-- Does this line pass somebody too much for you, where neither you nor what you want is next to them already?
local function Dreaded(g, px, py, line)
	if not ns.Peril or g.ghost then return false end
	local level, c = ns.PlayerLevel(), g.c
	if ns.Peril.At(c, px, py, level) or ns.Peril.At(c, g.x, g.y, level) then return false end
	local x, y = px, py
	for i = 1, #line - 1, 2 do
		local dx, dy = line[i] - x, line[i + 1] - y
		local n = max(1, floor(sqrt(dx * dx + dy * dy) / 25))
		for k = 1, n do if ns.Peril.At(c, x + dx * k / n, y + dy * k / n, level) then return true end end
		x, y = line[i], line[i + 1]
	end
	return false
end

-- The whole way from where you stand: corners and what's left from each.
local function Draw(g, px, py, inside)
	local w = g.w
	local function Cost(want) -- how far it is from the target to these points, one of them at least
		local found
		for n in pairs(want) do if g.cost[n] then found = true end end
		if found or g.all or not g.node then return found end
		local any = next(want)
		if not any then return nil end
		local stop
		repeat
			g.limit = max(g.limit * 2, Gap(w, any, g.node) * 2 + 800)
			g.cost, g.way = Flood(w, g.node, g.limit, true, function(u, x)
				if want[u] and not stop then stop = x + 600 end
				return stop and x > stop
			end, g.ghost and w.yards or w.foot)
			g.all = hn == 0
		until stop or g.all or g.limit > 20000
		return stop ~= nil
	end
	local line, low, best, long -- low[i]: corner i isn't on the ground you see from above, so there's no running straight to it
	-- close by: the exact way, step by step. (Through a cave or over a bridge can still be shorter: that's what the points know.)
	g.exact = nil
	local st = sqrt((g.x - px) ^ 2 + (g.y - py) ^ 2)
	if not inside and g.there and w.ground and st < CLOSE then
		local here = Foot(w, px, py)
		local path, cost = nil, nil
		if here then path, cost = Direct(w, here, g.there, 900, g.ghost) end
		if path then
			best, line, long, g.exact = 0, Pull(w, path), cost * UNIT, true
			if Dreaded(g, px, py, line) then long = long + 2 * DREAD end -- (step by step it knows nothing of elites: then the points may know better)
		end
	end
	if not inside and (not best or long > st * 1.5 + 60) then
		local b2, l2, c2 = Near(g, px, py, Cost)
		if b2 and (not best or c2 < long * 0.9 - 20) then best, line, g.exact = b2, l2, nil end
	end
	low = {}
	if not best then
		local a = Node(w, px, py, inside)
		if not a or not Cost({ [a] = true }) then return nil end
		-- Where to join: the best corner of the ways around your nearest point that you can run straight to.
		local bestCost, joined
		local px_, py_ = w.px, w.py
		local function Try(n, x, y, rest)
			local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if d < SEE and (not bestCost or d + rest < bestCost - 2) and Open(w, px, py, x, y) >= 1 then
				best, bestCost = n, d + rest
				return true
			end
		end
		if not w.low[a] then Try(a, px_[a], py_[a], g.cost[a]) end
		local e = w.out[a]
		for i = 1, #e, 3 do
			local n, r = e[i], e[i + 2]
			if g.cost[n] and not inside and byte(w.s, w.under + abs(r) - 1) % 2 == 0 then
				if Try(n, px_[n], py_[n], g.cost[n]) then joined = nil
				else -- a corner halfway along
					local part = {}
					Corners(w, r, part)
					local rest = g.cost[n]
					local x, y = px_[n], py_[n]
					for j = #part - 1, 1, -2 do
						rest = rest + sqrt((part[j] - x) ^ 2 + (part[j + 1] - y) ^ 2) * 1.1
						x, y = part[j], part[j + 1]
						if Try(n, x, y, rest) then
							joined = {}
							for q = j, #part do joined[#joined + 1] = part[q] end
						end
					end
				end
			end
		end
		if not best then best, joined = a, nil end
		line = joined or {}
		if not joined and w.low[best] then low[1] = true end
	end
	local u = best
	for _ = 1, 400 do
		if u == g.node or u == 0 then break end
		local r = g.way[u]
		if not r then return nil end
		local before = #line / 2
		if r < 0 then line[#line + 1], line[#line + 2] = w.px[u], w.py[u] end
		Corners(w, r, line)
		if byte(w.s, w.under + abs(r) - 1) % 2 == 1 then for i = before + 1, #line / 2 do low[i] = true end end
		if r > 0 then -- on to where this way ends
			local out, to = w.out[u], nil
			for i = 1, #out, 3 do if out[i + 2] == r then to = out[i] end end
			u = to
		else
			u = w.from[-r]
		end
		if not u then return nil end
	end
	if u ~= 0 then
		if #line == 0 or sqrt((w.px[g.node] - g.x) ^ 2 + (w.py[g.node] - g.y) ^ 2) > 4 then
			line[#line + 1], line[#line + 2] = w.px[g.node], w.py[g.node]
			low[#line / 2] = w.low[g.node]
		end
		line[#line + 1], line[#line + 2] = g.x, g.y
		low[#line / 2] = not g.there or nil
	else -- straight to the target, step by step
		local m = max(1, #line / 2)
		line[2 * m - 1], line[2 * m] = g.x, g.y
	end
	do -- corners on top of each other count once
		local out, flags, m = {}, {}, 0
		for i = 1, #line / 2 do
			local x, y = line[2 * i - 1], line[2 * i]
			if m > 0 and abs(out[2 * m - 1] - x) + abs(out[2 * m] - y) < 1 then flags[m] = flags[m] and low[i]
			else m = m + 1 out[2 * m - 1], out[2 * m], flags[m] = x, y, low[i] end
		end
		line, low = out, flags
	end
	-- the last point can lie behind the target: leave it out when you can run there straight
	local n = #line / 2
	if n >= 3 and not low[n] and not low[n - 2] and Open(w, line[2 * n - 5], line[2 * n - 4], g.x, g.y) >= 1 then
		line[2 * n - 3], line[2 * n - 2] = g.x, g.y
		line[2 * n - 1], line[2 * n] = nil, nil
		n = n - 1
	end
	g.low = low
	local left = { [n] = 0 }
	for i = n - 1, 1, -1 do left[i] = left[i + 1] + sqrt((line[2 * i + 1] - line[2 * i - 1]) ^ 2 + (line[2 * i + 2] - line[2 * i]) ^ 2) end
	g.line, g.left, g.n, g.seg = line, left, n, 0
	return true
end

-- The closest spot on the line from corner i to i + 1 (0 = from where you stood when it was drawn): distance squared, spot, share.
local function Closest(g, i, px, py)
	local line = g.line
	local ax, ay, bx, by = i > 0 and line[2 * i - 1] or g.sx, i > 0 and line[2 * i] or g.sy, line[2 * i + 1], line[2 * i + 2]
	local dx, dy = bx - ax, by - ay
	local len = dx * dx + dy * dy
	local s = len > 0 and max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / len)) or 0
	local x, y = ax + dx * s, ay + dy * s
	return (x - px) ^ 2 + (y - py) ^ 2, x, y
end

-- The big turns of the way. The
-- arrow holds one of these until you're there. What's closer to the straight line than WIDE you'll see for yourself: a rock, a
-- fence, a small hill. In a cave, a house or a city under a mountain it's TIGHT: there the walls are the way. (The pretend player of
-- tools/ways/walk.cpp, with nothing but the arrow: lost on 15 trips of 100 before, on 3 now, and it turns a quarter as often.)
local WIDE, TIGHT = 40, 7
local THERE, THERE_IN = 20, 9 -- yards: that turn's done
local function Turns(g)
	local line, low, n = g.line, g.low, g.n
	local keep = { [n] = true }
	local function At(i) if i > 0 then return line[2 * i - 1], line[2 * i] end return g.sx, g.sy end
	local function Split(a, b)
		if b - a < 2 then return end
		local ax, ay = At(a)
		local bx, by = At(b)
		local dx, dy = bx - ax, by - ay
		local len = dx * dx + dy * dy
		local most, at = 1, nil
		for i = a + 1, b - 1 do
			local x, y = At(i)
			local s = len > 0 and max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / len)) or 0
			local off = sqrt((ax + dx * s - x) ^ 2 + (ay + dy * s - y) ^ 2) / ((low[i] or g.tight) and TIGHT or WIDE)
			if off > most then most, at = off, i end
		end
		if at then
			keep[at] = true
			Split(a, at)
			Split(at, b)
		end
	end
	Split(0, n)
	local turns = {}
	for i = 1, n do if keep[i] then turns[#turns + 1] = i end end
	-- a turn you can run past, because the one after it lies in plain sight over open ground, isn't one
	local w, i = g.w, 1
	while w.ground and not g.tight and i < #turns do
		local a, b = i > 1 and turns[i - 1] or 0, turns[i + 1]
		local ax, ay = At(a)
		local bx, by = At(b)
		if not low[turns[i]] and not low[b] and not low[a] and (ax - bx) ^ 2 + (ay - by) ^ 2 < SEE * SEE and Clear(w, CellAt(w, ax, ay), CellAt(w, bx, by), g.ghost) then
			table.remove(turns, i)
			if i > 1 then i = i - 1 end
		else i = i + 1 end
	end
	g.turns, g.turn = turns, 1
end

-- Where to point: a spot in the world, the yards left on the way there, or nil (point straight at the target).
-- target: { mapID, x, y } on a map; tx, ty: the same in the world; map: the one you're on.
function W.Aim(c, px, py, target, tx, ty, map)
	if ns.db and ns.db.options.ways == false then return nil end
	local w = world[c]
	if not w or (UnitOnTaxi and UnitOnTaxi("player")) then return nil end
	local now = GetTime()
	local st = sqrt((px - tx) ^ 2 + (py - ty) ^ 2)
	local g = guide
	local ghost = target and target.corpse or nil -- (a ghost runs through camps and over water)
	if not g or g.c ~= c or g.x ~= tx or g.y ~= ty or g.ghost ~= ghost then
		local spot = { c = c, x = tx, y = ty, m = target and target.mapID, mx = target and target.x, my = target and target.y }
		local node = Spot(w, spot)
		g = { c = c, x = tx, y = ty, w = w, node = node, inside = spot.inside, cost = {}, way = {}, limit = 0, all = not node, at = 0, ghost = ghost }
		if not spot.inside then
			local cell = CellAt(w, tx, ty)
			if StepsFrom(w, cell) > 0 then g.there = cell end
		end
		guide = g
	end
	if st < 13 then return nil end
	if g.aim and now - g.at < 0.25 then return g.aim[1], g.aim[2], g.aim[3] + sqrt((g.aim[1] - px) ^ 2 + (g.aim[2] - py) ^ 2) end
	g.at, g.aim = now, nil
	local indoors = UNDER[map] or IsIndoors and IsIndoors() and true or false
	-- on the line, or off it?
	local seg, bestD, qx, qy
	if g.line then
		-- (a way can cross itself, over a tunnel say: a spot much further along only counts when the near ones are far off)
		local bestScore, nearest, nearD, nx, ny, nrest
		for i = g.seg, min(g.n - 1, g.seg + 8) do
			local d, x, y = Closest(g, i, px, py)
			local rest = g.left[i + 1] + sqrt((g.line[2 * i + 1] - x) ^ 2 + (g.line[2 * i + 2] - y) ^ 2)
			local score = sqrt(d) + 0.3 * max(0, (g.rest or rest) - rest - 12)
			if not bestScore or score < bestScore - 0.5 then bestScore, seg, bestD, qx, qy, g.near = score, i, d, x, y, rest end
			if not nearD or d < nearD - 1 then nearest, nearD, nx, ny, nrest = i, d, x, y, rest end
		end
		-- ... or when you've been on it for a few seconds: a shortcut of your own
		if nearest and nearest ~= seg and nearD < 225 then
			g.jump = g.jump or now
			if now - g.jump > 3 then seg, bestD, qx, qy, g.near, g.jump = nearest, nearD, nx, ny, nrest, nil end
		else
			g.jump = nil
		end
		g.rest = min(g.rest or g.near or 1e9, g.near or 1e9)
		if bestD > OFF * OFF then -- off it for two seconds: a new one from here
			g.astray = g.astray or now
			if now - g.astray > 2 then g.line = nil end
		else
			g.astray = nil
		end
	end
	if not g.line then
		if now < (g.wait or 0) then return nil end
		if not Draw(g, px, py, indoors) then g.wait = now + 5 return nil end
		g.drawn, g.sx, g.sy, g.turns, g.rest, g.near, g.astray, g.close = now, px, py, nil, nil, nil, nil, nil
		seg, bestD = 0, nil
		for i = 1, min(g.n - 1, 8) do -- the first corners may already lie behind you
			local d, x, y = Closest(g, i, px, py)
			if d < 30 * 30 and (not bestD or d < bestD - 1) then seg, bestD, qx, qy = i, d, x, y end
		end
	end
	g.seg = seg
	local line = g.line
	local here = g.left[min(g.n, seg + 1)] -- yards left from the line next to you
	if bestD then here = here + sqrt((line[2 * min(g.n, seg + 1) - 1] - qx) ^ 2 + (line[2 * min(g.n, seg + 1)] - qy) ^ 2) end
	-- close enough for the exact way there: once
	if g.there and not g.exact and not g.final and not indoors and st < CLOSE - 60 and here > 25 and w.ground then
		g.final, g.line = true, nil
		return W.Aim(c, px, py, target, tx, ty, map)
	end
	if not g.turns then
		g.tight = indoors
		Turns(g)
	end
	-- the turn you're on: until you're there, or past it
	local turns, k = g.turns, g.turn
	while k < #turns do
		local t = turns[k]
		local near = (g.low[t] or indoors) and THERE_IN or THERE
		if seg >= t or (line[2 * t - 1] - px) ^ 2 + (line[2 * t] - py) ^ 2 < near * near then k = k + 1 else break end
	end
	-- the one after it is in plain sight already: cut the corner
	if k < #turns and not indoors and w.ground and not g.low[turns[k]] and not g.low[turns[k + 1]] then
		local n = turns[k + 1]
		local nx, ny = line[2 * n - 1], line[2 * n]
		if (nx - px) ^ 2 + (ny - py) ^ 2 < SEE * SEE and Clear(w, CellAt(w, px, py), CellAt(w, nx, ny), g.ghost) then
			g.cut = g.cut == n and n or nil
			if g.cut then k, g.cut = k + 1, nil else g.cut = n end -- (twice in a row)
		else
			g.cut = nil
		end
	end
	local t = turns[k]
	local x, y, left = line[2 * t - 1], line[2 * t], g.left[t]
	-- you're walking away from it: you know a way of your own. Then the way is worked out again from where you are.

	local off = sqrt((x - px) ^ 2 + (y - py) ^ 2)
	if k ~= g.turn or not g.close then g.close = off end
	g.turn, g.close = k, min(g.close, off)
	if off > g.close + 25 and now - g.drawn > 2 then
		g.line = nil
		return W.Aim(c, px, py, target, tx, ty, map)
	end
	g.aim = { x, y, left }
	return x, y, left + off
end

-- The way ahead, corner by corner, for the dots on the maps: { x, y, x, y, ... } in the world, or nil while the arrow points straight.
function W.Line(c)
	local g = guide
	if not (g and g.line and g.c == c and g.aim) or GetTime() - g.at > 1.5 then return nil end
	local out = {}
	for i = g.seg + 1, g.n do out[#out + 1], out[#out + 2] = g.line[2 * i - 1], g.line[2 * i] end
	return out
end

-- The whole way between two places, to draw on a map: { x, y, x, y, ... } in the world, both ends included, or nil.
function W.Path(a, b)
	local w = a.c == b.c and world[a.c]
	local st = w and sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
	if not w or st > FAR then return nil end
	a.paths = a.paths or {}
	if a.paths[b] then return a.paths[b] end
	local line, low = { a.x, a.y }, { a.inside }
	local na, nb = Spot(w, a), Spot(w, b)
	if na and nb and na ~= nb and not (st < 300 and not a.inside and not b.inside and Open(w, a.x, a.y, b.x, b.y) >= 1) then
		local from, via, steps = {}, {}, {}
		if Reach(w, na, nb, from, via) then
			local u = nb
			while u ~= na do steps[#steps + 1] = via[u] u = from[u] end
			for i = #steps, 1, -1 do
				local before = #line / 2
				Corners(w, steps[i], line, steps[i] < 0)
				if byte(w.s, w.under + abs(steps[i]) - 1) % 2 == 1 then for k = before + 1, #line / 2 do low[k] = true end end
			end
			line[#line + 1], line[#line + 2] = w.px[nb], w.py[nb]
			low[#line / 2] = w.low[nb]
		end
	end
	line[#line + 1], line[#line + 2] = b.x, b.y
	low[#line / 2] = b.inside
	-- leave out the corners you can cut
	local out, n, i = { line[1], line[2] }, #line / 2, 1
	while i < n do
		local to, along, x, y = i + 1, 0, line[2 * i - 1], line[2 * i]
		for j = i + 1, min(n, i + 14) do
			along = along + sqrt((line[2 * j - 1] - line[2 * j - 3]) ^ 2 + (line[2 * j] - line[2 * j - 2]) ^ 2)
			local d = sqrt((line[2 * j - 1] - x) ^ 2 + (line[2 * j] - y) ^ 2)
			if j > i + 1 and d < SEE and not low[i] and not low[j] and along <= d * 1.45 + 30 and Open(w, x, y, line[2 * j - 1], line[2 * j]) >= 1 then to = j end
		end
		out[#out + 1], out[#out + 2] = line[2 * to - 1], line[2 * to]
		i = to
	end
	a.paths[b] = out
	return out
end

W.Open = function(c, x1, y1, x2, y2) return world[c] and Open(world[c], x1, y1, x2, y2) end
W.NodeAt = function(c, x, y, inside) if world[c] then return Node(world[c], x, y, inside) end end
W.Between = function(c, a, b) return world[c] and Between(world[c], a, b) end

-- Read this continent's map a few seconds after you log in or land, a little a frame.
local job
local function Prepare()
	local c = ns.MapToWorld(ns.GetPlayerMapPos())
	if not c or world[c] ~= nil or job then return end
	job = coroutine.create(function() W.Load(c, coroutine.yield) end)
	local function Step()
		if not job then return end
		local ok = coroutine.resume(job)
		if ok and coroutine.status(job) ~= "dead" then C_Timer.After(0.02, Step) return end
		job = nil
		if not ok then world[c], loading[c] = false, nil end
	end
	Step()
end
W.Prepare = Prepare
ns:On("MarchingOrders_Ready", function() ns.After(4, Prepare) end)
ns:On("ZONE_CHANGED_NEW_AREA", function() ns.After(3, Prepare) end)
ns:On("PLAYER_LEVEL_UP", function() ns.After(8, function() W.Forget() Prepare() end) end) -- (who's too much for you is another question now)
