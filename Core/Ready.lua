-- Marching Orders: ready for a dungeon or a raid?
-- What your class should have on it before it goes in, counted from your bags: what
-- your spells burn (the game's own tooltips say what that is, so nothing here goes stale), food and water, mana gems,
-- potions, bandages, gear, bag space and buffs.
local _, ns = ...
local U = ns.Util

local R = {}
ns.Ready = R

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Icon(n) return "Interface\\Icons\\" .. n end

-- Spells that use something up, and how many casts to carry. A name ending in a space means every spell that starts so.
local BURNS = {
	MAGE = { { "Arcane Brilliance", 10 }, { "Portal: ", 5 }, { "Teleport: ", 3 }, { "Slow Fall", 2 } },
	PRIEST = { { "Prayer of Fortitude", 10 }, { "Prayer of Spirit", 5 }, { "Prayer of Shadow Protection", 5 }, { "Levitate", 2 } },
	DRUID = { { "Gift of the Wild", 10 }, { "Rebirth", 3 } },
	PALADIN = { { "Greater Blessing of ", 40 }, { "Divine Intervention", 2 } },
	SHAMAN = { { "Reincarnation", 2 } },
	ROGUE = { { "Vanish", 5 }, { "Blind", 5 } },
}
-- Pictures for things that aren't in your bags yet (the game only has icons for items it has seen).
local ART = {
	["Arcane Powder"] = "INV_Misc_Dust_01", ["Rune of Portals"] = "INV_Misc_Rune_08", ["Rune of Teleportation"] = "INV_Misc_Rune_06", ["Light Feather"] = "INV_Feather_04",
	["Sacred Candle"] = "INV_Misc_Candle_02", ["Holy Candle"] = "INV_Misc_Candle_01", ["Wild Thornroot"] = "INV_Misc_Root_01", ["Wild Berries"] = "INV_Misc_Branch_01",
	Ankh = "INV_Jewelry_Talisman_06", ["Flash Powder"] = "INV_Misc_Ammo_Gunpowder_02", ["Blinding Powder"] = "INV_Misc_Ammo_Gunpowder_02", ["Symbol of Kings"] = "INV_Misc_SymbolofKings_01",
	["Symbol of Divinity"] = "INV_Stone_WeightStone_05",
}
-- Conjured by mages; mana potions, best first.
local WATER = { 8079, 8078, 8077, 3772, 2136, 2288, 5350 }
local FOOD = { 22895, 8076, 8075, 1487, 1114, 1113, 5349 }
local GEMS = { 8008, 8007, 5513, 5514 }
local MANA = { 13444, 13443, 6149, 3827, 3385, 2455 }
local MANA_USERS = { MAGE = true, PRIEST = true, WARLOCK = true, DRUID = true, SHAMAN = true, PALADIN = true, HUNTER = true }

local function SpellID(name)
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, name)
		if ok and type(info) == "table" then return Num(info.spellID) end
	end
	if GetSpellInfo then
		local ok, _, _, _, _, _, _, id = pcall(GetSpellInfo, name)
		if ok then return Num(id) end
	end
end

-- What a spell burns, from its tooltip: { { name, count } }. {} when it burns nothing, nil when the game can't say.
local burns = {}
function R.Reagents(spell)
	if burns[spell] then return burns[spell] end
	local id = SpellID(spell)
	if not (id and C_TooltipInfo and C_TooltipInfo.GetSpellByID) then return nil end
	local ok, data = pcall(C_TooltipInfo.GetSpellByID, id)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then return nil end
	local word = (SPELL_REAGENTS or "Reagents:"):gsub("|n", ""):gsub("%s+$", "")
	local out = {}
	for i, line in ipairs(data.lines) do
		local text = U.SafeString(line.leftText)
		text = text and U.StripColors(text):gsub("|n", "\n")
		if text and text:sub(1, #word) == word then
			local rest = text:sub(#word + 1)
			if not rest:find("%S") and data.lines[i + 1] then rest = U.StripColors(U.SafeString(data.lines[i + 1].leftText) or "") end
			for part in rest:gmatch("[^,\n]+") do
				local name = part:match("^%s*(.-)%s*$")
				local base, n = name:match("^(.-)%s*%((%d+)%)$")
				if (base or name) ~= "" then out[#out + 1] = { base or name, tonumber(n) or 1 } end
			end
		end
	end
	burns[spell] = out
	return out
end

local function CountOf(list, have)
	local n, best = 0, nil
	for _, e in ipairs(list or {}) do
		local id = type(e) == "table" and e[1] or e
		if have[id] then n, best = n + have[id], best or id end
	end
	return n, best
end

local function ByName(name)
	local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, n = pcall(fn, name)
	return ok and Num(n) or 0
end

-- The worst piece of gear you wear, in percent.
function R.Durability()
	if not GetInventoryItemDurability then return nil end
	local worst
	for slot = 1, 18 do
		local ok, now, max = pcall(GetInventoryItemDurability, slot)
		if ok and Num(now) and Num(max) and max > 0 then worst = math.min(worst or 100, math.floor(now / max * 100)) end
	end
	return worst
end

-- Everything worth checking: { { name, count, want, icon, why, short } }.
function R.List()
	local class, level = select(2, UnitClass("player")), ns.PlayerLevel()
	local have = ns.Helpers.BagCounts()
	local out, seen = {}, {}
	local function Add(name, count, want, icon, why)
		if seen[name] then
			seen[name].want = math.max(seen[name].want, want)
			seen[name].short = seen[name].count < seen[name].want
			return
		end
		local e = { name = name, count = count, want = want, icon = icon, why = why, short = count < want }
		seen[name] = e
		out[#out + 1] = e
	end
	for _, b in ipairs(BURNS[class] or {}) do
		local spell = b[1]:sub(-1) == " " and ns.Macros.KnownLike(b[1]) or (ns.Macros.KnowsSure(b[1]) and b[1]) or nil
		for _, r in ipairs(spell and R.Reagents(spell) or {}) do
			Add(r[1], ByName(r[1]), b[2] * r[2], ART[r[1]] and Icon(ART[r[1]]) or Icon("INV_Misc_Dust_01"), "For " .. spell:gsub(": .*", "s") .. ". A reagent vendor in any city sells it.")
		end
	end
	if class == "MAGE" then
		if ns.Macros.KnowsSure("Conjure Water") then Add("Conjured water", (CountOf(WATER, have)), 20, Icon("INV_Drink_18"), "Free, and everyone with a mana bar will ask you for some.") end
		if ns.Macros.KnowsSure("Conjure Food") then Add("Conjured food", (CountOf(FOOD, have)), 10, Icon("INV_Misc_Food_33"), "Free.") end
		if level >= 28 then
			local n, best = CountOf(GEMS, have)
			Add("Mana gem", n, 1, ns.Kit and best and ns.Kit.ItemIcon(best) or Icon("INV_Misc_Gem_Ruby_01"), "Conjure one before every pull that matters: it doesn't share a cooldown with potions.")
		end
	elseif class == "WARLOCK" and ns.Warlock and ns.Warlock.Is() then
		Add("Soul Shards", ns.Warlock.Shards() or 0, level >= 50 and 10 or 5, Icon("INV_Misc_Gem_Amethyst_02"), "Healthstones, Soulstones and summons all cost one.")
	elseif class == "HUNTER" and ns.char.usesAmmo then
		Add("Ammo", ns.Helpers.AmmoCount() or 0, 1000, Icon("INV_Ammo_Arrow_02"), "Two dungeon runs' worth.")
	end
	local n, best = CountOf(ns.Potions, have)
	Add("Healing potions", n, 5, ns.Kit and best and ns.Kit.ItemIcon(best) or Icon("INV_Potion_54"), "First Aid makes them on Forever.")
	if MANA_USERS[class] and level >= 30 then
		n, best = CountOf(MANA, have)
		Add("Mana potions", n, level >= 60 and 10 or 3, ns.Kit and best and ns.Kit.ItemIcon(best) or Icon("INV_Potion_76"), "An alchemist or the auction house.")
	end
	n, best = CountOf(ns.Bandages, have)
	Add("Bandages", n, 10, ns.Kit and best and ns.Kit.ItemIcon(best) or Icon("INV_Misc_Bandage_12"), "So the healer can drink.")
	return out
end

-- What's wrong, in words, worst first: gear, bags, buffs, then what's short.
function R.Missing(list)
	local out = {}
	local gear = R.Durability()
	if gear and gear < 60 then out[#out + 1] = string.format("repair first (your worst piece is at %d%%)", gear) end
	local free = ns.Insight.FreeSlots()
	if free and free < 8 then out[#out + 1] = string.format("only %d free bag slot%s", free, free == 1 and "" or "s") end
	for _, b in ipairs(ns.Insight.MissingBuffs()) do out[#out + 1] = b end
	for _, e in ipairs(list or R.List()) do
		if e.short then out[#out + 1] = string.format("%s %d of %d", e.name:lower() == "ankh" and "Ankh" or e.name:gsub("^%u", string.lower), e.count, e.want) end
	end
	return out
end

-- For the Journal: a card with everything on it.
function R.Card(small)
	local list = R.List()
	local missing = R.Missing(list)
	local chips = {}
	for i, e in ipairs(list) do
		chips[i] = { icon = e.icon, count = e.count > 999 and math.floor(e.count / 1000) .. "k" or tostring(e.count), short = e.short, tip = { e.name, string.format("You have %d, take %d. %s", e.count, e.want, e.why or "") } }
	end
	local gear = R.Durability()
	return { icon = Icon("INV_Misc_Bag_08"), small = small, title = "Ready for a dungeon or raid?", badge = #missing == 0 and "Ready" or (#missing .. " to fix"), badgeColor = #missing == 0 and ns.Kit.green or ns.Kit.yellow,
		accent = #missing == 0 and ns.Kit.green or ns.Kit.yellow, chips = chips,
		body = #missing == 0 and ("You're set." .. (gear and string.format(" Gear at %d%%.", gear) or "")) or ("Fix first: " .. table.concat(missing, "; ") .. ".") }
end

ns:On("LEARNED_SPELL_IN_SKILL_LINE", function() burns = {} end)
function R.Reset() burns = {} end -- tests
