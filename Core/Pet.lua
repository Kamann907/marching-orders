-- Marching Orders: hunter pet facts, read the way Forever exposes them (the C_PetInfo calls; the old
-- globals are gone on this client) with the Classic globals as a fallback for other clients.
local _, ns = ...
local U = ns.Util

local Pet = {}
ns.Pet = Pet

function Pet.Out()
	return UnitExists and UnitExists("pet") and true or false
end

-- 1 unhappy, 2 content, 3 happy; nil when there's no pet or the game won't say.
function Pet.Mood()
	local f = (C_PetInfo and C_PetInfo.GetPetHappiness) or GetPetHappiness
	if not (f and Pet.Out()) then return nil end
	local ok, h = pcall(f)
	if ok and U.AreNumbers(h) and h >= 1 and h <= 3 then return h end
	return nil
end

-- Food kinds the pet eats ("Meat", "Fish"...). Empty when there's no pet out or no way to ask.
function Pet.Diets()
	local f = (C_PetInfo and C_PetInfo.GetPetFoodTypes) or GetPetFoodTypes
	if not (f and Pet.Out()) then return {} end
	local r = { pcall(f) }
	if not r[1] then return {} end
	local list = type(r[2]) == "table" and r[2] or { select(2, unpack(r)) }
	local out = {}
	for _, d in ipairs(list) do
		if type(d) == "string" and not (issecretvalue and issecretvalue(d)) then out[#out + 1] = d end
	end
	return out
end

-- Will the pet eat this item? true / false, or nil when the game can't be asked right now.
function Pet.CanEat(itemID)
	local f = C_PetInfo and C_PetInfo.CanPetEatItem
	if not (f and Pet.Out()) then return nil end
	local ok, v = pcall(f, itemID)
	if ok and type(v) == "boolean" then return v end
	return nil
end

------------------------------------------------------------------------
-- Pet ability ranks to pick up from wild beasts (Data/PetData.lua)
------------------------------------------------------------------------
-- The pet's family ("Bird of Prey", "Wolf"...), remembered while it's dismissed.
function Pet.Family()
	if Pet.Out() and UnitCreatureFamily then
		local fam = U.SafeString(UnitCreatureFamily("pet"))
		if fam and ns.char then ns.char.petFamily = fam end
		if fam then return fam end
	end
	return ns.char and ns.char.petFamily or nil
end

function Pet.Level()
	if Pet.Out() and UnitLevel then
		local lvl = UnitLevel("pet")
		if U.AreNumbers(lvl) and lvl > 0 then
			if ns.char then ns.char.petLevel = lvl end
			return lvl
		end
	end
	return ns.char and ns.char.petLevel or ns.PlayerLevel()
end

-- The pet's abilities from its spellbook: name -> rank (0 when the book shows no rank), or nil when
-- the game won't say. Remembered per family, so a dismissed pet still counts.
function Pet.ReadRanks()
	if not Pet.Out() then return nil end
	local n
	if C_SpellBook and C_SpellBook.HasPetSpells then
		local ok, num = pcall(C_SpellBook.HasPetSpells)
		n = ok and U.AreNumbers(num) and num or nil
	elseif HasPetSpells then
		local ok, num = pcall(HasPetSpells)
		n = ok and U.AreNumbers(num) and num or nil
	end
	if not n or n <= 0 then return nil end
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
	local out, any = {}, false
	for i = 1, math.min(n, 40) do
		local ok, name, sub = false, nil, nil
		if C_SpellBook and C_SpellBook.GetSpellBookItemName and bank then
			ok, name, sub = pcall(C_SpellBook.GetSpellBookItemName, i, bank)
		elseif GetSpellBookItemName then
			ok, name, sub = pcall(GetSpellBookItemName, i, BOOKTYPE_PET or "pet")
		end
		name = ok and U.SafeString(name) or nil
		if name then
			any = true
			local s = ok and U.SafeString(sub)
			local r = s and tonumber(s:match("(%d+)")) or 0
			out[name] = math.max(out[name] or 0, r)
		end
	end
	if not any then return nil end
	local fam = Pet.Family()
	if fam and ns.char then
		ns.char.petRanks = ns.char.petRanks or {}
		ns.char.petRanks[fam] = out
	end
	return out
end

function Pet.Ranks()
	local fresh = Pet.ReadRanks()
	if fresh then return fresh end
	local fam = Pet.Family()
	return fam and ns.char and ns.char.petRanks and ns.char.petRanks[fam] or {}
end

local function OnKalimdor() return ns.OnKalimdor and ns.OnKalimdor() end

-- The best rank to go and get for each ability your pet's family can learn: one beast per ability,
-- on the continent you're on, that you can tame now (its level is yours or lower) and that teaches a
-- rank above what the pet has. Same rank: a beast in this zone first, then the lowest level.
-- Returns a list of { ability, rank, beast, low, high, zone, mapID, x, y, note, free }.
function Pet.SkillTips()
	local level = ns.PlayerLevel()
	local petLevel = math.min(Pet.Level() or level, level)
	local fam = Pet.Family()
	local learns
	if fam and ns.PetLearns and ns.PetLearns[fam] then
		learns = {}
		for _, a in ipairs(ns.PetLearns[fam]) do learns[a] = true end
	end
	learns = learns or { Bite = true, Claw = true, Cower = true, Dash = true, Dive = true, Growl = true } -- (which beast you have isn't known: what most of them can)
	local side = OnKalimdor() and "K" or "E"
	local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
	local hereName = here and ns.MapName and ns.MapName(here)
	local ranks = Pet.Ranks()
	local best = {}
	for _, e in ipairs(ns.PetSkills or {}) do
		local ability, rank, need, beast, low, high, zone, cont = e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8]
		zone = zone or ns.MapName(e[9])
		if e[9] and e[9] == here then cont = side end -- (Zephras Isle is neither)
		local known = ranks[ability]
		if (not learns or learns[ability]) and need <= petLevel and low <= level and cont == side
			and not (known and known > 0 and known >= rank) then
			local b = best[ability]
			local inZone = zone == hereName
			local better = not b or rank > b.rank
				or (rank == b.rank and inZone and not b.inZone)
				or (rank == b.rank and inZone == b.inZone and low < b.low)
			if better then
				best[ability] = { ability = ability, rank = rank, beast = beast, low = low, high = high, zone = zone,
					mapID = e[9], x = e[10], y = e[11], note = e[12], free = ns.PetFree and ns.PetFree[ability],
					inZone = inZone }
			end
		end
	end
	local out = {}
	for _, t in pairs(best) do out[#out + 1] = t end
	table.sort(out, function(a, b)
		if a.inZone ~= b.inZone then return a.inZone end
		return a.ability < b.ability
	end)
	return out
end

function Pet.SkillLine(t)
	local levels = t.low == t.high and tostring(t.low) or (t.low .. "-" .. t.high)
	return string.format("Pet skill: %s %d from %s (%s%s), %s%s.%s", t.ability, t.rank, t.beast,
		t.note and (t.note .. ", ") or "", "level " .. levels, t.zone,
		t.x and string.format(" %.1f, %.1f", t.x * 100, t.y * 100) or "",
		t.free and " Free to train." or "")
end

-- The beast to point the arrow at: the nearest tip with a known spot.
function Pet.BeastTarget()
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy
	if pMap and px then pc, pwx, pwy = ns.MapToWorld(pMap, px, py) end
	local best, bestD
	for _, t in ipairs(Pet.SkillTips()) do
		if t.mapID and t.x then
			local c, wx, wy = ns.MapToWorld(t.mapID, t.x, t.y)
			local d = (pc and c == pc) and U.Distance(pwx, pwy, wx, wy) or math.huge
			if not best or d < bestD then best, bestD = t, d end
		end
	end
	return best
end

-- For the review: what the pet's spellbook showed.
function Pet.Diagnose(d)
	local fam = Pet.Family()
	d.petFamily = fam
	local ranks = Pet.ReadRanks()
	d.petRanksRead = ranks and "spellbook" or (Pet.Out() and "unreadable" or "no pet out")
	local saved = fam and ns.char and ns.char.petRanks and ns.char.petRanks[fam]
	if saved then
		local parts = {}
		for name, r in pairs(saved) do parts[#parts + 1] = r > 0 and (name .. " " .. r) or name end
		table.sort(parts)
		d.petRanks = table.concat(parts, ", ")
	end
end
