-- Marching Orders: every quest on Forever, read from Data/Quests.lua one line at a time, and which of them this
-- character can pick up right now (level, race, class, what has to be done first).
local _, ns = ...
local U = ns.Util

local Q = {}
ns.Quests = Q

local parsed = {}

local function Split(s, sep, out)
	local n, from = 0, 1
	out = out or {}
	while true do
		local at = s:find(sep, from, true)
		n = n + 1
		out[n] = s:sub(from, at and at - 1 or nil)
		if not at then return out, n end
		from = at + 1
	end
end

local function Spot(s)
	local m, x, y, name = s:match("^(%d+),(%d+),(%d+),?(.*)$")
	if not m then return nil end
	local who, npc = name:match("^(.-)#(%d+)$") -- (a creature's number: somebody you can target, not a board or a crate)
	name = (who or name):gsub("%s+", " "):gsub("`", '"')
	return { m = tonumber(m), x = tonumber(x) / 1000, y = tonumber(y) / 1000, name = name ~= "" and name or nil, npc = tonumber(npc) }
end

local function IDs(s)
	if not s or s == "" then return nil end
	local out = {}
	for id in s:gmatch("%d+") do out[#out + 1] = tonumber(id) end
	return out
end

-- { id, name, level, min, xp, seen (the XP is the real one), bonus (a dungeon's quest without a dungeon in the data), elite, dungeon, skill, rep, races, classes, giver, taker, parts, any, all,
--   excl, next, parent, lead, door, needs (exactly what it asks for: { kind = "s" skill | "r" reputation | "?", id, sign, value }), found (starts from something lying there) }
-- parts: { kind = "k" kill | "i" item off mobs | "o" gather | "e" go there | "v" buy | "x" unknown, work, name, spots, mob,
--   seats (how many places there are for them on that map), one (a single creature, at any of those) }
function Q.Get(id)
	local q = parsed[id]
	if q ~= nil then return q or nil end
	local line = ns.QuestLines and ns.QuestLines[id]
	if not line then
		parsed[id] = false
		return nil
	end
	local f = Split(line, "^")
	local flags = f[5] or ""
	q = { id = id, name = f[1], level = tonumber(f[2]) or 0, min = tonumber(f[3]) or 1, xp = tonumber(f[4]) or 0,
		elite = flags:find("e", 1, true) and true or nil, dungeon = flags:find("d", 1, true) and true or nil,
		skill = flags:find("s", 1, true) and true or nil, seen = flags:find("x", 1, true) and true or nil, bonus = flags:find("b", 1, true) and true or nil, guess = flags:find("g", 1, true) and true or nil, rep = flags:find("p", 1, true) and true or nil,
		races = IDs(f[6]), classes = IDs(f[7]), giver = Spot(f[8] or ""), taker = Spot(f[9] or ""), parts = {},
		any = IDs(f[11]), all = IDs(f[12]), excl = IDs(f[13]), next = IDs(f[14]), parent = IDs(f[15]), lead = IDs(f[16]), door = tonumber(f[17] or ""),
		found = flags:find("i", 1, true) and true or nil }
	for word in (f[18] or ""):gmatch("[^,]+") do
		local kind, what, sign, value = word:match("^([sr])(%d+)([<>])(%-?%d+)$")
		q.needs = q.needs or {}
		q.needs[#q.needs + 1] = kind and { kind = kind, id = tonumber(what), sign = sign, value = tonumber(value) } or { kind = "?" }
	end
	if f[10] and f[10] ~= "" then
		for _, p in ipairs((Split(f[10], ";"))) do
			local b = Split(p, ":")
			local many, fights, seats, one = (b[2] or ""):match("^(%d+)~?(%d*)%*?(%d*)(!?)$") -- (10 of them, 15 fights: others share their spots; 23 places)
			local part = { kind = b[1], work = tonumber(many) or 1, fights = tonumber(fights), seats = tonumber(seats), one = one == "!" or nil, name = b[3] or "", spots = {} }
			part.thing = b[5] and tonumber(b[5]:match("^@(%d+)$")) or nil -- (lying on the ground: its number)
			if b[5] and b[5] ~= "" and not part.thing then -- who to look for: { name, creature number }, the most common first
				part.mobs = {}
				for _, m in ipairs((Split(b[5], "/"))) do
					local name, npc = m:match("^(.-)#(%d+)$")
					name = (name or m):gsub("`", '"')
					part.mobs[#part.mobs + 1] = { name ~= "" and name or part.name, tonumber(npc) }
				end
				if part.kind == "i" then part.mob = part.mobs[1][1] end
			end
			if b[4] and b[4] ~= "" then for _, s in ipairs((Split(b[4], "/"))) do part.spots[#part.spots + 1] = Spot(s) end end
			q.parts[#q.parts + 1] = part
		end
	end
	-- how dangerous: "43 4x43": the level of what it wants dead, and who stands around it (tools/gen_danger.py)
	local n = 0
	for word in (ns.Danger and ns.Danger[id] or ""):gmatch("%S+") do
		n = n + 1
		local part = q.parts[n]
		if part then
			local lv, e = word:match("^(%d+)(e?)%f[%+%z]")
			local near, level = word:match("(%d)x(%d+)$")
			part.lv, part.elite, part.near, part.nearLv = tonumber(lv), e == "e" or nil, tonumber(near), tonumber(level)
		end
	end
	for n, yards in pairs(ns.Underwater and ns.Underwater[id] or {}) do if q.parts[n] then q.parts[n].deep = yards end end
	parsed[id] = q
	return q
end

local function Has(list, v)
	for _, x in ipairs(list or {}) do if x == v then return true end end
	return false
end

-- who = a mate from Core/Party.lua, or nil for you. assume[id] = true (all of you will have handed it in by then) or { [key] = true }.
local function Done(id, assume, who)
	local by = assume and assume[id]
	if by == true or (by and by[who and who.key or ns.Party.Me()]) then return true end
	if who then return who.done[id] or false end
	return ns.QuestDone(id)
end
local function On(id, who)
	if who then return who.log[id] ~= nil end
	return ns.OnQuest(id)
end

-- Is the quest for this race and class at all, with nothing else in the way?
function Q.Fits(q)
	if q.races and not Has(q.races, select(3, UnitRace("player"))) then return false end
	if q.classes and not Has(q.classes, select(3, UnitClass("player"))) then return false end
	return Q.Needs(q) == nil and q.giver ~= nil
end

-- Exactly what a quest asks for besides level and earlier quests. nil: you have it. Else "skill" or "rep", and it in words: "Cooking 225",
-- "Friendly with the Magram Clan".
local TRADES = { [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting",
	[182] = "Herbalism", [186] = "Mining", [393] = "Skinning", [129] = "First Aid", [185] = "Cooking", [356] = "Fishing", [762] = "Riding" }
local STANDING = { { 42000, "Exalted" }, { 21000, "Revered" }, { 9000, "Honored" }, { 3000, "Friendly" }, { 0, "Neutral" } }
local ranks, ranksAt
local function Rank(trade)
	if not ranks or GetTime() - ranksAt > 5 or GetTime() < ranksAt then
		ranks, ranksAt = {}, GetTime()
		for _, p in ipairs(ns.Professions.List()) do ranks[p.name] = p.rank end
	end
	return ranks[trade]
end
function Q.Needs(q, who)
	if not q.needs and (q.skill or q.rep) then return q.skill and "skill" or "rep" end
	for _, n in ipairs(q.needs or {}) do
		if n.kind == "?" then return q.skill and "skill" or "rep" end
		if n.kind == "s" then
			local trade = TRADES[n.id]
			local have = trade and not who and Rank(trade)
			if not have or have < n.value then return "skill", trade and trade .. " " .. math.max(1, n.value) or nil end
		else
			local ok, d = pcall(C_Reputation and C_Reputation.GetFactionDataByID or error, n.id)
			d = not who and ok and type(d) == "table" and d or nil
			local have = d and U.AreNumbers(d.currentStanding) and d.currentStanding or nil
			if n.sign == ">" and not (have and have >= n.value) then
				local word = "Neutral"
				for _, s in ipairs(STANDING) do if n.value >= s[1] then word = s[2] break end end
				local name = d and U.SafeString(d.name)
				return "rep", name and word .. " with " .. name or nil
			elseif n.sign == "<" and have and have >= n.value then return "rep" end
		end
	end
	-- something only your craft can make: the crafting pages' business, not a stop on the way
	if q.skill then for _, p in ipairs(q.parts) do if p.kind == "x" then return "skill" end end end
	return nil
end

-- A quest in your log that wants a profession you don't have: the profession, in a word.

-- Only what the data names
-- exactly, and only once the game has said what you can do: an empty list right after a loading screen says nothing. Riding isn't a
-- profession here.
function Q.Lacks(q)
	if not (q and q.needs) then return nil end
	local known
	for _, n in ipairs(q.needs) do
		local trade = n.kind == "s" and n.id ~= 762 and TRADES[n.id]
		if trade then
			if known == nil then known = #ns.Professions.List() > 0 end
			if known and not Rank(trade) then return trade end
		end
	end
	return nil
end

-- Can this character pick the quest up? Returns true, or false and why ("done", "log", "level", "race", "class",
-- "first", "closed", "skill", "rep"). assume = quests to treat as handed in already, level = your level by then
-- (both for planning ahead). who = a mate instead of you.
function Q.Can(id, assume, level, who)
	local q = Q.Get(id)
	if not q or not q.giver then return false, "nobody" end
	if Done(id, assume, who) then return false, "done" end
	if On(id, who) then return false, "log" end
	if (level or ns.PlayerLevel()) < q.min then return false, "level" end
	local limit = ns.QuestLimits and ns.QuestLimits[id]
	if limit then
		if limit.max and (level or ns.PlayerLevel()) > limit.max then return false, "level" end
		if limit.no and not who and ns.Macros.KnownID(limit.no) then return false, "done" end -- (what it teaches, you can do)
		if limit.spell and not who and not ns.Macros.KnownID(limit.spell) then return false, "skill" end
	end
	if q.races and not Has(q.races, who and who.raceID or select(3, UnitRace("player"))) then return false, "race" end
	if q.classes and not Has(q.classes, who and who.classID or select(3, UnitClass("player"))) then return false, "class" end
	if q.needs or q.skill or q.rep then
		local what, words = Q.Needs(q, who)
		if what then return false, what, words end
	end
	if q.any then
		local ok = false
		for _, p in ipairs(q.any) do if Done(p, assume, who) then ok = true end end
		if not ok then return false, "first", q.any[1] end
	end
	for _, p in ipairs(q.all or {}) do if not Done(p, assume, who) then return false, "first", p end end
	local function Had(p) return On(p, who) or Done(p, assume, who) end
	for _, p in ipairs(q.excl or {}) do if Had(p) then return false, "closed" end end
	-- a quest whose follow-up is on or done, or that only leads to one you have, isn't offered any more
	for _, p in ipairs(q.next or {}) do if Had(p) then return false, "closed" end end
	for _, p in ipairs(q.lead or {}) do if Had(p) then return false, "closed" end end
	for _, p in ipairs(q.parent or {}) do if not On(p, who) then return false, "first", p end end
	return true
end

-- The same for a quest that nobody gives: it starts from something that drops or lies there (Data/QuestNotes.lua, ns.QuestStarts).
function Q.CanStart(id)
	local q = Q.Get(id)
	if not q then return false, "nobody" end
	local giver = q.giver
	q.giver = giver or {}
	local ok, why = Q.Can(id)
	q.giver = giver
	return ok, why
end

-- Every place what an objective wants was ever seen at: { { m, x, y } }.
-- Read once, when it's asked for.
local LETTERS, value = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-", nil
function Q.Places(part)
	if part.places then return part.places end
	if not value then
		value = {}
		for i = 1, 64 do value[LETTERS:byte(i)] = i - 1 end
	end
	local out, seen = {}, {}
	local function Read(text)
		for m, spots in (text or ""):gmatch("(%d+):([^;]*)") do
			m = tonumber(m)
			for i = 1, #spots - 3, 4 do
				local a, b, c, d = spots:byte(i, i + 3)
				local x, y = (value[a] * 64 + value[b]) / 4096, (value[c] * 64 + value[d]) / 4096
				local key = m * 1e6 + math.floor(x * 300 + 0.5) * 1000 + math.floor(y * 300 + 0.5) -- (two kinds of troll on one spot)
				if not seen[key] then seen[key] = true out[#out + 1] = { m = m, x = x, y = y } end
			end
		end
	end
	if part.thing then Read(ns.Things and ns.Things[part.thing]) end
	for _, m in ipairs(part.mobs or {}) do if m[2] then Read(ns.Spawns and ns.Spawns[m[2]]) end end
	part.places = out
	return out
end

-- What a quest pays when it's this many levels below you. The old game went on down to a tenth; Forever stops at half
-- .
function Q.Share(below) return below <= 5 and 1 or below == 6 and 0.8 or below == 7 and 0.6 or 0.5 end
-- (q.seen: the number in the data is the real one, bonus and all. tools/fix_xp.py)
Q.DUNGEON = 2
function Q.XP(id, level)
	if not level and ns.OnQuest(id) and GetQuestLogRewardXP then
		local ok, xp = pcall(GetQuestLogRewardXP, id)
		if ok and U.AreNumbers(xp) and xp > 0 then return xp end
	end
	local q = Q.Get(id)
	if not q then return ns.Planner and ns.Planner.QuestXP(id) or 0 end
	return math.floor(q.xp * Q.Share((level or ns.PlayerLevel()) - q.level) * ((q.dungeon or q.bonus) and not q.seen and Q.DUNGEON or 1))
end

-- Quest givers by map, built once from the raw lines: { [mapID] = { questID, ... } }.
local byMap
function Q.ByMap()
	if byMap then return byMap end
	byMap = {}
	for id, line in pairs(ns.QuestLines or {}) do
		-- name ^ level ^ min ^ xp ^ flags ^ races ^ classes ^ giver map
		local m = line:match("^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^(%d+),")
		m = tonumber(m)
		if m then
			byMap[m] = byMap[m] or {}
			byMap[m][#byMap[m] + 1] = id
		end
	end
	for _, list in pairs(byMap) do table.sort(list) end
	return byMap
end

-- Quests you could pick up on a map that are worth it at your level, best XP first.
function Q.OnMap(mapID)
	local out, level = {}, ns.PlayerLevel()
	for _, id in ipairs(Q.ByMap()[mapID] or {}) do
		local q = Q.Get(id)
		if q.level >= level - 6 and q.level <= level + 4 and Q.Can(id) then out[#out + 1] = q end
	end
	table.sort(out, function(a, b) if a.xp ~= b.xp then return a.xp > b.xp end return a.id < b.id end)
	return out
end

-- Quest IDs by quest level, and what opens after each quest, read off the raw lines once (numbers only, so
-- nothing has to be unpacked until it's needed).
local byLevel, follows
local function Index()
	byLevel, follows = {}, {}
	for id, line in pairs(ns.QuestLines or {}) do
		local level = tonumber(line:match("^[^^]*%^(%d+)")) or 0
		byLevel[level] = byLevel[level] or {}
		byLevel[level][#byLevel[level] + 1] = id
		local any, all = line:match("^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^[^^]*%^([^^]*)%^?([^^]*)")
		for _, list in ipairs({ any or "", all or "" }) do
			for p in list:gmatch("%d+") do
				p = tonumber(p)
				follows[p] = follows[p] or {}
				follows[p][#follows[p] + 1] = id
			end
		end
	end
	for _, list in pairs(byLevel) do table.sort(list) end
	for _, list in pairs(follows) do table.sort(list) end
end
function Q.AtLevel(level)
	if not byLevel then Index() end
	return byLevel[level] or {}
end
function Q.Follows(id)
	if not follows then Index() end
	return follows[id] or {}
end

-- Forget the unpacked quests (after planning a long way ahead).
function Q.Free() parsed = {} end
function Q.Reset() parsed, byMap, byLevel, follows = {}, nil, nil, nil end -- tests
