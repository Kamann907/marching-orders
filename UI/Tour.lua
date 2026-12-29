-- . One click opens every Journal page, starts the
-- planner, a gold run and a gathering loop for the picture, and takes a screenshot of each with the game's own
-- screenshot key. Everything it started is put back. The pictures land in the game's
-- Screenshots folder like any other. Nothing leaves this PC by itself.
-- Each page is also looked over by the addon itself (Tour.Look): text that's cut off, lies over other text or runs out
-- of the window ends up in char.tour.odd, and how long each page took to draw in char.tour.shots.
local _, ns = ...
local U = ns.Util

local Tour = {}
ns.Tour = Tour

local SETTLE, AFTER = 0.9, 0.7 -- seconds for a page to draw, and for the picture to be taken
local ODD_MOST = 80
local running

------------------------------------------------------------------------
-- A look over the page
------------------------------------------------------------------------
local LEFTOVERS = { "%%[%d%.]*[sdf]", "%f[%a]nil%f[%A]", "^item %d+", "^spell %d+", "table: %x", "function: %x" }

-- Where a piece of text really is: its own width, not the box it was given. Left, right, bottom, top.
local function Extent(fs)
	local l, r, t, b = fs:GetLeft(), fs:GetRight(), fs:GetTop(), fs:GetBottom()
	local w, h = fs:GetStringWidth(), fs:GetStringHeight()
	if not U.AreNumbers(l, r, t, b, w, h) then return end
	w = math.min(w, r - l)
	local side = fs:GetJustifyH()
	if side == "RIGHT" then l = r - w elseif side == "CENTER" then l = (l + r - w) / 2 end
	local mid = fs:GetJustifyV()
	if mid == "TOP" then b = t - math.min(h, t - b) elseif mid == "BOTTOM" then t = b + math.min(h, t - b) else local c, half = (t + b) / 2, math.min(h, t - b) / 2 t, b = c + half, c - half end
	return l, l + w, b, t
end

-- Everything written in a frame, sorted by what scrolls together: a page's text may lie under the banner while it's
-- scrolled away, and that's fine.
local function Collect(frame, group, edge, out, depth)
	if depth > 16 or not frame:IsVisible() then return end
	for _, r in ipairs({ frame:GetRegions() }) do
		if r.GetText and r:IsVisible() then
			local text = U.SafeString(r:GetText())
			if text and text ~= "" then out[#out + 1] = { fs = r, text = text, group = group, edge = edge } end
		end
	end
	local inside = frame.GetScrollChild and frame:GetScrollChild()
	for _, kid in ipairs({ frame:GetChildren() }) do
		if kid == inside then Collect(kid, kid, kid, out, depth + 1) else Collect(kid, group, edge, out, depth + 1) end
	end
end

-- What's wrong with the text in a frame right now: { "what: the text" }.
function Tour.Look(root)
	local odd = {}
	if not (root and root.IsVisible and root:IsVisible()) then return odd end
	local all = {}
	Collect(root, root, root, all, 1)
	local boxes = {}
	for _, e in ipairs(all) do
		local plain = e.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
		e.plain = plain:gsub("%s+", " "):sub(1, 60)
		if e.fs.IsTruncated and e.fs:IsTruncated() then odd[#odd + 1] = "cut off: " .. e.plain end
		for _, p in ipairs(LEFTOVERS) do if plain:find(p) then odd[#odd + 1] = "leftover: " .. e.plain break end end
		local l, r, b, t = Extent(e.fs)
		if l then
			local edge = e.edge:GetRight()
			if U.AreNumbers(edge) and r > edge + 2 then odd[#odd + 1] = string.format("%d over the edge: %s", r - edge, e.plain) end
			if #plain > 2 then e.l, e.r, e.b, e.t = l, r, b, t boxes[#boxes + 1] = e end -- numbers on map pins may touch
		end
	end
	for i, a in ipairs(boxes) do
		for j = i + 1, #boxes do
			local o = boxes[j]
			if a.group == o.group then
				local wide, high = math.min(a.r, o.r) - math.max(a.l, o.l), math.min(a.t, o.t) - math.max(a.b, o.b)
				if wide > 3 and high > 0.35 * math.min(a.t - a.b, o.t - o.b) then odd[#odd + 1] = "on top of each other: " .. a.plain .. " / " .. o.plain end
			end
		end
	end
	return odd
end

local function Shoot(name, ms, waited)
	Tour.shots[#Tour.shots + 1] = { name = name, t = time(), ms = ms, waited = waited }
	for _, root in pairs({ ns.Journal.Frame(), ns.Tracker.Frame(), MarchingOrdersToasts }) do
		local ok, odd = pcall(Tour.Look, root)
		if not ok then odd = { "the look itself failed: " .. tostring(U.SafeString(odd) or "?") } end
		for _, line in ipairs(odd) do -- once each: the box is on screen for every picture
			if #Tour.odd < ODD_MOST and not Tour.odd[line] then Tour.odd[line] = true Tour.odd[#Tour.odd + 1] = name .. ": " .. line end
		end
	end
	if Screenshot then pcall(Screenshot) end
end

------------------------------------------------------------------------
-- What the game itself knows and the review can't look up: kept with the account in MarchingOrdersDB.probe
------------------------------------------------------------------------
local function Stats(link)
	local get = C_Item and C_Item.GetItemStats or GetItemStats
	local list, out = get and link and get(link) or {}, {}
	for k, v in pairs(list) do out[#out + 1] = tostring(k):gsub("^ITEM_MOD_", ""):gsub("_SHORT$", "") .. "=" .. tostring(v) end
	table.sort(out)
	return table.concat(out, ";")
end

local PROBES = {
	-- the painting of every zone, Forever's own too
	maps = function()
		local out, ids = {}, { [2548] = true, [2482] = true, [2521] = true, [2652] = true, [2524] = true }
		for id in pairs(ns.ZoneLevels or {}) do ids[id] = true end
		for id in pairs(ids) do
			local info, layers = C_Map.GetMapInfo(id), C_Map.GetMapArtLayers(id)
			local tiles = layers and #layers > 0 and C_Map.GetMapArtLayerTextures(id, 1)
			out[#out + 1] = string.format("%d|%s|%d|%s", id, info and U.SafeString(info.name) or "?", tiles and #tiles or 0, tostring(tiles and tiles[1]))
		end
		return out
	end,
	-- what quests offer, and what's worn: the numbers a gear hint would compare
	rewards = function()
		local Q, out = C_QuestLog, {}
		local was = Q.GetSelectedQuest and Q.GetSelectedQuest()
		for i = 1, Q.GetNumQuestLogEntries() do
			local info = Q.GetInfo(i)
			if info and not info.isHeader and #out < 24 then
				Q.SetSelectedQuest(info.questID)
				for c = 1, GetNumQuestLogChoices(info.questID) or 0 do
					local name, _, _, quality, usable, item = GetQuestLogChoiceInfo(c, info.questID)
					out[#out + 1] = table.concat({ info.questID, "choice " .. c, U.SafeString(name) or "?", tostring(item), tostring(quality), tostring(usable), Stats(GetQuestLogItemLink("choice", c, info.questID)) }, "|")
				end
				for c = 1, GetNumQuestLogRewards(info.questID) or 0 do
					local name, _, _, quality, usable, item = GetQuestLogRewardInfo(c, info.questID)
					out[#out + 1] = table.concat({ info.questID, "reward " .. c, U.SafeString(name) or "?", tostring(item), tostring(quality), tostring(usable), Stats(GetQuestLogItemLink("reward", c, info.questID)) }, "|")
				end
			end
		end
		if was then Q.SetSelectedQuest(was) end
		return out
	end,
	worn = function()
		local out = {}
		for slot = 1, 18 do
			local link = GetInventoryItemLink("player", slot)
			if link then out[#out + 1] = table.concat({ slot, link:match("%[(.-)%]") or "?", tostring(link:match("item:(%d+)")), Stats(link) }, "|") end
		end
		return out
	end,
}

local function Probe()
	ns.db.probe = { build = GetBuildInfo and tostring(select(2, GetBuildInfo())) or "?", at = time() }
	for name, fn in pairs(PROBES) do
		local ok, out = pcall(fn)
		ns.db.probe[name] = ok and out or "error: " .. tostring(U.SafeString(out) or "?")
	end
end

-- Every recipe of the open window, known or not: "id|name|known|color|grey at|points|makes|item:count,...".
local function Recipes(base)
	local TS = C_TradeSkillUI
	local out = { rank = base.skillLevel, max = base.maxSkillLevel }
	for _, id in ipairs(TS.GetAllRecipeIDs()) do
		local r, s = TS.GetRecipeInfo(id), TS.GetRecipeSchematic(id, false)
		local mats = {}
		for _, slot in ipairs(s and s.reagentSlotSchematics or {}) do
			local first = slot.reagents and slot.reagents[1]
			if first and first.itemID then mats[#mats + 1] = first.itemID .. ":" .. tostring(slot.quantityRequired) end
		end
		if r then out[#out + 1] = table.concat({ id, U.SafeString(r.name) or "?", r.learned and 1 or 0, tostring(r.relativeDifficulty), tostring(r.maxTrivialLevel), tostring(r.numSkillUps), tostring(s and s.outputItemID), table.concat(mats, ",") }, "|") end
	end
	return out
end

-- The game doesn't let an addon open a crafting window, so this
-- happens when you open one yourself: once per profession and game version, for whoever has taken pictures before.
function Tour.Recipes()
	if not (ns.char and ns.char.tour) then return end
	local base = C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
	local name = base and U.SafeString(base.professionName)
	if not name or name == "" then return end
	local build = GetBuildInfo and tostring(select(2, GetBuildInfo())) or "?"
	ns.db.recipes = ns.db.recipes or {}
	local had = ns.db.recipes[name]
	if had and had.build == build and had.rank == base.skillLevel then return end
	local out = Recipes(base)
	if #out == 0 then return end
	out.build = build
	ns.db.recipes[name] = out
	return true
end
ns:On("TRADE_SKILL_LIST_UPDATE", function() ns.After(1.2, function() ns.Safe(Tour.Recipes) end) end)

------------------------------------------------------------------------
-- The round
------------------------------------------------------------------------
-- A gold run, a gathering loop or the planner started just for the picture, and everything put back after.
-- Does the game have everything Marching Orders asks for?
-- A function or picture that isn't there never shows: everything has a spare way, and the spare way hides it.
-- needs: written by tools/needs.py
local NEEDS = {
	calls =
		"AcceptQuest AuraUtil BuyMerchantItem BuyTrainerService C_AddOns.GetAddOnMetadata C_AddOns.IsAddOnLoaded C_ChatInfo.InChatMessagingLockdown "
		.. "C_ChatInfo.RegisterAddonMessagePrefix C_ChatInfo.SendAddonMessage C_ClassTalents.GetActiveConfigID C_ClassTalents.GetHasStarterBuild "
		.. "C_Container.GetContainerItemID C_Container.GetContainerItemInfo C_Container.GetContainerItemLink C_Container.GetContainerItemQuestInfo "
		.. "C_Container.GetContainerNumFreeSlots C_Container.GetContainerNumSlots C_Container.GetItemCooldown C_Container.UseContainerItem "
		.. "C_CurrencyInfo.GetCoinTextureString C_CVar.GetCVar C_DamageMeter.GetCombatSessionFromID C_DamageMeter.GetCombatSessionSourceFromID "
		.. "C_DeathInfo.GetCorpseMapPosition C_DeathRecap.GetRecapEvents C_DeathRecap.GetRecapMaxHealth C_EncounterJournal.GetLootInfoByIndex "
		.. "C_GossipInfo.GetActiveQuests C_GossipInfo.GetAvailableQuests C_GossipInfo.GetOptions C_GossipInfo.SelectActiveQuest C_GossipInfo.SelectAvailableQuest "
		.. "C_GossipInfo.SelectOption C_GossipInfo.SelectOptionByIndex C_Item.EquipItemByName C_Item.GetItemCooldown C_Item.GetItemCount C_Item.GetItemIconByID "
		.. "C_Item.GetItemInfo C_Item.GetItemInfoInstant C_Item.GetItemNameByID C_Item.GetItemSpell C_Item.GetItemStats C_Item.IsItemDataCachedByID "
		.. "C_Item.RequestLoadItemDataByID C_LFGList.GetActivityInfoTable C_LFGList.GetAvailableActivities C_LFGList.GetAvailableCategories "
		.. "C_MajorFactions.GetCurrentRenownLevel C_Map.CanSetUserWaypointOnMap C_Map.ClearUserWaypoint C_Map.GetBestMapForUnit C_Map.GetMapArtLayers "
		.. "C_Map.GetMapArtLayerTextures C_Map.GetMapInfo C_Map.GetMapPosFromWorldPos C_Map.GetPlayerMapPosition C_Map.GetWorldPosFromMapPos C_Map.HasUserWaypoint "
		.. "C_Map.SetUserWaypoint C_MapExplorationInfo.GetExploredAreaIDsAtPosition C_MapExplorationInfo.GetExploredMapTextures C_MerchantFrame.GetItemInfo "
		.. "C_MerchantFrame.IsSellAllJunkEnabled C_MerchantFrame.SellAllJunkItems C_PetInfo.CanPetEatItem C_PetInfo.GetPetFoodTypes C_PetInfo.GetPetHappiness "
		.. "C_PlayerInfo.CanUseItem C_QuestLog.GetAllCompletedQuestIDs C_QuestLog.GetInfo C_QuestLog.GetLogIndexForQuestID C_QuestLog.GetNextWaypoint "
		.. "C_QuestLog.GetNumQuestLogEntries C_QuestLog.GetQuestObjectives C_QuestLog.GetQuestsOnMap C_QuestLog.GetQuestTagInfo C_QuestLog.GetSuggestedGroupSize "
		.. "C_QuestLog.GetTitleForQuestID C_QuestLog.IsComplete C_QuestLog.IsOnQuest C_QuestLog.IsPushableQuest C_QuestLog.IsQuestFlaggedCompleted "
		.. "C_QuestLog.IsUnitOnQuest C_QuestLog.SetSelectedQuest C_Reputation.GetFactionDataByID C_Secrets.ShouldAurasBeSecret C_SkillInfo.GetSkillLineInfoByID "
		.. "C_Spell.GetSpellCooldown C_Spell.GetSpellInfo C_Spell.GetSpellLevelLearned C_Spell.GetSpellName C_Spell.GetSpellTexture "
		.. "C_SpellBook.GetNumSpellBookSkillLines C_SpellBook.GetSpellBookItemInfo C_SpellBook.GetSpellBookItemName C_SpellBook.GetSpellBookSkillLineInfo "
		.. "C_SpellBook.HasPetSpells C_SpellBook.IsSpellInSpellBook C_SpellBook.IsSpellKnown C_TaxiMap.GetAllTaxiNodes C_Texture.GetAtlasInfo C_Timer.After "
		.. "C_Timer.NewTicker C_TooltipInfo.GetHyperlink C_TooltipInfo.GetQuestPartyProgress C_TooltipInfo.GetSpellByID C_TooltipInfo.GetTraitEntry "
		.. "C_TooltipInfo.GetUnit C_TradeSkillUI.GetAllRecipeIDs C_TradeSkillUI.GetBaseProfessionInfo C_TradeSkillUI.GetRecipeInfo "
		.. "C_TradeSkillUI.GetRecipeSchematic C_Traits.GetConfigIDBySystemID C_Traits.GetConfigIDByTreeID C_Traits.GetConfigInfo C_Traits.GetConfigsByType "
		.. "C_Traits.GetDefinitionInfo C_Traits.GetEntryInfo C_Traits.GetNodeInfo C_Traits.GetTraitDescription C_Traits.GetTreeCurrencyInfo C_Traits.GetTreeNodes "
		.. "C_UnitAuras.GetAuraDataByIndex C_UnitAuras.GetAuraDataBySpellName CanMerchantRepair ChatFontNormal ChatFrame_OpenChat ChatFrameUtil CLASS_ICON_TCOORDS "
		.. "ClearCursor CompleteQuest Constants CreateColor CreateFrame CreateMacro CreateVector2D date debugprofilestop debugstack DEFAULT_CHAT_FRAME "
		.. "DeleteCursorItem Dismount EditMacro EJ_GetCurrentTier EJ_GetEncounterInfoByIndex EJ_GetInstanceByIndex EJ_GetNumLoot EJ_GetNumTiers EJ_GetTierInfo "
		.. "EJ_SelectInstance EJ_SelectTier Enum GameRulesUtil GameTooltip GetActionInfo GetActionText GetActiveQuestID GetActiveTitle GetAvailableQuestInfo "
		.. "GetBindingKey GetBindingText GetBindLocation GetBuildInfo GetChannelList GetCursorInfo GetCursorPosition GetCVar GetFileIDFromPath "
		.. "GetInventoryItemCount GetInventoryItemDurability GetInventoryItemID GetInventoryItemLink GetInventorySlotInfo GetLocale GetLootSourceInfo "
		.. "GetMacroIndexByName GetMacroInfo GetMerchantItemID GetMerchantItemMaxStack GetMerchantNumItems GetMoney GetNumActiveQuests GetNumAvailableQuests "
		.. "GetNumGroupMembers GetNumLootItems GetNumMacros GetNumQuestChoices GetNumQuestLogChoices GetNumQuestLogRewards GetNumTrainerServices GetPetExperience "
		.. "GetPlayerFacing GetProfessionInfo GetProfessions GetQuestID GetQuestItemInfo GetQuestItemLink GetQuestLogChoiceInfo GetQuestLogItemLink "
		.. "GetQuestLogRewardInfo GetQuestLogRewardXP GetQuestLogSpecialItemInfo GetQuestMoneyToGet GetQuestReward GetRaidTargetIndex GetRealmName GetRealZoneText "
		.. "GetRepairAllCost GetServerTime GetSpecializationInfoForClassID GetTaxiMapID GetTime GetTrainerServiceInfo GetUnitSpeed GetWeaponEnchantInfo "
		.. "GetXPExhaustion HasAction hooksecurefunc InCombatLockdown INVSLOT_RANGED IsIndoors IsInGroup IsInInstance IsInRaid IsMounted IsMouseButtonDown "
		.. "IsPlayerSpell IsQuestCompletable IsResting issecretvalue IsShiftKeyDown IsSpellKnown IsSwimming IsTradeskillTrainer ItemRefTooltip LowHealthFrame "
		.. "MenuUtil MerchantFrame Minimap NUM_BAG_SLOTS NumTaxiNodes ObjectiveTrackerFrame PickupMacro PlaceAction PlaySound QuestInfoRewardsFrame "
		.. "QuestLogPushQuest QuestMapFrame_OpenToQuestDetails RAID_CLASS_COLORS RaidNotice_AddMessage RaidWarningFrame ReloadUI RepairAllItems Screenshot "
		.. "SelectActiveQuest SelectAvailableQuest ShowMacroFrame SlashCmdList SOUNDKIT SPELL_FAILED_TARGET_UNSKINNABLE SPELL_REAGENTS StaticPopup_Hide "
		.. "StaticPopup_Visible strsplit TakeTaxiNode TaxiNodeCost TaxiNodeGetType TaxiNodeName time tinsert TooltipDataProcessor TooltipUtil UIErrorsFrame "
		.. "UiMapPoint UIParent UISpecialFrames UNIT_SKINNABLE_LEATHER UnitAffectingCombat UnitCanAttack UnitClass UnitClassification UnitCreatureFamily "
		.. "UnitDistanceSquared UnitExists UnitFactionGroup UnitFullName UnitGroupRolesAssigned UnitGUID UnitHealth UnitHealthMax UnitIsConnected UnitIsDead "
		.. "UnitIsDeadOrGhost UnitIsFeignDeath UnitIsGhost UnitIsPlayer UnitLevel UnitName UnitOnTaxi UnitPosition UnitPower UnitPowerMax UnitPowerType UnitRace "
		.. "UnitSex UnitXP UnitXPMax wipe WorldMapFrame WOW_PROJECT_ID ",
	art =
		"common-icon-forwardarrow crosshair_attack_64 crosshair_buy_64 crosshair_directions_64 crosshair_driver_64 crosshair_innkeeper_64 crosshair_lock_64 "
		.. "crosshair_lootall_64 crosshair_missions_64 crosshair_pickup_64 crosshair_quest_64 crosshair_questinteract_64 crosshair_questturnin_64 "
		.. "crosshair_repairnpc_64 crosshair_speak_64 crosshair_stablemaster_64 crosshair_taxi_64 crosshair_trainer_64 Professions-Slot-Frame questlog-frame "
		.. "questlog-icon-setting QuestLog-main-background RedButton-Exit RedButton-MiniCondense UI-Legacy-Tree-Adventure ui-questtracker-tracker-check ",
	files =
		"Buttons/UI-ActionButton-Border Buttons/UI-CheckBox-Check Buttons/UI-CheckBox-Up Buttons/UI-MinusButton-Up Buttons/UI-OptionsButton "
		.. "Buttons/UI-SpellbookIcon-NextPage-Up Buttons/UI-StopButton Buttons/WHITE8x8 CharacterFrame/TempPortraitAlphaMask ChatFrame/UI-ChatIM-SizeGrabber-Down "
		.. "ChatFrame/UI-ChatIM-SizeGrabber-Highlight ChatFrame/UI-ChatIM-SizeGrabber-Up COMMON/Indicator-Gray COMMON/Indicator-Green COMMON/Indicator-Red "
		.. "DialogFrame/UI-DialogBox-Background-Dark DialogFrame/UI-DialogBox-Border FrameGeneral/UI-Background-Rock "
		.. "Glues/CharacterCreate/UI-CharacterCreate-Classes GossipFrame/ActiveQuestIcon GossipFrame/AvailableQuestIcon GossipFrame/GossipGossipIcon "
		.. "GossipFrame/TaxiGossipIcon Icons/Ability_Creature_Cursed_02 Icons/Ability_DualWield Icons/Ability_Hunter_BeastCall Icons/Ability_Hunter_BeastTaming "
		.. "Icons/Ability_Hunter_BeastTraining Icons/Ability_Hunter_EagleEye Icons/Ability_Hunter_SwiftStrike Icons/Ability_MeleeDamage "
		.. "Icons/Ability_Mount_Gryphon_01 Icons/Ability_Mount_JungleTiger Icons/Ability_Mount_RidingHorse Icons/Ability_Mount_WhiteTiger "
		.. "Icons/Ability_Rogue_Sprint Icons/Creatureportrait_Darkshoreboat Icons/INV_Ammo_Arrow_02 Icons/INV_Box_02 Icons/INV_Crate_01 Icons/INV_Drink_18 "
		.. "Icons/INV_Letter_15 Icons/INV_Misc_ArmorKit_17 Icons/INV_Misc_Bag_08 Icons/INV_Misc_Bag_10 Icons/INV_Misc_Bag_CenarionHerbBag "
		.. "Icons/INV_Misc_Bandage_08 Icons/INV_Misc_Bandage_12 Icons/INV_Misc_Bomb_05 Icons/INV_Misc_Bone_HumanSkull_01 Icons/INV_Misc_Book_06 "
		.. "Icons/INV_Misc_Book_09 Icons/INV_Misc_Book_11 Icons/INV_Misc_Coin_01 Icons/INV_Misc_Coin_02 Icons/INV_Misc_Dust_01 Icons/INV_Misc_Food_33 "
		.. "Icons/INV_Misc_Gear_01 Icons/INV_Misc_Gem_Amethyst_02 Icons/INV_Misc_Gem_Ruby_01 Icons/INV_Misc_GroupLooking Icons/INV_Misc_GroupNeedMore "
		.. "Icons/INV_Misc_Key_03 Icons/INV_Misc_Map_01 Icons/INV_Misc_Note_01 Icons/INV_Misc_Note_02 Icons/INV_Misc_Pelt_Wolf_01 Icons/INV_Misc_PocketWatch_01 "
		.. "Icons/INV_Misc_QuestionMark Icons/INV_Misc_Rune_01 Icons/INV_Misc_Spyglass_03 Icons/INV_Potion_54 Icons/INV_Potion_76 Icons/INV_Scroll_03 "
		.. "Icons/INV_Stone_04 Icons/INV_Sword_04 Icons/Spell_Arcane_PortalStormWind Icons/Spell_Holy_GuardianSpirit Icons/Spell_Holy_HolySmite "
		.. "Icons/Spell_Holy_Resurrection Icons/Spell_Holy_SurgeOfLight Icons/Spell_Nature_Sleep Icons/Spell_Shadow_SoulGem Icons/Spell_Shadow_SummonFelHunter "
		.. "Icons/Trade_Engraving Icons/Trade_Tailoring Minimap/MiniMap-TrackingBorder Minimap/MinimapArrow Minimap/Tracking/Class Minimap/Tracking/FlightMaster "
		.. "Minimap/Tracking/Innkeeper Minimap/Tracking/Mailbox Minimap/Tracking/Profession Minimap/Tracking/StableMaster Minimap/UI-Minimap-Background "
		.. "Minimap/UI-Minimap-ZoomButton-Highlight RaidFrame/ReadyCheck-NotReady RaidFrame/ReadyCheck-Ready RaidFrame/ReadyCheck-Waiting "
		.. "TargetingFrame/UI-StatusBar TargetingFrame/UI-TargetingFrame-Skull Tooltips/UI-Tooltip-Background Tooltips/UI-Tooltip-Border WorldMap/Gear_64 ",
}
-- end of needs
function Tour.Lacks()
	local out, n = {}, 0
	local function Look(kind, there) for name in NEEDS[kind]:gmatch("%S+") do n = n + 1 if not there(name) then out[#out + 1] = kind .. " " .. name end end end
	Look("calls", function(path)
		local at = _G
		for part in path:gmatch("[^%.]+") do at = type(at) == "table" and at[part] or nil end
		return at ~= nil
	end)
	if C_Texture and C_Texture.GetAtlasInfo then Look("art", ns.Kit.HasAtlas) end
	if GetFileIDFromPath then
		Look("files", function(path)
			local ok, id = pcall(GetFileIDFromPath, "Interface/" .. path)
			return ok and id and id ~= 0
		end)
	end
	return out, n
end

-- The quest box in every shape, and as it looks in the air and on the way back to your body.
local shape
local function Box(fn)
	return function()
		if not shape then shape = { ns.db.trackerW, ns.db.trackerH, ns.db.trackerFold, ns.Flight.Air, ns.Waypoint.Corpse } end
		fn()
		ns.Tracker.Refresh()
	end
end
local function BoxBack()
	if not shape then return end
	ns.db.trackerW, ns.db.trackerH, ns.db.trackerFold, ns.Flight.Air, ns.Waypoint.Corpse = shape[1], shape[2], shape[3], shape[4], shape[5]
	shape = nil
	ns.Tracker.Roll(0)
	ns.Tracker.Refresh()
end

local borrowed, planner, spot
local function Borrow(entry)
	if not borrowed then borrowed = { gold = ns.char.gold } end
	ns.Gold.Start(entry)
end
local function GiveBack()
	if not borrowed then return end
	ns.Gold.Stop(true)
	ns.char.gold = borrowed.gold
	borrowed = nil
	ns.Tracker.Refresh()
end

-- { name, show, hide, ready, limit, silent } in order: what's waited for before the picture, and for how long at most.
function Tour.Stops()
	local J = ns.Journal
	local stops = {}
	local function Add(name, show, hide, ready, limit, silent) stops[#stops + 1] = { name = name, show = show, hide = hide, ready = ready, limit = limit, silent = silent } end
	local function Planned()
		local p, why, building = ns.Loop.Plan()
		return (p or why) and not building
	end
	local function Lower(key)
		if J.Current() ~= key then J.Open(key) end
		J.ScrollTo(1)
	end
	local quests = false
	for _, tab in ipairs(J.Tabs()) do quests = quests or tab.key == "quests" end
	if quests then
		Add("quests", function() J.Open("quests") end, nil, Planned, 25)
		if not ns.Loop.On() then Add("quests, started", function() planner = true ns.Loop.Start() J.Open("quests") end, nil, Planned, 25) end
		Add("quests, switched up", function() J.SwitchItUp(true) J.Open("quests") end)
		Add("quests, switched up (lower half)", function() Lower("quests") end, function() J.SwitchItUp(false) end)
		if ns.Cleanup.Count() > 0 then
			Add("clean up", function() J.Open("cleanup") end, nil, function() return ns.Cleanup.CanGo() end, 20)
			Add("clean up (lower half)", function() Lower("cleanup") end)
		end
	end
	for _, tab in ipairs(J.Tabs()) do
		if tab.key ~= "quests" then
			Add(tab.key, function() J.Open(tab.key) end)
			Add(tab.key .. " (lower half)", function() Lower(tab.key) end)
		end
	end
	Add("what to press in a dungeon", function() J.Press("dungeon") end)
	Add("what to press on a boss", function() J.Press("raid") end)
	if quests then
		Add("quest box", function() J.Close() end)
		Add("quest box, further down", Box(function() ns.Tracker.Roll(260) end))
		Add("quest box, what you did", Box(function() ns.Tracker.Roll(-120) end), BoxBack)
		Add("quest box, stretched", Box(function() ns.db.trackerW, ns.db.trackerH, ns.db.trackerFold = 470, 420, nil end), BoxBack)
		Add("quest box, folded", Box(function() ns.db.trackerFold = true end), BoxBack)
		Add("in the air", Box(function() ns.Flight.Air = function() return "Stormwind", 154 end end), BoxBack)
		Add("back to your body", Box(function()
			local m, x, y = ns.GetPlayerMapPos()
			ns.Waypoint.Corpse = function() return m and x and { mapID = m, x = math.min(0.98, x + 0.03), y = y, label = "Back to your body", corpse = true } or nil end
		end), BoxBack)
	end
	if ns.Gold.On() then
		Add("your gold run's box", function() J.Close() end)
	else
		local camp, loop = ns.Gold.List()[1], ns.Gold.BestLoop("Mining", 150)
		if camp then
			Add("gold run", function() Borrow(camp) J.Open("gold") end)
			Add("gold run's box", function() J.Close() end, GiveBack)
		end
		if loop then
			Add("gathering loop", function() Borrow(loop) J.Open("gold") end)
			Add("gathering loop's box", function() J.Close() end, GiveBack)
		end
	end
	if not ns.Gold.On() and ns.Climb.Mine("Skinning") then
		local p = ns.Climb.Mine("Skinning")
		local camp = ns.Climb.List("Skinning", p.rank, 300)[1]
		if camp then
			Add("skinning run", function() Borrow(camp) J.Open("professions") end)
			Add("skinning run's box", function() J.Close() end, GiveBack)
		end
	end
	for i, p in ipairs((ns.Professions.List())) do if i <= 4 then Add("level " .. p.name:lower(), function() J.OpenLevel(p.name) end) end end
	Add("report", function() SlashCmdList.MARCHINGORDERS("flights") end, function() J.Close() end)
	Add("pop-up card", function()
		ns.Toast.Show({ title = "Grab this flight path: Booty Bay", text = "Gyll is 240 yd away, about 40 seconds. Talk to them once and you can fly here from now on. Click for the arrow.",
			icon = "Interface\\Icons\\Ability_Mount_Gryphon_01", hold = 4, sound = false })
	end, function() ns.Toast.Clear() end)
	Add("level card", function() ns.LevelUp.Show(true) end, function() ns.LevelUp.Hide() end)
	Add("bar and its tooltip", function() ns.Bar.ShowTip() end, function() GameTooltip:Hide() end)
	Add("talent trees", function() ns.TreeScan.Run() end, nil, function() return ns.db.trees and ns.db.trees.done end, 25, true)
	return stops
end

function Tour.Start()
	if running then return end
	local function Fighting() return InCombatLockdown and InCombatLockdown() end
	if Fighting() then
		ns.Notify("Not in a fight", "Click again when it's over.", "Interface\\Icons\\INV_Misc_Spyglass_03")
		return
	end
	running = true
	ns.Toast.Clear()
	Tour.shots, Tour.odd = {}, {}
	spot = ns.char.manualWaypoint
	ns.Safe(Probe)
	ns.Safe(ns.TreeScan.Run)
	local stops = Tour.Stops()
	local was = ns.Journal.IsShown() and ns.Journal.Current() or nil
	local i = 0
	local function Done(cut)
		running = false
		GiveBack()
		BoxBack()
		if planner then planner = nil ns.Loop.Stop(true) end
		if spot then ns.Waypoint.SetManual(spot.mapID, spot.x, spot.y, spot.label, spot.radius, spot.near) end
		local odd = {}
		for n, line in ipairs(Tour.odd) do odd[n] = line end
		ns.char.tour = { at = time(), version = ns.version, shots = Tour.shots, odd = odd, stopped = cut and "a fight" or nil }
		local ok, lacks, n = pcall(Tour.Lacks)
		ns.char.tour.lacks, ns.char.tour.looked = ok and lacks or { "the look itself failed: " .. tostring(U.SafeString(lacks) or "?") }, ok and n or 0
		-- does "where you've been" say the same as the flight master's map? (Core/Flight.lua goes by it for somebody new)
		local been = {}
		for _, m in ipairs(ns.FlightMasters or {}) do
			if not m[6] or m[6] == UnitFactionGroup("player") then been[#been + 1] = m[4] .. (ns.Flight.Been(m) and " been" or " no") .. (ns.Flight.Sure(m[4]) and " has" or "") end
		end
		ns.char.tour.been = table.concat(been, ", ")
		-- your quest log with the clean-up's word on each, and the quest items in your bags: to go over the reasons later
		local ok_, log = pcall(ns.Cleanup.Notes)
		ns.char.tour.log = ok_ and log or { "the look itself failed: " .. tostring(U.SafeString(log) or "?") }
		if was then ns.Journal.Open(was) else ns.Journal.Close() end
		if cut then
			ns.Notify("The test stopped: a fight", "Start it again from the minimap menu: Take pictures for Claude.", "Interface\\Icons\\INV_Misc_Spyglass_03")
			return
		end
		ns.db.tourVersion = ns.version
		ns.Toast.Show({ title = "Test done: " .. #Tour.shots .. " pictures", text = "Click here to save it for Claude. The screen reloads for a few seconds, then play on or quit.",
			icon = "Interface\\Icons\\INV_Misc_Spyglass_03", hold = 900, onClick = function() ReloadUI() end })
	end
	local function Next()
		i = i + 1
		local stop = stops[i]
		if not stop or Fighting() then return Done(stop ~= nil) end
		local clock = debugprofilestop and debugprofilestop() or nil
		ns.Safe(stop.show)
		local ms = clock and math.floor((debugprofilestop() - clock) * 10 + 0.5) / 10 or nil
		local waited = 0
		local function Shot()
			if not stop.silent then ns.Safe(Shoot, stop.name, ms, waited > 0 and waited or nil) end
			C_Timer.After(AFTER, function()
				if stop.hide then ns.Safe(stop.hide) end
				Next()
			end)
		end
		local function Wait()
			local ok, ready = true, true
			if stop.ready then ok, ready = ns.Safe(stop.ready) end
			if not ok or ready or waited >= (stop.limit or 10) then return C_Timer.After(SETTLE, Shot) end
			waited = waited + 0.5
			C_Timer.After(0.5, Wait)
		end
		Wait()
	end
	Next()
end

function Tour.Running() return running or false end

-- After an update, whoever has taken pictures before gets asked once per login: one click does it all.
function Tour.Offer()
	if running or not (ns.char and ns.char.tour) or ns.db.tourVersion == ns.version then return end
	ns.Toast.Show({ title = "Test run for Claude", text = "Click here, then hands off for about a minute. Marching Orders checks and photographs every page by itself.",
		icon = "Interface\\Icons\\INV_Misc_Spyglass_03", hold = 900, onClick = Tour.Start })
	return true
end
ns:On("MarchingOrders_Ready", function() ns.After(10, function() ns.Safe(Tour.Offer) end) end)

------------------------------------------------------------------------
------------------------------------------------------------------------
local EACH = 2

function Tour.Tester() return ns.db.tourVersion ~= nil or (ns.char ~= nil and ns.char.tour ~= nil) end

function Tour.Moment(name, delay, still)
	if running or not Tour.Tester() or ns.db.options.fieldPictures == false then return end
	local m = ns.db.moments
	if not (m and m.version == ns.version) then
		m = { version = ns.version, n = {}, list = {}, odd = {} }
		ns.db.moments = m
	end
	if (m.n[name] or 0) >= EACH then return end
	m.n[name] = (m.n[name] or 0) + 1
	ns.After(delay or 1, function()
		if still and not still() then m.n[name] = m.n[name] - 1 return end
		-- where the arrow points right now, next to what the planner wants
		local yards, how, target = ns.Waypoint.Compute()
		local p = ns.Loop.On() and ns.Loop.Plan()
		m.list[#m.list + 1] = { name = name, t = time(), who = U.SafeString(UnitName("player")), map = (ns.GetPlayerMapPos()), arrow = target and string.format("%s: %s", target.label or "?", yards and math.floor(yards) .. " yd" or tostring(how)) or nil,
			stop = p and p.stops[1] and ns.Loop.Describe(p.stops[1]) or nil }
		for _, root in pairs({ ns.Tracker.Frame(), MarchingOrdersToasts }) do
			local ok, odd = pcall(Tour.Look, root)
			for _, line in ipairs(ok and odd or {}) do if #m.odd < 40 then m.odd[#m.odd + 1] = name .. ": " .. line end end
		end
		if Screenshot then pcall(Screenshot) end
	end)
end

do
	local function Shown(frame) return function() return frame:IsShown() end end
	local function Planner(name, delay, still) return function() if ns.Loop.On() or ns.Gold.On() then Tour.Moment(name, delay, still) end end end
	local function Fighting() return InCombatLockdown and InCombatLockdown() end
	ns:On("QUEST_DETAIL", function() Tour.Moment("a quest offered", 0.8) end)
	ns:On("QUEST_ACCEPTED", Planner("picked one up", 1.2))
	ns:On("QUEST_COMPLETE", function() if (tonumber(GetNumQuestChoices and GetNumQuestChoices()) or 0) >= 2 then Tour.Moment("choosing a reward", 0.9) end end)
	ns:On("QUEST_TURNED_IN", Planner("handed one in", 1.5))
	ns:On("PLAYER_REGEN_DISABLED", Planner("in a fight", 3, Fighting))
	ns:On("PLAYER_REGEN_ENABLED", Planner("after a fight", 1.6))
	ns:On("ZONE_CHANGED_NEW_AREA", Planner("a new zone", 6))
	ns:On("PLAYER_LEVEL_UP", function() Tour.Moment("a new level", 3) end)
	ns:On("PLAYER_DEAD", function() Tour.Moment("a death", 3) end)
	ns:On("TRADE_SKILL_SHOW", function() Tour.Moment("a crafting window", 3) end)
	ns:On("TAXIMAP_OPENED", function() Tour.Moment("a flight map", 0.8) end)
	ns:On("MERCHANT_SHOW", function() Tour.Moment("a vendor", 1.2) end)
	local last
	ns:On("MarchingOrders_Loop", function()
		local p = ns.Loop.On() and ns.Loop.Plan()
		local s = p and p.stops[1]
		if s and last and s ~= last then Tour.Moment("the next stop", 1) end
		last = s or last
	end)
	ns:On("MarchingOrders_Ready", function()
		if WorldMapFrame and WorldMapFrame.HookScript then WorldMapFrame:HookScript("OnShow", ns.Protect(function(self) Tour.Moment("the world map", 1, Shown(self)) end)) end
	end)
end
