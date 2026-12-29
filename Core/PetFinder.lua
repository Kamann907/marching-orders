-- Pet finder for hunters
-- . The best-known tames on Forever, which
-- you can tame now (you can't tame above your own level), which come later, and where: Broken
-- Tooth's spawn spots, the Stranglethorn tigers, and the steps for Ta'shkal, Forever's secret green
-- tiger. Menu > Check > Best pets to tame; the arrow goes to the best one you can tame now.
-- The list is in Data/PetFinds.lua.
local _, ns = ...
local F = {}
ns.PetFinder = F

local function IsHunter()
	return select(2, UnitClass("player")) == "HUNTER"
end

local function KalimdorMap(m)
	return m and ((m >= 1411 and m <= 1414) or (m >= 1438 and m <= 1452) or m == 1454 or m == 1456 or m == 1457) or false
end

local function Pos(x, y)
	return string.format("(%.1f, %.1f)", x * 100, y * 100)
end

local function Entry(e, i)
	return { order = i, name = e[1], family = e[2], level = e[3], levelMax = e[4], mapID = e[5], zone = e[6] or ns.MapName(e[5]), look = e[7], why = e[8],
		spots = e[9], camp = e.camp, rare = e.rare, tiger = e.tiger, secret = e.secret, where = e.where, how = e.how,
		npc = ns.PetModels and ns.PetModels[e[1]] }
end

local function All()
	local out = {}
	for i, e in ipairs(ns.PetFinds or {}) do out[#out + 1] = Entry(e, i) end
	return out
end
F.All = All

-- Worth showing now: in reach, and not so far below you that it's a step back. Broken Tooth and
-- the secret cat stay worth it at any level above theirs.
local function Worth(p, level)
	if p.level > level then return false end
	return p.secret or p.name == "Broken Tooth" or p.level >= level - 6
end

-- { now = { ... }, later = { ... } }, both by level; at the same level, the data's order (best first).
function F.Lists(level)
	level = level or ns.PlayerLevel()
	local now, later = {}, {}
	for _, p in ipairs(All()) do
		if Worth(p, level) then now[#now + 1] = p elseif p.level > level then later[#later + 1] = p end
	end
	local function ByLevel(a, b)
		if a.level ~= b.level then return a.level < b.level end
		return a.order < b.order
	end
	table.sort(now, function(a, b) -- (the one nearest your level first)
		if a.level ~= b.level then return a.level > b.level end
		return a.order < b.order
	end)
	table.sort(later, ByLevel)
	return { now = now, later = later }
end

local function LevelText(p)
	return p.levelMax and p.levelMax ~= p.level and string.format("%d-%d", p.level, p.levelMax) or tostring(p.level)
end

-- "Broken Tooth (rare cat, level 37), Badlands"
local function Head(p)
	return string.format("%s (%s%s, level %s), %s", p.name, p.rare and "rare " or "", p.family:lower(), LevelText(p), p.zone)
end

-- Where it is: its spots, or the words for it.
local function WhereText(p)
	if p.spots and #p.spots > 1 then
		local parts = {}
		for _, s in ipairs(p.spots) do parts[#parts + 1] = (s[3] and (s[3] .. " ") or "") .. Pos(s[1], s[2]) end
		return "It spawns at " .. table.concat(parts, ", ", 1, #parts - 1) .. " or " .. parts[#parts] .. "."
	elseif p.spots and p.spots[1] then
		local s = p.spots[1]
		return "It's at " .. (s[3] and (s[3] .. " ") or "") .. Pos(s[1], s[2]) .. "."
	elseif p.where then
		return p.where
	end
	return nil
end

-- The full lines for one pet.
function F.Lines(p, detail)
	local first = Head(p) .. ": " .. p.why .. "."
	if p.look then first = first .. " Looks: " .. p.look .. "." end
	local out = { first }
	local where = WhereText(p)
	if where then out[#out + 1] = "   " .. where end
	if detail and p.how then
		for _, step in ipairs(p.how) do out[#out + 1] = "   " .. step end
	end
	return out
end

function F.Report()
	if not IsHunter() then
		ns.Print("The pet finder is for hunters.")
		return
	end
	local level = ns.PlayerLevel()
	local lists = F.Lists(level)
	ns.Print("Best pets to tame (you can't tame a beast above your level, %d):", level)
	local function Say(text) ns.Line((text:gsub("^   ", ""))) end
	if #lists.now > 0 then
		Say("|cffffd100You can tame these now|r")
		for _, p in ipairs(lists.now) do for _, l in ipairs(F.Lines(p, true)) do Say("   " .. l) end end
	end
	if #lists.later > 0 then
		Say("|cffffd100Coming up|r")
		local shown = 0
		for _, p in ipairs(lists.later) do
			-- the next few, and the secret cat whatever its level
			if shown < 4 or p.secret then
				shown = shown + 1
				local lines = F.Lines(p, p.secret and p.level - level <= 3)
				lines[1] = "At " .. p.level .. ": " .. lines[1]
				for _, l in ipairs(lines) do Say("   " .. l) end
			end
		end
	end
	Say("|cffffd100Before you tame|r")
	Say("   Stable your pet first: you keep one out and two in the stable. Cats are the leveling pick from 30 on "
		.. "(fast attacks, Dash), and on Forever your pet uses your crit chance, so a fast attacker crits more often.")
	Say("   A new pet may know no attack: teach it Claw by taming a cat that knows it (Menu > Check > Pet skills to tame nearby, when there are some).")
end

-- The arrow: the pet you can tame now that's closest to your level (Broken Tooth at 37, Ta'shkal at
-- 58), with a known spot; your continent breaks ties. { mapID, x, y, label, name, zone } or nil.
function F.Target()
	if not IsHunter() then return nil end
	local here = ns.GetPlayerMapPos()
	local kal = KalimdorMap(here)
	local list = {}
	for _, p in ipairs(F.Lists().now) do
		if p.camp or p.spots then list[#list + 1] = p end
	end
	table.sort(list, function(a, b)
		if a.level ~= b.level then return a.level > b.level end
		local ah, bh = KalimdorMap(a.mapID) == kal, KalimdorMap(b.mapID) == kal
		if ah ~= bh then return ah end
		return a.order < b.order
	end)
	local p = list[1]
	if not p then return nil end
	local spot = p.camp or p.spots[1]
	return { mapID = p.mapID, x = spot[1], y = spot[2], name = p.name, zone = p.zone,
		label = string.format("%s (%s%s, level %s)", p.name, p.rare and "rare " or "", p.family:lower(), LevelText(p)) }
end

------------------------------------------------------------------------
-- Said once: entering a zone with one you can tame, and the level you can tame one
------------------------------------------------------------------------

local function CheckZone()
	if not (ns.char and IsHunter() and ns.db.options.supplyWarn ~= false) then return end
	if UnitOnTaxi and UnitOnTaxi("player") then return end -- not from the air
	local here = ns.GetPlayerMapPos()
	if not here then return end
	ns.char.petFindTold = ns.char.petFindTold or {}
	for _, p in ipairs(F.Lists().now) do
		if p.mapID == here and not ns.char.petFindTold[p.name] then
			ns.char.petFindTold[p.name] = true
			local where = WhereText(p)
			ns.Notify((Head(p):gsub(", [^,]+$", "")) .. " is in this zone", p.why:gsub("^%l", string.upper) .. "."
				.. (where and (" " .. where) or "") .. ((p.camp or p.spots) and " Click for the arrow." or ""),
				"Interface\\Icons\\" .. (p.tiger and "Ability_Mount_WhiteTiger" or "Ability_Hunter_BeastTaming"), "pets")
		end
	end
end
F.CheckZone = CheckZone

local function CheckLevel(level)
	if not (ns.char and IsHunter() and ns.db.options.supplyWarn ~= false) then return end
	local names = {}
	for _, p in ipairs(All()) do
		if p.level == level then names[#names + 1] = string.format("%s in %s", p.name, p.zone) end
	end
	if #names > 0 then
		ns.Notify("New pets to tame", string.format("At %d you can tame %s.", level, (table.concat(names, ", ", 1, #names)
			:gsub(", ([^,]+)$", " and %1"))), "Interface\\Icons\\Ability_Hunter_BeastTaming", "pets")
	end
end
F.CheckLevel = CheckLevel

ns:On("ZONE_CHANGED_NEW_AREA", function() ns.After(5, CheckZone) end)
ns:On("PLAYER_ENTERING_WORLD", function() ns.After(14, CheckZone) end)
ns:On("PLAYER_LEVEL_UP", function(level) ns.After(3, function() CheckLevel(tonumber(level) or ns.PlayerLevel()) end) end)
