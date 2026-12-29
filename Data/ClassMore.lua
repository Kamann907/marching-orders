-- where the rest of the addon looks for it, and corrects what the older lists had wrong.
local _, ns = ...

-- Talents: a leveling plan for the specs that had none (before Data/RaidBuilds.lua lends them a raid build instead).
for _, p in ipairs(ns.TalentPlansMore or {}) do
	local plans, has = ns.TalentPlans[p[1]], false
	for _, q in ipairs(plans or {}) do has = has or q.spec == p[2] end
	-- (a healer or a tank who levels in dungeons keeps the group's build under its own name: this is the one for playing alone)
	local alone = p[2] == "Holy" or p[2] == "Discipline" or p[2] == "Restoration" or p[1] == "WARRIOR" and p[2] == "Protection"
	if plans and not has then plans[#plans + 1] = { spec = alone and p[2] .. " alone" or p[2], base = alone and p[2] or nil, tree = alone and p[2] or nil, source = p[3], order = p[4] } end
end

-- Class quests ------------------------------------------------------------------
do
	local function Races(class, id, quest, races) -- the Skyborne (95 Alliance, 96 Horde) learn it too
		for _, e in ipairs(ns.QuestSpells[class] or {}) do
			if e[1] == id and e.quests[1] == quest then e.races = races end
		end
	end
	Races("DRUID", 8946, 6125, { 4, 95 }) Races("DRUID", 8946, 6130, { 6, 96 })
	Races("DRUID", 1066, 5061, { 4, 95 }) Races("DRUID", 1066, 31, { 6, 96 })
	-- where they start now: the spell's name -> area, for that side's quest
	local AREA = {
		{ "WARLOCK", "Summon Incubus", "A", 1519 }, { "PRIEST", "Shadowguard", nil, 1637 }, { "PRIEST", "Dark Sacrifice", nil, 1497 },
	}
	local HUMANS = { [1] = true, [3] = true, [4] = true, [7] = true, [95] = true }
	for _, a in ipairs(AREA) do
		for _, e in ipairs(ns.QuestSpells[a[1]] or {}) do
			if e[2]:find(a[2], 1, true) and (not a[3] or e.races[1] and HUMANS[e.races[1]]) then e.area = a[4] end
		end
	end
	local function Add(class, e) ns.QuestSpells[class] = ns.QuestSpells[class] or {} table.insert(ns.QuestSpells[class], e) end
	Add("PALADIN", { 1279399, "Summon Warhorse", 40, races = { 5 }, area = 85, quests = { 94971 } })
	Add("PALADIN", { 1296534, "Summon Charger", 60, races = { 5 }, area = 85, quests = { 97185 } })
	Add("MAGE", { 1302508, "Study", 20, races = { 1, 3, 4, 7, 95 }, area = 1519, quests = { 97286 } })
	Add("MAGE", { 1302508, "Study", 20, races = { 2, 5, 6, 8, 96 }, area = 1497, quests = { 97286 } })
	ns.ClassQuestStarts[13908] = { { 5634, "Desperate Prayer", "High Priest Rohan", 1455, 0.247, 0.082, "A" } }
	ns.ClassQuestStarts[1302508] = { { 97286, "Research Access", "Garion Wendell", 1453, 0.489, 0.865, "A" }, { 97286, "Research Access", "Owen Thadd", 1458, 0.734, 0.330, "H" } }
end

-- Teleports (from 20 and 30, 20 silver each) and portals (from 40 and 50, 1 gold 50 each) come from a portal trainer, not the mage trainer: one in each
-- of the six cities, who teaches that city's (Data/ClassFacts.lua has where they stand, as PORTAL).
ns.PortalLevels = { [20] = "teleports", [30] = "teleports", [40] = "portals", [50] = "portals" }
-- Riding costs a paladin or a warlock nothing at these, once the mount's class quest is done and the skill still missing.
-- { name, class, side, map, x, y }
ns.FreeRiding = { { "Lord Grayson Shadowbreaker", "PALADIN", "A", 1453, 0.484, 0.502 }, { "Danitha Morr", "PALADIN", "H", 1420, 0.221, 0.447 }, { "Zevrost", "WARLOCK", "H", 1454, 0.485, 0.454 }, { "Ursula Deline", "WARLOCK", "A", 1453, 0.399, 0.842 } }

-- Pets --------------------------------------------------------------------------
for _, a in ipairs({ "Pinch", "Savage Rend", "Swipe", "Tendon Rip", "Web", "Dust Cloud" }) do ns.PetFree[a] = true end
-- What the two you buy at a pet trainer cost in training points, by rank, and the pet's level for it. Growl is free.
ns.PetTraining = {
	levels = { 1, 12, 18, 24, 30, 36, 42, 48, 54, 60 },
	["Great Stamina"] = { 5, 10, 15, 25, 50, 75, 100, 125, 150, 185 },
	["Natural Armor"] = { 1, 5, 10, 15, 25, 50, 75, 100, 125, 150 },
}
do
	local TOLD = { -- { look, why }
		Deathmaw = { "black", "a rare wolf: it attacks every 1.2 seconds" },
		["Humar the Pridelord"] = { "black", "a rare elite lion: it attacks every 1.3 seconds" },
		Snarler = { "charcoal black", "a rare wolf: it knows Bite 6 and Furious Howl 3" },
		["Rak'shiri"] = { "teal", "a rare frostsaber: it attacks every 1.5 seconds and knows Dash 3" },
	}
	local has = {}
	for _, p in ipairs(ns.PetFinds) do
		has[p[1]] = true
		local t = TOLD[p[1]]
		if t then p[7], p[8] = t[1], t[2] end
	end
	for _, p in ipairs(ns.PetFindsMore or {}) do
		if not has[p[1]] then
			ns.PetFinds[#ns.PetFinds + 1] = { p[1], p[2], p[3], p[4], p[5], false, p[6] or nil, p[7], { { p[8], p[9] } }, rare = true }
			ns.PetModels[p[1]] = p[10]
		end
	end
	-- who teaches what: the newer list has every spot; the older one keeps what only it knows
	local new, merged = {}, {}
	for _, t in ipairs(ns.PetTeachers or {}) do
		local m = t[7]
		local kalimdor = m == 2482 or m >= 1411 and m <= 1414 or m >= 1438 and m <= 1452 or m == 1454 or m == 1456 or m == 1457
		new[t[1] .. t[2] .. t[4]] = true
		merged[#merged + 1] = { t[1], t[2], t[3], t[4], t[5], t[6], false, kalimdor and "K" or m == 2521 and "S" or "E", m, t[8], t[9], t[10] }
	end
	for _, t in ipairs(ns.PetSkills) do if not new[t[1] .. t[2] .. t[4]] then merged[#merged + 1] = t end end
	ns.PetSkills = merged
end
