-- Hunter pet data: what each diet can eat (common vendor food and raw drops), and wild beasts
local _, ns = ...

-- itemID lists by the diet names GetPetFoodTypes returns.
ns.PetFood = {
	Meat = { 117, 2287, 3770, 3771, 4599, 8952, 769, 723, 729, 1015, 1080, 1081, 2672, 2673, 2674, 2675, 2677,
		2924, 3173, 3667, 3712, 3730, 3731, 5465, 5467, 5469, 5470, 5471, 5503, 12037, 12184, 12202, 12203,
		12204, 12205, 12206, 12208, 12223 },
	Fish = { 787, 4592, 4593, 4594, 21552, 8957, 5095, 6290, 6289, 6291, 6303, 6308, 6317, 6361, 6362, 8365,
		13754, 13758, 13759, 13760 },
	Bread = { 4540, 4541, 4542, 4544, 4601, 8950 },
	Cheese = { 2070, 414, 422, 1707, 3927, 8932 },
	Fruit = { 4536, 4537, 4538, 4539, 4602, 8953 },
	Fungus = { 4604, 4605, 4606, 4607, 4608, 8948 },
}

-- Wild beasts that teach a pet ability rank. On Forever you tame one, fight until it says you
-- learned the rank, then teach it to your pet with Beast Training (Spellbook > General).
-- { ability, rank, pet level, beast, beast min level, beast max level, zone, continent ("K"/"E"),
--   mapID, x, y (when known), note }
-- Under pet level 30: Icy Veins. Pet level 30 and up, and Mine!: conquestcapped.com's
-- Left out: Riverglades teachers (which continent isn't given) and two rows with no usable level.
ns.PetSkills = {
	{ "Bite", 2, 8, "Webwood Silkspinner", 8, 9, "Teldrassil", "K" },
	{ "Claw", 2, 8, "Strigid Hunter", 8, 9, "Teldrassil", "K" },
	{ "Claw", 3, 16, "Clattering Crawler", 19, 20, "Ashenvale", "K" },
	{ "Furious Howl", 1, 10, "Mist Howler", 22, 22, "Ashenvale", "K", nil, nil, nil, "rare" },
	{ "Claw", 4, 24, "Elder Ashenvale Bear", 25, 26, "Ashenvale", "K" },
	{ "Furious Howl", 2, 24, "Ghostpaw Alpha", 27, 28, "Ashenvale", "K" },
	{ "Mine!", 1, 10, "Child of Jai'vhanel", 10, 12, "Darkshore", "K", 1439, 0.445, 0.594 },
	{ "Mine!", 1, 10, "Nightscreech", 10, 10, "Teldrassil", "K", 1438, 0.377, 0.321, "rare" },
	{ "Mine!", 1, 10, "Jai'vhanel", 12, 12, "Darkshore", "K", 1439, 0.443, 0.586 },
	{ "Mine!", 3, 30, "Marsh Owl", 34, 36, "Alterac Mountains", "E", 1416, 0.256, 0.499 },
	{ "Mine!", 4, 40, "Ironbeak Owl", 48, 49, "Felwood", "K" },
	{ "Mine!", 5, 50, "Hyjal Owl", 56, 57, "Mount Hyjal", "K" },
	{ "Mine!", 5, 50, "Winterspring Screecher", 57, 59, "Winterspring", "K", 1452, 0.602, 0.553 },
	{ "Dive", 1, 30, "Young Mesa Buzzard", 31, 32, "Arathi Highlands", "E", 1417, 0.503, 0.420 },
	{ "Dive", 1, 30, "Wayward Buzzard", 35, 37, "Badlands", "E", 1418, 0.436, 0.526 },
	{ "Dive", 1, 30, "Dread Flyer", 36, 37, "Desolace", "K", 1443, 0.554, 0.491 },
	{ "Dive", 2, 40, "Vale Screecher", 41, 43, "Feralas", "K" },
	{ "Dive", 2, 40, "Roc", 41, 43, "Tanaris", "K" },
	{ "Dive", 2, 40, "Ironbeak Owl", 48, 49, "Felwood", "K" },
	{ "Dive", 3, 50, "Ironbeak Hunter", 50, 51, "Felwood", "K" },
	{ "Dive", 3, 50, "Carrion Vulture", 50, 52, "Western Plaguelands", "E" },
	{ "Dive", 3, 50, "Plaguebat", 53, 55, "Eastern Plaguelands", "E" },
	{ "Claw", 5, 32, "Scorpashi Lasher", 34, 35, "Desolace", "K", 1443, 0.608, 0.545 },
	{ "Claw", 6, 40, "Scorpid Hunter", 40, 41, "Tanaris", "K" },
	{ "Claw", 6, 40, "Silt Crawler", 40, 41, "Swamp of Sorrows", "E" },
	{ "Claw", 6, 40, "Ironfur Bear", 41, 42, "Feralas", "K" },
	{ "Claw", 7, 48, "Ironfur Patriarch", 48, 49, "Feralas", "K" },
	{ "Claw", 7, 48, "Angerclaw Mauler", 49, 50, "Felwood", "K" },
	{ "Claw", 7, 48, "Shardtooth Bear", 53, 54, "Winterspring", "K" },
	{ "Claw", 8, 56, "Ursius", 56, 56, "Winterspring", "K", nil, nil, nil, "elite" },
	{ "Claw", 8, 56, "Elder Shardtooth", 57, 58, "Winterspring", "K" },
	{ "Claw", 8, 56, "Winterspring Screecher", 57, 59, "Winterspring", "K", 1452, 0.602, 0.553 },
	{ "Bite", 5, 32, "Plains Creeper", 32, 33, "Arathi Highlands", "E" },
	{ "Bite", 5, 32, "Sparkleshell Snapper", 34, 35, "Thousand Needles", "K" },
	{ "Bite", 5, 32, "Drywallow Crocolisk", 35, 36, "Dustwallow Marsh", "K" },
	{ "Bite", 6, 40, "Drywallow Daggermaw", 40, 41, "Dustwallow Marsh", "K" },
	{ "Bite", 6, 40, "Longtooth Runner", 40, 41, "Feralas", "K" },
	{ "Bite", 6, 40, "Deathstrike Tarantula", 40, 41, "Swamp of Sorrows", "E" },
	{ "Bite", 7, 48, "Saltwater Snapjaw", 49, 50, "The Hinterlands", "E" },
	{ "Bite", 7, 48, "Sewer Beast", 50, 50, "Stormwind City", "E", nil, nil, nil, "rare" },
	{ "Bite", 7, 48, "Felpaw Ravager", 51, 52, "Felwood", "K" },
	{ "Bite", 8, 56, "Ghostfang Alpha", 56, 57, "Mount Hyjal", "K" },
	{ "Bite", 8, 56, "Giant Moonstrider", 60, 60, "Moonglade", "K" },
	{ "Dash", 1, 30, "Sandstrider", 30, 31, "Desolace", "K" },
	{ "Dash", 1, 30, "Kurzen War Tiger", 32, 33, "Stranglethorn Vale", "E" },
	{ "Dash", 1, 30, "Spot", 35, 35, "Dustwallow Marsh", "K" },
	{ "Dash", 2, 40, "Longtooth Runner", 40, 41, "Feralas", "K" },
	{ "Dash", 2, 40, "Ridge Stalker Patriarch", 40, 41, "Badlands", "E" },
	{ "Dash", 2, 40, "Starving Blisterpaw", 41, 42, "Tanaris", "K" },
	{ "Dash", 3, 50, "Grunter", 50, 50, "Blasted Lands", "E", nil, nil, nil, "rare" },
	{ "Dash", 3, 50, "Blackrock Worg", 54, 55, "Burning Steppes", "E" },
	{ "Dash", 3, 50, "Frostsaber Huntress", 58, 59, "Winterspring", "K" },
	{ "Cower", 4, 35, "Ridge Stalker", 36, 37, "Badlands", "E", 1418, 0.462, 0.376 },
	{ "Cower", 4, 35, "Crazed Sandstrider", 37, 39, "Desolace", "K", 1443, 0.290, 0.748 },
	{ "Cower", 5, 45, "Jaguero Stalker", 50, 50, "Stranglethorn Vale", "E" },
	{ "Cower", 5, 45, "Plaguebat", 53, 55, "Eastern Plaguelands", "E" },
	{ "Cower", 5, 45, "Noxious Plaguebat", 54, 56, "Eastern Plaguelands", "E" },
	{ "Cower", 6, 55, "Frostsaber Cub", 55, 56, "Winterspring", "K" },
	{ "Cower", 6, 55, "Monstrous Plaguebat", 56, 58, "Eastern Plaguelands", "E" },
	{ "Cower", 6, 55, "Ta'shkal", 57, 58, "Mount Hyjal", "K" },
}

-- What each family can learn on Forever: Bite or Claw (some both), Dash or Dive, Cower, and the one
-- ability only that family has (same guide, family table). Growl comes from the pet trainer.
ns.PetLearns = {
	Bat = { "Bite", "Cower", "Dive", "Sonic Blast" },
	Bear = { "Bite", "Claw", "Cower", "Dash", "Swipe" },
	["Bird of Prey"] = { "Claw", "Cower", "Dive", "Mine!" },
	Boar = { "Bite", "Cower", "Dash", "Charge" },
	["Carrion Bird"] = { "Bite", "Claw", "Cower", "Dive", "Demoralizing Screech" },
	Cat = { "Bite", "Claw", "Cower", "Dash", "Prowl" },
	["Core Hound"] = { "Cower", "Lava Breath" },
	Crab = { "Claw", "Cower", "Dash", "Pinch" },
	Crocolisk = { "Bite", "Cower", "Dash", "Dismember" },
	Fox = { "Bite", "Cower", "Dash", "Trickster's Dance" },
	Gorilla = { "Bite", "Cower", "Dash", "Thunderstomp" },
	Hyena = { "Bite", "Cower", "Dash", "Tendon Rip" },
	Raptor = { "Bite", "Claw", "Cower", "Dash", "Savage Rend" },
	Scorpid = { "Claw", "Cower", "Dash", "Scorpid Poison" },
	Spider = { "Bite", "Cower", "Dash", "Web" },
	Tallstrider = { "Bite", "Cower", "Dash", "Dust Cloud" },
	Turtle = { "Bite", "Cower", "Dash", "Shell Shield" },
	["Wind Serpent"] = { "Bite", "Cower", "Dive", "Lightning Breath" },
	Wolf = { "Bite", "Cower", "Dash", "Furious Howl" },
}
-- Abilities that cost no training points.
ns.PetFree = { ["Mine!"] = true }

-- Best first: healing potions and bandages, { itemID, level needed }.
ns.Potions = { { 13446, 45 }, { 3928, 35 }, { 1710, 21 }, { 929, 12 }, { 858, 3 }, { 118, 1 } }
ns.Bandages = { 14530, 14529, 8545, 8544, 6451, 6450, 3531, 3530, 2581, 1251 }
