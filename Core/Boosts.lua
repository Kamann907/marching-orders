-- Marching Orders: XP boosts you're carrying but not using.
--  * Camp Tent (Leatherworking, skill 20): at a campfire it tops rested XP up to 5% of a level,
--    once an hour (then a 1-hour Boosted Rest debuff). Reminded when you start to log out.
--  * Cozy Sleeping Bag (quest chain from level 14): +3% XP for 2 hours. Reminded when you leave town.
local _, ns = ...

local Boosts = {}
ns.Boosts = Boosts

local TENT = "Camp Tent"
local BAG = "Cozy Sleeping Bag"
local BOOSTED = "Boosted Rest"

local function Num(v)
	return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v or nil
end

local function ItemName(id)
	local f = (C_Item and C_Item.GetItemNameByID) or (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not f then return nil end
	local ok, name = pcall(f, id)
	return ok and type(name) == "string" and name or nil
end

-- Item ID of the first item in your bags with this name.
function Boosts.FindItem(name)
	local C = C_Container
	local slots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
	if not slots then return nil end
	for bag = 0, 4 do
		for slot = 1, (Num(slots(bag)) or 0) do
			local id
			if C and C.GetContainerItemInfo then
				local info = C.GetContainerItemInfo(bag, slot)
				id = info and (info.itemID or info[10])
			elseif GetContainerItemID then
				id = GetContainerItemID(bag, slot)
			end
			id = Num(id)
			if id and ItemName(id) == name then
				return id
			end
		end
	end
end

local function HasAura(name, filter)
	if AuraUtil and AuraUtil.FindAuraByName then
		local ok, found = pcall(AuraUtil.FindAuraByName, name, "player", filter)
		return ok and found ~= nil
	end
	if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
		local ok, found = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, filter)
		return ok and found ~= nil
	end
	return false
end

local function OnCooldown(id)
	local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
	if not f then return false end
	local ok, start, duration = pcall(f, id)
	return ok and (Num(start) or 0) > 0 and (Num(duration) or 0) > 1.5
end

local function UseSpellName(id)
	local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
	if not f then return nil end
	local ok, name = pcall(f, id)
	return ok and type(name) == "string" and name or nil
end

local function RestedShare()
	local max = Num(UnitXPMax("player")) or 0
	if max <= 0 then return nil end
	return (Num(GetXPExhaustion()) or 0) / max
end

-- Should we suggest the Camp Tent? Has one, below 5% rested, no Boosted Rest, not 60.
function Boosts.TentWorthIt()
	if (ns.PlayerLevel() or 0) >= 60 then return false end
	local id = Boosts.FindItem(TENT)
	local rested = RestedShare()
	return id ~= nil and rested ~= nil and rested < 0.05 and not HasAura(BOOSTED, "HARMFUL") and not OnCooldown(id)
end

-- Should we suggest the sleeping bag? Has one, its buff isn't on you, it's ready to use.
function Boosts.BagWorthIt()
	if (ns.PlayerLevel() or 0) >= 60 then return false end
	local id = Boosts.FindItem(BAG)
	if not id or OnCooldown(id) then return false end
	local buff = UseSpellName(id) or BAG
	return not HasAura(buff, "HELPFUL")
end

local function On()
	return ns.db and ns.db.options.supplyWarn
end

ns:On("PLAYER_CAMPING", function()
	if On() and Boosts.TentWorthIt() then
		ns.Print("Before you go: put your Camp Tent down at a campfire for free rested XP (up to 5%% of a level). "
			.. "Cancel the logout to use it.")
	end
end)

local lastBag = -10000
ns:On("PLAYER_UPDATE_RESTING", function()
	if not On() or (IsResting and IsResting()) then
		return
	end
	if GetTime() - lastBag > 1800 and Boosts.BagWorthIt() then
		lastBag = GetTime()
		ns.Print("Use your Cozy Sleeping Bag: +3% XP for 2 hours.")
	end
end)
