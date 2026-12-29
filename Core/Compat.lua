-- Marching Orders: one-time notes about other addons doing the same job.
-- Enhance QoL and Questie can auto accept every quest, which overrides Marching Orders' route-only rule.
local _, ns = ...

local Compat = {}
ns.Compat = Compat

local function Loaded(name)
	local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
	return f and f(name) and true or false
end

-- Enhance QoL: the character's profile (keyed by GUID), else its global profile.
local function EnhanceQoLAutoQuest()
	local db = EnhanceQoLDB
	if not (Loaded("EnhanceQoL") and type(db) == "table" and type(db.profiles) == "table") then
		return false
	end
	local guid = UnitGUID and UnitGUID("player")
	local key = (guid and type(db.profileKeys) == "table" and db.profileKeys[guid]) or db.profileGlobal
	local p = key and db.profiles[key]
	return type(p) == "table" and p.autoChooseQuest == true
end

-- Questie (AceDB): "Name - Realm" picks the profile, "Default" otherwise.
local function QuestieAutoQuest()
	local db = QuestieConfig
	if not (Loaded("Questie") and type(db) == "table" and type(db.profiles) == "table") then
		return false
	end
	local name, realm = UnitName("player"), GetRealmName and GetRealmName()
	local keys = type(db.profileKeys) == "table" and db.profileKeys or {}
	-- AceDB uses "Name - Realm"; Questie on Forever saves "Name Realm".
	local key = (name and realm and (keys[name .. " - " .. realm] or keys[name .. " " .. realm])) or "Default"
	local p = db.profiles[key]
	if type(p) ~= "table" then
		return false
	end
	return (type(p.autoAccept) == "table" and p.autoAccept.enabled == true) or p.autocomplete == true
end

-- Names of loaded addons with their own auto quest switched on.
function Compat.AutoQuestClashes()
	local list = {}
	if EnhanceQoLAutoQuest() then
		list[#list + 1] = "Enhance QoL"
	end
	if QuestieAutoQuest() then
		list[#list + 1] = "Questie"
	end
	return list
end

-- RestedXP: when its guide addon is running, Marching Orders steps back to a helper. Two guides
-- pointing two ways and two addons grabbing the quest window is worse than either alone.
function Compat.RestedXP()
	return Loaded("RXPGuides")
end

function ns.HelperMode()
	return (ns.db and ns.db.options.helperMode ~= false and Compat.RestedXP()) and true or false
end

-- Is there no fixed list of steps to show? The planner is the guide, for everybody
-- . A list is only there when you load one, like your own recording.
function ns.NoRoute()
	return ns.HelperMode() or not ns.Route.Steps()
end

local HELPER_ON = "RestedXP is running, so Marching Orders leaves the quests to it and looks after the rest: training, repairs, your class, "
	.. "professions. Rather follow your own loop? Press Start on the Quests page (click the minimap button)."

-- Show or hide Marching Orders' guide parts to match helper mode. said = the player just flipped it.
function Compat.ApplyHelperMode(said)
	local on = ns.HelperMode()
	if said or ns.char.helperNoted ~= on then
		ns.char.helperNoted = on
		if on then
			ns.Print(HELPER_ON)
		elseif said then
			ns.Print("Helper mode %s.", Compat.RestedXP() and "off: Marching Orders guides again alongside RestedXP"
				or (ns.db.options.helperMode and "on, but RestedXP isn't running" or "off"))
		end
	end
	if not said then return end
	if on then
		ns.StepBox.Hide()
		ns.Arrow.Hide()
		if C_Map.ClearUserWaypoint and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then
			pcall(C_Map.ClearUserWaypoint)
		end
		-- A spot you asked for keeps its arrow and pin.
		ns.Arrow.FollowManual()
		ns.Waypoint.UpdateMapPin()
	else
		if ns.db.stepBox.shown and not ns.NoRoute() then ns.StepBox.SetShown(true) end
		if ns.NoRoute() then ns.Arrow.FollowManual() elseif ns.db.options.arrow then ns.Arrow.SetShown(true) end
		ns.Waypoint.UpdateMapPin()
	end
	if ns.Markers.Refresh then ns.Markers.Refresh() end
end

ns:On("MarchingOrders_Ready", function()
	Compat.ApplyHelperMode(false)
	if ns.HelperMode() then
		return -- RestedXP handles quests; no clash note needed
	end
	if not (ns.db and ns.db.options.autoQuest) then
		return
	end
	local list = Compat.AutoQuestClashes()
	local key = #list > 0 and table.concat(list, ", ") or nil
	if key == ns.char.autoQuestClash then
		return -- already told this character about this exact setup
	end
	ns.char.autoQuestClash = key
	if key then
		ns.Print("%s also auto accepts quests, including ones that aren't on your loop. "
			.. "Turn off auto quest in %s, or in Marching Orders (right-click the minimap button).",
			key, #list > 1 and "them" or "it")
	end
end)

-- Made for the English game so far: professions, inns and the target buttons go by their English names, so in another language they
-- quietly found nothing. Said once per language instead (quests and places go by their numbers and work everywhere).
ns:On("MarchingOrders_Ready", function()
	local locale = GetLocale and GetLocale()
	if type(locale) ~= "string" or locale == "enUS" or locale == "enGB" or not ns.db or ns.db.localeTold == locale then return end
	ns.db.localeTold = locale
	ns.After(8, function()
		ns.Print("Marching Orders is made for the English game so far. Your quest list and the arrow work in every language, with names in English. Professions, inns and the target buttons may not work yet. Other languages are on the way.")
	end)
end)
