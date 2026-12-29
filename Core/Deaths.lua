-- Marching Orders: death sense. Remembers where and to what you died, warns before you walk back in
-- at about the same level, and checks you're ready when you target something out of combat.
-- Everything here runs out of combat, which Forever allows.
local _, ns = ...
local U = ns.Util

local Deaths = {}
ns.Deaths = Deaths

local KEEP, NEAR_YARDS, REWARN = 60, 120, 900
local lastFoe -- { name, level, elite, player } of the last hostile thing you targeted

local function Num(v)
	return U.AreNumbers(v) and v or nil
end

local function Foe(unit)
	if not (UnitExists and UnitExists(unit) and UnitCanAttack and UnitCanAttack("player", unit)) then
		return nil
	end
	local name = U.SafeString(UnitName(unit))
	if not name then return nil end
	local class = UnitClassification and U.SafeString(UnitClassification(unit))
	return { name = name, level = Num(UnitLevel(unit)), elite = class == "elite" or class == "rareelite" or class == "worldboss",
		player = UnitIsPlayer and UnitIsPlayer(unit) and true or nil }
end

-- Killed by another player (or, for records from before Marching Orders could tell, by something 25+ levels
-- above you and far above the zone: no mob in a level 10-20 zone is level 60). A player kill isn't
-- a problem with the spot, so it gets no map pin, no "Danger" and no "come back at level 62".
function Deaths.IsPvP(d)
	if d.pvp then return true end
	local r = ns.ZoneLevels and d.m and ns.ZoneLevels[d.m]
	return (d.bl and d.l and r and d.bl >= d.l + 25 and d.bl > r[2] + 15) and true or false
end

local function List()
	ns.char.deaths = ns.char.deaths or {}
	return ns.char.deaths
end

local SAME_DEATH = 20
function Deaths.IsRepeat()
	local list = List()
	local last = list[#list]
	return last ~= nil and time() - (last.t or 0) <= SAME_DEATH
end

-- Drop doubled records saved by older versions.
function Deaths.Clean()
	local list, out = List(), {}
	for _, d in ipairs(list) do
		local prev = out[#out]
		if not (prev and math.abs((d.t or 0) - (prev.t or 0)) <= SAME_DEATH) then
			if d.inst then d.x, d.y = nil, nil end
			if not d.pvp and Deaths.IsPvP(d) then d.pvp = true end
			out[#out + 1] = d
		end
	end
	ns.char.deaths = out
	return #list - #out
end

function Deaths.LastFoe()
	return lastFoe and GetTime() - (lastFoe.at or 0) < 60 and lastFoe or nil
end

function Deaths.Record()
	if Deaths.IsRepeat() then return nil end
	local mapID, x, y = ns.GetPlayerMapPos()
	local list = List()
	local d = { m = mapID, x = x, y = y, l = ns.PlayerLevel(), t = time() }
	if IsInInstance and IsInInstance() then
		d.x, d.y, d.inst = nil, nil, true -- dungeon positions aren't real map spots: count it, don't pin it
	end
	if lastFoe and GetTime() - lastFoe.at < 60 then
		d.by, d.bl, d.e, d.pvp = lastFoe.name, lastFoe.level, lastFoe.elite or nil, lastFoe.player or nil
	end
	if not d.pvp and Deaths.IsPvP(d) then d.pvp = true end
	list[#list + 1] = d
	while #list > KEEP do table.remove(list, 1) end
	-- A close call in the last two minutes was this same fight: it wasn't close, it was a death.
	local calls = ns.char.closeCalls
	if calls then
		for i = #calls, 1, -1 do
			if d.t - (calls[i].t or 0) <= 120 then table.remove(calls, i) end
		end
	end
	return d
end

-- Death spots on a map: for the map pins.
function Deaths.OnMap(mapID)
	local out = {}
	for _, d in ipairs(List()) do
		if d.m == mapID and d.x and not d.pvp then out[#out + 1] = d end
	end
	return out
end

function Deaths.Describe(d, count)
	local what = d.by and (" to " .. d.by .. (d.bl and d.bl > 0 and (" (" .. d.bl .. (d.e and " elite" or "") .. ")") or "")) or ""
	local close = ns.Insight and d.x and ns.Insight.CloseCallsNear(d.m, d.x, d.y) or 0
	return string.format("You died here%s at level %d%s.%s", count and count > 1 and (" " .. count .. " times") or "", d.l or 0, what,
		close > 0 and string.format(" %d close call%s here too.", close, close == 1 and "" or "s") or "")
end

-- The death spot you're standing near that still matters at your level: spot, how many deaths there.
function Deaths.Near()
	local mapID, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy = ns.MapToWorld(mapID, px, py)
	if not pc then return nil end
	local level, best, count = ns.PlayerLevel(), nil, 0
	for _, d in ipairs(List()) do
		if d.m == mapID and d.x and not d.pvp and (d.l or 0) >= level - 2 then
			local c, wx, wy = ns.MapToWorld(d.m, d.x, d.y)
			if c == pc and U.Distance(pwx, pwy, wx, wy) <= NEAR_YARDS then
				best, count = d, count + 1
			end
		end
	end
	return best, count
end

local Alert
function Alert(text)
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage(text, 1, 0.82, 0)
	end
	ns.Print(text)
end

local function Busy()
	return (InCombatLockdown and InCombatLockdown()) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))
end

function Deaths.CheckNear()
	if not ns.db.options.deathSense or Busy() then return end
	local d, count = Deaths.Near()
	if d and GetTime() - (d.warned or -REWARN) >= REWARN then
		for _, o in ipairs(List()) do
			if o.m == d.m then o.warned = GetTime() end -- one warning per area, not per death
		end
		Alert(Deaths.Describe(d, count) .. " Go in careful.")
		return true
	end
end

-- Things that make the next pull risky, as short phrases. Empty when you're good to go.
function Deaths.Problems()
	local out = {}
	-- On a flight nothing can be fixed and nothing will attack you
-- .
	if UnitOnTaxi and UnitOnTaxi("player") then return out end
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return out end -- (Dec 23, as a ghost: "no Aspect up, no pet out")
	local hp, hpMax = Num(UnitHealth and UnitHealth("player")), Num(UnitHealthMax and UnitHealthMax("player"))
	if hp and hpMax and hpMax > 0 and hp / hpMax < 0.6 then
		out[#out + 1] = "health " .. math.floor(hp / hpMax * 100) .. "%"
	end
	local isMana = not UnitPowerType or Num(UnitPowerType("player")) == 0
	local mp, mpMax = Num(UnitPower and UnitPower("player")), Num(UnitPowerMax and UnitPowerMax("player"))
	if isMana and mp and mpMax and mpMax > 0 and mp / mpMax < 0.3 then
		out[#out + 1] = "mana " .. math.floor(mp / mpMax * 100) .. "%"
	end
	if ns.Insight and not (IsResting and IsResting()) then
		for _, b in ipairs(ns.Insight.MissingBuffs()) do out[#out + 1] = b end
	end
	if ns.Warlock then
		for _, p in ipairs(ns.Warlock.Problems()) do out[#out + 1] = p end
	end
	if select(2, UnitClass("player")) == "HUNTER" then
		if ns.PlayerLevel() >= 10 and ns.char.hadPet and not (UnitExists and UnitExists("pet")) then
			if not (IsResting and IsResting()) then out[#out + 1] = "no pet out" end
		elseif UnitExists and UnitExists("pet") then
			ns.char.hadPet = true
			if ns.Pet.Mood() == 1 then out[#out + 1] = "pet unhappy" end
		end
		if ns.char.usesAmmo and ns.Helpers.AmmoCount() < 100 then out[#out + 1] = "ammo low" end
	end
	return out
end

local lastReadyWarn, foeWarned = -100, {}
ns:On("PLAYER_TARGET_CHANGED", function()
	local foe = Foe("target")
	if not foe then return end
	foe.at = GetTime()
	lastFoe = foe
	if not ns.db.options.deathSense or Busy() then return end
	local level, now = ns.PlayerLevel(), GetTime()
	local over = foe.level and foe.level > 0 and foe.level - level or (foe.level == -1 and 10 or 0)
	if (over >= 3 or (foe.elite and over >= 0)) and now - (foeWarned[foe.name] or -100) > 60 then
		foeWarned[foe.name] = now
		Alert(string.format("%s is %s%s. Risky alone.", foe.name,
			foe.level and foe.level > 0 and ("level " .. foe.level) or "far above you", foe.elite and " elite" or ""))
	end
	local problems = Deaths.Problems()
	if #problems > 0 and now - lastReadyWarn > 30 then
		lastReadyWarn = now
		Alert("Not ready: " .. table.concat(problems, ", ") .. ".")
	end
end)

-- Zone sense: say when a zone is above your level as you walk in.
function Deaths.ZoneLine(mapID)
	mapID = mapID or (ns.GetPlayerMapPos())
	local r = ns.ZoneLevels and ns.ZoneLevels[mapID]
	if not r then return nil end
	local level = ns.PlayerLevel()
	local name = ns.MapName(mapID)
	if level < r[1] - 1 then
		return string.format("%s is about level %d-%d. You're %d: stay on the roads.", name, r[1], r[2], level), true
	elseif level > r[2] + 2 then
		return string.format("%s is about level %d-%d: little XP here for you at %d.", name, r[1], r[2], level), false
	end
	return string.format("%s is about level %d-%d.", name, r[1], r[2]), false
end

-- Dungeons around your level: { name, low, high, where }.
function Deaths.Dungeons(level)
	level = level or ns.PlayerLevel()
	local faction = UnitFactionGroup and UnitFactionGroup("player") or ""
	local out = {}
	for _, d in ipairs(ns.Dungeons or {}) do
		if level >= d[2] - 1 and level <= d[3] and (not d[5] or d[5] == faction) then
			out[#out + 1] = d
		end
	end
	-- Best fit first: your level near the lower-middle of the range
-- .
	local function Fit(d) return math.abs(level - (d[2] + (d[3] - d[2]) * 0.4)) end
	table.sort(out, function(a, b)
		local fa, fb = Fit(a), Fit(b)
		if fa ~= fb then return fa < fb end
		return a[1] < b[1]
	end)
	return out
end

function Deaths.DungeonLine(level)
	local list = Deaths.Dungeons(level)
	if #list == 0 then return nil end
	local parts = {}
	for i = 1, math.min(3, #list) do
		parts[#parts + 1] = string.format("%s (%d-%d, %s)", list[i][1], list[i][2], list[i][3], list[i][4])
	end
	return "Dungeons around your level: " .. table.concat(parts, "; ") .. "."
end

local zoneTold = {}
ns:On("ZONE_CHANGED_NEW_AREA", function()
	ns.After(2, function()
		if not ns.db.options.deathSense then return end
		local mapID = (ns.GetPlayerMapPos())
		-- Not from a flight: the gryphon doesn't land in Searing Gorge.
		if UnitOnTaxi and UnitOnTaxi("player") then return end
		local line, danger = Deaths.ZoneLine(mapID)
		if line and danger and GetTime() - (zoneTold[mapID] or -3600) > 1800 then
			zoneTold[mapID] = GetTime()
			Alert(line)
		end
	end)
end)

-- Who did it: the one you were fighting, else whoever landed the last hit in the game's own recap.

function Deaths.Killer(d)
	if d.by then return d.by, d.bl, d.e end
	for _, h in ipairs(d.e6 or {}) do if h[3] then return h[3] end end
end

-- C. Killed by something well below your level: that's a pack, not a strong mob. Say so once a session.
local packTold
-- What to do about the second mob, by class (only what that class actually has).
local PACK_HOW = {
	HUNTER = "let your pet take the first one, and use MO Slow or a Freezing Trap on the second.",
	WARLOCK = "Fear the second one (MO Fear) and finish the first before it comes back.",
	MAGE = "Polymorph the second one before you start on the first.",
	PRIEST = "Power Word: Shield before the pull, and Psychic Scream if a third joins.",
	ROGUE = "Sap the second one first, or pull with a ranged throw so they come one at a time.",
	DRUID = "Entangling Roots on the second one, or Bear Form for the pair.",
	PALADIN = "and save Divine Protection for when the second one joins.",
	SHAMAN = "and drop Earthbind and Stoneskin totems before the pull.",
	WARRIOR = "and Thunder Clap when two are on you.",
}

local function PackTip(d)
	if packTold or not (d and d.bl and d.bl > 0 and d.l and d.l - d.bl >= 3) or d.inst or d.pvp then return end
	packTold = true
	local how = PACK_HOW[select(2, UnitClass("player"))] or "fight them one at a time."
	ns.After(4, function()
		ns.Print("%s was %d levels under you, so that was a pack. Pull from the edge of the camp, %s", d.by,
			d.l - d.bl, how)
	end)
end
Deaths.PackTip = PackTip

-- Several deaths in one spot inside the hour, or a killer far above you: say what to do about it.
local function SpotTip(d)
	if not d or d.inst or d.pvp then return end
	local level = d.l or ns.PlayerLevel()
	if d.bl and (d.bl >= level + 6 or (d.e and d.bl >= level + 2)) then
		ns.After(4, function()
			ns.Print("%s is level %d%s: far above you. This spot is marked on your map; go around it for now.",
				d.by or "That", d.bl, d.e and " elite" or "")
		end)
		return true
	end
	local recent, top = 0, d.bl or level
	local pc, wx, wy = ns.MapToWorld(d.m, d.x, d.y)
	for _, o in ipairs(List()) do
		if o.m == d.m and o.x and not o.pvp and time() - (o.t or 0) <= 3600 then
			local c, ox, oy = ns.MapToWorld(o.m, o.x, o.y)
			if c and c == pc and U.Distance(wx, wy, ox, oy) <= NEAR_YARDS then
				recent = recent + 1
				if o.bl and o.bl > top then top = o.bl end
			end
		end
	end
	if recent >= 2 then
		-- The second death right after the first: usually a rez next to the mob that killed you.
		local quick = false
		for _, o in ipairs(List()) do
			if o ~= d and o.m == d.m and o.x and not o.pvp and d.t and o.t and d.t - o.t > 0 and d.t - o.t <= 600 then
				local c, ox, oy = ns.MapToWorld(o.m, o.x, o.y)
				if c and c == pc and U.Distance(wx, wy, ox, oy) <= NEAR_YARDS then quick = true end
			end
		end
		local rezTip = quick and ns.char and not ns.char.rezTipShown
		if rezTip then ns.char.rezTipShown = true end
		ns.After(4, function()
			local back = math.max(level + 1, top + 2)
			if recent >= 3 then
				Alert(string.format("%d deaths here in an hour. Stop pulling here: come back at level %d, or bring a friend.",
					recent, back))
			else
				ns.Print("%d deaths here this hour. Skip this one for now and come back at level %d, or bring a friend.",
					recent, back)
			end
			if rezTip then
				ns.Print("Two deaths in ten minutes: you come back with half health and mana. As a ghost, walk to "
					.. "the far side of your body from the mobs (the Resurrect button works up to about 40 yards "
					.. "away), then eat and drink to full before you pull again.")
			end
		end)
		return true
	end
end
Deaths.SpotTip = SpotTip

------------------------------------------------------------------------
-- D. What you had ready and didn't use in the fight that killed you. Marching Orders can't see the
-- fight itself on Forever (health and the combat log are hidden), but it sees your own casts.
------------------------------------------------------------------------
local fightCasts, fightMana, fightPet = {}, nil, nil
-- What was with you when the fight started: a pet family, false for none
-- .
ns:On("PLAYER_REGEN_DISABLED", function()
	fightCasts, fightMana = {}, nil
	local fam = UnitExists and UnitExists("pet") and UnitCreatureFamily and U.SafeString(UnitCreatureFamily("pet"))
	if UnitExists and not UnitExists("pet") then fam = false end
	fightPet = fam
end)
function Deaths.FightPet() return fightPet end
ns:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
	if unit ~= "player" or not U.AreNumbers(spellID) then return end
	-- mana after your last cast, when the game shows it: out of mana, only a stone or potion helps
	local mp, mpMax = UnitPower and UnitPower("player", 0), UnitPowerMax and UnitPowerMax("player", 0)
	if U.AreNumbers(mp, mpMax) and mpMax > 0 then fightMana = mp / mpMax end
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ok, name = pcall(nameOf, spellID)
	name = ok and U.SafeString(name) or nil
	if name then fightCasts[name] = true end
	local why = ns.Insight and ns.Insight.EmergencySpell(spellID)
	if why then fightCasts[why] = true end
	-- (NoteCast is defined below this handler, so call it through Deaths: a bare name here was
	if name and Deaths.NoteCast then Deaths.NoteCast(name) end
end)
function Deaths.FightCasts() return fightCasts end

-- The few things per class that turn a lost fight around. { spell, macro }
-- { spell, macro, cooldown in seconds (base game values; talents only shorten them) }
local KIT = {
	WARLOCK = { { "Fear", "MO Fear", 0 }, { "Death Coil", nil, 120 }, { "Drain Life", "MO Drain", 0 } },
	PALADIN = { { "Divine Protection", nil, 300 }, { "Lay on Hands", nil, 3600 }, { "Holy Light", nil, 0 } },
	DRUID = { { "Barkskin", nil, 60 }, { "Regrowth", nil, 0 }, { "Healing Touch", nil, 0 } },
	PRIEST = { { "Power Word: Shield", nil, 15 }, { "Psychic Scream", nil, 30 }, { "Flash Heal", nil, 0 } },
	MAGE = { { "Frost Nova", nil, 25 }, { "Ice Block", nil, 300 } },
	HUNTER = { { "Feign Death", "MO Escape", 30 }, { "Freezing Trap", "MO Escape", 15 } },
	ROGUE = { { "Evasion", nil, 300 }, { "Vanish", nil, 300 } },
	SHAMAN = { { "Healing Wave", nil, 0 } },
	WARRIOR = { { "Intimidating Shout", nil, 180 }, { "Shield Wall", nil, 1800 } },
}
-- Spells that share one cooldown (a hunter's traps).
local SHARED = { ["Freezing Trap"] = "trap", ["Frost Trap"] = "trap", ["Immolation Trap"] = "trap", ["Explosive Trap"] = "trap" }
local KIT_NAMES = {}
for _, list in pairs(KIT) do for _, k in ipairs(list) do KIT_NAMES[k[1]] = k[3] end end

-- When you last cast each kit spell (real time, so a long cooldown survives a reload). Forever hides
-- spell cooldowns from addons, so
-- Marching Orders keeps its own clock for these few.
local function NoteCast(name)
	if not (ns.char and (KIT_NAMES[name] or SHARED[name])) then return end
	ns.char.lastCast = ns.char.lastCast or {}
	ns.char.lastCast[SHARED[name] or name] = time()
end
Deaths.NoteCast = NoteCast

-- Ready right now? The game's answer when it gives one; otherwise Marching Orders' own clock.
local readable, tracked = 0, 0 -- for the review: cooldowns read from the game, and from our clock
local function SpellReady(name)
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, cd = pcall(C_Spell.GetSpellCooldown, name)
		if ok and type(cd) == "table" and U.AreNumbers(cd.startTime, cd.duration) then
			readable = readable + 1
			return cd.startTime == 0 or cd.duration <= 1.5
		end
	end
	local cd = KIT_NAMES[name]
	if not cd then return false end
	tracked = tracked + 1
	local last = ns.char and ns.char.lastCast and ns.char.lastCast[SHARED[name] or name]
	return not last or time() - last >= cd
end
Deaths.Ready = SpellReady
local function ItemReady(id)
	local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
	if not f then return false end
	local ok, start, duration = pcall(f, id)
	if not (ok and U.AreNumbers(start, duration)) then return false end
	readable = readable + 1
	return start == 0 or duration <= 1.5
end

Deaths.ItemReady = ItemReady

local function WithMacro(text, macro)
	if macro and GetMacroIndexByName then
		local ok, index = pcall(GetMacroIndexByName, macro)
		if ok and type(index) == "number" and index > 0 then return text .. " (" .. macro .. ")" end
	end
	return text
end

-- What you had ready and didn't use: list of short labels ("Healthstone (MO Stone)", "Fear (MO Fear)").
function Deaths.Unused()
	local out, used = {}, fightCasts
	local stone = ns.Warlock and ns.Warlock.Healthstone()
	if stone and not used["Healthstone"] and ItemReady(stone) then out[#out + 1] = WithMacro("your Healthstone", "MO Stone") end
	local potion = ns.Macros.BestInBags and ns.Potions and ns.Macros.BestInBags(ns.Potions)
	if potion and not used["healing potion"] and ItemReady(potion) then out[#out + 1] = WithMacro("a healing potion", "MO Potion") end
	local oom = fightMana and fightMana < 0.1
	for _, k in ipairs(oom and {} or KIT[select(2, UnitClass("player"))] or {}) do
		if ns.Macros.KnowsSure(k[1]) and not used[k[1]] and SpellReady(k[1]) then out[#out + 1] = WithMacro(k[1], k[2]) end
	end
	return out
end

-- The item macros you didn't use that aren't on your bars (you can't press what isn't there).
local function OffBars(unused)
	local on = ns.Macros.OnBars and ns.Macros.OnBars()
	if not on then return {} end
	local out = {}
	for _, label in ipairs(unused) do
		local macro = label:match("%((MO [^)]+)%)")
		if macro and not on[macro] then out[#out + 1] = macro end
	end
	return out
end
local offBarsTold = false

local petTold = {}
function Deaths.ResetPetTold() petTold = {} end -- tests
-- One line about the pet in the fight that killed you, or nil. Only for classes whose pet tanks.
function Deaths.PetLine(pet)
	local class = select(2, UnitClass("player"))
	if class == "WARLOCK" then
		if pet == false then return "You had no demon out for that fight." end
		if pet == "Imp" and ns.Macros.KnowsSure("Summon Voidwalker") then
			return "Your Imp was out for that fight: the Voidwalker holds mobs off you (MO Pet swaps him in)."
		end
	elseif class == "HUNTER" and pet == false then
		return "Your pet wasn't out for that fight (MO Pet calls it)."
	end
end

local function Debrief(d)
	if d.pvp or d.inst or (d.bl and d.l and d.bl >= d.l + 6) then return end -- nothing would have saved that one
	if fightPet ~= nil then d.pet = fightPet or "none" end
	-- Voidwalker's 56) and heard the same line after all three deaths.
	local petLine = Deaths.PetLine(fightPet)
	if petLine and petTold[petLine] then petLine = nil end
	if petLine then petTold[petLine] = true end
	readable, tracked = 0, 0
	local unused = Deaths.Unused()
	d.unused = #unused > 0 and table.concat(unused, ", ") or ((readable + tracked) > 0 and "none" or "cooldowns hidden")
	if tracked > 0 then d.unusedBy = "own clock" end
	if #unused == 0 then
		if petLine then ns.After(5, function() ns.Print(petLine) end) end
		return
	end
	local list = #unused == 1 and unused[1] or (table.concat(unused, ", ", 1, #unused - 1) .. " and " .. unused[#unused])
	local off = not offBarsTold and OffBars(unused) or {}
	if #off > 0 then offBarsTold = true end
	ns.After(5, function()
		ns.Print("You had %s ready in that fight and didn't use %s.", list, #unused == 1 and "it" or "them")
		if #off > 0 then
			ns.Print("%s %s on your action bars. Menu > My macros > Put my macros on my bars puts %s in empty slots.",
				table.concat(off, " and "), #off == 1 and "isn't" or "aren't", #off == 1 and "it" or "them")
		end
		if petLine then ns.Print(petLine) end
	end)
end
Deaths.Debrief = Debrief

local function PvPNote(d)
	if not d.pvp then return end
	ns.After(4, function()
		ns.Print("%s is a player%s. Marching Orders doesn't mark player kills on your map. If they wait at your body, "
			.. "stay a ghost for a few minutes before you rez.", d.by or "That", d.bl and (", level " .. d.bl) or "")
	end)
end

ns:On("PLAYER_DEAD", function()
	local d = Deaths.Record()
	if not d then return end
	if ns.Levels then ns.Levels.Died() end
	PvPNote(d)
	PackTip(d)
	local said = SpotTip(d)
	Debrief(d)
	ns.After(1, function()
		local _, count = Deaths.Near()
		if count and count >= 2 and not said then
			ns.Print("That's %d deaths in this spot. Marching Orders will warn you next time you come back.", count)
		end
		if ns.Markers and ns.Markers.Refresh then ns.Markers.Refresh() end
	end)
	return d
end)

ns:On("MarchingOrders_Ready", function()
	Deaths.Clean()
	C_Timer.NewTicker(5, ns.Protect(Deaths.CheckNear))
end)
