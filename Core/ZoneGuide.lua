-- Marching Orders: everything it knows about one zone, as pins and facts for the Journal's Zone map: inns,
-- flight masters, trainers you can use, pets worth taming, pet skills, your quests, and where you died.
local _, ns = ...
local U = ns.Util

local Z = {}
ns.ZoneGuide = Z

-- The kinds of pin, in legend order: { key, label, icon }.
Z.KINDS = {
	{ "quest", "Your quests", "Interface\\GossipFrame\\ActiveQuestIcon" },
	{ "offer", "New quests", "Interface\\GossipFrame\\AvailableQuestIcon" },
	{ "inn", "Inns", "Interface\\Minimap\\Tracking\\Innkeeper" },
	{ "flight", "Flight paths", "Interface\\Minimap\\Tracking\\FlightMaster" },
	{ "trainer", "Trainers", "Interface\\Minimap\\Tracking\\Class" },
	{ "mail", "Mailboxes", "Interface\\Minimap\\Tracking\\Mailbox" },
	{ "stable", "Stables", "Interface\\Minimap\\Tracking\\StableMaster" },
	{ "start", "Drops that start a quest", "Interface\\Icons\\INV_Misc_Note_01" },
	{ "peril", "Too strong for you", "Interface\\Icons\\Ability_Creature_Cursed_02" },
	{ "grave", "Spirit healers", "Interface\\Icons\\Spell_Holy_GuardianSpirit" },
	{ "pet", "Pets", "Interface\\Icons\\Ability_Hunter_BeastTaming" },
	{ "death", "Deaths", "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
}
local ICON = {}
for _, k in ipairs(Z.KINDS) do ICON[k[1]] = k[3] end

local function Side()
	return UnitFactionGroup and UnitFactionGroup("player") == "Horde" and "H" or "A"
end

-- Every zone with a level range, easiest first: { mapID, name, low, high }.
function Z.Zones()
	local out = {}
	for id, r in pairs(ns.ZoneLevels or {}) do
		local name = ns.MapName(id)
		if name ~= "Unknown" then out[#out + 1] = { id, name, r[1], r[2] } end
	end
	table.sort(out, function(a, b)
		if a[3] ~= b[3] then return a[3] < b[3] end
		if a[4] ~= b[4] then return a[4] < b[4] end
		return a[2] < b[2]
	end)
	return out
end

-- Mailboxes and spirit healers would bury the rest: they show when you ask for them.
function Z.Shown(shown, kind)
	if shown[kind] == nil then return kind ~= "mail" and kind ~= "grave" end
	return shown[kind] ~= false
end

-- How a quest that isn't given by anybody starts.
function Z.StartLine(e)
	local from = e.who and e.who[1] and table.concat(e.who, ", ", 1, math.min(3, #e.who)) or nil
	if not e.item then return e.how or "It starts by itself." end
	return string.format("%s%s: use it and the quest is yours.", e.item, from and (" drops from " .. from) or "")
end

-- What to know about a zone, by kind, yours only: the ways in and out, what to mind, its rares, its tricks.
local NOTES = {
	{ "care", "Mind this", "Ability_Creature_Cursed_02" }, { "way", "Ways in and out", "Ability_Rogue_Sprint" },
	{ "tip", "Good to know", "INV_Misc_Book_09" }, { "rare", "Rares", "INV_Misc_Head_Dragon_01" },
}
function Z.Notes(mapID)
	local out, side = {}, Side()
	for _, k in ipairs(NOTES) do
		local lines = {}
		for _, n in ipairs(ns.ZoneNotes and ns.ZoneNotes[mapID] or {}) do
			if n[1] == k[1] and (n[2] == "" or n[2] == side) then lines[#lines + 1] = n[3] end
		end
		if #lines > 0 then out[#out + 1] = { icon = "Interface\\Icons\\" .. k[3], title = k[2], body = table.concat(lines, "\n"), kind = k[1] } end
	end
	return out
end

-- The nearest of a list ({ map, x, y, ... }) on this continent: the row and the yards.
function Z.Nearest(list, ok)
	local c, x, y = ns.MapToWorld(ns.GetPlayerMapPos())
	local best, bestD
	for _, r in ipairs(c and list or {}) do
		local rc, rx, ry = ns.MapToWorld(r[1], r[2], r[3])
		if rc == c and (not ok or ok(r)) then
			local d = U.Distance(x, y, rx, ry)
			if not bestD or d < bestD then best, bestD = r, d end
		end
	end
	return best, bestD
end
function Z.Mailbox() return Z.Nearest(ns.Mailboxes) end
function Z.Stable() local side = Side() return Z.Nearest(ns.Stables, function(r) return r[5]:find(side, 1, true) end) end

-- Pins for a zone: { kind, x, y, label, detail, icon, radius, gray, count }.
function Z.Pins(mapID)
	local pins = {}
	local side = Side()
	local function Add(kind, x, y, label, detail, more)
		if not (x and y and x > 0 and y > 0) then return end
		local p = more or {}
		p.kind, p.x, p.y, p.label, p.detail, p.icon = kind, x, y, label, detail, p.icon or ICON[kind]
		pins[#pins + 1] = p
	end
	for _, i in ipairs(ns.Inns or {}) do
		if i[1] == mapID and i[5]:find(side, 1, true) then Add("inn", i[2], i[3], i[4], "Set your hearth here, and log out here for rested XP.") end
	end
	local faction = side == "H" and "Horde" or "Alliance"
	for _, fm in ipairs(ns.FlightMasters or {}) do
		if fm[1] == mapID and (not fm[6] or fm[6] == faction) then
			local known, sure = ns.Flight.Knows(fm[4]), ns.Flight.Sure(fm[4])
			Add("flight", fm[2], fm[3], fm[4], fm[5] .. (sure and ". You know this one." or known and ". Probably yours: you've been here." or ". You don't have this one yet: talk to them once."), { gray = known and true or false })
		end
	end
	local class = select(2, UnitClass("player"))
	for _, t in ipairs(ns.Trainers or {}) do
		if t[1] == class and t[2] == mapID and t[6]:find(side, 1, true) then
			Add("trainer", t[3], t[4], t[5], (UnitClass("player")) .. " trainer.")
		elseif t[2] == mapID and t[6]:find(side, 1, true) and (t[1] == "PORTAL" and class == "MAGE" or t[1] == "DEMON" and class == "WARLOCK") then
			Add("trainer", t[3], t[4], t[5], t[1] == "PORTAL" and "Portal trainer: teleports and portals to this city." or "Demon trainer: your demon's grimoires.")
		end
	end
	for _, m in ipairs(ns.Mailboxes or {}) do if m[1] == mapID then Add("mail", m[2], m[3], "Mailbox", "Mail your materials to another character, and pick up what sold.") end end
	if class == "HUNTER" then
		for _, s in ipairs(ns.Stables or {}) do if s[1] == mapID and s[5]:find(side, 1, true) then Add("stable", s[2], s[3], s[4], "Stable master: swap pets, or leave one here before you tame another.") end end
	end
	for _, g in ipairs(ns.SpiritHealers or {}) do if g[1] == mapID then Add("grave", g[2], g[3], "Spirit healer", "Where you wake up when you die near here.") end end
	for id, e in pairs(ns.QuestStarts or {}) do
		local q = e.m == mapID and e.x and ns.Quests and ns.Quests.Get(id)
		if q and not ns.OnQuest(id) and ns.Quests.CanStart(id) then
			Add("start", e.x, e.y, q.name, Z.StartLine(e) .. string.format(" Level %d, %s XP.", q.level, U.Commas(ns.Quests.XP(id))), { radius = 40 })
		end
	end
	if ns.Perils and ns.Perils[mapID] and ns.Peril then
		for _, r in ipairs(ns.Perils[mapID]) do
			if r[6] ~= side and ns.Peril.Threat({ lv = r[4], rank = r[5] }) >= ns.Peril.TOOMUCH and r[5] > 0 then
				Add("peril", r[1], r[2], r[7], string.format("Level %d %s. Keep your distance.", r[4], r[5] == 3 and "boss" or "elite"), { gray = true })
			end
		end
	end
	if ns.ProfGuide and ns.Professions then
		local seen = {}
		for _, p in ipairs(ns.Professions.List()) do
			local r = ns.ProfGuide.NextRank(p)
			for _, t in ipairs(r and ns.ProfGuide.Trainers(p.name, r.rank) or {}) do
				if t[3] == mapID and not seen[t[1]] then
					seen[t[1]] = true
					Add("trainer", t[4], t[5], t[1], string.format("%s trainer: teaches %s (skill %d).", p.name, r.name, r.learnAt), { icon = "Interface\\Minimap\\Tracking\\Profession" })
				end
			end
		end
	end
	if class == "HUNTER" and ns.PetFinder then
		local level = ns.PlayerLevel()
		for _, p in ipairs(ns.PetFinder.All()) do
			if p.mapID == mapID then
				for _, s in ipairs(p.spots or {}) do
					Add("pet", s[1], s[2], p.name, string.format("%s, level %d%s. %s", p.family, p.level, p.level > level and " (above your level)" or "", (p.why:gsub("^%l", string.upper))) .. ".",
						{ radius = 40, gray = p.level > level, icon = p.tiger and "Interface\\Icons\\Ability_Mount_JungleTiger" or nil })
				end
			end
		end
		for _, t in ipairs(ns.Pet.SkillTips()) do
			if t.mapID == mapID and t.x then
				Add("pet", t.x, t.y, t.beast, string.format("Teaches your pet %s %d.", t.ability, t.rank), { radius = 40, icon = "Interface\\Icons\\Ability_Hunter_BeastCall" })
			end
		end
	end
	-- Deaths close together become one skull with a count.
	local graves = {}
	for _, d in ipairs(ns.char.deaths or {}) do
		if d.m == mapID and d.x and d.y and not d.inst then
			local spot
			for _, g in ipairs(graves) do if math.abs(g.x - d.x) < 0.015 and math.abs(g.y - d.y) < 0.015 then spot = g end end
			if spot then
				spot.n = spot.n + 1
				spot.by = ns.Deaths.Killer(d) or spot.by
			else
				graves[#graves + 1] = { x = d.x, y = d.y, n = 1, by = (ns.Deaths.Killer(d)), l = d.l }
			end
		end
	end
	for _, g in ipairs(graves) do
		Add("death", g.x, g.y, g.n > 1 and ("You died here " .. g.n .. " times") or "You died here",
			(g.by and ("To " .. g.by .. ". ") or "") .. "Marching Orders warns you when you walk back in.", { count = g.n > 1 and g.n or nil })
	end
	-- quests you could pick up here and that are worth it at your level, one pin per quest giver
	local givers = {}
	for _, q in ipairs(ns.Quests and ns.QuestLines and ns.Quests.OnMap(mapID) or {}) do
		local g = q.giver
		local key = (g.name or "") .. math.floor(g.x * 200) .. ":" .. math.floor(g.y * 200)
		local e = givers[key]
		if not e then
			e = { g = g, list = {} }
			givers[key], givers[#givers + 1] = e, e
		end
		e.list[#e.list + 1] = string.format("%s (level %d%s, %s XP)", q.name, q.level, q.dungeon and ", dungeon" or q.elite and ", elite" or "", U.Commas(ns.Quests.XP(q.id)))
	end
	for _, e in ipairs(givers) do
		Add("offer", e.g.x, e.g.y, e.g.name or "New quest", table.concat(e.list, "\n"), { count = #e.list > 1 and #e.list or nil })
	end
	if C_QuestLog and C_QuestLog.GetQuestsOnMap then
		local ok, quests = pcall(C_QuestLog.GetQuestsOnMap, mapID)
		for _, q in ipairs(ok and type(quests) == "table" and quests or {}) do
			if U.AreNumbers(q.questID, q.x, q.y) and ns.OnQuest(q.questID) then
				local ready = ns.QuestReady(q.questID)
				Add("quest", q.x, q.y, ns.QuestTitle(q.questID), ready and "Ready to turn in." or "Objectives here.",
					{ icon = ready and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\Icons\\Ability_DualWield" })
			end
		end
	end
	return pins
end

-- How a zone fits your level: text and "good", "low", "high" or "soon".
function Z.Fit(mapID)
	local r = ns.ZoneLevels and ns.ZoneLevels[mapID]
	if not r then return nil end
	local level = ns.PlayerLevel()
	if level < r[1] - 3 then return string.format("Too high for now: %d levels away", r[1] - level), "high" end
	if level < r[1] then return "Soon: the easy end is just above you", "soon" end
	if level > r[2] + 3 then return "Behind you: most of it is gray", "low" end
	if level > r[2] then return "Nearly done here", "low" end
	return "A good fit for your level", "good"
end

-- Cards under the map: dungeons, skinning, pets without a known spot.
function Z.Facts(mapID)
	local out = {}
	local name = ns.MapName(mapID)
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	for _, d in ipairs(ns.Dungeons or {}) do
		if (d[4]:find(name, 1, true) or name == "Stranglethorn Vale" and d[4]:find("Stranglethorn", 1, true)) and (not d[5] or d[5] == faction) then
			out[#out + 1] = { icon = "Interface\\Icons\\INV_Misc_Key_03", small = true, title = d[1], badge = string.format("%d-%d", d[2], d[3]),
				body = "Dungeon" .. (d[6] and ", new in Forever." or "."), art = ns.Road and ns.Road.DungeonArt(d[1]) or nil }
		end
	end
	-- a skinner's camps here, the ones for your skill first
	local mine = ns.Climb and ns.Climb.Mine("Skinning")
	if mine and mine.rank < 300 then
		local said, n = {}, 0
		for _, e in ipairs(ns.Climb.Here(mapID, mine.rank)) do
			local who = ns.Climb.Names(e.spot) -- (two camps of the same beasts are one line)
			if n < 2 and not said[who] then
				said[who], n = true, n + 1
				out[#out + 1] = { icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", small = true, title = "Skinning", badge = string.format("orange %d-%d", e.from, e.to),
					body = string.format("%s, level %s: %s for you now.", ns.Climb.Names(e.spot), ns.Climb.Levels(e.spot), e.color == "red" and "still too high" or e.color) }
			end
		end
	end
	if select(2, UnitClass("player")) == "HUNTER" and ns.PetFinder then
		for _, p in ipairs(ns.PetFinder.All()) do
			if p.mapID == mapID and not (p.spots and p.spots[1]) then
				out[#out + 1] = { icon = "Interface\\Icons\\" .. (p.tiger and "Ability_Mount_JungleTiger" or "Ability_Hunter_BeastTaming"), small = true, title = p.name,
					badge = "level " .. p.level, body = p.where or (p.why:gsub("^%l", string.upper) .. ".") }
			end
		end
	end
	return out
end
