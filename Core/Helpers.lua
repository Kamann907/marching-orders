-- Marching Orders: small time savers. Junk selling and repairs at vendors, hunter ammo and pet
-- warnings, and class trainer reminders.
local _, ns = ...
local U = ns.Util

local Helpers = {}
ns.Helpers = Helpers

local function Money(copper)
	copper = math.floor(tonumber(copper) or 0)
	local f = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
	if f then
		local ok, s = pcall(f, copper)
		if ok and type(s) == "string" and s ~= "" then return s end
	end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. "g" end
	if s > 0 then parts[#parts + 1] = s .. "s" end
	if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
	return table.concat(parts, " ")
end
Helpers.Money = Money

local function Num(v)
	return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v or nil
end

------------------------------------------------------------------------
-- Bags
------------------------------------------------------------------------
-- Looked up at call time: the container API differs between game clients.
local function Container()
	return C_Container or {}
end
local function NumSlots(bag)
	local fn = Container().GetContainerNumSlots or GetContainerNumSlots
	return fn and Num(fn(bag)) or 0
end

-- itemID, count, quality, noValue for a bag slot.
local function SlotInfo(bag, slot)
	if Container().GetContainerItemInfo then
		local info = Container().GetContainerItemInfo(bag, slot)
		if info then
			return info.itemID, info.stackCount, info.quality, info.hasNoValue
		end
	elseif GetContainerItemInfo then
		local _, count, _, quality, _, _, _, _, noValue, itemID = GetContainerItemInfo(bag, slot)
		return itemID, count, quality, noValue
	end
end

local function ForEachSlot(fn)
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		for slot = 1, NumSlots(bag) do
			local itemID, count, quality, noValue = SlotInfo(bag, slot)
			if itemID then
				fn(bag, slot, itemID, count or 1, quality, noValue)
			end
		end
	end
end

Helpers.ForEachSlot = ForEachSlot

-- itemID -> count for everything in the bags.
-- Items in your bags whose name has `word`: { { id, name, count } }, for name-based fallbacks.
function Helpers.BagNamed(word)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local out = {}
	if not info then return out end
	for id, count in pairs(Helpers.BagCounts()) do
		local ok, name = pcall(info, id)
		name = ok and U.SafeString(name) or nil
		if name and name:find(word, 1, true) then out[#out + 1] = { id = id, name = name, count = count } end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

function Helpers.BagCounts()
	local have = {}
	ForEachSlot(function(_, _, itemID, count)
		have[itemID] = (have[itemID] or 0) + count
	end)
	return have
end

local function SellPrice(itemID)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not info then
		return 0
	end
	local ok, price = pcall(function() return select(11, info(itemID)) end)
	return ok and Num(price) or 0
end

------------------------------------------------------------------------
-- Vendor: sell gray items, repair
------------------------------------------------------------------------
local selling

-- The game's own "sell all junk" (one call, buyback-safe). Counted first for the summary line.
local function NativeSellJunk()
	local M = C_MerchantFrame
	if not (M and M.SellAllJunkItems) then
		return nil
	end
	if M.IsSellAllJunkEnabled and not M.IsSellAllJunkEnabled() then
		return nil
	end
	local items, value = 0, 0
	ForEachSlot(function(_, _, itemID, count, quality, noValue)
		if quality == 0 and not noValue then
			value = value + SellPrice(itemID) * count
			items = items + 1
		end
	end)
	if items > 0 then
		M.SellAllJunkItems()
	end
	return items, value
end

function Helpers.SellJunk()
	if selling then
		return 0, 0
	end
	local nItems, nValue = NativeSellJunk()
	if nItems then
		return nItems, nValue
	end
	local use = Container().UseContainerItem or UseContainerItem
	if not use then
		return 0, 0
	end
	local items, value, batch = 0, 0, 0
	ForEachSlot(function(bag, slot, itemID, count, quality, noValue)
		if quality == 0 and not noValue and batch < 12 then
			value = value + SellPrice(itemID) * count
			items, batch = items + 1, batch + 1
			use(bag, slot)
		end
	end)
	-- The server only takes so many at once; come back for the rest.
	if batch >= 12 then
		selling = true
		ns.After(0.6, function()
			selling = false
			if MerchantFrame and MerchantFrame:IsShown() then
				local more, moreValue = Helpers.SellJunk()
				Helpers.soldItems = (Helpers.soldItems or 0) + more
				Helpers.soldValue = (Helpers.soldValue or 0) + moreValue
				-- the first line only counted the first 12
				if more > 0 and not selling then
					ns.Print("Sold %d more junk item%s for %s.", Helpers.soldItems, Helpers.soldItems == 1 and "" or "s",
						Money(Helpers.soldValue))
					Helpers.soldItems, Helpers.soldValue = 0, 0
				end
			end
		end)
	end
	return items, value
end

function Helpers.Repair()
	if not (CanMerchantRepair and CanMerchantRepair()) then
		return 0
	end
	local cost, can = GetRepairAllCost()
	cost = Num(cost) or 0
	if not can or cost <= 0 then
		return 0
	end
	if (Num(GetMoney()) or 0) < cost then
		ns.Print("Not enough money to repair everything (%s).", Money(cost))
		return 0
	end
	RepairAllItems()
	return cost
end

ns:On("MERCHANT_SHOW", function()
	if IsShiftKeyDown and IsShiftKeyDown() then
		return -- Shift: leave the vendor alone this time
	end
	local o = ns.db.options
	local items, value, repaired = 0, 0, 0
	if o.sellJunk then
		items, value = Helpers.SellJunk()
	end
	if o.autoRepair then
		repaired = Helpers.Repair()
	end
	local parts = {}
	if items > 0 then
		parts[#parts + 1] = string.format("sold %d junk item%s for %s", items, items == 1 and "" or "s", Money(value))
	end
	if repaired > 0 then
		parts[#parts + 1] = "repaired for " .. Money(repaired)
	end
	if #parts > 0 then
		local msg = table.concat(parts, ", ")
		ns.Print(msg:sub(1, 1):upper() .. msg:sub(2) .. ".")
	end
	local bought = o.buyAmmo and Helpers.BuyAmmo()
	if not bought then
		Helpers.CheckAmmo("vendor")
	end
end)

------------------------------------------------------------------------
-- Hunter: ammo and pet happiness
------------------------------------------------------------------------
local AMMO_LOW = 400        -- about two stacks
local AMMO_CRITICAL = 100
local PROJECTILE = 6        -- item class for arrows and bullets

local function IsHunter()
	return select(2, UnitClass("player")) == "HUNTER"
end

function Helpers.AmmoCount()
	-- The ammo slot reports every matching arrow you carry, bags included, so the two counts
	-- overlap: take the larger, never the sum.
	local equipped, carried = 0, 0
	local ok, slot = pcall(GetInventorySlotInfo, "AMMOSLOT")
	if ok and slot then
		equipped = Num(GetInventoryItemCount("player", slot)) or 0
	end
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if instant then
		ForEachSlot(function(_, _, itemID, count)
			local classID = select(6, instant(itemID))
			if classID == PROJECTILE then
				carried = carried + count
			end
		end)
	end
	return math.max(equipped, carried)
end

-- The ammo you're using: the equipped stack, else the first ammo in your bags.
local function CurrentAmmo()
	local ok, slot = pcall(GetInventorySlotInfo, "AMMOSLOT")
	local id = ok and slot and GetInventoryItemID and Num(GetInventoryItemID("player", slot))
	if not id then
		local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
		ForEachSlot(function(_, _, itemID)
			if not id and instant and select(6, instant(itemID)) == PROJECTILE then id = itemID end
		end)
	end
	return id
end

-- price, stack size and item ID of a merchant slot, whichever API the client has.
local function MerchantItem(i)
	local id = GetMerchantItemID and Num(GetMerchantItemID(i))
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(i)
		if info then return id, Num(info.price), Num(info.stackCount) end
	elseif GetMerchantItemInfo then
		local _, _, price, stack = GetMerchantItemInfo(i)
		return id, Num(price), Num(stack)
	end
	return id
end

Helpers.MerchantItem = MerchantItem

local AMMO_TARGET, AMMO_MAX_STACKS, AMMO_BUDGET = 1000, 5, 0.3
-- At a vendor: top ammo up to about 1,000 with the best kind you can use that matches what you
-- shoot now. Spends at most 30% of your money. Returns how many were bought (nil if none).
function Helpers.BuyAmmo()
	if not (IsHunter() and ns.char.usesAmmo and GetMerchantNumItems and BuyMerchantItem) then
		return nil
	end
	local count = Helpers.AmmoCount()
	local current = CurrentAmmo()
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local need = ns.Upkeep and ns.Upkeep.AmmoKind()
	if need then
		count = select(1, ns.Upkeep.AmmoFit()) or count -- only ammo that fits your weapon counts
	end
	if count >= AMMO_TARGET - 200 or not ((current or need) and instant) then
		return nil
	end
	local kind = need or select(7, instant(current)) -- arrows or bullets
	local level, best = ns.PlayerLevel(), nil
	for i = 1, Num(GetMerchantNumItems()) or 0 do
		local id, price, stack = MerchantItem(i)
		if id and price and stack and stack > 0 and select(6, instant(id)) == PROJECTILE and select(7, instant(id)) == kind then
			local reqLevel = Num(select(5, info(id)))
			if id == current then reqLevel = reqLevel or 0 end
			if reqLevel and reqLevel <= level and (not best or reqLevel > best.need) then
				best = { index = i, id = id, price = price, stack = stack, need = reqLevel }
			end
		end
	end
	local money = Num(GetMoney and GetMoney()) or 0
	if not best then return nil end
	local stacks = math.min(AMMO_MAX_STACKS, math.ceil((AMMO_TARGET - count) / best.stack))
	if best.price > 0 then
		stacks = math.min(stacks, math.floor(money * AMMO_BUDGET / best.price))
	end
	if stacks < 1 then return nil end
	for _ = 1, stacks do
		BuyMerchantItem(best.index) -- one press buys one stack
	end
	local name = U.SafeString((info(best.id))) or "ammo"
	ns.Print("Bought %s %s for %s.", U.Commas(stacks * best.stack), name, Money(stacks * best.price))
	return stacks * best.stack
end

local lastAmmoWarn, lastPetWarn = 0, 0
-- when: "vendor" (standing at a merchant), "leaving" (just left town) or nil (after a fight).
function Helpers.CheckAmmo(when)
	if not (ns.db.options.supplyWarn and IsHunter()) then
		return
	end
	local count = Helpers.AmmoCount()
	if count > 0 then
		ns.char.usesAmmo = true -- only characters that use ammo get warnings
	end
	if not ns.char.usesAmmo then
		return
	end
	local now = GetTime()
	local limit = when and AMMO_LOW or AMMO_CRITICAL
	local quiet = when == "vendor" and 30 or (when == "leaving" and 120 or 600)
	if count < limit and now - lastAmmoWarn > quiet then
		lastAmmoWarn = now
		if when == "vendor" then
			ns.Print("You have %s ammo. Grab more here if this vendor sells it.", U.Commas(count))
		elseif count < AMMO_CRITICAL then
			ns.Print("|cffff6666Almost out of ammo|r (%s left).", U.Commas(count))
		else
			ns.Print("Low on ammo (%s left). Buy more before you leave town.", U.Commas(count))
		end
		return true
	end
end

function Helpers.CheckPet()
	if not (ns.db.options.supplyWarn and IsHunter() and ns.Pet.Out()) then
		return
	end
	local happiness = ns.Pet.Mood()
	if happiness == 1 and GetTime() - lastPetWarn > 300 then
		lastPetWarn = GetTime()
		ns.Print("Your pet is unhappy and doing less damage. Use Feed Pet.")
		return true
	end
end

-- Leaving town (rested area) is the moment to check supplies.
local wasResting
ns:On("PLAYER_UPDATE_RESTING", function()
	local resting = IsResting()
	if wasResting and not resting then
		Helpers.CheckAmmo("leaving")
		Helpers.CheckPet()
	elseif resting then
		Helpers.TrainerNudge()
	end
	wasResting = resting
end)
ns:On("UNIT_HAPPINESS", function(unit)
	if unit == "pet" then Helpers.CheckPet() end
end)
ns:On("PLAYER_REGEN_ENABLED", function()
	Helpers.CheckAmmo()
end)

------------------------------------------------------------------------
-- Class trainer reminders
------------------------------------------------------------------------
local function FactionLetter()
	return (UnitFactionGroup("player") or ""):sub(1, 1)
end

-- The trainers where characters start out (Northshire, Coldridge Valley, Shadowglen, the Valley of Trials, Camp Narache,
-- Deathknell) only know the first few spells: from level 8 on, the next town's is the one to see.
local START = { [1429] = { 0.44, 0.54, 0.36, 0.46 }, [1426] = { 0.26, 0.33, 0.62, 0.75 }, [1438] = { 0.53, 0.64, 0.32, 0.46 },
	[1411] = { 0.38, 0.46, 0.60, 0.74 }, [1412] = { 0.40, 0.49, 0.72, 0.84 }, [1420] = { 0.28, 0.36, 0.60, 0.70 } }
function Helpers.OnlyBeginners(t)
	local b = ns.PlayerLevel() >= 8 and START[t[2]]
	return b and t[3] >= b[1] and t[3] <= b[2] and t[4] >= b[3] and t[4] <= b[4] or false
end

-- The one of these places you're at first, with the flights you know
-- . list: { { mapID, x, y, yards = straight, ... } }.
-- Adds seconds and leg. Only the likeliest few go through the walking map.
function Helpers.Quickest(list)
	table.sort(list, function(a, b) return a.yards < b.yards end)
	local speed = ns.Loop.Speed()
	for _, t in ipairs(list) do t.guess = math.min(t.yards * 1.35 / speed, 110 + t.yards / 32) t.seconds = t.guess end
	if #list < 2 or list[1].yards < 150 and list[2].yards > 500 then return list[1] end
	local map, x, y = ns.GetPlayerMapPos()
	table.sort(list, function(a, b) return a.guess < b.guess end)
	local best
	for i = 1, math.min(5, #list) do
		local t = list[i]
		local seconds, leg = ns.Loop.TravelBetween(map, x, y, t.mapID, t.x, t.y)
		t.seconds, t.leg = seconds or t.guess, leg
		if not best or t.seconds < best.seconds then best = t end
	end
	return best
end

-- The trainer of a kind ("HUNTER", "PET", "SKINNING"...) on your continent you're at first. (Asked for a lot: the answer keeps
-- for as long as you're about where you were.)
local asked = {}
function Helpers.NearestTrainer(kind)
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy = ns.MapToWorld(pMap, px, py)
	if not pc then
		return nil
	end
	local function Yards(t) local _, wx, wy = ns.MapToWorld(t.mapID, t.x, t.y) return U.Distance(pwx, pwy, wx, wy) end
	local was, now = asked[kind], GetTime()
	if not (was and was.c == pc and was.level == ns.PlayerLevel() and now >= was.at and now - was.at < 25 and U.Distance(pwx, pwy, was.x, was.y) < 60) then
		local faction, list = FactionLetter(), {}
		for _, t in ipairs(ns.Trainers or {}) do
			if t[1] == kind and t[6]:find(faction, 1, true) and not Helpers.OnlyBeginners(t) then
				local c = ns.MapToWorld(t[2], t[3], t[4])
				if c == pc then
					local e = { name = t[5], mapID = t[2], x = t[3], y = t[4] }
					e.yards = Yards(e)
					list[#list + 1] = e
				end
			end
		end
		was = { c = pc, x = pwx, y = pwy, at = now, level = ns.PlayerLevel(), best = Helpers.Quickest(list) }
		asked[kind] = was
	end
	local t = was.best
	return t and { name = t.name, mapID = t.mapID, x = t.x, y = t.y, yards = Yards(t), seconds = t.seconds, leg = t.leg } or nil
end
function Helpers.ForgetNearest() asked = {} end -- tests, and when you learn a flight path
ns:On("TAXIMAP_OPENED", function() ns.After(1.5, Helpers.ForgetNearest) end)

-- Where your trainers are when there's none on your continent: up to two map names, busiest first
-- (cities have the most trainers). nil when your position can't be read (in an instance).
function Helpers.TrainerPlaces(kind)
	local pMap, px, py = ns.GetPlayerMapPos()
	if not (pMap and ns.MapToWorld(pMap, px, py)) then return nil end
	local faction, count, order = FactionLetter(), {}, {}
	for _, t in ipairs(ns.Trainers or {}) do
		if t[1] == kind and t[6]:find(faction, 1, true) then
			if not count[t[2]] then order[#order + 1] = t[2] end
			count[t[2]] = (count[t[2]] or 0) + 1
		end
	end
	table.sort(order, function(a, b)
		if count[a] ~= count[b] then return count[a] > count[b] end
		return a < b
	end)
	local out = {}
	for i = 1, math.min(2, #order) do out[i] = ns.MapName(order[i]) end
	return out
end

function Helpers.TrainerDue()
	return ns.db.options.trainerReminder and ns.char.trainerDue ~= nil
end

-- Does the character know this spell? nil when the game gives no way to tell.
local function KnownSpell(id)
	local SB = C_SpellBook
	local f = (SB and SB.IsSpellKnown) or IsPlayerSpell or IsSpellKnown
	if not f then
		return nil
	end
	local ok, known = pcall(f, id)
	if not ok then
		return nil
	end
	return known and true or false
end

local function SpellExists(id)
	local name = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	if not name then
		return true
	end
	local ok, v = pcall(name, id)
	return ok and v ~= nil
end

-- Spells waiting at your class trainer: ones for your level (and the few levels before it)
-- that you don't know yet. Data from What's Training. Returns a list and the total cost,
-- or nil when there's no data for your class or no way to check what you know.
local LOOKBACK = 4
-- Pet abilities in the hunter data: taught to the pet at Beast Training, not bought at the trainer.
local PET_SKILL = { ["Great Stamina"] = true, ["Natural Armor"] = true, ["Growl"] = true, ["Cower"] = true,
	["Arcane Resistance"] = true, ["Fire Resistance"] = true, ["Frost Resistance"] = true,
	["Nature Resistance"] = true, ["Shadow Resistance"] = true }
local function PetSkill(id)
	local f = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	if not f then return false end
	local ok, name = pcall(f, id)
	return ok and type(name) == "string" and PET_SKILL[name] or false
end
Helpers.PetSkill = PetSkill

-- Utility spells many players never train: shown apart, not in the "spells waiting" count.
local OPTIONAL = { ["Beast Lore"] = true, ["Track Hidden"] = true, ["Track Elementals"] = true, ["Track Undead"] = true,
	["Track Demons"] = true, ["Track Giants"] = true, ["Track Dragonkin"] = true, ["Eagle Eye"] = true,
	["Eyes of the Beast"] = true, ["Scare Beast"] = true, ["Sense Undead"] = true, ["Find Treasure"] = true,
	["Detect Lesser Invisibility"] = true, ["Hibernate"] = true, ["Soothe Animal"] = true,
	-- warlock utility: handy now and then, never needed to level
	["Unending Breath"] = true, ["Sense Demons"] = true, ["Eye of Kilrogg"] = true, ["Detect Invisibility"] = true,
	["Detect Greater Invisibility"] = true, ["Ritual of Summoning"] = true, ["Subjugate Demon"] = true,
	["Enslave Demon"] = true, ["Curse of Tongues"] = true,
	-- druid extras (Sense Undead, the paladin one, is listed above)
	["Track Humanoids"] = true }
function Helpers.OptionalSpell(id)
	if Helpers.Skipped(id) then return true end
	local f = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	if not f then return false end
	local ok, name = pcall(f, id)
	return ok and type(name) == "string" and (OPTIONAL[name] or Helpers.CanWait(name)) or false
end

-- Waiting spells split into the ones that matter and the optional ones.
function Helpers.TrainableSplit(level)
	local main, optional = {}, {}
	for _, id in ipairs(Helpers.TrainableSpells(level) or {}) do
		if Helpers.OptionalSpell(id) then optional[#optional + 1] = id else main[#main + 1] = id end
	end
	return main, optional
end
function Helpers.TrainableSpells(level)
	local data = ns.TrainerSpells and ns.TrainerSpells[select(2, UnitClass("player"))]
	level = level or ns.PlayerLevel()
	if not (data and level) or KnownSpell(6603) == nil then -- 6603: Auto Attack, everyone knows it
		return nil
	end
	local race = select(3, UnitRace("player"))
	local faction = UnitFactionGroup("player")
	local list, cost = {}, 0
	for lvl = math.max(1, level - LOOKBACK), level do
		for _, sp in ipairs(data[lvl] or {}) do
			local ok = not KnownSpell(sp[1]) and SpellExists(sp[1]) and not PetSkill(sp[1])
				and (not sp.faction or sp.faction == faction)
			if ok and sp.races then
				ok = false
				for _, r in ipairs(sp.races) do
					if r == race then ok = true end
				end
			end
			for _, need in ipairs(ok and sp.needs or {}) do
				if not KnownSpell(need) then ok = false end
			end
			if ok then
				list[#list + 1] = sp[1]
				cost = cost + (sp[2] or 0)
			end
		end
	end
	-- The game's own spellbook lists spells you'll learn later, with the level they come at. That
	-- covers spells new in Forever (Holy Strike, Seal of Fury...) that the Classic data doesn't have.
	local listed = {}
	for _, id in ipairs(list) do listed[id] = true end
	local unknownCost = false
	for _, id in ipairs(Helpers.FutureSpellsUpTo(level)) do
		if not listed[id] and not PetSkill(id) then
			list[#list + 1] = id
			listed[id] = true
			unknownCost = true
		end
	end
	return list, cost, unknownCost
end

-- What your trainer teaches at exactly this level, for the levels ahead: spell IDs you don't have, and
-- their cost. A rank whose first rank comes from a talent you haven't taken is left out.
function Helpers.SpellsAt(level)
	local data = ns.TrainerSpells and ns.TrainerSpells[select(2, UnitClass("player"))]
	local out, cost = {}, 0
	if not (data and data[level]) then return out, cost end
	local taught = {}
	for lvl = 1, level do for _, sp in ipairs(data[lvl] or {}) do taught[sp[1]] = true end end
	local race, faction = select(3, UnitRace("player")), UnitFactionGroup("player")
	for _, sp in ipairs(data[level]) do
		local ok = not KnownSpell(sp[1]) and SpellExists(sp[1]) and not PetSkill(sp[1]) and (not sp.faction or sp.faction == faction)
		if ok and sp.races then
			ok = false
			for _, r in ipairs(sp.races) do if r == race then ok = true end end
		end
		for _, need in ipairs(ok and sp.needs or {}) do
			if not (taught[need] or KnownSpell(need)) then ok = false end
		end
		if ok then
			out[#out + 1] = sp[1]
			cost = cost + (sp[2] or 0)
		end
	end
	return out, cost
end

-- Spell IDs the spellbook shows as "learn later" that are already within your level.
function Helpers.FutureSpellsUpTo(level)
	local out = {}
	local SB = C_SpellBook
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
	local future = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
	local learnedAt = (C_Spell and C_Spell.GetSpellLevelLearned) or GetSpellLevelLearned
	if not (SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo
		and bank and future and learnedAt) then
		return out
	end
	pcall(function()
		for line = 1, SB.GetNumSpellBookSkillLines() do
			local info = SB.GetSpellBookSkillLineInfo(line)
			if info and info.itemIndexOffset and info.numSpellBookItems and not info.offSpecID then
				for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
					local item = SB.GetSpellBookItemInfo(i, bank)
					local id = item and item.itemType == future and Num(item.spellID or item.actionID)
					local at = id and Num(learnedAt(id))
					if at and at > 0 and at <= level then
						out[#out + 1] = id
					end
				end
			end
		end
	end)
	return out
end

local nudged
-- Buy-first order when money is short, by spell name. Anything not listed comes after, cheapest first.
local TRAIN_FIRST = {
	HUNTER = { "Freezing Trap", "Aimed Shot", "Arcane Shot", "Aspect of the Hawk", "Mend Pet", "Multi-Shot",
		"Serpent Sting", "Raptor Strike", "Hunter's Mark", "Feign Death", "Frost Trap", "Concussive Shot", "Aspect of the Cheetah" },
	PALADIN = { "Holy Light", "Judgement", "Seal of Righteousness", "Holy Strike", "Hammer of Justice",
		"Consecration", "Flash of Light", "Blessing of Might", "Divine Protection" },
	["PALADIN:Protection"] = { "Righteous Fury", "Consecration", "Seal of Fury", "Judgement", "Holy Strike",
		"Seal of Righteousness", "Holy Light", "Hammer of Justice", "Devotion Aura", "Blessing of Might", "Flash of Light",
		"Divine Protection" },
	-- Feral by default; Balance below. Damage and the heals that keep you going first.
	DRUID = { "Cat Form", "Claw", "Rake", "Rip", "Ferocious Bite", "Tiger's Fury", "Shred", "Rejuvenation", "Regrowth",
		"Healing Touch", "Mark of the Wild", "Thorns", "Bear Form", "Maul", "Faerie Fire" },
	["DRUID:Balance"] = { "Wrath", "Moonfire", "Starfire", "Insect Swarm", "Regrowth", "Rejuvenation", "Healing Touch",
		"Mark of the Wild", "Thorns", "Entangling Roots", "Faerie Fire", "Hurricane" },
	-- Affliction leveling: DoTs and drains first, then the stones and armor that keep you alive.
	WARLOCK = { "Corruption", "Bane of Agony", "Drain Life", "Shadow Bolt", "Immolate", "Life Tap", "Create Healthstone",
		"Demon Armor", "Demon Skin", "Siphon Life", "Health Funnel", "Drain Soul", "Fear", "Create Soulstone", "Death Coil" },
	MAGE = { "Frostbolt", "Conjure Water", "Conjure Food", "Frost Nova", "Ice Lance", "Cone of Cold", "Arcane Intellect", "Ice Armor", "Frost Armor", "Blink",
		"Polymorph", "Evocation", "Ice Barrier", "Mana Shield", "Blizzard", "Arcane Explosion", "Counterspell" },
	WARRIOR = { "Rend", "Overpower", "Charge", "Battle Shout", "Victory Rush", "Mortal Strike", "Bloodthirst", "Slam", "Execute", "Whirlwind", "Heroic Strike", "Bloodrage",
		"Thunder Clap", "Demoralizing Shout", "Sunder Armor", "Cleave", "Retaliation" },
	ROGUE = { "Sinister Strike", "Eviscerate", "Evasion", "Sprint", "Kick", "Slice and Dice", "Gouge", "Vanish", "Cheap Shot", "Stealth" },
	PRIEST = { "Power Word: Shield", "Mind Blast", "Shadow Word: Pain", "Mind Flay", "Smite", "Power Word: Fortitude", "Inner Fire", "Flash Heal", "Heal", "Lesser Heal", "Renew",
		"Devouring Plague", "Psychic Scream" },
	SHAMAN = { "Stormstrike", "Windfury Weapon", "Rockbiter Weapon", "Earth Shock", "Lightning Shield", "Healing Wave", "Lesser Healing Wave", "Strength of Earth Totem", "Lightning Bolt",
		"Searing Totem", "Ghost Wolf", "Mana Spring Totem", "Flame Shock", "Earthbind Totem" },
}

-- Can you breathe under water? A spell of your own (Water Breathing, Unending Breath, the seal), the Forsaken's lungs, an elixir in your
-- bags (Water Breathing, Greater Water Breathing), Hydrocane or the Deepdive Helmet.
function Helpers.Breathes()
	if select(2, UnitRace("player")) == "Scourge" then return true end
	for _, id in ipairs({ 131, 5697, 1066 }) do if KnownSpell(id) then return true end end
	local count = (C_Item and C_Item.GetItemCount) or GetItemCount
	for _, id in ipairs(count and { 5996, 18294, 9452, 10506 } or {}) do
		local ok, n = pcall(count, id)
		if ok and U.AreNumbers(n) and n > 0 then return true end
	end
	return false
end

-- longer trap and a louder Distracting Shot, against 60% faster on every way. So from 36 on, until you ride or have the gold for both,
-- only armor and what you fight with count as waiting; the rest is back the day you're in the saddle.
local SAVE_FROM, BOTH = 36, 200000
local ARMOR = { ["Mail"] = true, ["Plate Mail"] = true, ["Dire Bear Form"] = true }
local LATER = { ["Raptor Strike"] = true, ["Freezing Trap"] = true, ["Frost Trap"] = true, ["Cleave"] = true, ["Thunder Clap"] = true, ["Demoralizing Shout"] = true,
	["Sunder Armor"] = true, ["Retaliation"] = true, ["Gouge"] = true, ["Kick"] = true, ["Cheap Shot"] = true, ["Stealth"] = true, ["Polymorph"] = true, ["Counterspell"] = true, ["Mana Shield"] = true,
	["Blizzard"] = true, ["Arcane Explosion"] = true, ["Lesser Heal"] = true, ["Earthbind Totem"] = true, ["Entangling Roots"] = true, ["Hurricane"] = true, ["Maul"] = true }
local saving = {}
function Helpers.Saving()
	local level, money, now = ns.PlayerLevel(), tonumber(GetMoney and GetMoney()) or 0, GetTime()
	if level < SAVE_FROM then return false end
	if saving.level ~= level or saving.money ~= money or now < saving.t or now - saving.t > 5 then
		local ok, m = pcall(ns.Road and ns.Road.Mount or error)
		saving = { level = level, money = money, t = now, on = ok and not m.free and m.level == 40 and money < ns.Road.Price(m) + BOTH }
	end
	return saving.on
end
local function BuyFirst()
	local class, plan = select(2, UnitClass("player")), ns.Talents and ns.Talents.Plan()
	return plan and TRAIN_FIRST[class .. ":" .. (plan.base or plan.spec)] or TRAIN_FIRST[class] or {}
end
function Helpers.CanWait(name)
	if ARMOR[name] or not Helpers.Saving() then return false end
	if LATER[name] then return true end
	for _, first in ipairs(BuyFirst()) do if first == name then return false end end
	return true
end
-- "6 more can wait until you have your mount: that keeps 9g 60s." nil when nothing does.
function Helpers.WaitLine(level)
	if not Helpers.Saving() then return nil end
	local n, keep = 0, 0
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	for _, id in ipairs(nameOf and Helpers.TrainableSpells(level) or {}) do
		local name = U.SafeString((nameOf(id)))
		if name and not Helpers.Skipped(id) and not OPTIONAL[name] and Helpers.CanWait(name) then n, keep = n + 1, keep + Helpers.CostOf({ id }) end
	end
	if n == 0 then return nil end
	return string.format("%d more can wait until you have your mount%s.", n, keep > 0 and ": that keeps " .. Money(keep) or ""), n, keep
end

-- With `money` copper: the spells to train first, as names, and what they cost together. Then the same with prices, and what the money isn't enough for.
function Helpers.TrainFirst(money)
	local class = select(2, UnitClass("player"))
	local data = ns.TrainerSpells and ns.TrainerSpells[class]
	local spells = Helpers.TrainableSpells()
	if not (data and spells) then return {}, 0 end
	local costOf = {}
	for _, list in pairs(data) do
		for _, sp in ipairs(list) do costOf[sp[1]] = sp[2] or 0 end
	end
	local rank = {}
	for i, name in ipairs(BuyFirst()) do rank[name] = i end
	for name in pairs(ARMOR) do rank[name] = 0 end
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local items = {}
	for _, id in ipairs(spells) do
		local name = nameOf and U.SafeString((nameOf(id)))
		if name and costOf[id] and not Helpers.CanWait(name) then
			items[#items + 1] = { name = name, cost = costOf[id], rank = rank[name] or 999 }
		end
	end
	table.sort(items, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		return a.cost < b.cost
	end)
	local names, spent, now, later = {}, 0, {}, {}
	for _, it in ipairs(items) do
		if spent + it.cost <= money then
			names[#names + 1], now[#now + 1] = it.name, it
			spent = spent + it.cost
		else
			later[#later + 1] = it
		end
	end
	return names, spent, now, later -- the last two: { { name, cost, rank } }
end

-- Trade goods in your bags (leather, cloth, herbs, ore...) and what they'd fetch: at the auction
-- house when Auctionator has a price, else at a vendor. Returns a list sorted by value and the total.
local TRADE_GOODS = 7
local CAMP = { [4470] = true, [4471] = true } -- Simple Wood, Flint and Tinder: what your campfire takes isn't for sale
function Helpers.TradeGoods()
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	local items = {}
	if not instant then return items, 0, false end
	local anyAH = false
	for id, count in pairs(Helpers.BagCounts()) do
		if not CAMP[id] and select(6, instant(id)) == TRADE_GOODS then
			local ah
			if api and api.GetAuctionPriceByItemID then
				local ok, p = pcall(api.GetAuctionPriceByItemID, "MarchingOrders", id)
				ah = ok and Num(p) or nil
			end
			local vendor = SellPrice(id) or 0
			local each = math.max(ah or 0, vendor)
			if each > 0 then
				anyAH = anyAH or ah ~= nil
				local name = info and U.SafeString((info(id))) or ("item " .. id)
				items[#items + 1] = { id = id, name = name, count = count, each = each, total = each * count, ah = ah ~= nil }
			end
		end
	end
	table.sort(items, function(a, b) return a.total > b.total end)
	local total = 0
	for _, it in ipairs(items) do total = total + it.total end
	return items, total, anyAH
end

-- "about 1g 20s (Light Leather x20, Linen Cloth x14...) at the auction house"
function Helpers.TradeGoodsLine()
	local items, total, anyAH = Helpers.TradeGoods()
	if total <= 0 then return nil end
	local names = {}
	for i = 1, math.min(3, #items) do
		names[#names + 1] = string.format("%s x%d", items[i].name, items[i].count)
	end
	return string.format("about %s (%s%s) %s", Money(total), table.concat(names, ", "), #items > 3 and ", ..." or "",
		anyAH and "at the auction house" or "at a vendor")
end

-- Before a dungeon or a long trip: what's short. Returns a list of phrases (empty when you're set).
function Helpers.Prep()
	local out = {}
	local have = Helpers.BagCounts()
	local function Count(list)
		local n = 0
		for _, e in ipairs(list or {}) do n = n + (have[type(e) == "table" and e[1] or e] or 0) end
		return n
	end
	if IsHunter() and ns.char.usesAmmo then
		local ammo = Helpers.AmmoCount()
		if ammo < 1000 then out[#out + 1] = string.format("ammo %s (take 1,000 or more)", U.Commas(ammo)) end
		if not ns.Macros.PetFood() then out[#out + 1] = "no pet food" end
		if ns.Pet.Mood() and ns.Pet.Mood() ~= 3 then
			out[#out + 1] = "pet isn't happy: feed it"
		end
	end
	if Count(ns.Bandages) < 10 then out[#out + 1] = Count(ns.Bandages) .. " bandages (take 10 or more)" end
	if Count(ns.Potions) < 3 then out[#out + 1] = Count(ns.Potions) .. " healing potions (take 3 or more)" end
	for _, e in ipairs(ns.Ready and ns.Ready.List() or {}) do
		if e.short and e.name ~= "Bandages" and e.name ~= "Healing potions" and e.name ~= "Ammo" then out[#out + 1] = string.format("%s %d (take %d)", (e.name:lower()), e.count, e.want) end
	end
	local free = 0
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		local fn = Container().GetContainerNumFreeSlots or GetContainerNumFreeSlots
		free = free + (fn and Num((fn(bag))) or 0)
	end
	if free < 8 then out[#out + 1] = free .. " free bag slots (clear 8 or more)" end
	if #(Helpers.TrainableSplit() or {}) > 0 then out[#out + 1] = "spells to train" end -- (not the ones you passed on)
	return out
end

function Helpers.TellPrep()
	local list = Helpers.Prep()
	if #list == 0 then
		ns.Print("Dungeon check: you're set. Repair before you go in.")
	else
		ns.Print("Dungeon check, fix first: %s. Repair too.", table.concat(list, "; "))
	end
end

local lastPrep = -3600
--
ns:On("GROUP_JOINED", function()
	ns.After(3, function()
		if GetTime() - lastPrep > 1800 and not (IsInInstance and IsInInstance()) and not (IsInRaid and IsInRaid()) and (GetNumGroupMembers and GetNumGroupMembers() or 1) >= 3 then
			lastPrep = GetTime()
			Helpers.TellPrep()
		end
	end)
end)

function Helpers.TrainerNudge()
	if not Helpers.TrainerDue() or nudged then
		return
	end
	nudged = true
	local class = select(2, UnitClass("player"))
	local t = Helpers.NearestTrainer(class)
	local where = t and string.format(" (%s, %s)", t.name, U.FormatDistance(t.yards)) or ""
	local all, _, unknownCost = Helpers.TrainableSpells()
	local spells = Helpers.TrainableSplit()
	local cost = Helpers.CostOf(spells)
	if all and #all > 0 and #spells == 0 then return end -- (only ones that can wait)
	if #spells > 0 then
		local money = Num(GetMoney and GetMoney()) or 0
		ns.Print("%d new spell%s at your class trainer%s, %s%s in all%s. Marching Orders menu > Point the arrow to > My class trainer.",
			#spells, #spells == 1 and "" or "s", where, unknownCost and "at least " or "", Money(cost),
			money < cost and string.format(" (you have %s)", Money(money)) or "")
		if money < cost then
			local first, spent = Helpers.TrainFirst(money)
			if #first > 0 then
				ns.Print("You can't afford them all. Train first: |cffffffff%s|r (%s).", table.concat(first, ", "), Money(spent))
			else
				ns.Print("You can't afford any yet.")
			end
			local goods = Helpers.TradeGoodsLine()
			if goods then
				ns.Print("Your trade goods are worth %s.", goods)
			end
		end
	else
		ns.Print("New spells are waiting at your class trainer%s. Marching Orders menu > Point the arrow to > My class trainer.", where)
	end
end

ns:On("PLAYER_LEVEL_UP", function(level)
	level = Num(level)
	if not level then
		return
	end
	local spells = Helpers.TrainableSpells(level) and Helpers.TrainableSplit(level)
	local due
	if spells then
		due = #spells > 0 -- we know exactly: only when something you need is trainable
	else
		due = level % 2 == 0 -- no data: class spells come every even level
	end
	if due then
		ns.char.trainerDue = level
		nudged = false
		if IsResting() then
			ns.After(2, Helpers.TrainerNudge)
		end
	end
end)

-- Visiting your class trainer clears the reminder (not a pet or profession trainer).
local function TrainerKind(name)
	for _, t in ipairs(ns.Trainers or {}) do
		if t[5] == name then
			return t[1]
		end
	end
end

-- Spells that save your life, by their first-rank ID: when one is waiting at the trainer, the bar
-- names it.
local KEY_SPELLS = {
	[5384] = "Feign Death", [1499] = "Freezing Trap",
	[633] = "Lay on Hands", [498] = "Divine Protection",
	[122] = "Frost Nova", [1953] = "Blink",
	[17] = "Power Word: Shield", [8122] = "Psychic Scream",
	[5277] = "Evasion", [1856] = "Vanish", [2983] = "Sprint",
	[20484] = "Rebirth",
	[5782] = "Fear", [689] = "Drain Life", [6789] = "Death Coil", [6201] = "Create Healthstone",
	[693] = "Create Soulstone",
	[5246] = "Intimidating Shout", [871] = "Shield Wall",
	[2645] = "Ghost Wolf", [20608] = "Reincarnation",
}
-- The first life-saving spell among `ids`, by name, or nil.
function Helpers.KeySpell(ids)
	for _, id in ipairs(ids or {}) do
		if KEY_SPELLS[id] then return KEY_SPELLS[id] end
	end
end

-- through two trainer visits. A spell you could afford and left behind while you trained something
-- else (or left behind twice) is your choice: it moves to the optional count and the bar stops asking.
local visit -- { due = { [id] = true } } while your class trainer's window is open

local function CostOf(id)
	local data = ns.TrainerSpells and ns.TrainerSpells[select(2, UnitClass("player"))]
	for _, list in pairs(data or {}) do
		for _, sp in ipairs(list) do
			if sp[1] == id then return sp[2] or 0 end
		end
	end
	return nil
end

-- What a list of spells costs at the trainer.
function Helpers.CostOf(ids)
	local sum = 0
	for _, id in ipairs(ids or {}) do sum = sum + (CostOf(id) or 0) end
	return sum
end

function Helpers.Skipped(id)
	return ns.char and ns.char.skipped and ns.char.skipped[id] or false
end

-- After your class trainer closes: which spells you left behind. Returns the names newly skipped.
function Helpers.TrainerLeft(before)
	if not (before and ns.char) then return {} end
	local now = {}
	for _, id in ipairs(Helpers.TrainableSpells() or {}) do now[id] = true end
	local learned = false
	for id in pairs(before) do
		if not now[id] then learned = true end
	end
	local money = tonumber(GetMoney and GetMoney()) or 0
	ns.char.passed = ns.char.passed or {}
	ns.char.skipped = ns.char.skipped or {}
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local out = {}
	for id in pairs(now) do
		local cost = CostOf(id)
		if before[id] and not ns.char.skipped[id] and not Helpers.OptionalSpell(id) and cost and cost <= money then
			ns.char.passed[id] = (ns.char.passed[id] or 0) + 1
			if learned or ns.char.passed[id] >= 2 then
				ns.char.skipped[id] = true
				local ok, name = pcall(nameOf, id)
				out[#out + 1] = ok and U.SafeString(name) or ("spell " .. id)
			end
		end
	end
	table.sort(out)
	return out
end

ns:On("TRAINER_SHOW", function()
	if IsTradeskillTrainer and IsTradeskillTrainer() then
		return
	end
	local kind = TrainerKind(U.SafeString(UnitName("npc")))
	-- Only your class trainer clears the reminder
-- . A class trainer the data doesn't know is
	-- covered on close: the reminder goes once nothing is left to train.
	if kind == select(2, UnitClass("player")) then
		ns.char.trainerDue = nil
		ns:Fire("MarchingOrders_Changed")
	end
	if kind == select(2, UnitClass("player")) then
		visit = { due = {} }
		for _, id in ipairs(Helpers.TrainableSpells() or {}) do visit.due[id] = true end
		for _, t in ipairs({ 0.3, 1.2 }) do ns.After(t, function() ns.Safe(Helpers.TrainerStrip) end) end
	end
end)

-- Under your trainer's window: what's worth it now,
local learning
local function Learn(names)
	if learning or not (BuyTrainerService and GetTrainerServiceInfo and GetNumTrainerServices) then return end
	learning = true
	local n, i = 0, 1
	local function Next()
		local at
		while visit and names[i] and not at do
			for s = 1, Num(GetNumTrainerServices()) or 0 do
				local name, kind = GetTrainerServiceInfo(s)
				if kind == "available" and U.SafeString(name) == names[i] then at = s break end
			end
			if not at then i = i + 1 end
		end
		if not at or n >= 40 then
			learning = nil
			if visit then Helpers.TrainerStrip() end
			return
		end
		n, i = n + 1, i + 1
		BuyTrainerService(at)
		ns.After(0.45, function() ns.Safe(Next) end)
	end
	Next()
end
local function Fit(names, room) -- as many names as there's room for: "Aimed Shot, Serpent Sting and 3 more"
	local out = names[1]
	for i = 2, #names do
		local left = #names - i
		local try = out .. (left == 0 and " and " or ", ") .. names[i]
		if #try + (left > 0 and 11 or 0) > room then return out .. " and " .. left + 1 .. " more" end
		out = try
	end
	return out
end
function Helpers.TrainerStrip()
	if not visit or learning or not ClassTrainerFrame then return end
	local names, cost, now, later = Helpers.TrainFirst(tonumber(GetMoney and GetMoney()) or 0)
	later = later or {}
	local wait = Helpers.WaitLine()
	local lines = {}
	for _, it in ipairs(now or {}) do lines[#lines + 1] = it.name .. ": " .. Money(it.cost) end
	if #later > 0 then
		local short = {}
		for _, it in ipairs(later) do short[#short + 1] = it.name .. " (" .. Money(it.cost) .. ")" end
		lines[#lines + 1] = "More than you have right now: " .. table.concat(short, ", ") .. "."
	end
	lines[#lines + 1] = wait
	local t = { icon = "Interface\\Icons\\INV_Misc_Book_09", full = #lines > 0 and table.concat(lines, "\n") or nil }
	if #names > 0 then
		t.title, t.text = "Learn " .. (#names == 1 and "this" or #names) .. " for " .. Money(cost), Fit(names, 46) .. "."
		t.button, t.onClick, t.tip = "Learn", function() Learn(names) end, "Click: learn " .. (#names == 1 and "it." or "all " .. #names .. ".")
	elseif #later > 0 then
		t.title, t.text = "Not yet", string.format("%s costs %s, more than you have.", later[1].name, Money(later[1].cost))
	else
		t.title, t.text = "All set", wait or string.format("you know everything worth training at level %d.", ns.PlayerLevel())
	end
	ns.Toast.Strip(ClassTrainerFrame, t)
end
ns:On("TRAINER_UPDATE", function() if visit and not learning then ns.After(0.2, function() ns.Safe(Helpers.TrainerStrip) end) end end) -- learned one by hand

ns:On("TRAINER_CLOSED", function()
	local v = visit
	visit = nil
	ns.After(2, function()
		local left = Helpers.TrainableSpells() and Helpers.TrainableSplit()
		if left and #left == 0 and ns.char.trainerDue then
			ns.char.trainerDue = nil
			ns:Fire("MarchingOrders_Changed")
		end
	end)
	if not v then return end
	-- the spellbook updates a moment after you train
	ns.After(2, function()
		local names = Helpers.TrainerLeft(v.due)
		if #names > 0 then
			ns.Print("You passed on %s at the trainer, so Marching Orders stops counting %s as a spell to train.",
				table.concat(names, ", "), #names == 1 and "it" or "them")
			ns:Fire("MarchingOrders_Changed")
		end
	end)
end)
