-- Marching Orders: how each level went: time played at that level, deaths, quests handed in.
-- Fills in older levels from RestedXP's own tracking when it's installed (deaths and kills only).
local _, ns = ...
local U = ns.Util

local Levels = {}
ns.Levels = Levels

local function Store()
	ns.char.levels = ns.char.levels or {}
	return ns.char.levels
end

local function Now(level)
	level = level or ns.PlayerLevel()
	local s = Store()
	s[level] = s[level] or { t = 0, d = 0, q = 0 }
	return s[level]
end

local lastTick
local function Tick()
	local now = GetTime()
	if lastTick and now - lastTick < 120 then -- skip gaps (loading screens, AFK in the background)
		local cur = Now()
		cur.t = cur.t + (now - lastTick)
	end
	lastTick = now
end

-- RestedXP's per-level deaths and kills for this character, or {}.
local function RestedXP()
	local db = RXPCTrackingData
	if type(db) ~= "table" or type(db.profiles) ~= "table" then return {} end
	local name = UnitName("player")
	local key = type(db.profileKeys) == "table" and name and db.profileKeys[name]
	local p = key and db.profiles[key]
	local levels = type(p) == "table" and p.levels
	if type(levels) ~= "table" then return {} end
	local out = {}
	for lvl, l in pairs(levels) do
		if type(lvl) == "number" and type(l) == "table" then
			local kills = 0
			for _, z in pairs(type(l.mobs) == "table" and l.mobs or {}) do
				kills = kills + (type(z) == "table" and tonumber(z.count) or 0)
			end
			-- RestedXP counts every death twice on Forever (the game reports it twice): halve it.
			out[lvl] = { d = math.ceil((tonumber(l.deaths) or 0) / 2), k = kills }
		end
	end
	return out
end

-- Every level we know about: { [level] = { t?, d, q?, k? } }. Marching Orders' own numbers win.
function Levels.History()
	local out = {}
	for lvl, r in pairs(RestedXP()) do out[lvl] = { d = r.d, k = r.k } end
	for lvl, s in pairs(Store()) do
		local o = out[lvl] or {}
		o.t, o.d, o.q, o.full = s.t, math.max(s.d or 0, o.d or 0), s.q, s.full
		out[lvl] = o
	end
	return out
end

-- Average deaths and time over finished levels (time only from levels Marching Orders saw whole).
function Levels.Averages()
	local level, deaths, nD, time, nT = ns.PlayerLevel(), 0, 0, 0, 0
	for lvl, l in pairs(Levels.History()) do
		if lvl < level and lvl >= level - 10 then
			deaths, nD = deaths + (l.d or 0), nD + 1
			if l.t and l.t > 300 and l.full then time, nT = time + l.t, nT + 1 end
		end
	end
	return nD > 0 and deaths / nD or nil, nT > 0 and time / nT or nil
end

-- "Level 20 so far: 1h 12m, 0 deaths, 4 quests. Recent levels: 2.8 deaths each."
function Levels.Line()
	local cur = Now()
	local avgD, avgT = Levels.Averages()
	local parts = { U.FormatDuration(cur.t) }
	parts[#parts + 1] = cur.d .. (cur.d == 1 and " death" or " deaths")
	if cur.q > 0 then parts[#parts + 1] = cur.q .. (cur.q == 1 and " quest" or " quests") end
	local line = string.format("Level %d so far: %s.", ns.PlayerLevel(), table.concat(parts, ", "))
	if avgD then
		line = line .. string.format(" Last levels: %.1f deaths each%s.", avgD,
			avgT and (", " .. U.FormatDuration(avgT)) or "")
	end
	return line
end

function Levels.Died()
	local cur = Now()
	cur.d = cur.d + 1
end

ns:On("QUEST_TURNED_IN", function()
	local cur = Now()
	cur.q = cur.q + 1
end)
ns:On("PLAYER_LEVEL_UP", function(level)
	Tick()
	local prev = U.AreNumbers(level) and Store()[level - 1]
	if prev and prev.seenStart then prev.full = true end
	if U.AreNumbers(level) then Now(level).seenStart = true end
end)
ns:On("PLAYER_LOGOUT", Tick)
ns:On("MarchingOrders_Ready", function()
	lastTick = GetTime()
	C_Timer.NewTicker(10, ns.Protect(Tick))
end)
