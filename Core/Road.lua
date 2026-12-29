-- Marching Orders: the road to 60.
-- What each level ahead brings: spells, your plan's talent, class quests, dungeons, pets, the mount.
-- And how the mount money is coming along, from what you really earn and keep per hour.
local _, ns = ...
local U = ns.Util

local Road = {}
ns.Road = Road

local function Icon(name) return "Interface\\Icons\\" .. name end
local function Class() return select(2, UnitClass("player")) end

------------------------------------------------------------------------
-- The purse: gold earned and spent per level, with the time it took
------------------------------------------------------------------------
local last, lastTick, mailOpen

local function Purse(level)
	ns.char.purse = ns.char.purse or {}
	level = level or ns.PlayerLevel()
	local p = ns.char.purse[level]
	if not p then
		p = { t = 0, e = 0, s = 0 }
		ns.char.purse[level] = p
	end
	return p
end

local function Money()
	local m = GetMoney and GetMoney()
	return U.AreNumbers(m) and m or nil
end

-- Mail is left out: gold you send between your characters isn't earned. (Auction sales come by mail
-- too, so the real pace can only be better than this.)
function Road.OnMoney()
	local now = Money()
	if not now then return end
	if last and not mailOpen then
		local p = Purse()
		if now > last then p.e = p.e + (now - last) else p.s = p.s + (last - now) end
	end
	last = now
end

function Road.Tick()
	local now = GetTime()
	if lastTick and now - lastTick < 120 then
		local p = Purse()
		p.t = p.t + (now - lastTick)
	end
	lastTick = now
end

-- Copper earned and kept per hour lately: this level, and the ones before it until there are two hours to go by. nil until there's
-- half an hour.
function Road.Pace()
	local level = ns.PlayerLevel()
	local t, e, s = 0, 0, 0
	for lvl = level, math.max(1, level - 3), -1 do
		local p = (ns.char.purse or {})[lvl]
		if p then t, e, s = t + p.t, e + p.e, s + p.s end
		if t >= 7200 then break end
	end
	if t < 1800 then return nil end
	return e / t * 3600, (e - s) / t * 3600
end

------------------------------------------------------------------------
-- The mount
------------------------------------------------------------------------
-- Prices agree across the Forever guides: Apprentice Riding, level 40, 100g with your first
-- mount; Journeyman Riding, level 60, 1,000g. 10% off at Honored with the trainer's city. Warlocks and
-- paladins get the level 40 mount and its riding from a class quest.
local FREE = { WARLOCK = "Felsteed", PALADIN = "Warhorse" }
local RACE_MOUNT = { NightElf = "Ability_Mount_WhiteTiger", Human = "Ability_Mount_RidingHorse", Dwarf = "Ability_Mount_MountainRam", Gnome = "Ability_Mount_MechaStrider",
	Orc = "Ability_Mount_BlackDireWolf", Troll = "Ability_Mount_Raptor", Tauren = "Ability_Mount_Kodo_03", Scourge = "Ability_Mount_Undeadhorse", Skyborne = "Spell_Nature_Swiftness" }

-- Your race as these lists have it (the game's word for the Skyborne isn't known: their numbers are).
function Road.Race()
	local _, race, id = UnitRace("player")
	return (id == 95 or id == 96) and "Skyborne" or race or ""
end

-- Can you ride yet? level = 40 for the first riding skill, 60 for the fast one.
local SKILL = { [40] = { 33388, "Apprentice Riding" }, [60] = { 33391, "Journeyman Riding" } }
function Road.Rides(level)
	if ns.PlayerLevel() < level then return false end
	if (ns.char.rides or 0) >= level then return true end
	for l, skill in pairs(SKILL) do
		if l >= level and (ns.Macros.KnownLike(skill[2]) or ns.Macros.KnownID(skill[1])) then return true end
	end
	return false
end

-- What it costs you: a tenth less when the trainer's people hold you in honor. The price, and whether that's in it.
local PEOPLE = { NightElf = 69, Human = 72, Dwarf = 47, Gnome = 54, Orc = 76, Troll = 530, Tauren = 81, Scourge = 68 }
function Road.Price(m)
	local id, standing = PEOPLE[Road.Race()], nil
	if id and C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
		standing = ok and type(d) == "table" and d.reaction or nil
	elseif id and GetFactionInfoByID then
		local ok, _, _, reaction = pcall(GetFactionInfoByID, id)
		standing = ok and reaction or nil
	end
	local honored = U.AreNumbers(standing) and standing >= 6
	return honored and m.honored or m.cost, honored
end

function Road.Mount()
	local class = Class()
	local icon = Icon(class == "WARLOCK" and "Spell_Nature_Swiftness" or class == "PALADIN" and "Ability_Mount_Charger"
		or RACE_MOUNT[Road.Race()] or "Ability_Mount_WhiteTiger")
	local first = not Road.Rides(40)
	if first and FREE[class] then
		return { level = 40, cost = 0, free = true, icon = icon, name = FREE[class],
			text = string.format("Your %s is free: a class quest from your trainer at 40 gives you the mount and the riding. Keep your gold for spells.", FREE[class]) }
	end
	if first then return { level = 40, cost = 1000000, honored = 900000, icon = icon, name = "Your first mount", skill = "Apprentice Riding" } end
	return { level = 60, cost = 10000000, honored = 9000000, icon = icon, name = "Your fast mount", skill = "Journeyman Riding", quest = FREE[class] and true or nil }
end

-- "At this pace, about 14 hours of play, around level 41." or nil when there's nothing to go by.
function Road.When(need)
	if need <= 0 then return nil end
	local _, kept = Road.Pace()
	if not kept or kept <= 0 then return nil end
	local hours = need / kept
	if hours > 400 then return nil end
	local text = string.format("At the pace you've kept lately, that's about %d hour%s of play", math.ceil(hours), math.ceil(hours) == 1 and "" or "s")
	local _, perLevel = ns.Levels.Averages()
	if perLevel and perLevel > 0 then
		text = text .. string.format(", around level %d", math.min(60, ns.PlayerLevel() + math.floor(hours * 3600 / perLevel + 0.5)))
	end
	return text .. "."
end

-- "keep 40 silver of it", or that it all goes out again.
function Road.KeepLine(earn, keep, show)
	return keep < earn * 0.08 and "spend all of it again" or string.format("keep %s of it", (show or ns.Helpers.Money)(math.floor(keep)))
end

-- One line for the gold tile on Today.
function Road.GoldLine()
	local earn, keep = Road.Pace()
	local m = Road.Mount()
	local out = {}
	if earn then out[#out + 1] = string.format("You earn about %s an hour and %s.", ns.Helpers.Money(math.floor(earn)), Road.KeepLine(earn, keep)) end
	if m.cost > 0 then
		local need = Road.Price(m) - (Money() or 0)
		out[#out + 1] = need > 0 and string.format("%s to go for %s.", ns.Helpers.Money(need), m.name:lower()) or (m.name .. " is paid for.")
	end
	return table.concat(out, " ")
end

------------------------------------------------------------------------
-- What a level brings
------------------------------------------------------------------------
-- The Dungeon Journal's painting for the old dungeons, Forever's loading screens for its new ones.
local EJ = { ["Ragefire Chasm"] = "RagefireChasm", ["The Deadmines"] = "Deadmines", ["Wailing Caverns"] = "WailingCaverns",
	["Shadowfang Keep"] = "ShadowFangKeep", ["Blackfathom Deeps"] = "BlackfathomDeeps", ["The Stockade"] = "TheStockade", Gnomeregan = "Gnomeregan",
	["Razorfen Kraul"] = "RazorfenKraul", ["Razorfen Downs"] = "RazorfenDowns", ["Scarlet Monastery"] = "ScarletMonastery", Uldaman = "Uldaman",
	["Zul'Farrak"] = "ZulFarrak", Maraudon = "Maraudon", ["Sunken Temple"] = "SunkenTemple", ["Blackrock Depths"] = "BlackrockDepths",
	["Lower Blackrock Spire"] = "BlackrockSpire", ["Dire Maul"] = "DireMaul", Stratholme = "Stratholme", Scholomance = "Scholomance" }
local LOAD = { ["City of Dalaran"] = "Dalaran", ["Hall of Thanes"] = "OldIronforge", ["Ruins of Lordaeron"] = "RuinsofLordaeron", ["Excavation Site"] = "Excavation" }

function Road.DungeonArt(name)
	if EJ[name] then
		return { file = "Interface\\EncounterJournal\\UI-EJ-DUNGEONBUTTON-" .. EJ[name], coords = { 0.012, 0.66, 0.02, 0.70 }, width = 240, height = 126, alpha = 0.85, shadeRight = 0 }
	elseif LOAD[name] then
		return { file = "Interface\\Glues\\LoadingScreens\\Camelot160\\Main\\LoadScreen_Camelot_" .. LOAD[name], coords = { 0.2, 0.9, 0.2, 0.8 }, width = 230, height = 126, alpha = 0.85, shadeRight = 0 }
	end
end

-- The plan's talent for the point you get at this level.
function Road.TalentAt(level)
	local plan = ns.Talents.Plan()
	if not (plan and plan.order) or ns.Talents.OffPlan() then return nil end
	if level > ns.PlayerLevel() and ns.Talents.Trees() then return ns.Talents.At(level) end
	if plan.key then return nil end
	local left, taken = level - ns.Talents.FirstLevel() + 1, {}
	if left < 1 then return nil end
	for _, e in ipairs(plan.order) do
		local before = taken[e[1]] or 0
		local add = e[2] - before
		if add > 0 then
			if left <= add then return e[1], before + left, e[2] end
			left = left - add
			taken[e[1]] = e[2]
		end
	end
end

local function Names(ids, most)
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local out, seen = {}, {}
	for _, id in ipairs(ids) do
		local ok, n = pcall(nameOf, id)
		if ok and type(n) == "string" and not seen[n] then
			seen[n] = true
			if #out < most then out[#out + 1] = n end
		end
	end
	return out
end

-- { level, title, icon, body, chips, art, weight }: the biggest thing leads, the rest follow. nil for a
-- level that only brings a talent point.
function Road.At(level)
	local class = Class()
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	local parts = {}
	local function Add(weight, title, line, icon, art) parts[#parts + 1] = { w = weight, title = title, line = line, icon = icon, art = art } end
	if level == 40 or level == 60 then
		local m = Road.Mount()
		if m.level == level then
			Add(100, m.name, m.free and m.text or string.format("%s costs %s%s.", m.skill, ns.Helpers.Money((Road.Price(m))), level == 40 and " and comes with your first mount" or ""), m.icon)
		end
	end
	local notes = ns.StepNotes and ns.StepNotes.levels or {}
	local plan = ns.Talents.Plan()
	local note = notes[class] and notes[class][level]
	local specNote = plan and notes[class .. ":" .. (plan.base or plan.spec)] and notes[class .. ":" .. (plan.base or plan.spec)][level]
	for _, n in ipairs({ note or false, specNote or false }) do
		if n then Add(55, (n:match("^(.-)[%.:]") or n), n, Icon("INV_Scroll_03")) end
	end
	if ns.ClassQuests and not note then
		for _, e in ipairs(ns.ClassQuests.Waiting(level, level)) do Add(60, "Class quest: " .. e[2], ns.ClassQuests.Describe(e), Icon("INV_Scroll_03")) end
	end
	if class == "MAGE" and ns.PortalLevels and ns.PortalLevels[level] then
		Add(62, "New " .. ns.PortalLevels[level], string.format("Your %s come from a portal trainer in a city, not your mage trainer: %s each.", ns.PortalLevels[level], level < 40 and "20 silver" or "1 gold 50"), Icon("Spell_Arcane_PortalStormWind"))
	end
	if class == "HUNTER" and ns.PetFinder then
		for _, p in ipairs(ns.PetFinder.All()) do
			if p.level == level then
				Add(p.tiger and 58 or 48, "Pet: " .. p.name, string.format("You can tame %s in %s: %s.", p.name, p.zone, p.why),
					Icon(p.tiger and "Ability_Mount_JungleTiger" or p.family == "Wolf" and "Ability_Hunter_Pet_Wolf" or "Ability_Hunter_Pet_Cat"))
			end
		end
	end
	for _, d in ipairs(ns.Dungeons or {}) do
		if d[2] == level and (not d[5] or d[5] == faction) then
			Add(40, d[1], string.format("%s opens up: levels %d-%d, %s.%s", d[1], d[2], d[3], d[4], d[6] and " New in Forever." or ""), Icon("INV_Misc_Key_03"), Road.DungeonArt(d[1]))
		end
	end
	if ns.Warlock and ns.Warlock.Is() then
		local tomes = {}
		for _, g in ipairs(ns.Warlock.Grimoires(level, level)) do tomes[#tomes + 1] = ns.Warlock.GrimoireName(g) .. " for your " .. g.family end
		if #tomes > 0 then Add(30, "New grimoires", "Demon trainer: " .. table.concat(tomes, "; ") .. ".", Icon("INV_Misc_Book_06")) end
	end
	local spells, cost = ns.Helpers.SpellsAt(level)
	if #spells > 0 then
		local names = Names(spells, 3)
		-- (the chips show which: name them only when there are a few)
		Add(10 + #spells, #spells == 1 and names[1] or (#spells .. " new spells"), string.format("Trainer: %s%s.",
			#spells <= 3 and table.concat(names, ", ") or (#spells .. " new spells"), cost > 0 and (", " .. ns.Helpers.Money(cost)) or ""), Icon("INV_Misc_Book_09"))
	end
	if #parts == 0 then return nil end
	table.sort(parts, function(a, b) return a.w > b.w end)
	local lines = {}
	for i, p in ipairs(parts) do if i <= 6 then lines[#lines + 1] = p.line end end
	local name, rank, goal = Road.TalentAt(level)
	if name then lines[#lines + 1] = string.format("|cffa89a86Talent point: %s %d/%d.|r", name, rank, goal) end
	local art
	for _, p in ipairs(parts) do art = art or p.art end
	local chips = {}
	for i = 1, math.min(#spells, 12) do
		local n = Names({ spells[i] }, 1)[1]
		chips[i] = { icon = ns.Kit and ns.Kit.SpellIcon(spells[i]), spell = spells[i], tip = { n or "New spell", "From your trainer at level " .. level .. "." } }
	end
	return { level = level, title = parts[1].title, icon = parts[1].icon, body = table.concat(lines, "\n"), chips = #chips > 0 and chips or nil,
		art = art, weight = parts[1].w }
end

-- The next level with something worth looking forward to.
function Road.Next(level)
	local fallback
	for lvl = level + 1, math.min(60, level + 8) do
		local stop = Road.At(lvl)
		if stop and stop.weight >= 40 then return stop end
		fallback = fallback or stop
	end
	return fallback
end

------------------------------------------------------------------------
ns:On("PLAYER_MONEY", Road.OnMoney)
ns:On("MAIL_SHOW", function() mailOpen = true end)
ns:On("MAIL_CLOSED", function()
	last = Money()
	mailOpen = false
end)
ns:On("MarchingOrders_Ready", function()
	last, lastTick = Money(), GetTime()
	C_Timer.NewTicker(30, ns.Protect(Road.Tick))
end)

------------------------------------------------------------------------
-- The main road. Data/Roads.lua
-- has it, tools/roadgen.lua makes it. Nothing is remembered about where you are on it: each time a list is wanted, the road is read from
-- two levels below yours, and the first steps that aren't behind you and can be done now are the list. So a death, a skip, a detour,
-- a quest done early or a logout need no mending. What it doesn't have (quests in your log, your trainer, a weapon) is worked in the way
-- every list gets it; where it has nothing for you, or you came another way than the road's (v0.70), the planner plans, town by town.
-- Off unless the option `road` is on.
------------------------------------------------------------------------
local BACK, AHEAD = 4, 2 -- levels of the road looked at behind you and in front
local NEAR, FULL = 2, 3 -- further back than NEAR levels only what you hold counts, or what's at most FULL levels below you (somebody who got ahead of the road)
local MOST, FEW = 30, 3 -- steps on a list; fewer quest steps than this, and today's planner plans instead
local GRAY = 7 -- levels a quest may be below you (the planner's own "low")
local DETOUR = 300 -- seconds a quest in your log that the road doesn't have may cost
local OWN, NEW = 8, 6 -- hand-ins of the road in the levels behind you, from which it's asked whether you came by it; the level up to which a character is new

-- Your start's road, and its name.
function Road.Mine()
	local side, race = UnitFactionGroup and UnitFactionGroup("player"), select(3, UnitRace("player"))
	for key, r in pairs(ns.Roads or {}) do if r.side == side and r.race == race then return r, key end end
end
function Road.On() return ns.db and ns.db.options.road == true and Road.Mine() ~= nil or false end

-- One word of the road: { kind = "get" | "do" | "hand" | "path" | "home" | "camp", id, part, spot, m, x, y, n, level }.
function Road.Word(word)
	local c = word:sub(1, 1)
	if c == "+" then return { kind = "get", id = tonumber(word:sub(2)) } end
	if c == "-" then return { kind = "hand", id = tonumber(word:sub(2)) } end
	if c == "F" then return { kind = "path", n = tonumber(word:sub(2)) } end
	if c == "H" then return { kind = "home", n = tonumber(word:sub(2)) } end
	if c == "G" then
		local level, n = word:match("^G(%d+):?(%d*)$")
		return { kind = "camp", level = tonumber(level), n = tonumber(n) }
	end
	local id, part, rest = word:match("^(%d+)%.(%d+)(.*)$")
	if not id then return nil end
	local m, x, y = rest:match("^@(%d+),(%d+),(%d+)$")
	return { kind = "do", id = tonumber(id), part = tonumber(part), spot = tonumber(rest:match("^:(%d+)$")) or 1, m = tonumber(m), x = m and tonumber(x) / 1000, y = m and tonumber(y) / 1000 }
end
-- The steps taken while at this level (read once, when asked for).
local read = {}
function Road.Steps(r, level)
	read[r] = read[r] or {}
	local list = read[r][level]
	if not list then
		list = {}
		for word in (r[level] or ""):gmatch("%S+") do list[#list + 1] = Road.Word(word) end
		read[r][level] = list
	end
	return list
end

local function Inn(n) return ns.Inns and ns.Inns[n] end
local function Master(n) return ns.FlightMasters and ns.FlightMasters[n] end
local function Camp(n) return ns.GoldSpots and ns.GoldSpots[n] end
local function Key(s) -- (the town stops' own names, so the same thing isn't on a list twice: Core/Errands.lua)
	if s.kind == "path" then return Master(s.n) and "path:" .. Master(s.n)[4] end
	if s.kind == "home" then return Inn(s.n) and "home:" .. Inn(s.n)[4] end
	return "camp:" .. s.level
end
local function Home(n) -- is that inn your home?
	local i, at = Inn(n), ns.char and ns.char.bindAt
	return i and at and at.m == i[1] and math.abs(at.x - i[2]) < 0.04 and math.abs(at.y - i[3]) < 0.05 or false
end

-- Where you stand with a step: "done", "now", "wait" (it opens at a level you don't have yet) or "never" (not for you, or not this time).
-- seen = { want = quests the list picks up before it, handed = the ones it hands in before it }; work(id) = the quest as the planner sees it.
function Road.Stand(s, level, seen, work)
	local id = s.id
	if s.kind == "path" then
		local m = Master(s.n)
		return not m and "never" or ns.Flight.Knows(m[4]) and "done" or ns.Errands.IsOver(Key(s)) and "never" or "now"
	elseif s.kind == "home" then
		return not Inn(s.n) and "never" or Home(s.n) and "done" or (ns.char.keepHome or ns.Errands.IsOver(Key(s))) and "never" or "now"
	elseif s.kind == "camp" then
		return level >= s.level and "done" or ns.Errands.IsOver(Key(s)) and "never" or "now"
	end
	if ns.QuestDone(id) then return "done" end
	local on = ns.OnQuest(id)
	if s.kind == "get" then
		if on then return "done" end
		local q = ns.Quests.Get(id)
		if not q or ns.Loop.IsSkipped(id) or q.level < level - GRAY then return "never" end
		local ok, why = ns.Quests.Can(id, seen.handed, level)
		if not ok then return why == "level" and "wait" or "never" end
		return work(id) and "now" or "never" -- (too dangerous today, under water, you died there twice: the planner's own reasons)
	end
	if not (on or seen.want[id]) then return "never" end
	if s.kind == "hand" then return "now" end
	if on and ns.QuestReady(id) then return "done" end
	local q = ns.Quests.Get(id)
	local part = q and q.parts[s.part]
	if on and part then
		local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
		local p = ns.Loop.Progress(q, part, ok and type(list) == "table" and list or {}, {})
		if p and p.done then return "done" end
	end
	return "now"
end

-- A flight master, an inn or a camp as a stop, the way the town stops are (Core/Errands.lua).
local function Icon_(n) return "Interface\\Icons\\" .. n end
local function Town(s, level, I)
	local e
	if s.kind == "path" then
		local m = Master(s.n)
		e = { key = Key(s), title = "Get the flight path: " .. m[4], text = "Talk to " .. m[5] .. " once and you can fly here", icon = Icon_("Ability_Mount_Gryphon_01"), role = "flight master",
			at = { { m = m[1], x = m[2], y = m[3], name = m[5] } }, sec = 10, allow = 150, soon = 0, done = function() return ns.Flight.Knows(m[4]) end }
	elseif s.kind == "home" then
		local i = Inn(s.n)
		e = { key = Key(s), title = "Make this inn your home", text = "The road comes back here: your hearthstone saves you the walk", icon = Icon_("INV_Misc_Rune_01"), role = "innkeeper",
			at = { { m = i[1], x = i[2], y = i[3], name = i[4] } }, sec = 12, allow = 45, soon = 0.05, done = function() return Home(s.n) end }
	else
		local c = Camp(s.n)
		local m, x, y = ns.GetPlayerMapPos()
		if c then m, x, y = c[1], c[2] / 100, c[3] / 100 end
		local who = c and type(c[8]) == "string" and c[8]:match("^[^,]+") or nil
		e = { key = Key(s), title = string.format("Kill %s until level %d", who and who .. "s" or "what's around you", s.level), text = "Nothing on the road pays better right now", icon = Icon_("Ability_DualWield"),
			role = "camp", at = { { m = m, x = x, y = y, name = who or "Here" } }, sec = math.max(60, (I.Needs(level) - (I.State().xp or 0)) / I.KillPay()), allow = 3000, soon = 0, level = s.level,
			done = function() return ns.PlayerLevel() >= s.level end }
	end
	local at = e.at[1].m and I.World(e.at[1].m, e.at[1].x, e.at[1].y)
	if not at then return nil end
	at.who = e.at[1].name
	return { at = at, kind = "town", sec = e.sec, travel = 0, q = { id = ns.Errands.Number(e.key), name = e.title, level = level, parts = {} }, work = { xp = 0, fight = 0, errand = e } }
end

-- The next steps of the road as a list of stops, like one of the planner's own: or nil, when it has too little for you right now, and
-- the zone where it goes on once you have the level (the planner fills in there first). Called from L.Make's background job.
function Road.Follow()
	local r = Road.On() and Road.Mine()
	local I = ns.Loop.Inner
	if not r or ns.Loop.Group() > 1 or ns.PlayerLevel() >= 60 then return nil end
	local S = I.Begin()
	if not S then return nil end
	S.wanted = ns.Goals.Wanted()
	S.ways = ns.Ways and ns.Ways.Load(S.here.c, coroutine.running() and coroutine.yield or nil) and true or nil
	local level = S.level
	-- Is this somebody who came by the road? Its steps of the levels behind you are a zig-zag for anybody who didn't: what's left of five
	-- zones, in the order of a character who did the rest.

	-- So the road is for a character who starts on it: new (up to level 6), or with nine in ten of its hand-ins of the last four levels done.
	local behind, did = 0, 0
	for l = math.max(1, level - BACK), level - 1 do
		for _, s in ipairs(Road.Steps(r, l)) do
			if s.kind == "hand" then
				behind = behind + 1
				if ns.QuestDone(s.id) then did = did + 1 end
			end
		end
	end
	if level <= NEW then ns.char.byRoad = true end
	if behind >= OWN then
		if did >= behind * 0.9 then ns.char.byRoad = true elseif did < behind * 0.6 then ns.char.byRoad = false end
	end
	if not ns.char.byRoad then return nil end
	local works = {}
	local function Work(id)
		if works[id] == nil then works[id] = I.Work(id) or false end
		return works[id] or nil
	end
	-- the steps
	local seen, list, ahead, quests = { want = {}, handed = {} }, {}, {}, 0
	local full, hint = false, nil
	-- (an inn the road made home and left again for another isn't gone back to: the last one that is your home counts)
	local n, home = 0, 0
	for l = math.max(1, level - BACK), math.min(59, level + AHEAD) do
		for _, s in ipairs(Road.Steps(r, l)) do
			n = n + 1
			if s.kind == "home" and Home(s.n) then home = n end
		end
	end
	n = 0
	for l = math.max(1, level - BACK), math.min(59, level + AHEAD) do
		for _, s in ipairs(Road.Steps(r, l)) do
			n = n + 1
			if s.id then ahead[s.id] = true end
			if not full then
				local how = s.kind == "home" and n < home and "never" or Road.Stand(s, level, seen, Work)
				if how == "now" and l < level - NEAR and (not s.id or s.kind == "get" and ns.Quests.Get(s.id).level < level - FULL) then how = "never" end
				if how == "wait" then
					full = true
					local q = ns.Quests.Get(s.id)
					hint = q and q.giver and q.giver.m -- (where the road goes on once you have the level)
				elseif how == "now" then
					list[#list + 1] = s
					if s.kind == "get" then seen.want[s.id] = true elseif s.kind == "hand" then seen.handed[s.id] = true end
					if s.id then quests = quests + 1 end
					if s.kind == "camp" or #list >= MOST then full = true end
				end
			end
		end
	end
	local camp = list[#list] and list[#list].kind == "camp"
	if quests < FEW and not camp then return nil, hint end
	-- as stops
	local route = { { at = S.here, home = S.home, sec = 0, travel = 0 } }
	local used, order = {}, {}
	for _, s in ipairs(list) do
		local stop
		if not s.id then stop = Town(s, level, I)
		else
			local w = Work(s.id)
			for _, o in ipairs(w and w.stops or {}) do
				if o.kind == s.kind and (s.kind ~= "do" or o.part == w.q.parts[s.part]) then
					local at = o.places[1]
					if s.kind == "do" then -- the road's own place, when the planner still has it
						local spot = s.m and s or o.part.spots[s.spot]
						local mine = spot and I.World(spot.m, spot.x, spot.y)
						for _, p in ipairs(o.places) do if p == mine then at = p end end
					end
					stop = { at = at, kind = o.kind, sec = o.sec, part = o.part, text = o.text, left = o.left, q = w.q, work = w }
					break
				end
			end
			if stop and not used[w] then used[w] = true order[#order + 1] = w end
		end
		if stop then route[#route + 1] = stop end
	end
	if #route < 2 then return nil end
	local total = I.Retime(route)
	-- quests in your log that the road doesn't have: where they cost least, when that's little
	local left, listed = {}, {}
	for _, s in ipairs(route) do if s.q then listed[s.q.id] = true end end
	for _, id in ipairs(S.log) do
		if not listed[id] then
			local w = Work(id)
			local extra, slots
			if w and not ahead[id] and not camp then extra, slots = I.Insertion(route, w) end -- (what the road gets to soon waits for it)
			local own = 0
			for _, o in ipairs(w and w.stops or {}) do own = own + o.sec end
			if extra and extra - own <= DETOUR then
				total = I.Place(route, w, slots)
				used[w] = true
				order[#order + 1] = w
			else
				local q = w and w.q or ns.Quests.Get(id) or { id = id, name = ns.QuestTitle(id), level = 0 }
				left[#left + 1] = { q = q, why = "later", zone = w and w.zone or (q.taker or q.giver or {}).m, sec = w and w.inner or 0 }
			end
		end
	end
	table.remove(route, 1)
	-- What this list pays: a quest's XP when its hand-in is on it, its fights by the share of its work that is. (A list is a stretch of the
	-- road and often holds only a quest's pick-up: counting whole quests told a new Night Elf "14.6k XP an hour" where it's 4.9k.)
	local xp, fight = 0, 0
	local handed, did = {}, {}
	for _, s in ipairs(route) do
		if s.work then
			if s.kind == "hand" then handed[s.work] = true
			elseif s.kind == "do" or s.kind == "run" then did[s.work] = (did[s.work] or 0) + 1 end
		end
	end
	for _, w in ipairs(order) do
		local dos = 0
		for _, o in ipairs(w.stops or {}) do if o.kind == "do" or o.kind == "run" then dos = dos + 1 end end
		if handed[w] then xp = xp + (w.xp or 0) end
		fight = fight + (w.fight or 0) * (dos > 0 and math.min(1, (did[w] or 0) / dos) or (handed[w] and 1 or 0))
	end
	local slack = ns.Loop.Slack()
	return { road = true, zone = route[1].at.m, seed = route[1].at.m, stops = route, works = order, total = #route, quests = #order, xp = math.floor(xp), kills = math.floor(fight),
		seconds = total * slack, slack = slack, rate = total > 0 and (xp + fight) / total * 3600 / slack or 0, travel = route[1].travel or 0, leg = route[1].leg, level = level,
		others = {}, left = left, zones = {}, at = time(), group = 1, style = S.style.key, here = { c = S.here.c, x = S.here.x, y = S.here.y, level = ns.PlayerLevel(), log = #S.log } }
end
