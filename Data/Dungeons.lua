-- Dungeons and rough level ranges: { name, low, high, where, faction (nil = both), new in Forever }.
local _, ns = ...

ns.Dungeons = {
	{ "Ragefire Chasm", 13, 18, "Orgrimmar", "Horde" },
	{ "Hall of Thanes", 13, 20, "beneath Ironforge", "Alliance", true },
	{ "Ruins of Lordaeron", 15, 22, "above Undercity", "Horde", true },
	{ "Wailing Caverns", 15, 24, "The Barrens" },
	{ "The Deadmines", 17, 26, "Westfall" },
	{ "Shadowfang Keep", 20, 30, "Silverpine Forest" },
	{ "Blackfathom Deeps", 24, 32, "Ashenvale" },
	{ "The Stockade", 24, 32, "Stormwind", "Alliance" },
	{ "Excavation Site", 26, 33, "Wetlands", nil, true },
	{ "City of Dalaran", 28, 35, "Alterac Mountains", nil, true },
	{ "Gnomeregan", 29, 38, "Dun Morogh" },
	{ "Razorfen Kraul", 29, 38, "The Barrens" },
	{ "Scarlet Monastery", 30, 46, "Tirisfal Glades" },
	{ "The Drowned City", 35, 42, "off the Stranglethorn coast", nil, true },
	{ "Razorfen Downs", 37, 46, "The Barrens" },
	{ "Krol'dok Stronghold", 40, 47, "Riverglades", nil, true },
	{ "Uldaman", 41, 51, "Badlands" },
	{ "Zul'Farrak", 44, 54, "Tanaris" },
	{ "Maraudon", 46, 55, "Desolace" },
	{ "Alcaz Prison", 48, 55, "Alcaz Island, Dustwallow Marsh", nil, true },
	{ "Sunken Temple", 50, 60, "Swamp of Sorrows" },
	{ "Blackrock Depths", 52, 60, "Blackrock Mountain" },
	{ "Blackmaw Hold", 55, 60, "northern Azshara", nil, true },
	{ "Lower Blackrock Spire", 55, 60, "Blackrock Mountain" },
	{ "Dire Maul", 54, 60, "Feralas" },
	{ "Stratholme", 58, 60, "Eastern Plaguelands" },
	{ "Scholomance", 58, 60, "Western Plaguelands" },
	{ "The Shaper's Terrace", 58, 60, "Un'Goro Crater", nil, true },
}

-- The raids that are open (since December 9, 2026), for the Dungeons page at 58 and up: { name, players, goal it needs }.
ns.Raids = { { "Barrow Deeps", 10 }, { "Hyjal Summit", 20 }, { "Onyxia's Lair", nil, "onyxia" } }

-- Level range of a dungeon by name: { low, high }.
function ns.DungeonRange(name)
	for _, d in ipairs(ns.Dungeons) do
		if d[1] == name or (name == "Blackrock Spire" and d[1] == "Lower Blackrock Spire") then return { d[2], d[3] } end
	end
end
