-- Marching Orders: the fight recorder and coach.
-- Forever hides health and damage from addons while a fight runs, but its own damage meter hands the
-- numbers over once the fight ends (the meter's window doesn't have to be on). About a second after each
-- fight Marching Orders saves a small summary with the character: what you did, what hit you, how long it took,
-- which buttons you pressed and, after a death, the last hits. The Combat page reads them back.
local _, ns = ...
local U = ns.Util

local F = {}
ns.Fights = F

local KEEP = 60 -- fights kept per character
local REST_MAX = 120 -- a longer gap is a trip to town, not the time between two pulls
local OPENER = 5 -- casts this close before the fight started it
local TYPE = { done = 0, healing = 2, taken = 7, deaths = 9, enemy = 10 } -- Enum.DamageMeterType
F.KEEP, F.TYPE = KEEP, TYPE

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Whole(v) return math.floor(v + 0.5) end
local function Yes(v) return not U.IsSecret(v) and v == true end

function F.On()
	return ns.char ~= nil and ns.db.options.fights ~= false
end

------------------------------------------------------------------------
-- Marching Orders' own half: when the fight ran, against what, and what you pressed
------------------------------------------------------------------------
local now -- the fight in progress
local waiting = {} -- ended, still without the meter's numbers
local lastEnd
local recent = {} -- your last few casts, for the opener

ns:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
	if unit ~= "player" or not U.AreNumbers(spellID) then return end
	if now then
		now.casts[spellID] = (now.casts[spellID] or 0) + 1
	else
		recent[#recent + 1] = { spellID, GetTime() }
		if #recent > 6 then table.remove(recent, 1) end
	end
end)

ns:On("PLAYER_REGEN_DISABLED", function()
	if not F.On() then return end
	local at = GetTime()
	local foe = ns.Deaths.LastFoe()
	now = { start = at, rest = lastEnd and at - lastEnd or nil, casts = {}, l = ns.PlayerLevel(), m = (ns.GetPlayerMapPos()), foe = foe,
		group = IsInGroup and IsInGroup() and true or nil }
	for _, c in ipairs(recent) do
		if at - c[2] <= OPENER then now.casts[c[1]] = (now.casts[c[1]] or 0) + 1 end
	end
	recent = {}
end)

ns:On("PLAYER_DEAD", function()
	local f = now or (lastEnd and GetTime() - lastEnd < 5 and waiting[#waiting]) or nil
	if f then f.dead = true end
end)

ns:On("PLAYER_REGEN_ENABLED", function()
	if not now then return end
	lastEnd = GetTime()
	now.s, now.t = lastEnd - now.start, time()
	waiting[#waiting + 1] = now
	if #waiting > 10 then table.remove(waiting, 1) end
	now = nil
	ns.After(1.2, F.Collect)
end)

------------------------------------------------------------------------
-- The game's half: its damage meter, read after the fight
------------------------------------------------------------------------
local read = {} -- session IDs already used

ns:On("DAMAGE_METER_RESET", function() read = {} end)

-- Longer than this isn't a fight: the meter keeps one now and then with a clock that never stopped.
local LONGEST = 1200

-- The meter's fights, oldest first: { id, seconds }.
local function Sessions()
	local DM = C_DamageMeter
	if not (DM and DM.GetAvailableCombatSessions and DM.GetCombatSessionSourceFromID) then return nil end
	local ok, list = pcall(DM.GetAvailableCombatSessions)
	if not (ok and type(list) == "table") then return nil end
	local out = {}
	for _, s in ipairs(list) do
		local id = type(s) == "table" and Num(s.sessionID)
		if id then out[#out + 1] = { id, Num(s.durationSeconds) } end
	end
	table.sort(out, function(a, b) return a[1] < b[1] end)
	return out
end

-- One side of a fight for you: total, rows { spellID, amount, who }, biggest first. nil while the game
-- still keeps it secret.
local function Mine(id, kind)
	local ok, total, rows = pcall(function()
		local src = C_DamageMeter.GetCombatSessionSourceFromID(id, kind, UnitGUID("player"))
		local sum = type(src) == "table" and Num(src.totalAmount)
		if not sum then return nil end
		local list = {}
		for _, sp in ipairs(src.combatSpells or {}) do
			local amount, spell = Num(sp.totalAmount), Num(sp.spellID)
			if amount and spell and amount >= 1 then
				local det = type(sp.combatSpellDetails) == "table" and sp.combatSpellDetails or {}
				local who = U.SafeString(sp.creatureName)
				if not who and kind == TYPE.taken then who = U.SafeString(det.unitName) end
				list[#list + 1] = { spell, Whole(amount), who }
			end
		end
		table.sort(list, function(a, b) return a[2] > b[2] end)
		return Whole(sum), list
	end)
	if ok then return total, rows end
end

-- How many enemies the meter saw you (or your pet) hit, and the one that took the most.
local function Enemies(id)
	local ok, n, top = pcall(function()
		local s = C_DamageMeter.GetCombatSessionFromID(id, TYPE.enemy)
		local count, name, most = 0, nil, 0
		for _, src in ipairs(type(s) == "table" and s.combatSources or {}) do
			local amount = Num(src.totalAmount)
			if amount and amount > 0 then
				count = count + 1
				if amount > most then name, most = U.SafeString(src.name), amount end
			end
		end
		return count, name
	end)
	if ok then return n, top end
end

-- The last hits before you died, newest first: { amount, what, who, health left in %, seconds before }.
local function LastHits(id)
	local DR = C_DeathRecap
	if not (DR and DR.GetRecapEvents) then return nil end
	local ok, out = pcall(function()
		local recapID
		local s = id and C_DamageMeter.GetCombatSessionFromID(id, TYPE.deaths)
		for _, src in ipairs(type(s) == "table" and s.combatSources or {}) do
			if Yes(src.isLocalPlayer) and Num(src.deathRecapID) and src.deathRecapID ~= 0 then recapID = src.deathRecapID end
		end
		local events = DR.GetRecapEvents(recapID)
		local most = DR.GetRecapMaxHealth and Num(DR.GetRecapMaxHealth(recapID))
		local hits, died = {}, nil
		for _, e in ipairs(type(events) == "table" and events or {}) do
			local amount, at, hp = Num(e.amount), Num(e.timestamp), Num(e.currentHP)
			if amount and #hits < 6 then
				died = died or at
				local kind = U.SafeString(e.event)
				local what = U.SafeString(e.spellName) or (kind == "ENVIRONMENTAL_DAMAGE" and (U.SafeString(e.environmentalType) or "the world")) or "melee"
				hits[#hits + 1] = { Whole(amount), what, U.SafeString(e.sourceName) or false,
					hp and most and most > 0 and Whole(math.max(0, hp) / most * 100) or false, at and died and U.Round(died - at, 1) or false }
			end
		end
		return hits
	end)
	return ok and #out > 0 and out or nil
end

local function Top(rows, n)
	local out = {}
	for i = 1, math.min(n, rows and #rows or 0) do out[i] = rows[i] end
	return #out > 0 and out or nil
end

-- One fight as it's saved. s = the meter's session, or nil when it had none.
local function Record(f, s)
	local length = s and Num(s[2])
	if not length or length <= 0 or length > math.max(300, (f.s or 0) * 3 + 60) then length = f.s end
	local casts, any = {}, false
	for id, n in pairs(f.casts) do casts[id], any = n, true end
	local r = { t = f.t, l = f.l, m = f.m, s = U.Round(length, 1), r = f.rest and f.rest <= REST_MAX and Whole(f.rest) or nil,
		x = f.dead, g = f.group, c = any and casts or nil }
	if f.foe then r.foe, r.fl, r.fe, r.pvp = f.foe.name, f.foe.level, f.foe.elite or nil, f.foe.player end
	if s then
		local done, spells = Mine(s[1], TYPE.done)
		local taken, hits = Mine(s[1], TYPE.taken)
		if not done and not taken then return r, true end -- still secret
		r.d, r.k = done, taken
		r.h = (Mine(s[1], TYPE.healing))
		r.a, r.b = Top(spells, 8), Top(hits, 5)
		local pet = 0
		for _, row in ipairs(spells or {}) do if row[3] then pet = pet + row[2] end end
		r.p = pet > 0 and pet or nil
		local n, name = Enemies(s[1])
		r.n = n and n > 0 and n or nil
		r.foe = r.foe or name
	end
	if f.dead then
		r.e = LastHits(s and s[1])
		-- the death record on the map learns what killed you too
		local d = ns.char.deaths and ns.char.deaths[#ns.char.deaths]
		if r.e and d and math.abs((d.t or 0) - (f.t or 0)) <= 60 then d.e6 = r.e end
	end
	return r
end

ns:On("MarchingOrders_Ready", function() -- levels such a fight has spoiled: they start over
	for l, v in pairs(ns.char.fightLevels or {}) do if (v.s or 0) > (v.n or 0) * 600 + 600 then ns.char.fightLevels[l] = nil end end
end)

-- Per level: fights, seconds fighting, seconds between, damage done, by your pet, damage taken, deaths.
local function Tally(r)
	ns.char.fightLevels = ns.char.fightLevels or {}
	local L = ns.char.fightLevels[r.l] or { n = 0, s = 0, r = 0, d = 0, p = 0, k = 0, x = 0 }
	ns.char.fightLevels[r.l] = L
	L.r = L.r + (r.r or 0)
	if r.x then L.x = L.x + 1 end
	if r.d then -- only fights the meter covered, so damage per second stays honest
		L.n, L.s, L.d, L.p, L.k = L.n + 1, U.Round(L.s + r.s, 1), L.d + r.d, L.p + (r.p or 0), L.k + (r.k or 0)
	end
end

local tries = 0
function F.Collect()
	if not (F.On() and #waiting > 0) then return end
	if InCombatLockdown and InCombatLockdown() then return end -- pulled again: the end of that fight reads both
	local sessions = Sessions()
	local fresh = {}
	for _, s in ipairs(sessions or {}) do if not read[s[1]] then fresh[#fresh + 1] = s end end
	ns.char.fights = ns.char.fights or {}
	local list, made = ns.char.fights, {}
	-- the newest fight goes with the newest session, and so on back
	for i = 0, #waiting - 1 do
		local r, secret = Record(waiting[#waiting - i], fresh[#fresh - i])
		if secret and tries < 4 then
			tries = tries + 1
			ns.After(2, F.Collect)
			return
		end
		table.insert(made, 1, r)
	end
	tries = 0
	for _, s in ipairs(fresh) do read[s[1]] = true end
	waiting = {}
	for _, r in ipairs(made) do
		-- a three-second "fight" with no damage is a mob that lost interest
		if r.x or (r.d and r.d > 0) or (r.s >= 4 and not sessions) then
			list[#list + 1] = r
			Tally(r)
		end
	end
	while #list > KEEP do table.remove(list, 1) end
	ns:Fire("MarchingOrders_Fight", list[#list])
end

-- Fights already in the meter when Marching Orders loads: read before the reload, or from before Marching Orders kept
-- any. In that case they start the page off.
function F.Adopt()
	local sessions = Sessions() or {}
	local list = ns.char.fights or {}
	ns.char.fights = list
	local first = #list == 0 and F.On() and not (InCombatLockdown and InCombatLockdown())
	for _, s in ipairs(sessions) do
		if first and not read[s[1]] and (s[2] or 0) >= 3 and s[2] <= LONGEST then
			local r, secret = Record({ casts = {}, l = ns.PlayerLevel(), s = s[2], t = time() }, s)
			if not secret and r.d and r.d > 0 then
				r.old = true
				list[#list + 1] = r
				Tally(r)
			end
		end
		read[s[1]] = true
	end
	while #list > KEEP do table.remove(list, 1) end
end

ns:On("MarchingOrders_Ready", function()
	local list = ns.char.fights or {}
	for i = #list, 1, -1 do if (list[i].s or 0) > LONGEST then table.remove(list, i) end end -- (kept before that rule)
	-- (marked as read at once, so the first fight can't pair with an old one; adopted a few seconds later)
	if #(ns.char.fights or {}) > 0 then F.Adopt() else ns.After(2, F.Adopt) end
end)

function F.Reset() now, waiting, lastEnd, recent, read, tries = nil, {}, nil, {}, {}, 0 end -- tests

------------------------------------------------------------------------
-- Reading them back
------------------------------------------------------------------------
local function NameOf(id)
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ok, n = pcall(nameOf, id)
	return ok and U.SafeString(n) or nil
end
F.SpellName = NameOf

-- The last `n` fights near your level, added up. nil when there are none.
function F.Sum(n)
	local list = ns.char.fights or {}
	local level = ns.PlayerLevel()
	local sum = { n = 0, measured = 0, s = 0, rest = 0, rests = 0, d = 0, p = 0, k = 0, x = 0, multi = 0, multiDead = 0, long = 0, spells = {}, hurt = {}, used = {} }
	local spells, hurt = {}, {}
	for i = #list, 1, -1 do
		local f = list[i]
		if sum.n >= (n or 30) or (f.l or 0) < level - 2 then break end
		if not f.pvp and (f.s or 0) <= LONGEST then
			sum.n = sum.n + 1
			if f.r and not f.g then sum.rest, sum.rests = sum.rest + f.r, sum.rests + 1 end
			if f.x then sum.x = sum.x + 1 end
			if (f.n or 1) >= 2 then
				sum.multi = sum.multi + 1
				if f.x then sum.multiDead = sum.multiDead + 1 end
			end
			if f.s >= 8 and not f.old then -- (a fight taken over from the meter doesn't say what you pressed)
				sum.long = sum.long + 1
				local seen = {}
				for id in pairs(f.c or {}) do
					local name = NameOf(id)
					if name and not seen[name] then
						seen[name] = true
						sum.used[name] = (sum.used[name] or 0) + 1
					end
				end
			end
			if f.d then
				sum.measured = sum.measured + 1
				sum.s, sum.d, sum.p, sum.k = sum.s + f.s, sum.d + f.d, sum.p + (f.p or 0), sum.k + (f.k or 0)
				for _, row in ipairs(f.a or {}) do
					local name = NameOf(row[1]) or ("Spell " .. row[1])
					local key = name .. (row[3] and "\1pet" or "")
					local e = spells[key]
					if not e then
						e = { name = name, id = row[1], pet = row[3], amount = 0, fights = 0 }
						spells[key] = e
						sum.spells[#sum.spells + 1] = e
					end
					e.amount, e.fights = e.amount + row[2], e.fights + 1
				end
				for _, row in ipairs(f.b or {}) do
					local what = NameOf(row[1]) or "Melee"
					local who = row[3] or f.foe or "An enemy"
					local key = who .. "\1" .. what
					local e = hurt[key]
					if not e then
						e = { who = who, what = what, id = row[1], amount = 0, fights = 0 }
						hurt[key] = e
						sum.hurt[#sum.hurt + 1] = e
					end
					e.amount, e.fights = e.amount + row[2], e.fights + 1
				end
			end
		end
	end
	if sum.n == 0 then return nil end
	local function Big(a, b) if a.amount ~= b.amount then return a.amount > b.amount end return a.name and a.name < b.name or false end
	table.sort(sum.spells, Big)
	table.sort(sum.hurt, function(a, b) return a.amount > b.amount end)
	sum.dps = sum.s > 0 and sum.d / sum.s or nil
	sum.length = sum.measured > 0 and sum.s / sum.measured or nil
	sum.between = sum.rests >= 3 and sum.rest / sum.rests or nil
	sum.takenEach = sum.measured > 0 and sum.k / sum.measured or nil
	return sum
end

-- Damage per second at each level: { level, dps, fights, taken a fight }, oldest first.
function F.ByLevel()
	local out = {}
	for l, v in pairs(ns.char.fightLevels or {}) do
		if v.n >= 3 and v.s > 0 then out[#out + 1] = { l, v.d / v.s, v.n, v.k / v.n } end
	end
	table.sort(out, function(a, b) return a[1] < b[1] end)
	return out
end

-- The "what to press" guide for your class and plan (Data/PressGuide.lua), or nil.
-- By the tree your points are in once there are ten of them: a spec without a guide gets none, never another spec's.
function F.Guide()
	local all = ns.PressGuide and ns.PressGuide[select(2, UnitClass("player")) or ""]
	if not all then return nil end
	local tree, points = ns.Talents.MainTree()
	if tree and points >= 10 then
		for spec, guide in pairs(all) do if tree:sub(1, #spec):lower() == spec:lower() then return guide end end
		return nil
	end
	local plan = ns.Talents.Plan()
	return all[plan and (plan.base or plan.spec) or ""] or all.any
end

local MELEE = { ["Raptor Strike"] = true, ["Auto Attack"] = true, Attack = true, Melee = true, ["Wing Clip"] = true, ["Mongoose Bite"] = true, ["Strider Kick"] = true, Counterattack = true }

-- What stands out in those fights: { { icon, title, body, tone } }, most useful first. Every line carries
-- the numbers it rests on, and nothing shows until there are enough fights to mean something.
function F.Coach(sum)
	local out = {}
	local function Say(icon, title, body, tone) out[#out + 1] = { icon = icon, title = title, body = body, tone = tone } end
	if not sum then return out end
	local class = select(2, UnitClass("player"))
	-- Buttons that should be part of every fight and weren't.
	local guide = F.Guide()
	if sum.long >= 8 and guide then
		local said = 0
		for _, e in ipairs(guide.every or {}) do
			local name, plays = e[1], not e.with
			for _, other in ipairs(e.with or {}) do if (sum.used[other] or 0) >= sum.long * 0.5 then plays = true end end
			local n = sum.used[name] or 0
			if said < 2 and plays and ns.Macros.KnowsSure(name) and n <= sum.long * 0.25 then
				said = said + 1
				Say("spell:" .. name, "Use " .. name .. " more", string.format("You pressed it in %d of your last %d fights of 8 seconds or longer. It belongs in every one of them.", n, sum.long), "yellow")
			end
		end
	end
	-- Serpent Sting needs 15 seconds to pay off (Method, Mobalytics: leave it off ordinary mobs).
	if class == "HUNTER" and sum.long >= 8 and sum.length and sum.length < 13 and (sum.used["Serpent Sting"] or 0) >= sum.long * 0.6 then
		Say("spell:Serpent Sting", "Skip Serpent Sting on quick mobs", string.format("You put it on %d of your last %d fights, but they last about %d seconds and the sting needs 15. Keep it for elites and save the mana: less drinking.",
			sum.used["Serpent Sting"], sum.long, Whole(sum.length)), "blue")
	end
	if class == "HUNTER" and sum.measured >= 8 and sum.d > 0 then
		local melee = 0
		for _, e in ipairs(sum.spells) do if not e.pet and MELEE[e.name] then melee = melee + e.amount end end
		local share = melee / sum.d
		if share >= 0.12 then
			Say("Ability_MeleeDamage", string.format("%d%% of your damage is melee", Whole(share * 100)),
				"The mob is on you instead of your pet. Send the pet first, give it two seconds to hold the mob, then shoot. If it still comes, Wing Clip and step back.", "yellow")
		end
		local pet = sum.p / sum.d
		if sum.p > 0 and pet < 0.12 then
			Say("Ability_Hunter_BeastCall", string.format("Your pet does %d%% of the damage", Whole(pet * 100)),
				"Low for a hunter. Check that it's happy (it hits 25% harder), at your level, and that Claw or Bite is set to cast by itself: right-click it on the pet bar.", "yellow")
		end
	end
	if sum.x >= 2 and sum.multiDead >= 2 and sum.multiDead / sum.x >= 0.5 then
		Say("Ability_Creature_Cursed_02", string.format("%d of %d deaths had two or more mobs", sum.multiDead, sum.x),
			"One at a time you win. Pull from farther out, wait for patrols to pass, and run early when a second one joins.", "red")
	end
	if sum.between and sum.length and sum.rests >= 8 then
		local busy = sum.length / (sum.length + sum.between)
		if busy < 0.4 then
			Say("INV_Misc_PocketWatch_01", string.format("%d%% of your time is spent fighting", Whole(busy * 100)),
				string.format("A fight takes %d seconds and the next one starts %d seconds later. Pull the next mob while you loot, and eat and drink at the same time.", Whole(sum.length), Whole(sum.between)), "blue")
		end
	end
	local by = F.ByLevel()
	if #by >= 3 then
		local a, b = by[math.max(1, #by - 3)], by[#by]
		if b[3] >= 8 and a[3] >= 8 and b[2] < a[2] * 1.05 then
			Say("INV_Weapon_Bow_07", string.format("Your damage hasn't grown since level %d", a[1]),
				string.format("%.0f a second then, %.0f now. A better %s is the biggest single jump: check quest rewards, the auction house and what your professions make.", a[2], b[2],
					class == "HUNTER" and "bow or gun" or (class == "WARLOCK" or class == "MAGE" or class == "PRIEST") and "wand and staff" or "weapon"), "yellow")
		end
	end
	return out
end

-- For the review: what the game's meter gave us.
function F.Diagnose(d)
	local DM = C_DamageMeter
	local ok, yes, why = false, nil, nil
	if DM and DM.IsDamageMeterAvailable then ok, yes, why = pcall(DM.IsDamageMeterAvailable) end
	local list = Sessions()
	local measured = 0
	for _, f in ipairs(ns.char.fights or {}) do if f.d then measured = measured + 1 end end
	local cvar = C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("damageMeterEnabled")
	d.fights = string.format("%d saved, %d measured; meter %s%s, window %s, %s sessions", #(ns.char.fights or {}), measured,
		ok and tostring(yes) or "no call", why and why ~= "" and (" (" .. tostring(why) .. ")") or "", tostring(cvar), list and #list or "no")
end
