-- Pets worth taming on Forever
-- . You can't tame a beast above your
-- own level (wow.gg, Conquest Capped, Blazing Boost, Forever guides).
--
--   Broken Tooth: Conquest Capped (spawn spots, camp spot, 1.0 attack speed); Icy Veins (1.0, "the
--     fastest of any pet in the game"); lfcarry (the same three spots).
--   Ta'shkal: Conquest Capped (figurine pools, Lonely Lantern 26.5, 64.9, the steps); Icy Veins and
--     wow.gg (green with orange stripes, level 57-58, 1.0 attack speed).
--   Sin'Dall, Stranglethorn Tigress: metaforge's Forever pet database (levels); warcraft.wiki.gg
--     (Sin'Dall's hill); Warcraft Tavern (the orange tiger look).
--   Rak'shiri, Snarler, Deathmaw, Humar, Lupos: gamingcy and lfcarry.
--   Places of Sin'Dall, the Tigress, Deathmaw and Rak'shiri: QuestieDB's spawn lists, which also has the other
--     four where these guides put them.
-- Mount Hyjal's map ID (2482) is from Icy Veins' /mappin lines.
local _, ns = ...

-- { name, family, level (lowest), levelMax, mapID, zone, look, why, spots { { x, y, label } },
--   camp = { x, y } (one place to watch every spot from), rare, tiger, where (a sentence), how { steps } }
-- Listed best first: at the same level, the earlier one leads.
ns.PetFinds = {
	{ "Broken Tooth", "Cat", 37, 37, 1418, "Badlands", "a tawny mountain lion with darker shoulders",
		"the famous one: it attacks every 1.0 seconds, as fast as any pet",
		{ { 0.445, 0.365, "Angor Fortress" }, { 0.53, 0.13, "the north hills" }, { 0.615, 0.305, "the east clearing" } },
		camp = { 0.50, 0.24 }, rare = true,
		how = { "Wait at (50.0, 24.0), between its three spawn spots; Eagle Eye shows them all.",
			"It's a rare with a long respawn (6 to 8 hours on the original game; not timed on Forever yet)." } },
	{ "Sin'Dall", "Cat", 37, 37, 1434, "Stranglethorn Vale", "an orange tiger",
		"the legendary tigress of Stranglethorn, one of a kind", { { 0.322, 0.174, "her hill" } }, tiger = true,
		where = "She's on a small hill north of Grom'gol Base Camp, southwest of Nesingwary's Expedition.",
		how = { "Nesingwary's Tiger Mastery quest sends hunters after her: if she's not there, someone just killed her." } },
	{ "Stranglethorn Tigress", "Cat", 37, 38, 1434, "Stranglethorn Vale", "an orange tiger",
		"the same tiger, with no rare to wait for", { { 0.387, 0.373, "the most of them" }, { 0.483, 0.237, "the north jungle" } }, tiger = true,
		where = "They roam Stranglethorn's jungle with the other tigers." },
	{ "Snarler", "Wolf", 42, 42, 1444, "Feralas", nil, "a rare wolf", { { 0.790, 0.386 } }, rare = true },
	{ "Deathmaw", "Wolf", 53, 53, 1428, "Burning Steppes", nil, "a rare wolf", { { 0.874, 0.505 }, { 0.827, 0.304 }, { 0.755, 0.329 }, { 0.815, 0.567 } }, rare = true },
	{ "Rak'shiri", "Cat", 57, 57, 1452, "Winterspring", "teal", "a rare frostsaber for collectors", { { 0.511, 0.108 } }, rare = true },
	{ "Ta'shkal", "Cat", 57, 58, 2482, "Mount Hyjal", "bright green with orange stripes",
		"Forever's secret cat: it attacks every 1.0 seconds, like Broken Tooth",
		{ { 0.265, 0.649, "the Lonely Lantern above Mourning's Rest" } }, rare = true, tiger = true, secret = true,
		how = {
			"Find a Corrupted Cat Figurine under the bone piles at the bottom of the fel pools in the Felblood Scar: "
				.. "the south pool (44.0, 82.0 or 43.8, 83.3) is where most players find one; also the east pool (47.6, 74.2) "
				.. "and the west pool (43.2, 75.2). It's very hard to see.",
			"Stable your pet, put a Freezing Trap next to the Lonely Lantern (26.5, 64.9), then use the figurine on the lantern and back off to range.",
			"Freeze or slow it (Concussive Shot), switch to Aspect of the Monkey and Tame Beast (a 20-second channel), then feed it.",
			"It knows no attack when tamed: teach it Claw from another cat. Mind the level 58 elite slimes near the pools.",
		} },
	{ "Humar the Pridelord", "Cat", 23, 23, 1413, "The Barrens", "black", "a rare lion for collectors", { { 0.620, 0.334 } }, rare = true },
	{ "Lupos", "Wolf", 23, 23, 1431, "Duskwood", nil, "a rare wolf", { { 0.392, 0.252 } }, rare = true },
}

-- Creature IDs, for the 3D model on the Journal's Pets page (Ta'shkal: Icy Veins' Forever database and
-- Wowhead; the rest are the Classic IDs of the same beasts).
ns.PetModels = {
	["Broken Tooth"] = 2850, ["Sin'Dall"] = 729, ["Stranglethorn Tigress"] = 772, ["Snarler"] = 5356, ["Deathmaw"] = 10077,
	["Rak'shiri"] = 10200, ["Ta'shkal"] = 268231, ["Humar the Pridelord"] = 5828, ["Lupos"] = 521,
}
