-- Offline test for playing together: several copies of Marching Orders, each in a world of its own, joined by a pretend party channel.
-- Run from the repo root:  lua5.1 tests/party.lua   (tests/run.lua runs it too)
local standalone = not PARTY_CHECK
local passed, failed = 0, 0
local check = PARTY_CHECK or function(name, cond, detail)
	if cond then passed = passed + 1 else
		failed = failed + 1
		print("FAIL: " .. name .. (detail ~= nil and ("  (" .. tostring(detail) .. ")") or ""))
	end
end

------------------------------------------------------------------------
-- The pretend world: one clock, one party channel, two maps next to each other
------------------------------------------------------------------------
local file = assert(io.open("tests/run.lua"))
local src = file:read("*a")
file:close()
src = src:sub(1, assert(src:find("\n%-%- Util\n"))) .. "\nreturn { G = G, ns = ns, fire = fire }"

local LUA = {}
for _, k in ipairs({ "assert", "collectgarbage", "coroutine", "debug", "error", "getfenv", "getmetatable", "io", "ipairs", "load", "loadfile", "loadstring", "math", "next", "os",
	"pairs", "pcall", "print", "rawequal", "rawget", "rawset", "require", "select", "setfenv", "setmetatable", "string", "table", "tonumber", "tostring", "type", "unpack", "xpcall", "package" }) do LUA[k] = _G[k] end

local W = { now = 1000, clients = {}, party = {}, wire = {}, jobs = {}, sent = 0, bytes = 0, order = 0 }
local a_prefix = "MOloop1"
local MAPS = { [1] = "Homefield", [2] = "Farland" }

-- name ^ level ^ min ^ xp ^ flags ^ races ^ classes ^ giver ^ taker ^ parts ^ any ^ all ^ excl ^ next ^ parent ^ lead ^ door
local QUESTS = {
	[101] = "Wolves at the Door^20^15^1500^^^^1,500,500,Farmer Ann^1,500,500,Farmer Ann^k:10:Gray Wolf:1,520,500",
	[102] = "Wolf Fangs^20^15^1600^^^^1,502,500,Cook Cal^1,502,500,Cook Cal^i:12:Wolf Fang:1,520,502:Gray Wolf",
	[103] = "The Pack Leader^21^15^2100^^^^1,500,500,Farmer Ann^1,500,500,Farmer Ann^k:1:Old Greyback:1,530,505^^101",
	[104] = "Herbs for Ida^20^15^1400^^^^1,498,502,Herbalist Ida^1,498,502,Herbalist Ida^o:6:Silverleaf Bundle:1,485,520",
	[105] = "Hunter's Way^20^15^1500^^^3^1,501,498,Ranger Rob^1,501,498,Ranger Rob^k:8:Brown Bear:1,480,480",
	[106] = "Bandits^21^16^1800^^^^1,560,500,Guard Gil^1,560,500,Guard Gil^k:12:Road Bandit:1,570,510",
	[107] = "Bandit Chief^22^16^2600^e^^^1,560,500,Guard Gil^1,560,500,Guard Gil^k:1:Chief Rook:1,575,512",
	[108] = "Letter to Farland^20^15^900^^^^1,500,501,Mayor May^2,500,500,Scout Sue^",
	[109] = "Farland Spiders^21^16^1700^^^^2,501,500,Scout Sue^2,501,500,Scout Sue^k:10:Farland Spider:2,520,500",
	[110] = "Long Line One^20^15^1200^^^^1,499,499,Old Oz^1,499,499,Old Oz^k:5:Marsh Rat:1,510,520",
	[112] = "An Old Favor^20^15^1500^p^^^1,505,505,Elder Eve^1,505,505,Elder Eve^k:5:Field Rat:1,515,505", -- (nobody can plan on getting it: it takes a reputation)
	[111] = "Long Line Two^20^15^2200^^^^1,499,499,Old Oz^1,499,499,Old Oz^k:5:Marsh Toad:1,512,522^^110",
	[113] = "Camp Herbs^20^15^900^s^^^1,503,503,Camper Cy^1,503,503,Camper Cy^k:1:Herb Lesson:1,503,503^^^^^^^^s182>1,x", -- (wants Herbalism)
}
local OBJ = { [101] = { "Gray Wolf slain", 10 }, [102] = { "Wolf Fang", 12 }, [103] = { "Old Greyback slain", 1 }, [104] = { "Silverleaf Bundle", 6 }, [105] = { "Brown Bear slain", 8 },
	[106] = { "Road Bandit slain", 12 }, [107] = { "Chief Rook slain", 1 }, [109] = { "Farland Spider slain", 10 }, [110] = { "Marsh Rat slain", 5 }, [111] = { "Marsh Toad slain", 5 }, [112] = { "Field Rat slain", 5 }, [113] = { "Herb Lesson", 1 } }

local CLASS = { HUNTER = { "Hunter", 3 }, WARRIOR = { "Warrior", 1 }, MAGE = { "Mage", 8 } }

local function Client(name, class, level, o)
	o = o or {}
	local env = {}
	for k, v in pairs(LUA) do env[k] = v end
	env._G = env
	local c = { name = name, class = class, guid = "Player-91-00" .. (o.id or string.format("%06X", #W.clients * 4097 + 17)), env = env, cards = {}, online = true, shared = {} }
	local co = coroutine.create(function()
		setfenv(0, env)
		return assert(loadstring(src, "=" .. name))()
	end)
	local ok, H = coroutine.resume(co)
	if not ok then error(name .. ": " .. tostring(H)) end
	c.G, c.ns, c.fire = H.G, H.ns, H.fire
	local G, ns = c.G, c.ns
	G.quests, G.level, G.mapID, G.px, G.py, G.xp, G.maxXP, G.rested = {}, level, 1, o.x or 0.5, o.y or 0.5, 1000, 21300, 0
	local function Set(k, v) env[k] = v end
	Set("GetTime", function() return W.now end)
	Set("time", function() return 1700000000 + math.floor(W.now) end)
	Set("GetServerTime", function() return 1700000000 + math.floor(W.now) end)
	Set("UnitLevel", function(u) local who = c.Unit(u) return who and who.G.level or 0 end)
	Set("UnitClass", function(u) local who = c.Unit(u) or c return CLASS[who.class][1], who.class, CLASS[who.class][2] end)
	Set("UnitRace", function() return "Night Elf", "NightElf", 4 end)
	Set("UnitName", function(u) local who = c.Unit(u) return who and who.name or nil, "Tester" end)
	Set("UnitGUID", function(u) local who = c.Unit(u) return who and who.guid or nil end)
	Set("UnitExists", function(u) return c.Unit(u) ~= nil end)
	Set("UnitIsPlayer", function(u) return c.Unit(u) ~= nil end)
	Set("UnitIsConnected", function(u) local who = c.Unit(u) return who and who.online or false end)
	Set("IsInGroup", function() return W.party[1] ~= nil and c.inParty or false end)
	Set("IsInRaid", function() return false end)
	Set("GetNumGroupMembers", function() return c.inParty and #W.party or 0 end)
	Set("InCombatLockdown", function() return false end)
	Set("UnitDistanceSquared", function(u)
		local who = c.Unit(u)
		if not who or who.G.mapID ~= G.mapID then return 0, false end
		return ((who.G.px - G.px) * 4000) ^ 2 + ((who.G.py - G.py) * 4000) ^ 2, true
	end)
	Set("GetBindLocation", function() return o.home or "Nowhere" end)
	Set("issecretvalue", function() return false end)
	env.C_Map.GetWorldPosFromMapPos = function(m, v)
		local x, y = v:GetXY()
		if not MAPS[m] then return nil end
		return 0, env.CreateVector2D(-y * 4000 - (m - 1) * 5000, -x * 4000)
	end
	env.C_Map.GetMapInfo = function(m) return { name = MAPS[m] or "Unknown" } end
	env.C_Timer.After = function(d, fn) W.order = W.order + 1 W.jobs[#W.jobs + 1] = { at = W.now + math.max(d, 0.01), n = W.order, fn = fn, who = c } end
	env.C_Timer.NewTicker = function(d, fn)
		local t = { off = false }
		function t:Cancel() t.off = true end
		local function Go() if not t.off then fn() env.C_Timer.After(d, Go) end end
		env.C_Timer.After(d, Go)
		return t
	end
	env.C_ChatInfo = { RegisterAddonMessagePrefix = function() return 0 end, SendAddonMessage = function(prefix, text, channel)
		assert(#text <= 255, "too long: " .. #text)
		assert(channel == "PARTY" and prefix == a_prefix)
		if W.slow and math.random() < W.slow then return 3 end
		W.sent, W.bytes = W.sent + 1, W.bytes + #text
		c.sent = (c.sent or 0) + 1
		W.wire[#W.wire + 1] = { at = W.now + 0.2, prefix = prefix, text = text, from = c }
		return 0
	end }
	local QL = env.C_QuestLog
	QL.IsPushableQuest = function(id) return G.quests[id] ~= nil and G.quests[id].onQuest and not (o.noshare and o.noshare[id]) or false end
	QL.IsUnitOnQuest = function(u, id) local who = c.Unit(u) return who and who.G.quests[id] and who.G.quests[id].onQuest or false end
	QL.GetAllCompletedQuestIDs = function() local out = {} for id, q in pairs(G.quests) do if q.done then out[#out + 1] = id end end return out end
	QL.GetLogIndexForQuestID = function(id) return G.quests[id] and G.quests[id].onQuest and id or nil end
	QL.GetNumQuestLogEntries = function() local n = 0 for _, q in pairs(G.quests) do if q.onQuest then n = n + 1 end end return n end
	QL.GetInfo = function(i)
		local ids = {}
		for id, q in pairs(G.quests) do if q.onQuest then ids[#ids + 1] = id end end
		table.sort(ids)
		return ids[i] and { questID = ids[i], isHeader = false } or nil
	end
	Set("QuestLogPushQuest", function(id)
		c.shared[#c.shared + 1] = id
		for _, p in ipairs(W.party) do if p ~= c and p.online and not (p.G.quests[id] and (p.G.quests[id].onQuest or p.G.quests[id].done)) then p.Accept(id) end end
	end)
	ns.QuestLines = QUESTS
	ns.Danger, ns.Underwater, ns.Walks = nil, nil, nil -- (made-up quests under real numbers)
	ns.Quests.Reset()
	ns.QuestGoods = nil
	-- the start of a session
	c.fire("ADDON_LOADED", "MarchingOrders")
	ns.db.options.ways, ns.db.options.errands, ns.db.options.toasts = false, false, false
	ns.char.paths, ns.char.speed, ns.char.loopSlack = {}, 7, 1
	ns.Notify = function(title, text, _, _, fn) c.cards[#c.cards + 1] = { title = title, text = text, fn = fn } return true end
	W.clients[#W.clients + 1] = c

	function c.Unit(u)
		if u == "player" then return c end
		local i = tonumber(tostring(u):match("^party(%d)$"))
		if not i or not c.inParty then return nil end
		for _, p in ipairs(W.party) do
			if p ~= c then i = i - 1 if i == 0 then return p end end
		end
	end
	function c.Load(seconds) -- a loading screen: what's said meanwhile never comes, and your own clocks stand still
		c.loading = W.now + seconds
		W.order = W.order + 1
		W.jobs[#W.jobs + 1] = { at = c.loading, n = W.order, who = c, load = true, fn = function() c.loading = nil c.fire("PLAYER_ENTERING_WORLD") end }
	end
	function c.Go(x, y, m) G.px, G.py, G.mapID = x, y, m or G.mapID end
	function c.Accept(id)
		local ob = OBJ[id]
		G.quests[id] = { title = QUESTS[id]:match("^[^^]*"), onQuest = true, objectives = ob and { { text = ob[1] .. ": 0/" .. ob[2], numRequired = ob[2], numFulfilled = 0, finished = false } } or {} }
		c.fire("QUEST_ACCEPTED", id)
		c.fire("QUEST_LOG_UPDATE")
	end
	function c.Have(id, n)
		local b, ob = G.quests[id].objectives[1], OBJ[id]
		b.numFulfilled, b.finished, b.text = n, n >= ob[2], ob[1] .. ": " .. n .. "/" .. ob[2]
		c.fire("QUEST_LOG_UPDATE")
	end
	function c.HandIn(id)
		G.quests[id].onQuest, G.quests[id].done = false, true
		c.fire("QUEST_TURNED_IN", id, 100)
		c.fire("QUEST_LOG_UPDATE")
	end
	function c.Abandon(id) G.quests[id] = nil c.fire("QUEST_REMOVED", id) c.fire("QUEST_LOG_UPDATE") end
	function c.Done(id) G.quests[id] = { title = "", objectives = {}, done = true } end
	function c.List() -- "get 101, do 101, hand 101": what's on the list, in order
		local out, p = {}, ns.Loop.Plan()
		for _, s in ipairs(p and p.stops or {}) do out[#out + 1] = s.kind .. " " .. s.q.id end
		return table.concat(out, ", "), p
	end
	function c.Stop(kind, id)
		for i, s in ipairs((ns.Loop.Plan() or { stops = {} }).stops) do if s.kind == kind and s.q.id == id then return s, i end end
	end
	function c.Card(what) for _, card in ipairs(c.cards) do if card.title:find(what, 1, true) then return card end end end
	return c
end

-- Let time pass: timers and messages in the order they're due.
local function Run(seconds)
	local stop = W.now + seconds
	while true do
		local best
		for i, j in ipairs(W.jobs) do if j.at <= stop and (not best or j.at < W.jobs[best].at or (j.at == W.jobs[best].at and j.n < W.jobs[best].n)) then best = i end end
		local mail = W.wire[1] and W.wire[1].at <= stop and (not best or W.wire[1].at <= W.jobs[best].at) and table.remove(W.wire, 1)
		if mail then
			W.now = math.max(W.now, mail.at)
			for _, p in ipairs(W.party) do if p.online and not p.loading and not (W.lose and math.random() < W.lose) then p.fire("CHAT_MSG_ADDON", mail.prefix, mail.text, "PARTY", mail.from.name .. " Tester-Forever", "", 0, 0, "", 0) end end
		elseif best then
			local j = table.remove(W.jobs, best)
			W.now = math.max(W.now, j.at)
			if j.who.loading and not j.load then
				j.at = j.who.loading + 0.01
				W.jobs[#W.jobs + 1] = j
			elseif not j.who.gone then j.fn() end
		else break end
	end
	W.now = stop
end

local function Party(...)
	for _, p in ipairs(W.party) do p.inParty = false end
	W.party = { ... }
	for _, p in ipairs(W.party) do p.inParty = true end
	for _, c in ipairs(W.clients) do if not c.gone then c.fire("GROUP_ROSTER_UPDATE") end end
end

local function Errors(c)
	local e = c.ns.char.errors or {}
	return #e == 0, #e > 0 and (type(e[1]) == "table" and (e[1].msg or e[1].message or e[1][1]) or e[1]) or nil
end

local function New()
	for _, c in ipairs(W.clients) do c.gone = true end
	W.clients, W.party, W.wire, W.jobs, W.sent, W.bytes, W.slow, W.lose = {}, {}, {}, {}, 0, 0, nil, nil
end

------------------------------------------------------------------------
-- Two friends
------------------------------------------------------------------------
do
	local a = Client("Ann", "HUNTER", 20)
	local b = Client("Bob", "WARRIOR", 20)
	a.fire("PLAYER_LOGIN") b.fire("PLAYER_LOGIN")
	Run(20)
	check("party: alone, nothing is sent", W.sent == 0, W.sent)
	check("party: alone, own plan", a.ns.Loop.Plan() ~= nil, select(2, a.ns.Loop.Plan()))
	b.Accept(102) b.Have(102, 5)
	Run(10)
	Party(a, b)
	Run(10)
	local m = a.ns.Party.Mates()[1]
	check("party: they see each other", m and m.name == "Bob" and m.has and m.same and m.level == 20 and m.class == "WARRIOR", m and tostring(m.has) .. " " .. tostring(m.same))
	check("party: nothing about your quests before you say yes", m.log == nil and m.done == nil and m.now == nil)
	check("party: an offer, not a decision", a.Card("Bob has Marching Orders too") ~= nil and not a.ns.Party.Shared() and a.ns.Party.Role() == "alone", a.cards[1] and a.cards[1].title)
	-- Ann says yes; Bob gets an invitation
	a.Card("Bob has Marching Orders too").fn()
	Run(4)
	check("party: a yes starts your planner", a.ns.Loop.On() and a.ns.Party.Joined())
	check("party: the other one is asked", b.Card("Ann wants to quest together") ~= nil and not b.ns.Loop.On())
	b.Card("Ann wants to quest together").fn()
	Run(12)
	check("party: then they know each other's log", m.log and m.log[102] and m.log[102].parts[1][1] == 12 and m.log[102].parts[1][2] == 5)
	check("party: whoever started first plans", a.ns.Party.Leads() and b.ns.Party.Follows() and b.ns.Party.Follows().name == "Ann", a.ns.Party.Role() .. " / " .. b.ns.Party.Role())
	local la, pa = a.List()
	local lb, pb = b.List()
	check("party: one list for both", la ~= "" and la == lb and pa.teamKeys == b.ns.Party.Me() and pb.host == a.ns.Party.Me(), la .. " | " .. lb)
	check("party: what only Bob holds is on it", la:find("do 102", 1, true) and not la:find("get 102", 1, true), la)
	local s = a.Stop("do", 102)
	check("party: and he can hand it to Ann", s and s.who[a.ns.Party.Me()] and s.who[b.ns.Party.Me()])
	local share = b.ns.Party.ToShare()
	check("party: Bob is asked to share it", share[1] and share[1].id == 102 and share[1].mate.name == "Ann" and #a.ns.Party.ToShare() == 0, #share)
	b.ns.Party.Share(102)
	Run(4)
	check("party: shared", a.ns.OnQuest(102) and #b.ns.Party.ToShare() == 0)
	local hunter = a.Stop("do", 105)
	check("party: a class quest is only for the class", hunter and hunter.who[a.ns.Party.Me()] and not hunter.who[b.ns.Party.Me()], a.List())
	local get = a.Stop("get", 101)
	check("party: both pick up what both need", get and get.who[a.ns.Party.Me()] and get.who[b.ns.Party.Me()])

	-- the pages and the box draw in company
	local function Draw(c)
		c.ns.Journal.Open("quests")
		c.ns.Journal.Render()
		c.ns.Tracker.Update()
		c.ns.Tracker.Refresh()
		c.ns.Journal.Close()
	end
	Draw(a) Draw(b)
	check("party: pages draw", Errors(a) and Errors(b), select(2, Errors(a)) or select(2, Errors(b)))

	-- going along the list
	a.Accept(101)
	Run(3)
	check("party: waits at the quest giver", a.Stop("get", 101) ~= nil and a.ns.Party.WaitFor(a.Stop("get", 101)) ~= nil)
	check("party: Bob's own list still has it", b.Stop("get", 101) ~= nil)
	b.Accept(101)
	Run(3)
	check("party: on when both have it", not a.Stop("get", 101) and not b.Stop("get", 101), a.List())
	a.Go(0.52, 0.5) b.Go(0.52, 0.501)
	a.Have(101, 10) b.Have(101, 7)
	Run(3)
	s = a.Stop("do", 101)
	local have, need = a.ns.Party.Count(a.ns.Party.Mates()[1], s or {})
	check("party: waits for the one who isn't done", s and a.ns.Party.WaitFor(s) and have == 7 and need == 10, tostring(have) .. "/" .. tostring(need))
	local mine, done, who = a.ns.Loop.Standing(s)
	check("party: your part is done, theirs isn't", mine and done and who and who.name == "Bob")
	local function Click(c)
		c.ns.Tracker.Update()
		c.ns.Tracker.Refresh()
		local row = c.ns.Tracker.Frame().share
		return row:IsShown() and (row.quest and "share " .. row.quest or "go on") or "nothing"
	end
	a.Accept(104)
	Run(3)
	do
		local pl = a.ns.Loop.Plan()
		local all = pl.stops
		local herbs = (a.Stop("do", 104))
		pl.stops = { (a.Stop("do", 101)), herbs }
		check("party: waiting for him: go on without", Click(a) == "go on" and #a.ns.Party.ToShare() > 0, Click(a) .. " " .. #a.ns.Party.ToShare())
		pl.stops = all
		pl.stops = { (a.Stop("do", 102)), herbs }
		check("party: more to do here yourself: no waiting", Click(a) == "share 104", Click(a))
		pl.stops = all
	end
	a.Abandon(104)
	Run(3)
	b.Go(0.60, 0.5)
	Run(1)
	a.fire("QUEST_LOG_UPDATE")
	Run(2)
	check("party: doesn't wait for someone far away", not a.Stop("do", 101) and b.Stop("do", 101) ~= nil)
	b.Go(0.52, 0.5) b.Have(101, 10)
	Run(3)
	check("party: done there too", not b.Stop("do", 101))
	a.HandIn(101) b.HandIn(101)
	Run(3)
	check("party: handed in, off both lists", not a.Stop("hand", 101) and not b.Stop("hand", 101))
	check("party: the next one in line is on both", a.Stop("get", 103) and b.Stop("get", 103) and true or false, a.List() .. " | " .. b.List())

	-- "don't wait"
	a.Go(0.5, 0.5) b.Go(0.5, 0.5)
	a.Accept(103)
	Run(3)
	check("party: waiting because he doesn't have it: share it", a.ns.Loop.Plan().stops[1] ~= a.Stop("get", 103) or Click(a) == "share 103", Click(a))
	if a.Stop("get", 103) and a.ns.Loop.Plan().stops[1] == a.Stop("get", 103) then
		a.ns.Loop.Skip()
		Run(2)
		check("party: skip = don't wait, when you're done", not a.Stop("get", 103) and a.Stop("do", 103) ~= nil and b.Stop("get", 103) ~= nil, a.List())
	end
	b.Accept(103)
	Run(3)

	-- Bob picks up something that isn't on the list
	b.Accept(108)
	Run(75)
	local left
	for _, l in ipairs(b.ns.Loop.Plan().left) do if l.q.id == 108 then left = l.why end end
	-- (town by town since v0.70: the letter isn't walked for while the zone has anything left. It's handed in when the list moves on to where it goes.)
	local at = {}
	for i, st in ipairs(a.ns.Loop.Plan().stops) do at[st.kind .. st.q.id] = i end
	check("party: a long walk for one letter waits until the zone is done", (not at.hand108 and left == "later") or (at.hand106 and at.hand108 > at.hand106 and at.hand108 > at.hand111), tostring(left) .. ": " .. a.List())
	b.Accept(112)
	Run(75)
	local extra = a.Stop("do", 112)
	check("party: what Bob picks up gets worked in", extra and extra.who[b.ns.Party.Me()] and not extra.who[a.ns.Party.Me()] and b.Stop("hand", 112) ~= nil, a.List())
	mine, done, who = a.ns.Loop.Standing(extra or {})
	check("party: that one is helping Bob", mine == false and not done)
	check("party: still the same list", a.List() == b.List(), a.List() .. " | " .. b.List())

	-- a quest left out is off both lists
	local first = b.ns.Loop.Plan().stops[1]
	b.ns.Loop.Skip()
	Run(3)
	local still = false
	for _, x in ipairs(a.ns.Loop.Plan().stops) do if x.q.id == first.q.id then still = true end end
	check("party: skipped by one, off everybody's list", not still and a.Card("Bob skipped") ~= nil, first.kind .. " " .. first.q.id .. ": " .. a.List())

	b.ns.Loop.Choose(2)
	Run(15)
	check("party: picking a zone takes the lead", b.ns.Party.Leads() and a.ns.Party.Follows() and a.ns.Loop.Plan().zone == 2, b.ns.Party.Role() .. " " .. tostring(a.ns.Loop.Plan().zone))
	check("party: one list again", a.List() == b.List(), a.List() .. " | " .. b.List())

	-- a loading screen: the party is empty for a moment
	a.inParty = false
	a.fire("PLAYER_ENTERING_WORLD") Run(1.5)
	a.inParty = true
	Run(6)
	check("party: a loading screen breaks nothing up", a.ns.Party.Shared() and a.ns.Party.Follows() and not a.Card("own loop again"), a.ns.Party.Role())

	a.Load(25)
	Run(1)
	b.ns.Loop.Choose(1) Run(6)
	b.Have(112, 2)
	Run(12)
	local told = function() local e = a.ns.Party.Mates()[1].log[112] return e and e.parts[1][2] end
	check("party: behind a loading screen Ann misses the new list", a.List() ~= b.List() and told() == 0, a.List() .. " " .. tostring(told()))
	Run(25)
	check("party: and has it all a moment later", a.List() == b.List() and told() == 2, tostring(told()) .. " " .. a.List() .. " | " .. b.List())
	b.ns.Loop.Choose(2) Run(15)

	a.Accept(106) b.Accept(106) Run(3)
	a.ns.Loop.Choose(1) Run(15)
	if a.Stop("do", 106) then
		a.Go(0.56, 0.5) b.Go(0.72, 0.51)
		a.Have(106, 12) Run(3)
		check("party: Ann is done with the bandits, Bob isn't", not a.Stop("do", 106) and b.Stop("do", 106) ~= nil, a.List())
		b.ns.Loop.SetPlan(nil)
		b.ns.Party.Ask() Run(12)
		check("party: he gets a list with the bandits on it", b.Stop("do", 106) ~= nil, b.List())
	end
	b.ns.Loop.Choose(2) Run(15)

	-- the numbers: nobody floods the channel
	local before = W.sent
	Run(300)
	check("party: quiet when nothing happens", W.sent - before <= 25, W.sent - before)

	-- a reload: the friend is remembered, no new cards needed
	local cards = #a.cards
	Party(a)
	Run(5)
	check("party: alone again, own plan again", a.ns.Party.Role() == "alone" and a.ns.Loop.Plan() and not a.ns.Loop.Plan().team, a.ns.Party.Role())
	check("party: says so", #a.cards > cards and a.Card("own loop again") ~= nil)
	Run(20)
	Party(a, b)
	Run(25)
	check("party: remembered next time", a.ns.Party.Shared() and b.ns.Party.Shared() and a.List() == b.List(), a.ns.Party.Role() .. " / " .. b.ns.Party.Role())
	-- "go my own way"
	b.ns.Party.Leave()
	Run(12)
	check("party: go your own way", not a.ns.Party.Shared() and not b.ns.Party.Shared() and a.ns.Loop.On() and b.ns.Loop.On(), a.ns.Party.Role())
	Party() Run(3) Party(a, b) Run(12)
	check("party: and it stays that way", not b.ns.Party.Shared())
	check("party: no errors", Errors(a) and Errors(b), select(2, Errors(a)) or select(2, Errors(b)))
	New()
end

------------------------------------------------------------------------
-- Four of them, a slow channel, someone who drops out, and rubbish on the line
------------------------------------------------------------------------
do
	math.randomseed(7)
	local list = { Client("Ann", "HUNTER", 20), Client("Bob", "WARRIOR", 21), Client("Cid", "MAGE", 19), Client("Dee", "WARRIOR", 20) }
	W.slow = 0.35
	for i, c in ipairs(list) do
		c.fire("PLAYER_LOGIN")
		if i > 1 then c.Done(101) end
		if i > 2 then c.Accept(104) end
	end
	Run(15)
	Party(unpack(list))
	Run(15)
	for i, c in ipairs(list) do c.ns.Party.Join() Run(i) end
	Run(45)
	local a = list[1]
	local same = true
	for _, c in ipairs(list) do if c.List() ~= a.List() then same = c.name .. ": " .. c.List() .. " | " .. a.List() end end
	check("four: one list for all", same == true and a.List() ~= "", same)
	check("four: Ann leads, planned for four", a.ns.Party.Leads() and #a.ns.Loop.Plan().team == 4 and a.ns.Loop.Plan().group == 4, a.ns.Party.Role())
	local get = a.Stop("get", 101)
	local n = 0
	for _ in pairs(get and get.who or {}) do n = n + 1 end
	check("four: an elite is fine with four", a.Stop("do", 107) ~= nil, a.List())
	check("four: only Ann still needs the wolves", not get or n == 1, n)
	check("four: names", a.ns.Party.Names(a.ns.Party.Mates()) == "Bob, Cid and Dee", a.ns.Party.Names(a.ns.Party.Mates()))
	-- rubbish, and messages from an older version
	for _, text in ipairs({ "", "P", "P111", "P1009999", "L000~~~~", "D000zzzzzzzzzzzzzzzz", "K000", "H000;;;;;;", "H000" .. table.concat({ 1, "0.1", "x", "Player-91-00FFFFFF", 20, 1, 1, 7, 5, "", 0 }, ";"), "U0001", "?000abc", "P000" .. string.rep("z", 200) }) do
		for _, c in ipairs(list) do c.fire("CHAT_MSG_ADDON", a_prefix, text, "PARTY", "Bob Tester-Forever") end
	end
	Run(2)
	check("four: rubbish does no harm", Errors(a), select(2, Errors(a)))
	-- the one who plans drops out for ten seconds: nothing happens
	local before = list[2].ns.Party.Role()
	list[1].online = false
	for i = 2, 4 do list[i].fire("UNIT_CONNECTION", "party1", false) end
	Run(10)
	check("four: a short drop breaks nothing up", list[2].ns.Party.Role() == before and list[4].ns.Party.Follows() and list[4].ns.Party.Follows().name == "Ann", list[2].ns.Party.Role())
	list[1].online = true
	for i = 2, 4 do list[i].fire("UNIT_CONNECTION", "party1", true) end
	Run(30)
	check("four: and she's back", list[2].ns.Party.Role() == before and list[2].List() == list[1].List(), list[2].ns.Party.Role())
	-- and then for good
	list[1].online = false
	for i = 2, 4 do list[i].fire("UNIT_CONNECTION", "party1", false) end
	Run(70)
	local l2 = nil
	for i = 2, 4 do if list[i].ns.Party.Leads() then l2 = (l2 or 0) + 1 end end
	check("four: another one takes over", l2 == 1, tostring(l2) .. " " .. list[2].ns.Party.Role())
	check("four: with one list for the rest", list[2].List() == list[3].List() and list[3].List() == list[4].List() and list[2].List() ~= "", list[2].List() .. " | " .. list[3].List() .. " | " .. list[4].List())
	for _, c in ipairs(list) do check("four: no errors, " .. c.name, Errors(c), select(2, Errors(c))) end
	New()
end

------------------------------------------------------------------------
-- A friend without Marching Orders, and one with another version's quest data
------------------------------------------------------------------------
do
	local a, b = Client("Ann", "HUNTER", 20), Client("Bob", "WARRIOR", 20)
	b.ns.db.options.together = false
	a.fire("PLAYER_LOGIN")
	a.env.C_TooltipInfo = { GetQuestPartyProgress = function(id)
		local q = b.G.quests[id]
		return { lines = { { type = 18, leftText = "Bob" }, { type = 8, leftText = "- " .. (q and q.objectives[1].text or "") } } }
	end }
	a.Accept(101) b.Accept(101) b.Have(101, 4) a.Accept(104)
	Party(a, b)
	Run(10)
	a.ns.Loop.Start()
	Run(10)
	local m = a.ns.Party.Mates()[1]
	check("without: no shared list, but he's there", m and not m.has and not a.ns.Party.Shared())
	check("without: which quests he's on", a.ns.Party.Has(m, 101) and not a.ns.Party.Has(m, 104))
	local s = a.Stop("do", 101)
	local have, need = a.ns.Party.Count(m, s)
	check("without: how far he is, from the game itself", have == 4 and need == 10, tostring(have) .. "/" .. tostring(need))
	local list = a.ns.Party.ToShare()
	check("without: what to share", list[1] and list[1].id == 104, list[1] and list[1].id)
	check("without: planned for two all the same", a.ns.Loop.Plan().group == 2 and not a.ns.Loop.Plan().team)
	b.ns.db.options.together = true
	b.ns.Party.Stamp = function() return "3.14" end
	b.ns.Party.Toggle()
	Run(10)
	check("other version: known, no shared list", m.has and not m.same and not a.Card("Bob has Marching Orders too"), tostring(m.has) .. " " .. tostring(m.same))
	a.ns.Party.Join()
	Run(10)
	check("other version: everybody on their own", not a.ns.Party.Shared() and a.ns.Loop.Plan() ~= nil)
	check("without: no errors", Errors(a) and Errors(b), select(2, Errors(a)) or select(2, Errors(b)))
	New()
end

------------------------------------------------------------------------
-- Pretend players who follow their own arrow for hours, with drops, reloads, skips and people coming and going. Nobody may
-- get stuck, the lists stay the same, and the channel stays quiet. ROUNDS=50 for a long one.
------------------------------------------------------------------------
do
	local rounds = tonumber(os.getenv("ROUNDS") or "") or 3
	for round = 1, rounds do
		math.randomseed(100 + round)
		local n = math.random(2, 4)
		local names, classes, list = { "Ann", "Bob", "Cid", "Dee" }, { "HUNTER", "WARRIOR", "MAGE", "HUNTER" }, {}
		W.slow = math.random() < 0.4 and 0.25 or nil
		W.lose = math.random() < 0.3 and 0.02 or nil -- some of it never arrives
		for i = 1, n do
			local c = Client(names[i], classes[i], math.random(19, 21), { x = 0.49 + math.random() * 0.02, y = 0.49 + math.random() * 0.02, noshare = math.random() < 0.3 and { [102] = true, [104] = true } or nil })
			list[i] = c
			c.fire("PLAYER_LOGIN")
			for id = 101, 111 do
				if math.random() < 0.12 and id ~= 103 and id ~= 111 then c.Done(id)
				elseif math.random() < 0.15 and id ~= 105 then c.Accept(id) end
			end
		end
		Run(12)
		Party(unpack(list))
		Run(12)
		for _, c in ipairs(list) do c.ns.Party.Join() Run(math.random(1, 9)) end
		Run(30)
		local quiet, last, why = 0, W.now, nil
		local seen = {}
		local function Sum() -- everything anybody has done so far
			local sum = 0
			for _, c in ipairs(list) do for _, q in pairs(c.G.quests) do
				sum = sum + (q.done and 1000 or 0) + (q.onQuest and 10 or 0)
				for _, o in ipairs(q.objectives or {}) do sum = sum + (o.numFulfilled or 0) end
			end end
			return sum
		end
		local before, turn, start = Sum(), 0, W.now
		while turn < 1500 do
			turn = turn + 1
			local busy = false
			for _, c in ipairs(list) do
				local L, G = c.ns.Loop, c.G
				local p = L.Plan()
				local s = c.online and not c.loading and p and p.stops[1]
				if c.loading then busy = true end
				if s then
					busy = true
					local id, q = s.q.id, G.quests[s.q.id]
					c.Go(s.at.mx + (math.random() - 0.5) * 0.004, s.at.my + (math.random() - 0.5) * 0.004, s.at.m)
					local mine, done, wait = L.Standing(s)
					if s.kind == "town" then L.Skip()
					elseif mine and not done and math.random() < 0.6 then
						if s.kind == "get" and not (q and (q.onQuest or q.done)) then c.Accept(id)
						elseif s.kind == "do" and q and q.onQuest and q.objectives[1] then c.Have(id, math.min(OBJ[id][2], (q.objectives[1].numFulfilled or 0) + math.random(1, 3)))
						elseif s.kind == "hand" and q and q.onQuest and c.ns.QuestReady(id) then c.HandIn(id) end
					elseif wait and math.random() < 0.02 then L.Skip() end
					local offer = c.ns.Party.ToShare()[1]
					if offer and math.random() < 0.3 then c.ns.Party.Share(offer.id, true) end
				end
				local dice = c.loading and 1 or math.random()
				if dice < 0.002 then L.Skip()
				elseif dice < 0.004 and c.online then L.Choose(math.random() < 0.5 and 1 or nil)
				elseif dice < 0.006 and #list > 2 then
					c.online = not c.online
					for _, o in ipairs(list) do o.fire("UNIT_CONNECTION", "party1") end
				elseif dice < 0.007 then c.Accept(112)
				elseif dice > 0.993 and dice < 1 then c.Load(math.random(3, 40))
				elseif dice < 0.008 then c.ns.Party.Leave()
				elseif dice < 0.012 and not c.ns.Party.Joined() then c.ns.Party.Join()
				elseif dice < 0.03 then
					c.ns.Journal.Open("quests") c.ns.Journal.Render() c.ns.Tracker.Update() c.ns.Tracker.Refresh() c.ns.Journal.Close()
				end
			end
			Run(5)
			local now = Sum()
			if now ~= before then before, last = now, W.now end
			if not busy then quiet = quiet + 1 if quiet > 12 then break end else quiet = 0 end
			if W.now - last > 900 and busy then
				local all = {}
				for _, c in ipairs(list) do all[#all + 1] = c.name .. (c.online and "" or " (off)") .. " " .. c.ns.Party.Role() .. " [" .. c.List() .. "]" end
				why = table.concat(all, "  ")
				break
			end
		end
		check("hours of play, round " .. round .. ": nobody gets stuck", why == nil, why)
		local rate = W.sent / #list / ((W.now - start) / 60)
		check("hours of play, round " .. round .. ": a quiet channel", rate < 22, string.format("%.1f messages a minute each", rate))
		for _, c in ipairs(list) do check("hours of play, round " .. round .. ": no errors, " .. c.name, Errors(c), select(2, Errors(c))) end
		if standalone then print(string.format("round %d: %d players, %d turns, %d minutes, %.1f messages a minute each, %d bytes a minute each", round, n, turn, (W.now - start) / 60, rate, W.bytes / #list / ((W.now - start) / 60))) end
		New()
	end
end

------------------------------------------------------------------------
------------------------------------------------------------------------
do
	local function Trades(c, ...) local list = { ... } c.ns.Professions.List = function() return list end end
	local function Pair(tradeA, tradeB, holdsB)
		local a = Client("Ann", "HUNTER", 20)
		local b = Client("Bob", "WARRIOR", 20)
		Trades(a, { name = tradeA, rank = 60, max = 75 })
		Trades(b, { name = tradeB, rank = 60, max = 75 })
		a.fire("PLAYER_LOGIN") b.fire("PLAYER_LOGIN")
		Run(20)
		a.Accept(113) a.Have(113, 1) -- (done long ago, with the Herbalism of that day)
		if holdsB then b.Accept(113) b.Have(113, 1) end
		Run(10)
		Party(a, b)
		Run(10)
		a.Card("Bob has Marching Orders too").fn()
		Run(4)
		b.Card("Ann wants to quest together").fn()
		Run(20)
		return a, b
	end
	--
	local a, b = Pair("Herbalism", "Herbalism", true)
	local hand = a.Stop("hand", 113)
	check("dropped profession: with it, both hand the quest in", a.ns.Party.Leads() and a.List() == b.List() and hand and hand.who[a.ns.Party.Me()] and hand.who[b.ns.Party.Me()] and true or false, a.List() .. " | " .. b.List())
	New()
	a, b = Pair("Tailoring", "Herbalism", true)
	hand = a.Stop("hand", 113)
	check("dropped profession: the one who plans has dropped it: only the other one's stop", a.ns.Party.Leads() and a.List() == b.List() and hand and not hand.who[a.ns.Party.Me()] and hand.who[b.ns.Party.Me()] and true or false, a.List() .. " | " .. b.List())
	New()
	a, b = Pair("Herbalism", "Tailoring", true)
	hand = a.Stop("hand", 113)
	local m = a.ns.Party.Mates()[1]
	check("dropped profession: the other one has dropped it: nothing said about it, no stop for him", a.ns.Party.Leads() and m and m.log and m.log[113] == nil and hand and hand.who[a.ns.Party.Me()] and not hand.who[b.ns.Party.Me()] and true or false,
		a.List() .. " | " .. b.List())
	New()
	a, b = Pair("Tailoring", "Tailoring", false)
	local why
	for _, l in ipairs(a.ns.Loop.Plan().left or {}) do if l.q.id == 113 then why = l.why end end
	check("dropped profession: nobody can hand it in: not on the list, and the reason is kept", a.ns.Party.Leads() and a.List() ~= "" and a.List() == b.List() and not a.Stop("hand", 113) and not a.Stop("do", 113) and why == "skill", a.List() .. ": " .. tostring(why))
	check("dropped profession: no errors", Errors(a) and Errors(b), select(2, Errors(a)) or select(2, Errors(b)))

	--


	local p = a.ns.Loop.Plan()
	local get
	for _, s in ipairs(p.stops) do if s.kind == "get" and s.who and s.who[a.ns.Party.Me()] and s.who[b.ns.Party.Me()] then get = get or s end end
	local far
	a.Accept(108) -- (a letter for Farland, the next map)
	Run(30)
	p = a.ns.Loop.Plan()
	far = a.Stop("hand", 108)
	get = nil
	for _, s in ipairs(p.stops) do if s.kind == "get" and s.who and s.who[a.ns.Party.Me()] and s.who[b.ns.Party.Me()] then get = get or s end end
	check("leftovers in company: a letter for the next map and something to pick up", far ~= nil and get ~= nil and a.List() == b.List(), a.List() .. " | " .. b.List())
	if far and get then
		local serial = p.serial
		far.travel = math.max(far.travel or 0, 600)
		p.stops = { get, far }
		local pb = b.ns.Loop.Plan()
		pb.stops = { (b.Stop("get", get.q.id)), (b.Stop("hand", 108)) }
		a.Accept(get.q.id) b.Accept(get.q.id)
		Run(40)
		local now = a.ns.Loop.Plan()
		check("leftovers in company: the one who plans makes a new list", now and now.serial ~= serial and #now.stops > 1, a.List())
		check("leftovers in company: and the other one gets it", a.List() == b.List() and b.ns.Party.Follows() ~= nil, a.List() .. " | " .. b.List())
		check("leftovers in company: no errors", Errors(a) and Errors(b), select(2, Errors(a)) or select(2, Errors(b)))
	end
	New()
end

------------------------------------------------------------------------
-- The letters: what goes out comes back
------------------------------------------------------------------------
do
	local a = Client("Ann", "HUNTER", 20)
	local P = a.ns.Party
	local out, nums = {}, { 0, 1, 31, 32, 1023, 1024, 32767, 93712, 1000000, 2 ^ 31 }
	for _, n in ipairs(nums) do P.Put(out, n) end
	local r, ok = { s = table.concat(out), at = 1 }, true
	for _, n in ipairs(nums) do if P.Take(r) ~= n then ok = false end end
	check("letters: numbers", ok and r.at == #r.s + 1)
	local list = { serial = 7, zone = 1434, seed = 1424, xp = 40205, kills = 43164, seconds = 7920, quests = 2, rate = 38586, total = 40, slack = 1.4, style = "dungeons", group = 3, level = 38, team = { "0A1B2C3D", "00000011" },
		works = { { q = 101, xp = 1500, fight = 900, opens = 1 }, { q = -7, xp = 9000, fight = 100, opens = 0, runs = { 105, 106 } } },
		stops = { { k = "get", q = 101, m = 1434, x = 0.2712, y = 0.7701, s = 9, w = 1, who = { ["0A1B2C3D"] = true } }, { k = "town", q = -5, m = 1, x = 0, y = 0, s = 1 },
			{ k = "do", q = 101, m = 1434, x = 1, y = 0, s = 200, p = 2, w = 1, who = { ["0A1B2C3D"] = true, ["00000011"] = true } }, { k = "hand", q = 105, m = 1, x = 0.5, y = 0.5, s = 9, w = 2, who = {} } } }
	local text = P.Pack(list)
	local back = P.Unpack(text)
	check("letters: a list", back.serial == 7 and back.zone == 1434 and back.slack == 1.4 and back.style == "dungeons" and back.works[2].q == -7 and back.works[2].runs[2] == 106 and #back.stops == 3 and back.stops[2].p == 2
		and math.abs(back.stops[1].x - 0.2712) < 1e-4 and back.stops[1].who["0A1B2C3D"] and not back.stops[1].who["00000011"] and back.stops[2].who["00000011"] and back.stops[3].q == 105 and next(back.stops[3].who) == nil, #text)
	New()
end

if standalone then
	print(string.format("%d passed, %d failed", passed, failed))
	os.exit(failed == 0 and 0 or 1)
end
