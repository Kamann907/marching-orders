-- Profession leveling data for WoW Forever, Alliance side

-- .
--
-- These are written guides, not the game's own data. Forever changed when many recipes go grey
-- (Wowhead: "a Classic guide can stop giving you skill partway through a step"), so when your
-- profession window is open Marching Orders reads the real colors there and picks from what you know
-- (Core/ProfGuide.lua). The steps below are the plan; the window has the final word.
--
-- Sources (all WoW Forever guides):
--     routes to 225 (Cooking to 300). (Trainers: Data/ProfTrainers.lua. Where to skin: ns.SkinCamps in Data/GoldSpots.lua.)
--   Wowhead Forever profession planners: Leatherworking 225-300, Enchanting
--     225-250, First Aid 1-260.
--   method.gg Tailoring 225-300 for the Alliance (Wowhead's last steps need a Horde vendor).
--   Conquest Capped Skinning: Darkshore, Redridge and Westfall for 50-100.
--   wowforever.be camping guide (revised after launch): camp objects, materials, buffs.
local _, ns = ...

-- Steps: { from, to, recipe, materials per craft { { item, count } }, where the recipe comes from }.
-- "trainer" means any trainer of that rank, "?" that no guide says where the pattern is sold. A
-- materials list of nil means the guides don't agree on it: the profession window shows the real list.
ns.ProfRoutes = {
	Leatherworking = {
		source = "Icy Veins (Nov 4) to 150, WoW-Professions (Dec 25) to 225, Wowhead (Nov 23) from 225",
		{ 1, 30, "Light Armor Kit", { { "Light Leather", 1 } }, "trainer" },
		{ 30, 55, "Cured Light Hide", { { "Light Hide", 1 }, { "Salt", 1 } }, "trainer", note = "Keep them for the Light Leather Pants at 100" },
		{ 55, 75, "Embossed Leather Gloves", { { "Light Leather", 3 }, { "Coarse Thread", 2 } }, "trainer" },
		{ 75, 80, "Medium Leather", { { "Light Leather", 4 } }, "trainer" },
		{ 80, 90, "Cured Medium Hide", { { "Medium Hide", 1 }, { "Salt", 1 } }, "trainer", note = "Keep 10 for the Dark Leather Belts at 115" },
		{ 90, 100, "Fine Leather Belt", { { "Light Leather", 6 }, { "Coarse Thread", 2 } }, "trainer", note = "Keep 10 for the Dark Leather Belts at 115" },
		{ 100, 115, "Light Leather Pants", { { "Light Leather", 10 }, { "Cured Light Hide", 1 }, { "Fine Thread", 1 } }, "trainer" },
		{ 115, 125, "Dark Leather Belt", { { "Fine Leather Belt", 1 }, { "Cured Medium Hide", 1 }, { "Fine Thread", 2 }, { "Gray Dye", 1 } }, "trainer" },
		{ 125, 130, "Heavy Leather", { { "Medium Leather", 5 } }, "trainer" },
		{ 130, 135, "Cured Heavy Hide", { { "Heavy Hide", 1 }, { "Salt", 3 } }, "trainer", note = "Make 20 and keep them for the Barbaric Shoulders and Guardian Gloves" },
		{ 135, 150, "Heavy Armor Kit", { { "Heavy Leather", 5 }, { "Fine Thread", 1 } }, "trainer" },
		{ 150, 165, "Barbaric Shoulders", { { "Heavy Leather", 8 }, { "Cured Heavy Hide", 1 }, { "Fine Thread", 2 } }, "trainer", per = 1 },
		{ 165, 175, "Guardian Gloves", { { "Heavy Leather", 4 }, { "Cured Heavy Hide", 1 }, { "Silken Thread", 1 } }, "trainer", per = 1 },
		{ 175, 185, "Thick Armor Kit", { { "Thick Leather", 5 }, { "Silken Thread", 1 } }, "trainer", per = 1 },
		{ 185, 205, "Nightscape Headband", { { "Thick Leather", 5 }, { "Silken Thread", 2 } }, "trainer", per = 1.1 },
		{ 205, 225, "Nightscape Pants", { { "Thick Leather", 14 }, { "Silken Thread", 4 } }, "Drakk Stonehand in Aerie Peak, The Hinterlands" },
		{ 225, 230, "Rugged Armor Kit", { { "Rugged Leather", 5 } }, "trainer" },
		{ 230, 240, "Nightscape Pants", { { "Thick Leather", 14 }, { "Silken Thread", 4 } }, "Drakk Stonehand in Aerie Peak, The Hinterlands" },
		{ 240, 255, "Wicked Leather Gauntlets", { { "Rugged Leather", 8 }, { "Black Dye", 1 }, { "Rune Thread", 1 } }, "Leonard Porter at Chillwind Camp, Western Plaguelands" },
		{ 255, 260, "Heavy Scorpid Bracers", { { "Rugged Leather", 4 }, { "Heavy Scorpid Scale", 4 }, { "Rune Thread", 1 } }, "Zannok Hidepiercer in Silithus, who has one at a time" },
		{ 260, 270, "Wicked Leather Gauntlets", { { "Rugged Leather", 8 }, { "Black Dye", 1 }, { "Rune Thread", 1 } }, "Leonard Porter at Chillwind Camp, Western Plaguelands" },
		{ 270, 300, "Heavy Scorpid Helm", { { "Rugged Leather", 8 }, { "Heavy Scorpid Scale", 12 }, { "Cured Rugged Hide", 1 }, { "Rune Thread", 1 } }, "Zannok Hidepiercer in Silithus, who has one at a time" },
	},
	Tailoring = {
		source = "Icy Veins (Nov 4) to 225, method.gg from 225",
		{ 1, 30, "Bolt of Linen Cloth", { { "Linen Cloth", 2 } }, "trainer" },
		{ 30, 55, "Linen Belt", { { "Bolt of Linen Cloth", 1 }, { "Coarse Thread", 1 } }, "trainer" },
		{ 55, 80, "Bolt of Woolen Cloth", { { "Wool Cloth", 3 } }, "trainer" },
		{ 80, 100, "Woolen Cape", { { "Bolt of Woolen Cloth", 1 }, { "Fine Thread", 1 } }, "trainer" },
		{ 100, 120, "Bolt of Silk Cloth", { { "Silk Cloth", 4 } }, "trainer", note = "Keep the bolts: the next steps use them" },
		{ 120, 135, "Azure Silk Hood", { { "Bolt of Silk Cloth", 2 }, { "Blue Dye", 2 }, { "Fine Thread", 1 } }, "trainer" },
		{ 135, 140, "Formal White Shirt", { { "Bolt of Silk Cloth", 3 }, { "Bleach", 2 }, { "Fine Thread", 1 } }, "trainer" },
		{ 140, 150, "Bolt of Mageweave", { { "Mageweave Cloth", 5 } }, "trainer", note = "Keep the bolts for the gloves and bags" },
		{ 150, 170, "Crimson Silk Vest", { { "Bolt of Silk Cloth", 4 }, { "Red Dye", 2 }, { "Fine Thread", 2 } }, "trainer" },
		{ 170, 190, "Crimson Silk Pantaloons", { { "Bolt of Silk Cloth", 4 }, { "Red Dye", 2 }, { "Silken Thread", 2 } }, "trainer" },
		{ 190, 215, "Black Mageweave Gloves", { { "Bolt of Mageweave", 2 }, { "Heavy Silken Thread", 2 } }, "trainer" },
		{ 215, 225, "Mageweave Bag", { { "Bolt of Mageweave", 4 }, { "Silken Thread", 2 } }, "trainer", note = "The bags sell well" },
		{ 225, 240, "Runecloth Belt", { { "Bolt of Runecloth", 3 }, { "Rune Thread", 1 } }, "trainer", note = "A Bolt of Runecloth takes 5 Runecloth" },
		{ 240, 260, "Runecloth Gloves", nil, "Qia in Winterspring", note = "Or the Runecloth Cloak (to 250) and Boots (to 260): Darnall in Moonglade sells both patterns, one at a time" },
		{ 260, 280, "Runecloth Cuffs", { { "Bolt of Runecloth", 5 }, { "Ironweb Spider Silk", 1 }, { "Rune Thread", 1 } }, "Pexmit on Mount Hyjal (58.8, 41.8)" },
		{ 280, 300, "Runecloth Shoulders", nil, "no shop: it drops from creatures of level 50 to 60 and from two bosses in Blackrock Spire, or try the auction house" },
	},
	Enchanting = {
		source = "Icy Veins (Nov 4) to 225, Wowhead (Nov 3) from 225",
		{ 1, 2, "Runed Copper Rod", { { "Copper Rod", 1 }, { "Mote of Magic", 1 } }, "trainer", note = "The Enchanting supplies vendor sells the Copper Rod and Mote of Magic" },
		{ 2, 20, "Enchant Bracer - Inferior Stamina", { { "Mote of Magic", 1 } }, "trainer" },
		{ 20, 70, "Enchant Chest - Inferior Stamina", { { "Strange Dust", 1 } }, "trainer" },
		{ 70, 100, "Enchant Bracer - Minor Stamina", { { "Strange Dust", 2 } }, "trainer" },
		{ 100, 129, "Enchant Cloak - Minor Protection", { { "Strange Dust", 2 } }, "trainer" },
		{ 129, 130, "Runed Silver Rod", { { "Silver Rod", 1 }, { "Strange Dust", 3 }, { "Lesser Magic Essence", 4 }, { "Shadowgem", 1 } }, "trainer", note = "The Silver Rod comes from a Blacksmith or the auction house" },
		{ 130, 159, "Enchant Bracer - Lesser Stamina", { { "Soul Dust", 1 } }, "trainer" },
		{ 159, 160, "Runed Golden Rod", { { "Golden Rod", 1 }, { "Iridescent Pearl", 1 }, { "Greater Astral Essence", 1 }, { "Soul Dust", 1 } }, "trainer" },
		{ 160, 180, "Enchant Boots - Lesser Agility", { { "Soul Dust", 1 } }, "trainer" },
		{ 180, 204, "Enchant Bracer - Strength", { { "Vision Dust", 1 } }, "trainer" },
		{ 204, 205, "Runed Truesilver Rod", { { "Truesilver Rod", 1 }, { "Black Pearl", 1 }, { "Greater Mystic Essence", 1 }, { "Vision Dust", 1 } }, "trainer" },
		{ 205, 225, "Enchant Cloak - Greater Defense", { { "Vision Dust", 1 } }, "Kitta Firewind in the Tower of Azora, Elwynn Forest" },
		{ 225, 230, "Enchant Gloves - Agility", { { "Vision Dust", 1 } }, "Annora inside Uldaman" },
		{ 230, 235, "Enchant Boots - Stamina", { { "Vision Dust", 2 } }, "Annora inside Uldaman" },
		{ 235, 250, "Enchant Chest - Superior Stamina", { { "Vision Dust", 3 } }, "Annora inside Uldaman" },
		{ 250, 265, "Lesser Mana Oil", { { "Dream Dust", 1 }, { "Purple Lotus", 1 }, { "Crystal Vial", 1 } }, "Kania in Silithus (52.0, 39.4)", note = "She may want reputation first: no guide says" },
		{ 265, 294, "Enchant Shield - Greater Stamina", { { "Dream Dust", 6 } }, "Mythrin'dir in Darnassus, who has one at a time", note = "The Runed Arcanite Rod comes in here too" },
		{ 294, 300, "Enchant Cloak - Superior Defense", { { "Illusion Dust", 8 } }, "a drop: the auction house has it" },
	},
	Cooking = {
		source = "Icy Veins (Nov 4): meat only, no Fishing needed",
		{ 1, 50, "Roasted Boar Meat", { { "Chunk of Boar Meat", 1 } }, "trainer" },
		{ 50, 90, "Coyote Steak", { { "Coyote Meat", 1 } }, "trainer" },
		{ 90, 130, "Dry Pork Ribs", { { "Boar Ribs", 1 }, { "Mild Spices", 1 } }, "trainer" },
		{ 130, 175, "Curiously Tasty Omelet", { { "Raptor Egg", 1 }, { "Hot Spices", 1 } }, "Kendor Kabonka in Old Town, Stormwind", per = 1.05, recipe = { 3682, 1600, "Recipe: Curiously Tasty Omelet" } },
		{ 175, 225, "Roast Raptor", { { "Raptor Flesh", 1 }, { "Hot Spices", 1 } }, "Hammon Karwn in Refuge Pointe, Arathi Highlands", per = 1.1, recipe = { 12228, 5000, "Recipe: Roast Raptor", vendor = true } },
		{ 225, 300, "Tender Wolf Steak", { { "Tender Wolf Meat", 1 }, { "Soothing Spices", 1 } }, "Truk Wildbeard at Aerie Peak (14.4, 42.4), Innkeeper Zizplink in the Riverglades or Dirge Quikcleave in Gadgetzan", per = 1.6, recipe = { 18046, 12000, "Recipe: Tender Wolf Steak" } },
	},
	["First Aid"] = {
		source = "Wowhead Forever planner",
		{ 1, 40, "Linen Bandage", { { "Linen Cloth", 1 } }, "known" },
		{ 40, 80, "Heavy Linen Bandage", { { "Linen Cloth", 2 } }, "trainer" },
		{ 80, 115, "Wool Bandage", { { "Wool Cloth", 1 } }, "trainer" },
		{ 115, 150, "Heavy Wool Bandage", { { "Wool Cloth", 2 } }, "trainer" },
		{ 150, 180, "Silk Bandage", { { "Silk Cloth", 1 } }, "trainer" },
		{ 180, 210, "Heavy Silk Bandage", { { "Silk Cloth", 2 } }, "Deneb Walker in Stromgarde Keep, Arathi Highlands, who sells the manual" },
		{ 210, 240, "Mageweave Bandage", { { "Mageweave Cloth", 1 } }, "Deneb Walker in Stromgarde Keep, Arathi Highlands, who sells the manual" },
		{ 240, 260, "Heavy Mageweave Bandage", { { "Mageweave Cloth", 2 } }, "Doctor Gustaf VanHowzen on Theramore Isle" },
		{ 260, 290, "Runecloth Bandage", { { "Runecloth", 1 } }, "Doctor Gustaf VanHowzen on Theramore Isle" },
		{ 290, 300, "Heavy Runecloth Bandage", { { "Runecloth", 2 } }, "Doctor Gustaf VanHowzen on Theramore Isle" },
	},
}

-- whichever costs you least from what you already have. per = crafts for a point, recipe = { item, about what it costs, name }.
ns.ProfAlts = {
	Cooking = {
		{ 125, 175, "Goblin Deviled Clams", { { "Tangy Clam Meat", 1 }, { "Hot Spices", 1 } }, "trainer", per = 1.12 },
		{ 175, 225, "Mithril Head Trout", { { "Raw Mithril Head Trout", 1 } }, "any fish seller: Southshore, Menethil, Auberdine, Ironforge or Booty Bay", per = 1.1, recipe = { 17062, 2200, "Recipe: Mithril Head Trout", vendor = true } },
		{ 225, 300, "Filet of Redgill", { { "Raw Redgill", 1 } }, "Kelsey Yance in Booty Bay, or the auction house", per = 1.88, recipe = { 13941, 15000, "Recipe: Filet of Redgill" } },
	},
}

ns.ProfHorde = {
	["Kendor Kabonka in Old Town, Stormwind"] = "Nerrist at Grom'gol, Stranglethorn, or Keena at Hammerfall, Arathi Highlands",
	["Hammon Karwn in Refuge Pointe, Arathi Highlands"] = "Nerrist at Grom'gol, Stranglethorn, or Keena at Hammerfall, Arathi Highlands",
	["Leonard Porter at Chillwind Camp, Western Plaguelands"] = "Werg Thickblade in Tirisfal Glades (83.2, 69.6)",
	["Deneb Walker in Stromgarde Keep, Arathi Highlands, who sells the manual"] = "Balai Lok'Wein in Brackenwall, Dustwallow Marsh, who sells the manual",
	["Doctor Gustaf VanHowzen on Theramore Isle"] = "Doctor Gregory Victor at Hammerfall, Arathi Highlands",
	["Mythrin'dir in Darnassus, who has one at a time"] = "Daniel Bartlett in the Undercity, who has one at a time",
	["Truk Wildbeard at Aerie Peak (14.4, 42.4), Innkeeper Zizplink in the Riverglades or Dirge Quikcleave in Gadgetzan"] = "Innkeeper Zizplink in the Riverglades or Dirge Quikcleave in Gadgetzan",
	["any fish seller: Southshore, Menethil, Auberdine, Ironforge or Booty Bay"] = "any fish seller: Orgrimmar, Undercity, Shadowprey, Zoram Strand or Booty Bay",
}

-- Materials a vendor sells (trade supplies, a profession's supplier, the cook's spices).
ns.ProfVendorMats = {
	["Salt"] = true, ["Coarse Thread"] = true, ["Fine Thread"] = true, ["Silken Thread"] = true,
	["Heavy Silken Thread"] = true, ["Rune Thread"] = true, ["Gray Dye"] = true, ["Black Dye"] = true,
	["Blue Dye"] = true, ["Red Dye"] = true, ["Bleach"] = true, ["Mild Spices"] = true, ["Hot Spices"] = true,
	["Soothing Spices"] = true, ["Simple Wood"] = true, ["Copper Rod"] = true, ["Mote of Magic"] = true,
	["Flint and Tinder"] = true,
}

-- Forever's camp objects, first tier (skill 20, from the trainer or a "Camping 101" quest).
-- { profession, object, materials, what sitting at the camp for a minute gives everyone there }.
-- The campfire gives nothing itself: it's what the other objects go around.
ns.CampObjects = {
	{ "Leatherworking", "Camp Tent", "5 Light Leather", "rested XP, up to 5% of a level" },
	{ "Skinning", "Camp Chair", "3 Light Leather and 2 Simple Wood", "2% crit" },
	{ "Tailoring", "Faction Banner", "a Bolt of Linen Cloth and Coarse Thread", "up to 32 Spirit" },
	{ "Enchanting", "Enchanted Lute", "Simple Wood and Strange Dust", "armor, all stats and resistances" },
	{ "First Aid", "First Aid Kit", "3 Linen Bandages and Refreshing Spring Water", "up to 56 Stamina" },
	{ "Fishing", "Fish Bowl", "a Raw Brilliant Smallfish and an Empty Vial", "8% to all stats" },
	{ "Alchemy", "Mana Well", "Peacebloom and an Empty Vial", "29 mana every 5 seconds" },
	{ "Blacksmithing", "Sharpening Wheel", "a Rough Stone and a Copper Bar", "34 Strength" },
	{ "Engineering", "Reagent Bot", "a Handful of Copper Bolts and a Copper Tube", "nothing by itself, but it sells reagents" },
	{ "Herbalism", "Incense Candle", "Peacebloom and Silverleaf", "25 Intellect" },
	{ "Mining", "Lodestone", "something no guide has written down yet", "90 melee attack power" },
	{ "Cooking", "Basic Campfire", "Simple Wood, with Flint and Tinder in your bags", nil },
}
