-- Marching Orders: warlock upkeep. Soul Shards, Healthstone and Soulstone, your demon and the Grimoires
-- it hasn't learned, the summon you should have out. Nothing here casts or deletes for you.
-- Grimoire data: Data/WarlockTomes.lua, generated from What's Training (MIT).
local _, ns = ...
local U = ns.Util

local W = {}
ns.Warlock = W

W.SHARD = 6265
W.KEEP = 5 -- shards worth carrying while leveling: a Voidwalker, a Healthstone, a Soulstone and spares
W.CAP = 12 -- past this they crowd your bags (they don't stack)

local SPELLS = {
	Imp = 688, Voidwalker = 697, Succubus = 712, Incubus = 713, Felhunter = 691,
	DrainSoul = 1120, Healthstone = 6201, Soulstone = 693,
}
W.SPELLS = SPELLS

-- The demon each family's starter spell, used to check that the game really reports pet spells.
local STARTER = { Imp = 3110, Voidwalker = 3716, Succubus = 7814, Incubus = 7814, Felhunter = 19505 }

function W.Is()
	return select(2, UnitClass("player")) == "WARLOCK"
end

local function KnowsID(id)
	return ns.Macros.KnownID(id)
end

local function Knows(name, id)
	if id and KnowsID(id) then return true end
	return ns.Macros.KnowsSure and ns.Macros.KnowsSure(name) or false
end
W.Knows = Knows

local function ItemCount(id)
	local f = (C_Item and C_Item.GetItemCount) or GetItemCount
	if f then
		local ok, n = pcall(f, id)
		if ok and U.AreNumbers(n) then return n end
	end
	return ns.Helpers.BagCounts()[id] or 0
end

function W.Shards()
	return ItemCount(W.SHARD)
end

-- The first item in your bags whose name contains `word` (each stone rank is its own item).
local function FindByName(word, skip)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not info then return nil end
	local best, bestName
	for id in pairs(ns.Helpers.BagCounts()) do
		local ok, name = pcall(info, id)
		name = ok and U.SafeString(name) or nil
		if name and name:find(word, 1, true) and not (skip and name:find(skip, 1, true)) then
			if not best or id > best then best, bestName = id, name end
		end
	end
	return best, bestName
end

function W.Healthstone() return FindByName("Healthstone") end
function W.Soulstone() return FindByName("Soulstone") end

-- Is a Soulstone on you right now? nil when the game hides your buffs.
function W.Soulstoned()
	return ns.Insight.HasAura and ns.Insight.HasAura("Soulstone") or nil
end

------------------------------------------------------------------------
-- Demons
------------------------------------------------------------------------
-- The family of the demon that's out ("Imp", "Voidwalker", ...), or nil.
function W.Demon()
	if not (UnitExists and UnitExists("pet")) then return nil end
	local fam = UnitCreatureFamily and U.SafeString(UnitCreatureFamily("pet"))
	if fam == "Sayaad" then
		local _, gender = pcall(UnitSex, "pet")
		fam = gender == 3 and "Succubus" or "Incubus"
	end
	return fam
end

-- Demon families you can summon.
function W.KnownDemons()
	local out = {}
	for _, fam in ipairs({ "Imp", "Voidwalker", "Succubus", "Incubus", "Felhunter" }) do
		if KnowsID(SPELLS[fam]) or Knows("Summon " .. fam) then out[fam] = true end
	end
	return out
end

-- Does the demon that's out know this pet spell? nil when the game can't say.
local function PetKnows(spellID)
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
	local tries = {}
	if C_SpellBook and C_SpellBook.IsSpellKnown and bank then
		tries[#tries + 1] = function() return C_SpellBook.IsSpellKnown(spellID, bank) end
	end
	if C_SpellBook and C_SpellBook.IsSpellInSpellBook and bank then
		tries[#tries + 1] = function() return C_SpellBook.IsSpellInSpellBook(spellID, bank) end
	end
	if IsSpellKnown then
		tries[#tries + 1] = function() return IsSpellKnown(spellID, true) end
	end
	if #tries == 0 then return nil end
	for _, f in ipairs(tries) do
		local ok, v = pcall(f)
		if ok and v == true then return true end
	end
	return false
end

-- Grimoires the demon trainer sells for demons you can summon, up to your level (or at exactly
-- `onlyAt`): { item, cost, family, spell, level }.
function W.Grimoires(level, onlyAt)
	level = level or ns.PlayerLevel()
	local fams = W.KnownDemons()
	local out = {}
	for lvl, list in pairs(ns.WarlockTomes or {}) do
		if (onlyAt and lvl == onlyAt) or (not onlyAt and lvl <= level) then
			for _, t in ipairs(list) do
				if fams[t[3]] then
					out[#out + 1] = { item = t[1], cost = t[2], family = t[3], spell = t[4], level = lvl }
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.level ~= b.level then return a.level < b.level end
		return a.item < b.item
	end)
	return out
end

-- The demon's own spellbook: spellID -> name, or nil when the game doesn't list it.
function W.PetBook()
	local SB = C_SpellBook
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
	if not (SB and SB.HasPetSpells and SB.GetSpellBookItemInfo and bank) then return nil end
	local ok, n = pcall(SB.HasPetSpells)
	if not (ok and U.AreNumbers(n) and n > 0) then return nil end
	local book = {}
	for i = 1, n do
		local okInfo, info = pcall(SB.GetSpellBookItemInfo, i, bank)
		local id = okInfo and type(info) == "table" and (info.spellID or info.actionID)
		if U.AreNumbers(id) then book[id] = U.SafeString(info.name) or true end
	end
	return next(book) and book or nil
end

local function SpellName(id)
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ok, name = pcall(nameOf or error, id)
	return ok and U.SafeString(name) or nil
end

-- Grimoires the demon that's out hasn't learned. nil when no demon is out or the game can't tell.
function W.MissingGrimoires()
	local fam = W.Demon()
	if not fam or not STARTER[fam] then return nil end
	local mine = {}
	for _, g in ipairs(W.Grimoires()) do
		if g.family == fam then mine[#mine + 1] = g end
	end
	local book = W.PetBook()
	if book then
		-- The modern spellbook lists only a spell's top rank: a rank the demon has covers the ranks below it.
		local top = {}
		for _, g in ipairs(mine) do
			local name = SpellName(g.spell)
			if book[g.spell] and name then top[name] = math.max(top[name] or 0, g.level) end
		end
		local out = {}
		for _, g in ipairs(mine) do
			local name = SpellName(g.spell)
			if not book[g.spell] and not (name and (top[name] or 0) > g.level) then out[#out + 1] = g end
		end
		return out
	end
	if PetKnows(STARTER[fam]) ~= true then return nil end -- can't read pet spells: say nothing
	local out = {}
	for _, g in ipairs(mine) do
		if PetKnows(g.spell) == false then out[#out + 1] = g end
	end
	return out
end

function W.GrimoireName(g)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, name = pcall(info or error, g.item)
	name = ok and U.SafeString(name) or nil
	if name then return (name:gsub("^Grimoire of ", "")) end
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	ok, name = pcall(nameOf or error, g.spell)
	return ok and U.SafeString(name) or "a new skill"
end

function W.GrimoireLine()
	local missing = W.MissingGrimoires()
	if not missing or #missing == 0 then return nil end
	local names, cost = {}, 0
	for i, g in ipairs(missing) do
		cost = cost + g.cost
		if i <= 4 then names[#names + 1] = W.GrimoireName(g) end
	end
	return string.format("Demon trainer: %d Grimoire%s your %s hasn't learned (%s%s), %s.", #missing,
		#missing == 1 and "" or "s", W.Demon(), table.concat(names, ", "), #missing > #names and ", ..." or "",
		ns.Helpers.Money(cost))
end

-- The demon to have out when you're alone: the Voidwalker tanks for you.
function W.SoloDemon()
	local fams = W.KnownDemons()
	return fams.Voidwalker and "Voidwalker" or (fams.Imp and "Imp") or nil
end

function W.DemonLine()
	local fam = W.Demon()
	local grouped = IsInGroup and IsInGroup()
	if fam == "Imp" and not grouped and W.SoloDemon() == "Voidwalker" then
		return "Demon: Imp. Alone, your Voidwalker tanks for you: MO Pet summons it (it costs a Soul Shard)."
	end
	return nil
end

------------------------------------------------------------------------
-- The bar and the ready check
------------------------------------------------------------------------
function W.ShardSegment()
	if not W.Is() then return nil end
	local n = W.Shards()
	local drains = KnowsID(SPELLS.DrainSoul) or Knows("Drain Soul")
	if n == 0 and not drains then return nil end
	-- Yellow, not red: red on the bar is for danger (Not ready, a death spot).
	local color = (n < 3 and "|cffffd100") or (n > W.CAP and "|cffffd100") or "|cffffffff"
	local tip = { string.format("%d Soul Shard%s.", n, n == 1 and "" or "s") }
	if n < W.KEEP then
		tip[#tip + 1] = string.format("Finish mobs with Drain Soul (MO Drain with Shift) to get more: about %d covers your Voidwalker, a Healthstone and a Soulstone.", W.KEEP)
	elseif n > W.CAP then
		tip[#tip + 1] = string.format("%d over %d: shards don't stack, so each takes a bag slot. Delete the extras or carry them in a Soul Pouch (Tailoring).", n - W.CAP, W.CAP)
	end
	local stone = W.Healthstone()
	if stone then
		tip[#tip + 1] = "Healthstone ready (MO Stone)."
	elseif Knows("Create Healthstone", SPELLS.Healthstone) then
		tip[#tip + 1] = n > 0 and "No Healthstone: MO Stone makes one." or "No Healthstone, and no shard to make one."
	end
	if Knows("Create Soulstone", SPELLS.Soulstone) then
		local on = W.Soulstoned()
		if on then
			tip[#tip + 1] = "Soulstone on you: if you die, you can come back where you fell."
		elseif W.Soulstone() then
			tip[#tip + 1] = "Use your Soulstone on yourself before risky pulls: you come back where you fell."
		end
	end
	return color .. "Shards " .. n .. "|r", table.concat(tip, " ")
end

-- Problems worth fixing before the next pull (added to the bar's "Not ready").
function W.Problems()
	local out = {}
	if not W.Is() then return out end
	local resting = IsResting and IsResting()
	-- mounted, on a flight or dead: the game sends the demon away, nothing to fix
	local away = (IsMounted and IsMounted()) or (UnitOnTaxi and UnitOnTaxi("player"))
		or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))
	if UnitExists and UnitExists("pet") then
		ns.char.hadPet = true
	elseif ns.char.hadPet and not resting and not away and not ns.Macros.KnowsSure("Demonic Sacrifice") then
		-- (with Demonic Sacrifice, having no demon out can be on purpose)
		out[#out + 1] = "no demon out"
	end
	if Knows("Create Healthstone", SPELLS.Healthstone) and W.Shards() > 0 and not W.Healthstone() then
		out[#out + 1] = "no Healthstone"
	end
	return out
end

------------------------------------------------------------------------
-- Where the shards go. Every demon but the Imp costs one to summon, so each death (and each time the
------------------------------------------------------------------------
local SHARD_SUMMONS = { [SPELLS.Voidwalker] = true, [SPELLS.Succubus] = true, [SPELLS.Incubus] = true,
	[SPELLS.Felhunter] = true }
local lastShardTold = -3600
ns:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
	if unit ~= "player" or not W.Is() or not ns.char or not (U.AreNumbers(spellID) and SHARD_SUMMONS[spellID]) then return end
	local s = ns.char.summons or { n = 0, afterDeath = 0 }
	ns.char.summons = s
	s.n = s.n + 1
	local deaths = ns.char.deaths
	local last = deaths and deaths[#deaths]
	if last and time() - (last.t or 0) <= 300 then s.afterDeath = s.afterDeath + 1 end
	-- Once in a while, not every summon: the shard count updates a moment after the cast.
	ns.After(1.5, function()
		if W.Shards() == 0 and GetTime() - lastShardTold > 1800 then
			lastShardTold = GetTime()
			ns.Print("That was your last Soul Shard. Finish the next mob with Drain Soul (hold Shift on MO Drain) "
				.. "to get one back: you need one for each demon summon and each Healthstone.")
		end
	end)
end)

-- For the review: what the game reports about shards, stones and the demon.
function W.Diagnose(d)
	if not W.Is() then return end
	local s = ns.char.summons
	d.summons = s and string.format("%d (%d right after a death)", s.n, s.afterDeath) or nil
	d.shards = W.Shards()
	d.healthstone = W.Healthstone()
	d.soulstone = W.Soulstone()
	d.soulstoned = W.Soulstoned()
	d.demon = W.Demon()
	local fams = {}
	for fam in pairs(W.KnownDemons()) do fams[#fams + 1] = fam end
	table.sort(fams)
	d.demons = table.concat(fams, ",")
	local fam = d.demon
	if fam and STARTER[fam] then
		local known = PetKnows(STARTER[fam])
		d.petSpellsReadable = known == nil and "no API" or tostring(known)
	end
	-- Which demon you level with: a minute per snapshot (snapshots run about once a minute).
	if fam then
		ns.char.demonMinutes = ns.char.demonMinutes or {}
		ns.char.demonMinutes[fam] = (ns.char.demonMinutes[fam] or 0) + 1
	end
	local dm = {}
	for k, v in pairs(ns.char.demonMinutes or {}) do dm[#dm + 1] = k .. " " .. v end
	table.sort(dm)
	d.demonMinutes = table.concat(dm, ", ")
	local book, list = W.PetBook(), {}
	for id, name in pairs(book or {}) do list[#list + 1] = tostring(name) .. ":" .. id end
	table.sort(list)
	d.petBook = book and table.concat(list, ", ") or "unreadable"
	local missing = W.MissingGrimoires()
	d.grimoiresMissing = missing and #missing or "unknown"
end
