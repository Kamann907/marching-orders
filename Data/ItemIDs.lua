-- Item IDs for the profession plans, so every material and recipe shows its real icon even if you have never
-- held it. The crafted ones were checked against What's Training's Forever recipe list; the rest are the
-- Classic items of the same name, and Marching Orders drops an ID whose name doesn't match in game (Core/ProfGuide.lua).
local _, ns = ...

ns.ItemIDs = {
	["Tangy Clam Meat"] = 5504, ["Goblin Deviled Clams"] = 5527, ["Raw Mithril Head Trout"] = 8365, ["Mithril Head Trout"] = 8364, ["Raw Redgill"] = 13758, ["Filet of Redgill"] = 13930,
	["Azure Silk Hood"] = 7048, ["Barbaric Shoulders"] = 5964, ["Black Dye"] = 2325, ["Black Mageweave Gloves"] = 10003,
	["Black Pearl"] = 7971, ["Bleach"] = 2324, ["Blue Dye"] = 6260, ["Boar Ribs"] = 2677,
	["Bolt of Linen Cloth"] = 2996, ["Bolt of Mageweave"] = 4339, ["Bolt of Runecloth"] = 14048,
	["Bolt of Silk Cloth"] = 4305, ["Bolt of Woolen Cloth"] = 2997, ["Chunk of Boar Meat"] = 769,
	["Coarse Thread"] = 2320, ["Copper Rod"] = 6217, ["Coyote Meat"] = 2673, ["Coyote Steak"] = 2684,
	["Crimson Silk Pantaloons"] = 7062, ["Crimson Silk Vest"] = 7058, ["Cured Heavy Hide"] = 4236,
	["Cured Light Hide"] = 4231, ["Cured Medium Hide"] = 4233, ["Cured Rugged Hide"] = 15407,
	["Curiously Tasty Omelet"] = 3665, ["Dark Leather Belt"] = 4249, ["Dry Pork Ribs"] = 2687,
	["Embossed Leather Gloves"] = 4239, ["Fine Leather Belt"] = 4246, ["Fine Thread"] = 2321,
	["Flint and Tinder"] = 4471, ["Formal White Shirt"] = 4334, ["Golden Rod"] = 11128, ["Gray Dye"] = 4340,
	["Greater Astral Essence"] = 11082, ["Greater Mystic Essence"] = 11135, ["Guardian Gloves"] = 5966,
	["Heavy Armor Kit"] = 4265, ["Heavy Hide"] = 4235, ["Heavy Leather"] = 4234, ["Heavy Linen Bandage"] = 2581,
	["Heavy Mageweave Bandage"] = 8545, ["Heavy Scorpid Bracers"] = 15077, ["Heavy Scorpid Helm"] = 15080,
	["Heavy Scorpid Scale"] = 15408, ["Heavy Silk Bandage"] = 6451, ["Heavy Silken Thread"] = 8343,
	["Heavy Wool Bandage"] = 3531, ["Hot Spices"] = 2692, ["Iridescent Pearl"] = 5500, ["Lesser Magic Essence"] = 10938,
	["Light Armor Kit"] = 2304, ["Light Hide"] = 783, ["Light Leather"] = 2318, ["Light Leather Pants"] = 7282,
	["Linen Bandage"] = 1251, ["Linen Belt"] = 7026, ["Linen Cloth"] = 2589, ["Mageweave Bag"] = 10050,
	["Mageweave Bandage"] = 8544, ["Mageweave Cloth"] = 4338, ["Medium Hide"] = 4232, ["Medium Leather"] = 2319,
	["Mild Spices"] = 2678, ["Nightscape Headband"] = 8176, ["Nightscape Pants"] = 8193, ["Raptor Egg"] = 3685,
	["Raptor Flesh"] = 12184, ["Red Dye"] = 2604, ["Roast Raptor"] = 12210, ["Roasted Boar Meat"] = 2681,
	["Rugged Armor Kit"] = 15564, ["Rugged Leather"] = 8170, ["Rune Thread"] = 14341, ["Runecloth"] = 14047,
	["Runecloth Bandage"] = 14529, ["Runecloth Belt"] = 13856, ["Runecloth Gloves"] = 13863,
	["Runecloth Shoulders"] = 13867, ["Runed Copper Rod"] = 6218, ["Runed Golden Rod"] = 11130,
	["Runed Silver Rod"] = 6339, ["Runed Truesilver Rod"] = 11145, ["Salt"] = 4289, ["Shadowgem"] = 1210,
	["Silk Bandage"] = 6450, ["Silk Cloth"] = 4306, ["Silken Thread"] = 4291, ["Silver Rod"] = 6338,
	["Simple Wood"] = 4470, ["Soothing Spices"] = 3713, ["Soul Dust"] = 11083, ["Strange Dust"] = 10940,
	["Tender Wolf Meat"] = 12208, ["Tender Wolf Steak"] = 18045, ["Thick Armor Kit"] = 8173, ["Thick Leather"] = 4304,
	["Truesilver Rod"] = 11144, ["Vision Dust"] = 11137, ["Wicked Leather Gauntlets"] = 15083, ["Wool Bandage"] = 3530,
	["Wool Cloth"] = 2592, ["Woolen Cape"] = 2584,
}
