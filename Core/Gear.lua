-- Marching Orders: what's an upgrade for you. The game's own
-- item numbers against what you wear, weighed for your class and spec: the rewards of the quests in your log before you
-- do them, the choice when you hand one in, and what already sits in your bags.
local _, ns = ...
local U = ns.Util

local Gear = {}
ns.Gear = Gear

local function Num(v) return U.AreNumbers(v) and v or nil end

-- What a point of each number is worth while leveling, against a point of your main stat. Rounded on purpose: this
-- decides between two items, it doesn't sim a raid. shot and swing = a point of ranged or melee damage a second.
local MELEE = { STRENGTH = 1, AGILITY = 0.6, ATTACK_POWER = 0.5, STAMINA = 0.5, SPIRIT = 0.12, INTELLECT = 0.02, RESISTANCE0_NAME = 0.01, swing = 7 }
local TANK = { STAMINA = 1, STRENGTH = 0.6, AGILITY = 0.6, ATTACK_POWER = 0.3, SPIRIT = 0.1, RESISTANCE0_NAME = 0.035, swing = 4 }
local CASTER = { SPELL_POWER = 1, SPELL_DAMAGE_DONE = 1, INTELLECT = 0.7, SPIRIT = 0.35, STAMINA = 0.45, MANA_REGENERATION = 1.2, RESISTANCE0_NAME = 0.006, shot = 0.8 }
local HEALER = { SPELL_POWER = 1, SPELL_HEALING_DONE = 0.6, INTELLECT = 0.9, SPIRIT = 0.7, STAMINA = 0.45, MANA_REGENERATION = 1.6, RESISTANCE0_NAME = 0.006, shot = 0.5 }
local function With(base, more) local t = {} for k, v in pairs(base) do t[k] = v end for k, v in pairs(more) do t[k] = v end return t end
local WEIGHTS = {
	HUNTER = { any = { AGILITY = 1, RANGED_ATTACK_POWER = 0.4, ATTACK_POWER = 0.4, STAMINA = 0.45, INTELLECT = 0.3, SPIRIT = 0.12, STRENGTH = 0.04, RESISTANCE0_NAME = 0.006, shot = 5.5, swing = 0.4 } },
	WARRIOR = { any = MELEE, Protection = TANK },
	ROGUE = { any = { AGILITY = 1, STRENGTH = 0.5, ATTACK_POWER = 0.5, STAMINA = 0.45, SPIRIT = 0.08, RESISTANCE0_NAME = 0.006, swing = 7 } },
	PALADIN = { any = With(MELEE, { INTELLECT = 0.25, SPELL_POWER = 0.35 }), Protection = With(TANK, { INTELLECT = 0.3, SPELL_POWER = 0.4 }), Holy = HEALER },
	SHAMAN = { any = With(MELEE, { AGILITY = 0.7, INTELLECT = 0.4, SPELL_POWER = 0.35 }), Elemental = CASTER, Restoration = HEALER },
	DRUID = { any = With(MELEE, { AGILITY = 0.9, INTELLECT = 0.25, swing = 0.3, RESISTANCE0_NAME = 0.012 }), Balance = CASTER, Restoration = HEALER },
	MAGE = { any = CASTER },
	WARLOCK = { any = With(CASTER, { STAMINA = 0.7 }) },
	PRIEST = { any = With(CASTER, { SPIRIT = 0.7, shot = 2.5 }), Holy = HEALER, Discipline = HEALER },
}

local SLOTS = { INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
	INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
	INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 } }
Gear.SLOT_NAMES = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "Ring", "Ring", "Trinket", "Trinket", "Back", "Weapon", "Off hand", "Ranged" }

local NAMES = { AGILITY = "Agility", STRENGTH = "Strength", STAMINA = "Stamina", INTELLECT = "Intellect", SPIRIT = "Spirit", RESISTANCE0_NAME = "Armor", ATTACK_POWER = "Attack Power", RANGED_ATTACK_POWER = "Ranged Attack Power",
	SPELL_POWER = "Spell Power", SPELL_DAMAGE_DONE = "Spell Damage", SPELL_HEALING_DONE = "Healing", MANA_REGENERATION = "Mana every 5 seconds" }

local function Weights()
	local class = WEIGHTS[select(2, UnitClass("player")) or ""]
	if not class then return nil end
	local tree, points = ns.Talents.MainTree()
	if tree and points and points >= 10 then
		for spec, w in pairs(class) do if tree:sub(1, #spec):lower() == spec:lower() then return w end end
	end
	return class.any
end
Gear.Weights = Weights

------------------------------------------------------------------------
-- One item
------------------------------------------------------------------------
local known = {} -- [link] = its numbers
local function Stats(link)
	if known[link] then return known[link] end
	local get = C_Item and C_Item.GetItemStats or GetItemStats
	local ok, list = pcall(get or error, link)
	local out = {}
	for k, v in pairs(ok and type(list) == "table" and list or {}) do
		if type(k) == "string" and Num(v) then out[(k:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""))] = v end
	end
	if next(out) then known[link] = out end
	return out
end
Gear.Stats = Stats

-- "Use:", "Chance on hit:": what the numbers leave out.
local function Effect(link)
	local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
	local ok, data = pcall(get or error, link)
	for _, line in ipairs(ok and type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
		local text = U.SafeString(line.leftText)
		if text and (text:find("^Use:") or text:find("^Chance on hit:")) then return true end
	end
	return false
end

local function Score(stats, w, kind)
	local total = 0
	for k, v in pairs(stats) do
		if k == "DAMAGE_PER_SECOND" then total = total + v * (kind == "shot" and w.shot or kind == "swing" and w.swing or kind == "off" and (w.swing or 0) * 0.5 or 0)
		else total = total + v * (w[k] or 0) end
	end
	return total
end

-- "+7 Stamina, +6 Attack Power, -3 Agility": what counts for you, the biggest first.
local function Difference(new, old, w, kind)
	local list, seen = {}, {}
	for _, t in ipairs({ new, old }) do
		for k in pairs(t) do
			if not seen[k] then
				seen[k] = true
				local d, worth = (new[k] or 0) - (old[k] or 0), w[k] or 0
				if k == "DAMAGE_PER_SECOND" then
					if kind and math.abs(d) >= 0.05 then list[#list + 1] = { (kind == "shot" and w.shot or w.swing or 0) * math.abs(d) + 1000, string.format("%.1f damage a second against %.1f", new[k] or 0, old[k] or 0) } end
				elseif worth >= 0.1 and math.abs(d) >= 1 or k == "RESISTANCE0_NAME" and math.abs(d) >= 10 then
					list[#list + 1] = { worth * math.abs(d), string.format("%+d %s", d, NAMES[k] or k:lower():gsub("_", " ")) }
				end
			end
		end
	end
	table.sort(list, function(a, b) if a[1] ~= b[1] then return a[1] > b[1] end return a[2] < b[2] end)
	-- the three that count most, what you gain before what you lose
	local out = {}
	for _, minus in ipairs({ false, true }) do
		for i = 1, math.min(3, #list) do if (list[i][2]:sub(1, 1) == "-") == minus then out[#out + 1] = list[i][2] end end
	end
	return table.concat(out, ", ")
end

local function Instant(item)
	local fn = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	local ok, id, _, _, loc, icon = pcall(fn or error, item)
	if ok then return Num(id), U.SafeString(loc), icon end
end
local function NameOf(link) return link and link:match("%[(.-)%]") or nil end

-- An item against what you wear: { link, id, name, icon, slot, gain, share, versus, text, effect }, nil when it can't be told.
function Gear.Compare(link)
	link = U.SafeString(link)
	local w = link and Weights()
	if not w then return nil end
	local id, loc, icon = Instant(link)
	local slots = SLOTS[loc or ""]
	local new = slots and Stats(link)
	if not new or not next(new) then return nil end
	local kind = slots[1] == 18 and "shot" or slots[1] == 16 and "swing" or loc == "INVTYPE_WEAPONOFFHAND" and "off" or nil
	local value = Score(new, w, kind)
	local best
	for _, slot in ipairs(slots) do
		local worn = U.SafeString(GetInventoryItemLink("player", slot))
		local old = worn and Stats(worn) or {}
		if worn and not next(old) then
			-- no numbers on it: a trinket with only an effect, or not loaded yet. Nothing honest to say.
		else
			local was = Score(old, w, kind)
			if slot == 16 and loc == "INVTYPE_2HWEAPON" then -- takes both hands
				local off = U.SafeString(GetInventoryItemLink("player", 17))
				if off then was = was + Score(Stats(off), w, "off") end
			elseif slot == 17 then
				local _, main = Instant(GetInventoryItemLink("player", 16) or 0)
				if main == "INVTYPE_2HWEAPON" then return nil end
			end
			if not best or was < best.was then best = { slot = slot, worn = worn, was = was, old = old } end
		end
	end
	if not best then return nil end
	local gain = value - best.was
	return { link = link, id = id, name = NameOf(link) or "?", icon = icon, slot = best.slot, gain = gain, share = best.was > 0 and gain / best.was or 1, versus = NameOf(best.worn),
		text = Difference(new, best.old, w, kind), effect = Effect(link) or (best.worn and Effect(best.worn)) or false }
end

-- For Core/GearAhead.lua: is the game done loading this item (nothing asked for)?
function Gear.Loaded(id)
	local has = C_Item and C_Item.IsItemDataCachedByID
	if not has then return false end
	local ok, yes = pcall(has, id)
	return ok and yes == true
end

-- Enough better to bother.
function Gear.Better(c) return c and c.gain >= 1.5 and c.share >= 0.04 or false end

------------------------------------------------------------------------
-- What the quests in your log pay
------------------------------------------------------------------------
local rewards, tries, askedAt = {}, {}, {} -- [quest] = { { link, choice = n or nil, usable } }
local best, dressed = {}, 0 -- [quest] = its best upgrade or false, until you change clothes

-- Choosing a quest in the log to read it would jump about under your hands while the log is open.
local function Busy()
	for _, f in ipairs({ "QuestMapFrame", "QuestLogFrame", "QuestFrame", "WorldMapFrame" }) do
		local o = _G[f]
		if o and o.IsVisible and o:IsVisible() then return true end
	end
	return InCombatLockdown and InCombatLockdown() or false
end

local function Look(id)
	local Q = C_QuestLog
	local was = Q.GetSelectedQuest and Q.GetSelectedQuest()
	Q.SetSelectedQuest(id)
	local out, whole = {}, true
	for _, kind in ipairs({ "choice", "reward" }) do
		local count, info = GetNumQuestLogRewards, GetQuestLogRewardInfo
		if kind == "choice" then count, info = GetNumQuestLogChoices, GetQuestLogChoiceInfo end
		for i = 1, Num(count(id)) or 0 do
			local name, _, _, _, usable, item = info(i, id)
			local _, loc = Instant(item or 0)
			if SLOTS[loc or ""] then
				local link = U.SafeString(GetQuestLogItemLink(kind, i, id))
				if link and U.SafeString(name) and name ~= "" and next(Stats(link)) then
					out[#out + 1] = { link = link, choice = kind == "choice" and i or nil, usable = usable ~= false }
				else
					whole = false -- the game loads an item the first time it's asked for
					if C_Item and C_Item.RequestLoadItemDataByID and Num(item) then C_Item.RequestLoadItemDataByID(item) end
				end
			end
		end
	end
	if Num(was) and was > 0 then Q.SetSelectedQuest(was) end
	return out, whole
end

-- Reads a quest's rewards once. nil while that isn't possible.
function Gear.Read(id)
	if rewards[id] then return rewards[id] end
	if not (C_QuestLog and C_QuestLog.SetSelectedQuest and GetNumQuestLogChoices and GetNumQuestLogRewards and GetQuestLogChoiceInfo and GetQuestLogRewardInfo and GetQuestLogItemLink) then return nil end
	if askedAt[id] and GetTime() - askedAt[id] < 3 and GetTime() >= askedAt[id] or Busy() then return nil end
	askedAt[id], tries[id] = GetTime(), (tries[id] or 0) + 1
	local ok, out, whole = pcall(Look, id)
	if not ok then return nil end
	if whole or tries[id] >= 4 then rewards[id], best[id] = out, nil end
	return rewards[id]
end

-- The best thing this quest has for you, when it's better than what you wear: Compare's table plus choice. nil otherwise.
-- quiet: only what's been read already (the planner asks from the background).
function Gear.Quest(id, quiet)
	local e = best[id]
	if e and e.dressed == dressed and not (e.ahead and ns.OnQuest(id)) then return e.up end
	local list = rewards[id] or (not quiet and Gear.Read(id)) or nil
	if not list then -- not in your log: the data knows what it pays (Core/GearAhead.lua)
		local ahead = ns.GearAhead and not ns.OnQuest(id) and ns.GearAhead.Reward(id)
		if ahead == nil then return nil end
		best[id] = { dressed = dressed, up = ahead or nil, ahead = true }
		return ahead or nil
	end
	local up
	for _, r in ipairs(list) do
		local c = r.usable and Gear.Compare(r.link)
		if Gear.Better(c) and (not up or c.gain > up.gain) then up = c up.choice = r.choice end
	end
	best[id] = { dressed = dressed, up = up }
	return up
end

-- Every quest in your log with something better for you: { { id, title, up, ready } }, ready to hand in first, then the biggest.
function Gear.Waiting()
	local out = {}
	local Q = C_QuestLog
	if not (Q and Q.GetNumQuestLogEntries and Q.GetInfo) then return out end
	for i = 1, Num(Q.GetNumQuestLogEntries()) or 0 do
		local info = Q.GetInfo(i)
		local id = type(info) == "table" and not info.isHeader and not info.isHidden and Num(info.questID)
		local up = id and Gear.Quest(id)
		if up then
			local ok, ready = pcall(Q.IsComplete or error, id)
			out[#out + 1] = { id = id, title = U.SafeString(info.title) or "a quest", up = up, ready = ok and ready == true, level = Num(info.level), group = Num(info.suggestedGroup) }
		end
	end
	table.sort(out, function(a, b)
		if a.ready ~= b.ready then return a.ready end
		if a.up.share ~= b.up.share then return a.up.share > b.up.share end
		return a.id < b.id
	end)
	return out
end

-- Better things you already carry: { Compare's table }, one for each slot.
function Gear.InBags()
	local C = C_Container or {}
	local slots, linkOf = C.GetContainerNumSlots or GetContainerNumSlots, C.GetContainerItemLink or GetContainerItemLink
	local out, by = {}, {}
	if not (slots and linkOf) then return out end
	local can = C_PlayerInfo and C_PlayerInfo.CanUseItem
	for bag = 0, 4 do
		for i = 1, Num(slots(bag)) or 0 do
			local link = U.SafeString(linkOf(bag, i))
			local id, loc = Instant(link or 0)
			if link and SLOTS[loc or ""] then
				local ok, usable = pcall(can or error, id)
				local c = ok and usable and Gear.Compare(link)
				if Gear.Better(c) and (not by[c.slot] or c.gain > by[c.slot].gain) then by[c.slot] = c end
			end
		end
	end
	for _, c in pairs(by) do out[#out + 1] = c end
	table.sort(out, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.id < b.id end)
	return out
end

-- "+7 Stamina, +6 Attack Power against your Courier's Wristguards"
function Gear.Line(c)
	local against = c.versus and (c.text:find(" against ") and (" (" .. c.versus .. ")") or (" against your " .. c.versus)) or ", and that slot is empty"
	return c.text .. against .. "." .. (c.effect and " One of the two also has an effect these numbers leave out." or "")
end

------------------------------------------------------------------------
-- Handing one in: a green arrow on the upgrade, a coin on what sells best
------------------------------------------------------------------------
local marks = {}
local function Mark(button, atlas)
	local m = marks[button]
	if not m then
		m = button:CreateTexture(nil, "OVERLAY", nil, 7)
		m:SetSize(20, 22)
		m:SetPoint("TOPLEFT", button, "TOPLEFT", 1, 3)
		marks[button] = m
	end
	if atlas and ns.Kit.Atlas(m, atlas) then m:Show() else m:Hide() end
end

-- Which choice is the upgrade, and which one a vendor or the auction house pays the most for: number, Compare's table, number.
function Gear.Choices(count)
	local up, index, sells, most
	for i = 1, count do
		local link = GetQuestItemLink and U.SafeString(GetQuestItemLink("choice", i))
		local usable = GetQuestItemInfo and select(5, GetQuestItemInfo("choice", i))
		local c = link and usable ~= false and Gear.Compare(link)
		if Gear.Better(c) and (not up or c.gain > up.gain) then up, index = c, i end
		local id = link and Instant(link)
		local price = id and ns.Gold and ns.Gold.Price(id) or 0
		if price > 0 and (not most or price > most) then sells, most = i, price end
	end
	return index, up, sells
end

function Gear.MarkChoices()
	for _, m in pairs(marks) do m:Hide() end
	local count = Num(GetNumQuestChoices and GetNumQuestChoices()) or 0
	local frame = QuestInfoRewardsFrame
	if count < 2 or not (frame and frame.RewardButtons) or ns.db.options.gearTips == false then return end
	local index, up, sells = Gear.Choices(count)
	for _, b in ipairs(frame.RewardButtons) do
		if b.type == "choice" and b:IsShown() and b.GetID then
			local i = b:GetID()
			Mark(b, i == index and "bags-greenarrow" or i == sells and not index and "bags-junkcoin" or nil)
		end
	end
	if up then ns.Toast.Show({ title = "Upgrade: " .. up.name, text = Gear.Line(up), icon = up.icon, hold = 12, sound = false }) end
	return index, sells
end

ns:On("QUEST_COMPLETE", function() ns.After(0.2, function() ns.Safe(Gear.MarkChoices) end) end)
ns:On("PLAYER_EQUIPMENT_CHANGED", function() dressed = dressed + 1 end)
ns:On("PLAYER_LEVEL_UP", function() dressed = dressed + 1 end)

-- Read the log's rewards a few seconds after login (the game loads the items as they're asked for), and each new quest's.
local function ReadLog()
	if ns.db.options.gearTips ~= false then Gear.Waiting() end
end
ns:On("MarchingOrders_Ready", function() for _, t in ipairs({ 9, 13, 18, 24 }) do ns.After(t, function() ns.Safe(ReadLog) end) end end)
ns:On("QUEST_ACCEPTED", function() for _, t in ipairs({ 2, 6 }) do ns.After(t, function() ns.Safe(ReadLog) end) end end)
ns:On("QUEST_REMOVED", function(id) if Num(id) then rewards[id], best[id], tries[id], askedAt[id] = nil, nil, nil, nil end end)

------------------------------------------------------------------------
-- Pointing at gear
-- , and a card when something better drops
------------------------------------------------------------------------
local HEAVIEST = { MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 } -- cloth, leather, mail, plate (the last four: from 40 on)
local ARMS = { HUNTER = " 0 1 2 3 6 7 8 10 13 15 16 18 ", WARRIOR = " 0 1 2 3 4 5 6 7 8 10 13 15 16 18 ", ROGUE = " 2 3 4 7 13 15 16 18 ", PALADIN = " 0 1 4 5 6 7 8 ", SHAMAN = " 0 1 4 5 10 13 15 ",
	DRUID = " 4 5 10 13 15 ", MAGE = " 7 10 15 19 ", WARLOCK = " 7 10 15 19 ", PRIEST = " 4 10 15 19 " } -- weapon kinds by the game's numbers
local SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }

-- Could you ever wear it, and from which level? nil: not for your class.
local function Wearable(link)
	local get = C_Item and C_Item.GetItemInfo or GetItemInfo
	local ok, name, _, _, _, need, _, _, _, loc, _, _, class, sub = pcall(get or error, link)
	if not (ok and U.SafeString(name)) or not SLOTS[loc or ""] then return nil end
	local mine = select(2, UnitClass("player")) or ""
	need = Num(need) or 0
	if class == 2 then return (ARMS[mine] or ""):find(" " .. tostring(sub) .. " ", 1, true) and need or nil end
	if class ~= 4 or loc == "INVTYPE_CLOAK" or not Num(sub) or sub == 0 then return need end
	if sub == 6 then return SHIELD[mine] and need or nil end
	if sub > 4 then return nil end
	if sub > (HEAVIEST[mine] or 0) then return nil end
	return sub >= 3 and sub == HEAVIEST[mine] and math.max(need, 40) or need
end

Gear.Wearable = Wearable

local hovers = {} -- [link] = { dressed, level, head, line, tone }
-- What to say when you point at it: head ("28% better for you than Triprunner Dungarees"), line (what you gain and lose), tone ("up", "down", "same"). Empty when there's nothing honest to say.
function Gear.Hover(link)
	local h = hovers[link]
	if h and h.dressed == dressed and h.level == ns.PlayerLevel() then return h end
	h = { dressed = dressed, level = ns.PlayerLevel() }
	local need = Wearable(link)
	local id, loc = Instant(link)
	if not need then return h end
	for _, slot in ipairs(SLOTS[loc] or {}) do
		local worn = U.SafeString(GetInventoryItemLink("player", slot))
		if worn and Instant(worn) == id then hovers[link] = h return h end -- the one you have on
	end
	local c = Gear.Compare(link)
	if not c then return h end
	hovers[link] = h
	local when = need > h.level and "At level " .. need .. ": " or ""
	if not c.versus then
		h.tone, h.head = c.gain > 0 and "up" or "same", when .. "fills your empty " .. (Gear.SLOT_NAMES[c.slot] or ""):lower() .. " slot"
	else
		local pct = math.floor(c.share * 100 + (c.share >= 0 and 0.5 or -0.5))
		h.tone = (pct >= 3 and c.gain >= 1) and "up" or (pct <= -3 and c.gain <= -1) and "down" or "same"
		h.head = when .. (h.tone == "same" and "about as good as " .. c.versus or pct > 300 and "far better for you than " .. c.versus or string.format("%d%% %s for you than %s", math.abs(pct), h.tone == "up" and "better" or "worse", c.versus))
	end
	h.head = h.head:gsub("^%l", string.upper)
	h.line = c.text ~= "" and c.text .. (c.effect and ". One of the two has an effect that's not in this." or "") or nil
	return h
end

local TONE = { up = { 0.45, 0.85, 0.42 }, down = { 1, 0.48, 0.42 }, same = { 0.75, 0.70, 0.62 } }
function Gear.OnTooltip(tip)
	if tip ~= GameTooltip and tip ~= ItemRefTooltip or ns.db.options.gearHover == false then return end
	local _, link = TooltipUtil.GetDisplayedItem(tip)
	local h = U.SafeString(link) and Gear.Hover(link)
	if h and h.head then
		local t = TONE[h.tone]
		tip:AddLine(h.head, t[1], t[2], t[3], true)
		if h.line then tip:AddLine(h.line, 0.66, 0.60, 0.52, true) end
	end
	local said = U.SafeString(link) and ns.Greens and ns.Greens.Line(link, h) -- wear, disenchant, sell or auction
	if said then tip:AddLine(said, 0.93, 0.78, 0.36, true) end
end

-- a half-updated Bagnon (BagBrother 12.1.20 next to Bagnon 12.1.18), so they may come back once they've been seen working.
local function Hook()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and TooltipUtil and not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Pawn")) then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip) ns.Safe(Gear.OnTooltip, tip) end)
	end
end

-- Something better landed in your bags: a card, once for each. What's in there when you log in is on the Today page.
local first, looking = true, false
local function Drops()
	looking = false
	if not (GetInventoryItemLink and ns.char) then return end
	if not first and InCombatLockdown and InCombatLockdown() then return end -- after the fight
	local told = ns.char.upgradesTold or {}
	ns.char.upgradesTold = told
	for slot = 1, 18 do -- what you wear is no news when you swap it for a fishing pole
		local id = Instant(U.SafeString(GetInventoryItemLink("player", slot)) or 0)
		if id then told[id] = true end
	end
	for _, c in ipairs(Gear.InBags()) do
		if not told[c.id] then
			told[c.id] = true
			if not first and ns.db.options.gearTips ~= false then
				ns.Notify("Better for you: " .. c.name, Gear.Line(c) .. " Click: put it on.", c.icon, nil, function()
					local put = C_Item and C_Item.EquipItemByName or EquipItemByName
					if put and not (InCombatLockdown and InCombatLockdown()) then put(c.link) end
				end)
			end
		end
	end
	first = false
end
Gear.Drops = Drops
local function Later() if not looking and not first then looking = true ns.After(1.2, function() ns.Safe(Drops) end) end end
ns:On("BAG_UPDATE_DELAYED", Later)
ns:On("PLAYER_REGEN_ENABLED", Later)
ns:On("MarchingOrders_Ready", function()
	ns.Safe(Hook)
	ns.After(12, function() ns.Safe(Drops) end)
end)

function Gear.Reset() known, rewards, tries, askedAt, best, dressed, hovers, first = {}, {}, {}, {}, {}, 0, {}, true end -- tests
