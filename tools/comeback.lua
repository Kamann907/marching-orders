--
-- usage, from the repo:  [DAYS=7] [RACE=Human] [RULES=...] lua5.1 tools/comeback.lua . <character's saved file> <account's saved file>
local repo, charSV, acctSV = arg[1], arg[2], arg[3]
assert(repo and charSV and acctSV, "usage: lua5.1 tools/comeback.lua <repo> <character's saved file> <account's saved file>")
local function Saved(path, key)
	local text = assert(io.open(path)):read("*a"):gsub("MarchingOrders", "Marching Orders")
	local env = {}
	local chunk = assert(loadstring(text, path))
	setfenv(chunk, env)
	chunk()
	return env[key]
end
local function Clock(t) return os.date("!%m-%d %H:%M", t - 6 * 3600) end
local function Quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local db = Saved(charSV, "MarchingOrdersCharDB")
local ev = assert(db.recording and db.recording.events, "no recording in that file")
local last = ev[#ev].t
local FROM = tonumber(os.getenv("FROM") or "") or last - (tonumber(os.getenv("DAYS") or "") or 7) * 86400
local TO = tonumber(os.getenv("TO") or "") or last
local NEAR, GAP, APART = 0.03, 300, 600 -- a town: this share of the map across; one visit: no longer than this between two things done; and another visit: this long before

local names = {}
for _, file in ipairs({ "/Data/Quests.lua", "/Data/QuestsHorde.lua" }) do
	for line in io.lines(repo .. file) do
		local id, name, level = line:match('^%s*%[(%d+)%]="([^%^"]*)%^(%d*)')
		if id and not names[tonumber(id)] then names[tonumber(id)] = { name, tonumber(level) or 0 } end
	end
end

local visits = {}
for _, e in ipairs(ev) do
	if (e.k == "A" or e.k == "T") and e.q and e.m and e.x then
		local v = visits[#visits]
		if v and v.m == e.m and e.t - v.t1 <= GAP and math.abs(v.x - e.x) <= NEAR and math.abs(v.y - e.y) <= NEAR then v.t1 = e.t
		else visits[#visits + 1] = { t0 = e.t, t1 = e.t, m = e.m, x = e.x, y = e.y, l = e.l or 0 } end
	end
end
local function Had(q, t)
	local state
	for _, e in ipairs(ev) do
		if e.t > t then break end
		if e.q == q then if e.k == "A" then state = "log" elseif e.k == "T" then state = "done" elseif e.k == "X" then state = nil end end
	end
	return state
end
-- every quest taken in the days asked for, and the earlier visits to the same spot
local ask, taken = {}, {}
for _, e in ipairs(ev) do
	if e.k == "A" and e.q and e.m and e.x and e.t >= FROM and e.t <= TO then
		local a = { q = e.q, t = e.t, l = e.l or 0, chances = {} }
		for i, v in ipairs(visits) do
			if v.t1 < e.t - APART and v.t1 >= FROM - 7 * 86400 and v.m == e.m and math.abs(v.x - e.x) <= NEAR and math.abs(v.y - e.y) <= NEAR and not Had(e.q, v.t1) then
				a.chances[#a.chances + 1] = i
				ask[i] = ask[i] or {}
				ask[i][#ask[i] + 1] = e.q
			end
		end
		if #a.chances > 0 then taken[#taken + 1] = a end
	end
end
-- this build's word at each of those visits
local word, runs = {}, 0
for i, ids in pairs(ask) do
	local v = visits[i]
	local cmd = string.format("LATE=1 AT=%d MAP=%d X=%.4f Y=%.4f BOARD=1 WHY=%s lua5.1 %s %s %s %s one 2>&1", v.t1 + 1, v.m, v.x, v.y, table.concat(ids, ","), Quote(repo .. "/tools/replay.lua"), Quote(repo), Quote(charSV), Quote(acctSV))
	local pipe = assert(io.popen(cmd))
	local out = pipe:read("*a")
	pipe:close()
	runs = runs + 1
	word[i] = {}
	for id, r in out:gmatch("WHY (%d+) ([^\n]*)") do word[i][tonumber(id)] = r end
	if out:find("NOLIST") then for _, id in ipairs(ids) do word[i][id] = word[i][id] or "no list" end end
end
local function Closed(r) return not r or r:find("^opens later") or r:find("^can't be picked up") or r == "not in the data" end

-- older ones (days and levels before) are mostly quests that were rightly left for later.
local back, soon, by, onList, onSoon = {}, {}, {}, 0, 0
for _, a in ipairs(taken) do
	for _, i in ipairs(a.chances) do
		local r = word[i][a.q]
		if not Closed(r) then
			a.first, a.why = visits[i], r
			break
		end
	end
	if a.first then
		back[#back + 1] = a
		if a.why == "on the list" then onList = onList + 1 end
		if a.first.l >= a.l - 1 then
			soon[#soon + 1] = a
			by[a.why] = (by[a.why] or 0) + 1
			if a.why == "on the list" then onSoon = onSoon + 1 end
		end
	end
end
print(string.format("%s to %s (his clock): %d quests taken from somebody he had stood next to before, %d moments asked", Clock(FROM), Clock(TO), #taken, runs))
print(string.format("CAME BACK FOR   %d quests that were open at an earlier visit; this build's list at that first chance has %d of them", #back, onList))
print(string.format("SOON            %d of them at the same level or one below; this build's list at that first chance has %d of them", #soon, onSoon))
local order = {}
for r, n in pairs(by) do order[#order + 1] = { r, n } end
table.sort(order, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
for _, o in ipairs(order) do print(string.format("    %-44s %2d", o[1], o[2])) end
table.sort(back, function(a, b) return a.t < b.t end)
for _, a in ipairs(back) do
	local n = names[a.q]
	print(string.format("%s %s  L%-2d %-34s [%s]  open since %s at L%-2d (%5d min before)  %s", a.first.l >= a.l - 1 and "soon " or "     ", Clock(a.t), a.l, (n and n[1] or ("#" .. a.q)):sub(1, 34), n and n[2] or "?", Clock(a.first.t1), a.first.l, (a.t - a.first.t1) / 60, a.why))
end
