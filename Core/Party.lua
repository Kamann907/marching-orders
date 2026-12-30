-- Marching Orders: playing together. Everybody in the party who has Marching Orders says what's
-- in their quest log and how far along they are, in the game's hidden addon messages that only the party gets. One of you
-- (whoever started first) plans one loop for all: quests that help more of you count for more, kills are shared, and what one
-- of you holds the others can get from them. Then every Marching Orders leads its own player through that same list, and waits for
-- whoever is close by and not done yet. Friends without Marching Orders: the game itself says which of your quests they're on.
-- Nobody ends up on a shared list without a click; friends you've done it with are remembered. Until you say yes the others
-- only get to know that you have Marching Orders, which version, your class and your level: nothing about your quests.
local _, ns = ...
local U = ns.Util

local P = {}
ns.Party = P

local PREFIX, PROTO = "MOloop1", 1
local NEAR, SHARE = 150, 45 -- yards: close enough to wait for, and to hand a quest over
local mates, order = {}, {} -- the others in the party: by key, and in the game's order
local senders = {} -- the game's name for who a message comes from -> key
local me, joined, refused -- your own key; you said yes to one list for all of you; you said no in this party
local role = "alone" -- "alone", "lead:<keys>" or "follow:<key>"

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Text(v) return U.SafeString(v) end

------------------------------------------------------------------------
-- Who's in the party
------------------------------------------------------------------------
-- A player's own number is the end of their GUID: short enough to send along with every stop.
local function KeyOf(guid) return guid and #guid >= 8 and guid:sub(-8) or nil end
function P.Me()
	if not me then me = KeyOf(Text(UnitGUID and UnitGUID("player"))) end
	return me or "me"
end

local function InParty() return (IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid())) and true or false end
function P.Enabled()
	return ns.db and ns.db.options.together ~= false and InParty() and C_ChatInfo ~= nil and C_ChatInfo.SendAddonMessage ~= nil or false
end

-- { { key, guid, unit, name, class, level, online, has = version, same, join, on, since, log, done, taxi, home, stone, now } }
function P.Mates() return order end
function P.Mate(key) return mates[key] end

-- Does everybody read the same quest data? Two versions of Marching Orders may count a quest's parts differently.
local stamp
function P.Stamp()
	if not stamp then
		local sum, n = 0, 0
		for id, line in pairs(ns.QuestLines or {}) do sum, n = (sum + #line * (id % 97 + 1)) % 1000003, n + 1 end
		stamp = n .. "." .. sum
	end
	return stamp
end

-- On one list with you: a Marching Orders that understands yours, a yes, and the planner on.
local function In(m) return m.online and m.has and m.same and m.join and m.on and m.log and not (m.deaf and GetTime() - m.deaf < 300) and true or false end
P.In = In

local function Partners()
	local out = {}
	if joined and P.Enabled() and ns.Loop.On() then
		for _, m in ipairs(order) do if In(m) then out[#out + 1] = m end end
	end
	return out
end
P.Partners = Partners
function P.Joined() return joined or false end
function P.Shared() return #Partners() > 0 end

-- Whoever started first plans for everybody. "Taking the lead" (picking a zone yourself) is starting before the other one.
local function Since()
	local l = ns.char and ns.char.loop
	return l and (l.lead or l.since or l.began) or 0
end
-- The one whose list you're on: a mate, or nil when it's yours or nobody else is with you.
function P.Follows()
	local list = Partners()
	local host, best, bestKey = nil, Since(), P.Me()
	for _, m in ipairs(list) do
		if m.since < best or (m.since == best and m.key < bestKey) then host, best, bestKey = m, m.since, m.key end
	end
	return host
end
function P.Leads() return P.Shared() and P.Follows() == nil end
function P.TakeLead()
	local host = P.Follows()
	if not host then return end
	ns.char.loop.lead = host.since - 1
	P.Hello()
	P.Look()
end

-- The mates a plan is made for: when it's yours to make, and once their finished quests have come in.
function P.Team()
	local out = {}
	if P.Leads() then for _, m in ipairs(Partners()) do if m.done and m.logAt then out[#out + 1] = m end end end
	return out
end

-- Do all of you have the same home, with the hearthstone ready? Else nobody hearths out of a shared loop.
function P.OneHome(name)
	for _, m in ipairs(Partners()) do if not (name and m.stone and m.home == name) then return false end end
	return true
end
-- Does everybody have this flight path? i = its place in ns.FlightMasters.
function P.AllFly(i)
	for _, m in ipairs(Partners()) do if m.taxi and not m.taxi[i] then return false end end
	return true
end

-- How far away a mate is: close?, yards.
function P.Near(m, yards)
	if not (UnitDistanceSquared and m.unit) then return false end
	local ok, d, known = pcall(UnitDistanceSquared, m.unit)
	if not (ok and Num(d)) or U.IsSecret(known) or known == false then return false end
	d = math.sqrt(d)
	return d <= (yards or NEAR), d
end

-- Too far off to be questing with you: offline, on another continent, or a long way away. (Not when you're on one list: then
-- you're on your way to each other.)
function P.Away()
	local n = 0
	for _, m in ipairs(order) do
		if not In(m) or not joined then
			local close, yards = P.Near(m, 2500)
			if not m.online or (UnitDistanceSquared and not close and (yards or m.unit)) then n = n + 1 end
		end
	end
	return n
end

-- A short diary for testers' reviews: "when|what|detail", the last 150. No names: class and level will do.
local function Note(what, detail)
	if not (ns.char and ns.Tour and ns.Tour.Tester and ns.Tour.Tester()) then return end
	local log = ns.char.partyLog or {}
	ns.char.partyLog = log
	log[#log + 1] = time() .. "|" .. what .. "|" .. tostring(detail or "")
	while #log > 150 do table.remove(log, 1) end
end

function P.Names(list)
	local names = {}
	for _, m in ipairs(list) do names[#names + 1] = m.name end
	if #names < 2 then return names[1] or "nobody" end
	return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

-- A mate's name in their class color, and the class icon.
function P.Color(m)
	local c = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
	local hex = c and (Text(c.colorStr) or (Num(c.r) and string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)))
	return "|c" .. (hex or "ff8fc7ff") .. m.name .. "|r"
end
function P.Icon(m)
	return m.class and "Interface\\Icons\\ClassIcon_" .. m.class:sub(1, 1) .. m.class:sub(2):lower() or "Interface\\Icons\\INV_Misc_GroupLooking"
end

------------------------------------------------------------------------
-- Numbers as letters: five bits each, small ones short
------------------------------------------------------------------------
local LETTERS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"
local VALUE = {}
for i = 1, 64 do VALUE[LETTERS:byte(i)] = i - 1 end
local function Put(out, n)
	n = math.max(0, math.floor(tonumber(n) or 0))
	while n >= 32 do
		out[#out + 1] = LETTERS:sub(n % 32 + 33, n % 32 + 33)
		n = math.floor(n / 32)
	end
	out[#out + 1] = LETTERS:sub(n + 1, n + 1)
end
-- r = { s, at }. Anything that isn't what it should be stops the reading (the message is dropped).
local function Take(r)
	local n, by = 0, 1
	while true do
		local v = VALUE[r.s:byte(r.at) or 0]
		if not v or by > 2 ^ 40 then error("bad message", 0) end
		r.at = r.at + 1
		if v < 32 then return n + v * by end
		n, by = n + (v - 32) * by, by * 32
	end
end
local function More(r) return r.at <= #r.s end
P.Put, P.Take = Put, Take -- tests

------------------------------------------------------------------------
-- Sending: a few at once, then one a second (the game drops what comes faster)
------------------------------------------------------------------------
local SIZE, BURST = 240, 7
local queue, budget, spentAt, pumping, serial = {}, BURST, 0, false, 0
local Pump
function Pump()
	pumping = false
	local now = GetTime()
	budget = math.min(BURST, budget + math.max(0, now - spentAt) / 1.1)
	spentAt = now
	local wait = 1.2
	if not P.Enabled() then queue = {} return end
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then wait = 10
	else
		while queue[1] and budget >= 1 do
			local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, queue[1].text, "PARTY")
			if ok and (result == 3 or result == 8 or result == 11) then -- too fast, or not during this fight: the same one again later
				budget, wait = 0, result == 11 and 10 or 2.5
				Note("held back", result)
				break
			end
			if not ok or (type(result) == "number" and result ~= 0) then Note("not sent", tostring(result)) end
			budget = budget - 1
			table.remove(queue, 1)
		end
	end
	if queue[1] and not pumping then
		pumping = true
		ns.After(wait, Pump)
	end
end

-- kind = one letter. A newer one of the same kind takes the place of what's still waiting (keep: they all count).
local function Send(kind, text, keep)
	if not P.Enabled() then return end
	text = text or ""
	if not keep then
		for i = #queue, 1, -1 do if queue[i].kind == kind then table.remove(queue, i) end end
	end
	serial = (serial + 1) % 60
	local pieces = math.max(1, math.ceil(#text / SIZE))
	if pieces > 60 then return end
	for i = 1, pieces do
		queue[#queue + 1] = { kind = kind, text = kind .. LETTERS:sub(serial + 1, serial + 1) .. LETTERS:sub(i, i) .. LETTERS:sub(pieces, pieces) .. text:sub((i - 1) * SIZE + 1, i * SIZE) }
	end
	if not pumping then
		pumping = true
		ns.After(0.1, Pump)
	end
end

------------------------------------------------------------------------
-- What gets said
------------------------------------------------------------------------
local function Bool(v, n) return v and n or 0 end

-- The number of the list you've made for all of you (0: none), so that nobody stays on an older one.
local function Newest()
	local p = ns.Loop.Plan()
	return p and p.team and P.Leads() and p.serial or 0
end

-- H: who you are and whether you're in. ask = "tell me about yourself too".
local saidHello, helloAt
function P.Hello(ask)
	if not P.Enabled() then return end
	local _, _, class = UnitClass("player")
	local _, _, race = UnitRace("player")
	local home, stone
	if joined then home, stone = ns.Loop.Home() end
	local flags = Bool(ask, 1) + Bool(joined, 2) + Bool(ns.Loop.On(), 4) + Bool(stone, 8)
	local xp, max = joined and Num(UnitXP and UnitXP("player")), Num(UnitXPMax and UnitXPMax("player"))
	local text = table.concat({ PROTO, ns.version or "?", P.Stamp(), Text(UnitGUID and UnitGUID("player")) or "?", ns.PlayerLevel(), Num(class) or 0, Num(race) or 0, flags, Since(),
		((home or ""):gsub(";", ",")), xp and max and max > 0 and math.floor(xp / max * 100) or 0, Newest() }, ";")
	if not ask and text == saidHello and helloAt and GetTime() - helloAt < 60 then return end
	saidHello, helloAt = not ask and text or nil, GetTime()
	Send("H", text)
end

-- L: your whole quest log; U: only what changed. id, flags (1 ready, 2 can be shared, 4 gone, 8 handed in), and for each part
-- of the quest how many it takes and how many you have.
local said, handed = {}, {}
local function Entry(id, e)
	local out = {}
	Put(out, id)
	Put(out, e and Bool(e.ready, 1) + Bool(e.push, 2) or 4 + Bool(handed[id] or ns.QuestDone(id), 8))
	Put(out, e and #e.parts or 0)
	for _, p in ipairs(e and e.parts or {}) do Put(out, p[1]) Put(out, p[2]) end
	return table.concat(out)
end
function P.SayLog(full)
	if not (joined and P.Enabled()) then return end
	local now, out = {}, {}
	local ids = ns.Loop.LogIDs()
	table.sort(ids)
	for _, id in ipairs(ids) do
		-- (one for a profession you've dropped is nobody's business: whoever plans would send you to hand it in)
		if not ns.Quests.Lacks(ns.Quests.Get(id)) then
			now[id] = Entry(id, ns.Loop.State(id))
			if full or said[id] ~= now[id] then out[#out + 1] = now[id] end
		end
	end
	if not full then
		for id in pairs(said) do if not now[id] then out[#out + 1] = Entry(id) end end
		if #out == 0 then return end
	end
	said = now
	Send(full and "L" or "U", table.concat(out), not full)
end

-- D: every quest you've handed in (as steps from one to the next), and your flight paths.
local toldDone
local function SayDone()
	local list = {}
	local ok, all = pcall(C_QuestLog.GetAllCompletedQuestIDs or error)
	if ok and type(all) == "table" then
		for _, id in ipairs(all) do if Num(id) and ns.QuestLines and ns.QuestLines[id] then list[#list + 1] = id end end
	else
		for id in pairs(ns.QuestLines or {}) do if ns.QuestDone(id) then list[#list + 1] = id end end
	end
	table.sort(list)
	local out, last = {}, 0
	Put(out, #list)
	for _, id in ipairs(list) do Put(out, id - last) last = id end
	local fm = ns.FlightMasters or {}
	Put(out, #fm)
	for i = 1, #fm, 5 do
		local bits = 0
		for k = 0, 4 do if fm[i + k] and ns.Flight.Knows(fm[i + k][4]) then bits = bits + 2 ^ k end end
		out[#out + 1] = LETTERS:sub(bits + 1, bits + 1)
	end
	toldDone = true
	Send("D", table.concat(out))
end

-- N: the stop you're going for, in words.
local saidNow
local function SayNow()
	if #order == 0 or not (joined and P.Enabled()) then return end
	local hub = ns.Loop.On() and ns.Loop.Hubs(1)[1]
	local text = hub and ns.Loop.HubTitle(hub, true):sub(1, 60) or ""
	if text == saidNow then return end
	saidNow = text
	Send("N", text)
end

-- P: the list, for everybody on it.
local KINDS = { "get", "do", "hand", "run" }
local KIND = {}
for i, k in ipairs(KINDS) do KIND[k] = i end
local STYLE = { fast = 1, dungeons = 2, all = 3 }
function P.Pack(r)
	local out = {}
	Put(out, 1) -- the shape of what follows
	Put(out, r.serial or 0)
	for _, k in ipairs({ "zone", "seed", "xp", "kills", "seconds", "quests", "rate", "total" }) do Put(out, r[k]) end
	Put(out, (r.slack or 1) * 100)
	Put(out, STYLE[r.style] or 1)
	Put(out, r.group)
	Put(out, r.level)
	Put(out, #r.team)
	local bit = {}
	for i, key in ipairs(r.team) do bit[key] = 2 ^ (i - 1) out[#out + 1] = key end
	Put(out, #r.works)
	for _, w in ipairs(r.works) do
		Put(out, w.q < 0 and -w.q * 2 + 1 or w.q * 2) -- (a dungeon run has the dungeon's number, below zero)
		Put(out, w.xp) Put(out, w.fight) Put(out, w.opens)
		Put(out, w.runs and #w.runs or 0)
		for _, id in ipairs(w.runs or {}) do Put(out, id) end
	end
	local stops = {}
	for _, s in ipairs(r.stops) do if KIND[s.k] and s.w then stops[#stops + 1] = s end end
	Put(out, #stops)
	for _, s in ipairs(stops) do
		local mask = 0
		for key in pairs(s.who or {}) do mask = mask + (bit[key] or 0) end
		Put(out, KIND[s.k]) Put(out, s.w)
		Put(out, s.q == r.works[s.w].q and 0 or s.q)
		Put(out, s.p or 0) Put(out, s.m)
		Put(out, s.x * 10000 + 0.5) Put(out, s.y * 10000 + 0.5)
		Put(out, s.s) Put(out, mask)
	end
	return table.concat(out)
end
function P.Unpack(text)
	local r = { s = text, at = 1 }
	if Take(r) ~= 1 then error("bad message", 0) end
	local o = { team = {}, works = {}, stops = {}, format = ns.Loop.FORMAT, serial = Take(r) }
	for _, k in ipairs({ "zone", "seed", "xp", "kills", "seconds", "quests", "rate", "total" }) do o[k] = Take(r) end
	o.slack = math.max(1, math.min(3, Take(r) / 100))
	local style = Take(r)
	for k, i in pairs(STYLE) do if i == style then o.style = k end end
	o.group, o.level = math.max(1, math.min(5, Take(r))), Take(r)
	local n = Take(r)
	if n > 5 then error("bad message", 0) end
	for i = 1, n do
		o.team[i] = r.s:sub(r.at, r.at + 7)
		r.at = r.at + 8
	end
	n = Take(r)
	if n > 200 then error("bad message", 0) end
	for i = 1, n do
		local q = Take(r)
		local w = { q = q % 2 == 1 and -(q - 1) / 2 or q / 2, xp = Take(r), fight = Take(r), opens = Take(r) }
		for k = 1, math.min(40, Take(r)) do w.runs = w.runs or {} w.runs[k] = Take(r) end
		o.works[i] = w
	end
	n = Take(r)
	if n > 400 then error("bad message", 0) end
	for i = 1, n do
		local s = { k = KINDS[Take(r)], w = Take(r), t = 0 }
		local q, p = Take(r), Take(r)
		local w = o.works[s.w]
		if not (s.k and w) then error("bad message", 0) end
		s.q, s.p = q == 0 and w.q or q, p > 0 and p or nil
		s.m, s.x, s.y, s.s = Take(r), Take(r) / 10000, Take(r) / 10000, Take(r)
		local mask = Take(r)
		s.who = {}
		for k, key in ipairs(o.team) do if math.floor(mask / 2 ^ (k - 1)) % 2 == 1 then s.who[key] = true end end
		o.stops[i] = s
	end
	return o
end

local toldPlan
local function SayPlan(again)
	local p = ns.Loop.Plan()
	if not (p and p.team and p.stops[1] and P.Leads()) then return end
	if not again and toldPlan == p.serial then return end
	toldPlan = p.serial
	local list = ns.Loop.ListOut(p)
	list.serial = p.serial
	local text = P.Pack(list)
	Note("list sent", #p.stops .. " stops, " .. #text .. " letters")
	Send("P", text)
end

-- The one who plans is asked for the list; nothing after three times: then you're on your own again.
local askedAt, asked
function P.Ask()
	local host = P.Follows()
	if not host then return end
	if askedAt and GetTime() - askedAt < 3 and GetTime() >= askedAt then return end
	asked, askedAt = (asked or 0) + 1, GetTime()
	local mine = asked
	Send("Q")
	ns.After(15, function()
		local now = P.Follows()
		local p = ns.Loop.Plan()
		if asked ~= mine or now ~= host or (p and p.host == host.key and p.stops[1]) then return end
		if mine >= 3 then
			Note("no answer", "asked three times")
			host.deaf, asked = GetTime(), 0
			P.Look()
		else P.Ask() end
	end)
end

------------------------------------------------------------------------
-- Hearing it
------------------------------------------------------------------------
local heard = {} -- [sender .. kind] = { serial, n, parts }

local function Flags(v) return v % 2 == 1, math.floor(v / 2) % 2 == 1, math.floor(v / 4) % 2 == 1, math.floor(v / 8) % 2 == 1 end

local function Entries(m, text)
	local r, new = { s = text, at = 1 }, nil
	while More(r) do
		local id, flags, n = Take(r), Take(r), Take(r)
		if n > 40 then error("bad message", 0) end
		local ready, push, gone, done = Flags(flags)
		local e = { ready = ready, push = push, parts = {} }
		for i = 1, n do e.parts[i] = { Take(r), Take(r) } end
		if gone then
			m.log[id] = nil
			if done and m.done then m.done[id] = true end
		else
			if not m.log[id] then new = new or {} new[#new + 1] = id end
			m.log[id] = e
		end
	end
	m.logAt = GetTime()
	return new
end

local HEAR = {}
function HEAR.L(m, text)
	m.log = {}
	Entries(m, text)
	P.Look()
end
function HEAR.U(m, text)
	if not m.log then return end -- (only the changes? the whole one has to come first)
	local new = Entries(m, text)
	if In(m) then
		ns.Loop.Recheck()
		if P.Leads() then for _, id in ipairs(new or {}) do ns.Loop.Extra(id) end end
	end
	ns:Fire("MarchingOrders_Party")
end
function HEAR.D(m, text)
	local r, done, id = { s = text, at = 1 }, {}, 0
	for _ = 1, math.min(6000, Take(r)) do
		id = id + Take(r)
		done[id] = true
	end
	local taxi = {}
	local n = Take(r)
	if n == #(ns.FlightMasters or {}) then
		for i = 1, n, 5 do
			local bits = Take(r)
			for k = 0, 4 do if math.floor(bits / 2 ^ k) % 2 == 1 then taxi[i + k] = true end end
		end
		m.taxi = taxi
	end
	m.done = done
	P.Look()
end
-- (what comes from outside is shown as plain words: no colors, pictures or links in it)
local function Plain(text, most) return (text:gsub("|", ""):gsub("%c", ""):sub(1, most)) end
function HEAR.N(m, text) m.now = text ~= "" and Plain(text, 60) or nil end
-- Somebody asks for the list. It may have moved on past something they still have to do (they reloaded while they were behind):
-- then it's planned again.
function HEAR.Q(m)
	if not P.Leads() then return end
	local p = ns.Loop.Plan()
	local todo = {}
	for _, s in ipairs(p and p.team and p.stops or {}) do if s.kind == "do" and s.who and s.who[m.key] then todo[s.q.id] = true end end
	for _, s in ipairs(p and p.team and p.stops or {}) do
		local e = s.kind == "hand" and s.who and s.who[m.key] and m.log and m.log[s.q.id]
		if e and not e.ready and #s.q.parts > 0 and not todo[s.q.id] then return ns.Loop.Make(nil, "hold") end
	end
	SayPlan(true)
end
function HEAR.A() SayDone() end
function HEAR.K(m, text)
	if In(m) and joined then ns.Loop.Drop(Take({ s = text, at = 1 }), m.name) end
end
function HEAR.P(m, text)
	if P.Follows() ~= m then return end
	local r = P.Unpack(text)
	r.host = m.key
	m.listGot, asked = r.serial, 0
	Note("list came", #r.stops .. " stops")
	ns.Loop.Adopt(r)
end

local function HearHello(sender, text)
	local f = {}
	for v in (text .. ";"):gmatch("([^;]*);") do f[#f + 1] = v end
	local key = KeyOf(f[4])
	if key == P.Me() then senders[sender] = key return end
	local m = key and mates[key]
	if not m then return end
	senders[sender] = key
	local ask, join, on, stone = Flags(tonumber(f[8]) or 0)
	local first = not m.has
	m.has, m.same = f[2] ~= "" and Plain(f[2], 12) or "?", tonumber(f[1]) == PROTO and f[3] == P.Stamp()
	m.level, m.classID, m.raceID = tonumber(f[5]) or m.level, tonumber(f[6]) or 0, tonumber(f[7]) or 0
	m.join, m.on, m.stone, m.since, m.home, m.xp = join, on, stone, tonumber(f[9]) or 0, f[10] ~= "" and f[10] or nil, tonumber(f[11])
	m.list = tonumber(f[12]) or 0
	if first then Note("met", string.format("%s %d, version %s, %s", m.class or "?", m.level or 0, m.has, m.same and "same data" or "other data")) end
	if first or ask then
		saidHello, saidNow, toldDone = nil, nil, nil
		P.Hello()
		P.SayLog(true)
		SayNow()
	end
	-- someone you've done this with before: no need to ask again
	if m.same and not joined and not refused and ns.db.friends and ns.db.friends[m.guid] then
		joined = true
		P.Hello()
		P.SayLog(true)
		SayNow()
	end
	P.Look()
end

ns:On("CHAT_MSG_ADDON", function(prefix, text, _, sender)
	if prefix ~= PREFIX or not P.Enabled() then return end
	text, sender = Text(text), Text(sender)
	if not (text and sender and #text >= 4) then return end
	local kind, n, i, all = text:sub(1, 1), text:sub(2, 2), VALUE[text:byte(3)], VALUE[text:byte(4)]
	if not (i and all) or i > all then return end
	i, all = i + 1, all + 1 -- (the first letter stands for one)
	local slot = sender .. kind
	local h = heard[slot]
	if not h or h.serial ~= n or h.all ~= all then h = { serial = n, all = all, got = 0, parts = {} } heard[slot] = h end
	if not h.parts[i] then h.parts[i], h.got = text:sub(5), h.got + 1 end
	if h.got < all then return end
	heard[slot] = nil
	local whole = table.concat(h.parts)
	if kind == "H" then return HearHello(sender, whole) end
	local m = mates[senders[sender] or ""]
	if not m then -- somebody we haven't met (a reload in between): who are you?
		if senders[sender] ~= P.Me() and HEAR[kind] and not (helloAt and GetTime() - helloAt < 10) then P.Hello(true) end
		return
	end
	if HEAR[kind] and m.has then
		local ok, problem = pcall(HEAR[kind], m, whole)
		if not ok then Note("unreadable " .. kind, problem) end
	end
end)

------------------------------------------------------------------------
-- Keeping up: who's here, who leads, what to tell
------------------------------------------------------------------------
local carded = {} -- cards shown in this party
local function Card(key, title, text, fn)
	if carded[key] then return end
	carded[key] = true
	ns.Notify(title, text, "Interface\\Icons\\INV_Misc_GroupLooking", "quests", fn)
end

local function Remember()
	ns.db.friends = ns.db.friends or {}
	for _, m in ipairs(order) do if m.has and m.join then ns.db.friends[m.guid] = m.name end end
end

-- What changed about who's with you, and what that means for the list.
local waiting, tried, triedAt
function P.Look()
	local list = Partners()
	local host = P.Follows()
	local now = "alone"
	if #list > 0 then
		if host then now = "follow:" .. host.key
		else
			local keys = {}
			for i, m in ipairs(list) do keys[i] = m.key end
			table.sort(keys)
			now = "lead:" .. table.concat(keys, ",")
		end
	end
	if #list > 0 and not toldDone then SayDone() end -- (what you've done decides what you can still pick up)
	-- cards: an offer, an invitation
	for _, m in ipairs(order) do
		if m.has and m.same and P.Enabled() then
			if m.join and not joined and not refused then
				Card("invite" .. m.key, m.name .. " wants to quest together", "Click to go along: one loop for all of you, and the arrow waits for whoever isn't done yet.", P.Join)
			elseif not joined and not refused and ns.PlayerLevel() < 60 and math.abs((m.level or 0) - ns.PlayerLevel()) <= 8 then
				Card("offer" .. m.key, m.name .. " has Marching Orders too", "Click to quest together: one loop for both of you, quests that help you both first, and the arrow waits for whoever isn't done yet.", P.Join)
			end
		end
	end
	if now ~= role then
		local was = role
		role = now
		Note("role", (now:gsub(":.*", "")) .. " of " .. (#list + 1))
		if now == "alone" then
			toldDone, toldPlan = nil, nil
			if was ~= "alone" and ns.Loop.On() then
				if order[1] == nil or joined then ns.Notify("You're on your own loop again", "It's planned for you alone now, from the stop you're on.", "Interface\\Icons\\INV_Misc_Map_01", "quests") end
				ns.Loop.Make(nil, "hold")
			end
		else
			Remember()
			if was == "alone" then
				ns.Notify("One loop for you and " .. P.Names(list), (host and host.name .. "'s Marching Orders plans it" or "Yours plans it") .. ": quests that help more of you come first, and the arrow waits for whoever isn't done yet.", "Interface\\Icons\\INV_Misc_GroupLooking", "quests")
			end
			if host then P.Ask() end
		end
	end
	-- something never came (a loading screen on your side swallows what the others say): ask again
	for _, m in ipairs(order) do
		if joined and m.join and m.on and m.same and m.online and not m.log and (m.logTries or 0) < 6 and not (m.askedLog and GetTime() - m.askedLog < 12) then
			m.askedLog, m.logTries = GetTime(), (m.logTries or 0) + 1
			ns.After(8, function() if mates[m.key] == m and joined and m.join and not m.log then P.Hello(true) end end)
		end
	end
	if host and (host.list or 0) > 0 and host.list ~= host.listGot and host.listSoon ~= host.list then
		local number = host.list
		host.listSoon = number
		ns.After(9, function() if P.Follows() == host and host.list == number and host.listGot ~= number then askedAt = nil P.Ask() end end)
	end
	-- yours to plan: once everybody's quests have come in, or after ten seconds with who's there
	if role:find("^lead") then
		local p, team = ns.Loop.Plan(), P.Team()
		local keys = {}
		for i, m in ipairs(team) do keys[i] = m.key end
		table.sort(keys)
		local want = table.concat(keys, ",")
		if #team > 0 and want ~= (p and p.teamKeys or "") and not (tried == want and GetTime() - triedAt < 60) then
			local function Go()
				waiting = nil
				if P.Leads() then
					tried, triedAt = want, GetTime()
					ns.Loop.Make(nil, "hold")
				end
			end
			if #team == #list and waiting ~= want then
				waiting = want
				ns.After(0.5, function() if waiting == want then Go() end end)
			elseif not waiting then
				waiting = "some"
				ns.After(10, function() if waiting == "some" then Go() end end)
			end
		end
		-- somebody's list of finished quests never came
		for _, m in ipairs(list) do
			if not m.done and not (m.askedDone and GetTime() - m.askedDone < 12) then
				m.askedDone = GetTime()
				ns.After(8, function() if mates[m.key] == m and In(m) and not m.done then Send("A") end end)
			end
		end
	end
	ns:Fire("MarchingOrders_Party")
end

-- One list for all of you: yes, or never mind.
function P.Join()
	joined, refused = true, nil
	Remember()
	P.Hello()
	P.SayLog(true)
	if not ns.Loop.On() then ns.Loop.Start() end
	SayNow()
	P.Look()
end
function P.Leave()
	joined, refused = false, true
	for _, m in ipairs(order) do if ns.db.friends then ns.db.friends[m.guid] = nil end end
	if ns.char.loop then ns.char.loop.lead = nil end
	P.Hello()
	P.Look()
end

-- More of you, or fewer: elites come in or go out, kills are shared. (On a shared list the one who plans sees to it.)
local sizeSoon
local function Size()
	if sizeSoon then return end
	sizeSoon = true
	ns.After(6, function()
		sizeSoon = nil
		local p = ns.Loop.Plan()
		if p and ns.Loop.On() and not P.Shared() and p.group and p.group ~= ns.Loop.Group() then ns.Loop.Make(nil, "hold") end
	end)
end

-- A loading screen empties the party for a moment, and a dropped line is often back in ten seconds: neither breaks up a list.
local GRACE = 20
local missing, arrived
local RosterSoon
local function Roster(sure)
	local seen, list, fresh = {}, {}, false
	if InParty() then
		for i = 1, 4 do
			local unit = "party" .. i
			local there = UnitExists and UnitExists(unit)
			local guid = there and Text(UnitGUID and UnitGUID(unit))
			if there and not guid then return end -- (the game won't say who it is just now)
			local key = KeyOf(guid)
			if key and key ~= P.Me() and not (UnitIsPlayer and not UnitIsPlayer(unit)) then
				local m = mates[key]
				if not m then m = { key = key, guid = guid, since = 0 } mates[key] = m fresh = true end
				m.unit = unit
				m.name = Text(UnitName(unit)) or m.name or "Your friend"
				m.class = Text((select(2, UnitClass(unit)))) or m.class
				if not m.has or not m.level then m.level = Num(UnitLevel(unit)) or m.level or 0 end
				local on = not UnitIsConnected or UnitIsConnected(unit)
				if on then
					if m.off then fresh = true end
					m.off = nil
				elseif not m.off then
					m.off = GetTime()
					ns.After(GRACE + 1, function() Roster() end)
				end
				m.online = not m.off or GetTime() - m.off < GRACE
				seen[key] = true
				list[#list + 1] = m
			end
		end
	end
	if sure ~= true and #order > 0 then
		for _, m in ipairs(order) do
			if not seen[m.key] then -- gone? look again in three seconds
				if not missing then
					missing = true
					ns.After(3, function() missing = nil Roster(true) end)
				end
				return
			end
		end
	end
	for key in pairs(mates) do if not seen[key] then mates[key] = nil end end
	order = list
	if #list == 0 then
		senders, heard, carded, queue, said = {}, {}, {}, {}, {}
		joined, refused, saidHello, saidNow, toldDone = nil, nil, nil, nil, nil
		if ns.char and ns.char.loop then ns.char.loop.lead = nil end
	elseif (fresh or arrived) and P.Enabled() then
		P.Hello(true) -- (after a loading screen too: what they said meanwhile never reached you)
		if fresh then P.SayLog(true) end
		if arrived and not fresh and P.Follows() then
			askedAt = nil
			P.Ask()
		end
	end
	arrived = nil
	Size()
	P.Look()
end
P.Roster = Roster

local rosterSoon
function RosterSoon()
	if rosterSoon then return end
	rosterSoon = true
	ns.After(1, function() rosterSoon = false Roster() end)
end

for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "GROUP_JOINED", "GROUP_LEFT", "UNIT_CONNECTION" }) do ns:On(event, RosterSoon) end
ns:On("PLAYER_ENTERING_WORLD", function() arrived = true RosterSoon() end)

local function Company() -- anybody listening?
	for _, m in ipairs(order) do if m.has then return true end end
	return false
end

local logSoon
local function LogSoon()
	if logSoon or not joined or not Company() then return end
	logSoon = true
	ns.After(1.2, function() logSoon = false P.SayLog(false) end)
end
ns:On("QUEST_LOG_UPDATE", LogSoon)
ns:On("QUEST_ACCEPTED", LogSoon)
ns:On("QUEST_REMOVED", LogSoon)
ns:On("QUEST_TURNED_IN", function(id)
	if Num(id) then handed[id] = true end
	LogSoon()
end)
ns:On("PLAYER_LEVEL_UP", function() if Company() then ns.After(2, function() P.Hello() end) end end)

local loopSoon
ns:On("MarchingOrders_Loop", function()
	if loopSoon or not Company() then return end
	loopSoon = true
	ns.After(0.4, function()
		loopSoon = false
		P.Hello()
		P.Look()
		SayPlan()
		SayNow()
	end)
end)

ns:On("MarchingOrders_Ready", function()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
	ns.After(4, Roster)
end)

-- Switched on or off in Settings.
function P.Toggle()
	if P.Enabled() then Roster() if #order > 0 then P.Hello(true) P.SayLog(true) end
	else P.Look() end
end

------------------------------------------------------------------------
-- How far a mate is
------------------------------------------------------------------------
-- Friends without Marching Orders: what the game says about one of your quests. nil when they aren't on it.
local LINE_PLAYER = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestPlayer or 18
local looks = {}
local function LookAt(m, id)
	local key = m.key .. ":" .. id
	local l = looks[key]
	if l and GetTime() - l.at < 3 and GetTime() >= l.at then return l.e or nil end
	l = { at = GetTime(), e = false }
	looks[key] = l
	local ok, on = pcall(C_QuestLog.IsUnitOnQuest or error, m.unit, id)
	if not ok or on ~= true then return nil end
	l.e = { lines = {} }
	local got, tip = pcall(C_TooltipInfo and C_TooltipInfo.GetQuestPartyProgress or error, id, true, true)
	local mine = false
	for _, line in ipairs(got and type(tip) == "table" and type(tip.lines) == "table" and tip.lines or {}) do
		local text = Text(line.leftText)
		if text and line.type == LINE_PLAYER then mine = text:find(m.name, 1, true) ~= nil
		elseif text and mine then
			local have, need = text:match("(%d+)%s*/%s*(%d+)")
			l.e.lines[#l.e.lines + 1] = { text = text, numFulfilled = tonumber(have), numRequired = tonumber(need), finished = have and tonumber(have) >= tonumber(need) or false }
		end
	end
	return l.e
end

-- Is this mate on the quest?
function P.Has(m, id)
	if m.has and m.log then return m.log[id] ~= nil end
	return LookAt(m, id) ~= nil
end

local function PartNumber(s)
	for i, part in ipairs(s.q.parts or {}) do if part == s.part then return i end end
end

-- What a mate has of a stop's count: have, need; or nil.
function P.Count(m, s)
	if s.kind ~= "do" or not s.part then return nil end
	if m.has and m.same and m.log then
		local e = m.log[s.q.id]
		local c = e and e.parts[PartNumber(s) or 0]
		if c then return c[2], c[1] end
		return nil
	end
	local e = LookAt(m, s.q.id)
	local p = e and #e.lines > 0 and ns.Loop.Progress(s.q, s.part, e.lines, {})
	if p and p.need then return p.have, p.need end
end

local pushed = {} -- [mate:quest] = how often you've offered it
-- Will they still get this quest: is there a stop for it ahead, or one of you to hand it over?
local function Coming(m, id)
	local p = ns.Loop.Plan()
	for _, s in ipairs(p and p.stops or {}) do if s.kind == "get" and s.q.id == id and s.who and s.who[m.key] then return true end end
	for _, o in ipairs(order) do if o ~= m and In(o) and o.log[id] and o.log[id].push then return true end end
	return ns.OnQuest(id) and P.Pushable(id) and (pushed[m.key .. ":" .. id] or 0) < 3 -- (asked three times: they can't have it)
end

-- Has this mate done their part of a stop?
function P.Finished(m, s)
	local id = s.q.id
	if m.done and m.done[id] then return true end
	if s.kind == "run" then
		for _, q in ipairs(s.work and s.work.runs or {}) do
			local e = m.log[q.id]
			if e and not e.ready then return false end
		end
		return true
	end
	local e = m.log[id]
	if s.kind == "get" then return e ~= nil end
	if not e then return not Coming(m, id) end
	if s.kind == "hand" then return false end
	if e.ready then return true end
	local c = e.parts[PartNumber(s) or 0]
	return c ~= nil and c[2] >= c[1]
end

-- Nobody has anything left to do at a stop that isn't for you?
function P.AllDone(s)
	for _, m in ipairs(Partners()) do if s.who[m.key] and not P.Finished(m, s) then return false end end
	return true
end

-- Could you get this quest from one of the others? From whom.
function P.Offered(id)
	for _, m in ipairs(Partners()) do if m.log[id] and m.log[id].push then return m end end
end

-- The mate this stop waits for: close by, on the same list, and not done here. s.go = "don't wait".
function P.WaitFor(s)
	if s.go or not s.who then return nil end
	for _, m in ipairs(Partners()) do
		if s.who[m.key] and not P.Finished(m, s) and P.Near(m) then return m end
	end
end

-- What the others still have to do at these stops: { { mate, stop, have, need } }, for the box on your screen. Mates on your
-- list, and friends without Marching Orders when the game knows they're on the quest.
function P.Behind(acts)
	local out = {}
	for _, m in ipairs(order) do
		for _, s in ipairs(m.online and acts or {}) do
			local have, need = P.Count(m, s)
			if s.who and In(m) and joined then
				if s.who[m.key] and not P.Finished(m, s) then out[#out + 1] = { mate = m, stop = s, have = have, need = need } end
			elseif not s.who and need and have < need then out[#out + 1] = { mate = m, stop = s, have = have, need = need } end
		end
	end
	return out
end

------------------------------------------------------------------------
-- Handing quests over
------------------------------------------------------------------------
function P.Pushable(id)
	local ok, can = pcall(C_QuestLog.IsPushableQuest or error, id)
	return ok and can == true
end

-- Your quests a mate close by could take from you: { { id, q, mate } }, the ones on your list first. all = wherever they are.
function P.ToShare(all)
	local out = {}
	if not InParty() then return out end
	local p, rank = ns.Loop.Plan(), {}
	for i, s in ipairs(p and p.stops or {}) do rank[s.q.id] = rank[s.q.id] or i end
	for _, id in ipairs(ns.Loop.LogIDs()) do
		local q = ns.Quests.Get(id)
		if q and not q.dungeon and P.Pushable(id) then
			for _, m in ipairs(order) do
				local key = m.key .. ":" .. id
				if m.online and not (pushed[key] and pushed[key] > 2) and (all or P.Near(m, SHARE)) then
					local can
					if m.same and m.done and m.log then can = not m.log[id] and ns.Quests.Can(id, nil, m.level, m) and (rank[id] ~= nil or not P.Shared())
					elseif m.has and m.log then can = not m.log[id] and (m.level or 0) >= q.min and not (q.all or q.any)
					else can = (m.level or 0) >= q.min and not (q.all or q.any or q.classes) and not P.Has(m, id) end
					if can then out[#out + 1] = { id = id, q = q, mate = m, rank = rank[id] or 1000 + id } end
				end
			end
		end
	end
	table.sort(out, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.mate.key < b.mate.key end)
	return out
end

-- Hand one over; with more = true the next one follows when this one has arrived (they have to say yes to each).
function P.Share(id, more)
	local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
	if not (index and QuestLogPushQuest) then return false end
	Note("shared", id)
	for _, e in ipairs(P.ToShare()) do if e.id == id then pushed[e.mate.key .. ":" .. id] = (pushed[e.mate.key .. ":" .. id] or 0) + 1 end end
	local ok = pcall(QuestLogPushQuest, index)
	if ok and more then
		local tries = 0
		local function Next()
			tries = tries + 1
			local list, still = P.ToShare(), false
			for _, e in ipairs(list) do if e.id == id then still = true end end
			if still and tries < 5 then return ns.After(2, Next) end
			for _, e in ipairs(list) do if e.id ~= id then return P.Share(e.id, true) end end
		end
		ns.After(2, Next)
	end
	ns:Fire("MarchingOrders_Party")
	return ok
end

-- You leave a quest out: it's off everybody's list.
function P.Skipped(id)
	if not P.Shared() or id <= 0 then return end
	local out = {}
	Put(out, id)
	Send("K", table.concat(out), true)
end

function P.Reset() -- tests
	mates, order, senders, heard, carded, queue, said, handed, pushed, looks = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	me, joined, refused, role, stamp, budget, spentAt, pumping, serial = nil, nil, nil, "alone", nil, BURST, 0, false, 0
	tried, triedAt, sizeSoon, missing, arrived = nil, nil, nil, nil, nil
	saidHello, helloAt, saidNow, toldDone, toldPlan, askedAt, asked, waiting, rosterSoon, logSoon, loopSoon = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
end
function P.Role() return role end
