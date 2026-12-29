-- Marching Orders: the special things worth going out of your way for
-- . Written by hand from
-- quests behind each one come from Data/Quests*.lua.
local _, ns = ...

-- { key, name, icon, group, level, last = quest IDs (any of them finishes it) or by side, class = { CLASS = true },
--   gives = what you get, say = the opinion, verdict = "yes" | "way" | "fun" | "key", bring = who or what you need,
--   upto = not worth starting past this level }
local A, H = "Alliance", "Horde"
local function For(...) local t = {} for _, c in ipairs({ ... }) do t[c] = true end return t end

ns.GoalKinds = { { "level", "Level faster" }, { "class", "Your class" }, { "gear", "Gear" }, { "bags", "Bags" }, { "keys", "Keys and attunements" }, { "fun", "For the fun of it" } }

ns.GoalList = {
	-- leveling
	{ key = "sleepingbag", kind = "level", name = "Cozy Sleeping Bag", icon = "INV_Misc_NightElfBedroll", level = 14, upto = 53, last = { 79976 }, verdict = "yes",
		gives = "A bag you lie down in for up to 3% more XP, again and again.",
		say = "The best early trip in the game: clicks in five zones and nothing to fight. Worth it until about level 50." },
	{ key = "stopwatch", kind = "level", name = "Nifty Stopwatch", icon = "INV_Misc_PocketWatch_02", level = 35, upto = 58, last = { 778 }, verdict = "way",
		gives = "A trinket: 40% run speed for 10 seconds, every 6 minutes.",
		say = "The Badlands quests behind it pay full XP, so do it when you level there." },
	{ key = "postal", kind = "bags", name = "Hyjal Postal Satchel", icon = "INV_Misc_Bag_17", level = 56, last = { 93269 }, verdict = "yes",
		gives = "An 18-slot bag, and a trinket with 5% run speed.",
		say = "Three mail runs between Mount Hyjal and Everlook for the biggest bag you can get without a tailor." },

	-- bags
	{ key = "cratebag", kind = "bags", name = "Scuffed Shipping Crate", icon = "INV_Crate_01", level = 9, upto = 18, last = { 97253 }, verdict = "way",
		gives = "An 8-slot bag.", say = "Parts from the pirate camp by Ratchet. Quick, if you're there early." },
	{ key = "satchel", kind = "bags", name = "Hunting Satchel", icon = "INV_Misc_Bag_10", level = 15, upto = 25, side = A, last = { 531 }, verdict = "way",
		gives = "A 10-slot bag.", say = "Loch Modan's boar, bear and Ol' Sooty hunt. Good XP on the way.", bring = "Ol' Sooty is elite: bring a friend." },
	{ key = "deviate", kind = "bags", name = "Deviate Hide Pack", icon = "INV_Misc_Bag_10_Green", level = 13, upto = 25, last = { 1486 }, verdict = "way",
		gives = "A 10-slot bag.", say = "Eight hides from the caves outside Wailing Caverns. Do it when you're in the Barrens." },
	{ key = "spidersilk", kind = "bags", name = "Spidersilk Sack", icon = "INV_Misc_Bag_12", level = 23, upto = 34, side = H, last = { 96260 }, verdict = "way",
		gives = "A 12-slot bag before level 30.", say = "One quest. Take it when you pass through." },

	-- gear for everyone
	{ key = "nesingwary", kind = "gear", name = "Big Game Hunter", icon = "Ability_Hunter_SniperShot", level = 28, upto = 52, last = { 208 }, verdict = "yes",
		gives = "A Master Hunter's weapon.",
		say = "Fourteen hunts in Stranglethorn, all good XP. The last ones are elite: go a few levels over, or with a friend.", bring = "Bring a friend for the last three." },
	{ key = "sharpbeak", kind = "gear", name = "Vilebranch trinket", icon = "INV_Jewelry_Talisman_06", level = 40, upto = 59, last = { [A] = { 2994 }, [H] = { 7862 } }, verdict = "yes",
		gives = "A trinket with hit and attack power, or spell crit and spell damage. Three times as strong in forests and grassland.",
		say = "One of the best trinkets before 60. Plan it around the Hinterlands and Zul'Farrak.", bring = "One step needs a group." },
	{ key = "wrynn", kind = "gear", name = "Seal of Wrynn", icon = "INV_Jewelry_Ring_03", level = 16, upto = 45, side = A, last = { 396 }, verdict = "way",
		gives = "A ring with a bit of everything.",
		say = "The Defias story from the letter on VanCleef to the king himself. Rings are rare before 40, so it lasts.", bring = "One step is in the Stockade." },
	{ key = "shawarma", kind = "gear", name = "Shawarmageddon", icon = "INV_Mace_13", level = 32, upto = 44, last = { 79678 }, verdict = "way",
		class = For("WARRIOR", "PALADIN", "SHAMAN", "ROGUE", "PRIEST", "DRUID"),
		gives = "A mace with a burst of fire.", say = "Three cooking errands in the Arathi Highlands. Do it when you're there and use maces." },
	{ key = "hyjal", kind = "gear", name = "Guardians of Hyjal", icon = "INV_Misc_Head_Dragon_Green", level = 54, last = { 93848 }, verdict = "yes",
		gives = "Your pick of rare gear good enough to start raiding in.",
		say = "Mount Hyjal is the best-paying zone at the end anyway, and this is its main story.", bring = "Two steps are elite: bring friends." },

	-- class
	{ key = "sunken", kind = "class", name = "Sunken Temple class quest", icon = "INV_Misc_Gem_Emerald_02", level = 50, verdict = "yes",
		byClass = { WARRIOR = { 8425 }, PALADIN = { 8418 }, HUNTER = { 8232 }, ROGUE = { 8236 }, PRIEST = { 8257 }, SHAMAN = { 8413 }, MAGE = { 8253 }, WARLOCK = { 8422 }, DRUID = { 9053 } },
		gives = "Three rare items made for your class, and you keep all of them.",
		say = "Do it the day you hit 50. Only the last step needs the dungeon.", bring = "The end needs a Sunken Temple group." },
	{ key = "whirlwind", kind = "class", name = "Whirlwind Axe", icon = "INV_Axe_09", level = 30, upto = 46, class = For("WARRIOR"), last = { 1792 }, verdict = "yes",
		gives = "A level 40 two-hander at level 30.", say = "Nothing else comes close at 30. Plan a day around it.", bring = "Cyclonian is elite: bring help." },
	{ key = "verigan", kind = "class", name = "Verigan's Fist", icon = "INV_Hammer_05", level = 20, upto = 32, class = For("PALADIN"), last = { 1806 }, verdict = "way",
		gives = "A big two-handed mace for your twenties.", say = "Worth it if you run the early dungeons anyway: its parts are in them.", bring = "Needs dungeon groups." },
	{ key = "warhorse", kind = "class", name = "Summon Warhorse", icon = "Spell_Nature_Swiftness", level = 40, class = For("PALADIN"), last = { 1661 }, verdict = "yes",
		gives = "Your mount and riding skill, free instead of 100 gold.", say = "Do it the minute you hit 40." },
	{ key = "charger", kind = "class", name = "Summon Charger", icon = "Ability_Mount_Charger", level = 60, class = For("PALADIN"), last = { 7647 }, verdict = "yes",
		gives = "The epic mount and epic riding.", say = "Long, and about 350 gold in fees, but far cheaper than buying it.", bring = "Needs dungeon groups." },
	{ key = "felsteed", kind = "class", name = "Summon Felsteed", icon = "Spell_Nature_Swiftness", level = 40, class = For("WARLOCK"), last = { 4490 }, verdict = "yes",
		gives = "Your mount and riding skill, free instead of 100 gold.", say = "Do it the minute you hit 40. Keep your gold." },
	{ key = "dreadsteed", kind = "class", name = "Dreadsteed of Xoroth", icon = "Ability_Mount_Dreadsteed", level = 60, class = For("WARLOCK"), last = { 7631 }, verdict = "yes",
		gives = "The epic mount and epic riding.", say = "The best class quest there is. Start gathering for it early.", bring = "The end needs five of you in Dire Maul West." },
	{ key = "bloodrobe", kind = "class", name = "Enchanted Gold Bloodrobe", icon = "INV_Chest_Cloth_17", level = 31, upto = 45, class = For("WARLOCK"), last = { 4786 }, verdict = "way",
		gives = "A robe for your thirties.", say = "Errands with decent XP. Do the steps that lie on your way." },
	{ key = "soranruk", kind = "class", name = "Orb of Soran'ruk", icon = "INV_Misc_Orb_05", level = 20, upto = 32, class = For("WARLOCK"), last = { 1740 }, verdict = "way",
		gives = "An off-hand orb or a staff.", say = "Only if you're running Blackfathom Deeps and Shadowfang Keep anyway.", bring = "Needs dungeon groups." },
	{ key = "magewand", kind = "class", name = "Mage's Wand", icon = "INV_Wand_07", level = 30, upto = 46, class = For("MAGE"), last = { 1952, 1948 }, verdict = "yes",
		gives = "A wand that carries you through your thirties.", say = "Wands are a big part of a mage's damage while leveling. Tabetha in Dustwallow Marsh starts it." },
	{ key = "tempest", kind = "class", name = "The Tempest's Weapons", icon = "INV_Gauntlets_04", level = 30, upto = 50, class = For("SHAMAN"), last = { [A] = { 96016 }, [H] = { 79442 } }, verdict = "yes",
		gives = "Lightning's Grasp, a fist weapon with a lot of spell power, or a shield.", say = "Made for shamans, and it lasts well past 40.", bring = "Some of it is elite: bring help." },

	-- keys
	{ key = "dalaran", kind = "keys", name = "City of Dalaran key", icon = "INV_Misc_Key_10", level = 30, upto = 40, last = { [A] = { 92458 }, [H] = { 96984 } }, verdict = "key",
		gives = "Opens the City of Dalaran dungeon (28-35). One per group is enough.",
		say = "Quick to get, and groups look for whoever has it.", bring = "The last step is inside the dungeon." },
	{ key = "shadowforge", kind = "keys", name = "Shadowforge Key", icon = "INV_Misc_Key_08", level = 48, last = { 3802 }, verdict = "key",
		gives = "Opens the shortcut to the back of Blackrock Depths.", say = "Get it on your first Blackrock Depths run.", bring = "Needs a Blackrock Depths group." },
	{ key = "scholomance", kind = "keys", name = "Skeleton Key", icon = "INV_Misc_Key_11", level = 50, last = { [A] = { 5505 }, [H] = { 5511 } }, verdict = "key",
		gives = "Opens Scholomance. One per group is enough; a rogue can pick the lock instead.",
		say = "The Western Plaguelands quests behind it are good XP at 50 to 58, so work it in there." },
	{ key = "ascension", kind = "keys", name = "Seal of Ascension", icon = "INV_Jewelry_Ring_01", level = 57, last = { 4743 }, verdict = "key",
		gives = "Opens Upper Blackrock Spire. One per group is enough.", say = "Whoever has it gets invited. The gems and the seal drop in Lower Blackrock Spire.", bring = "Needs Lower Blackrock Spire groups." },
	{ key = "onyxia", kind = "keys", name = "Drakefire Amulet", icon = "INV_Jewelry_Talisman_11", level = 48, last = { [A] = { 6502 }, [H] = { 6602 } }, verdict = "key",
		gives = "Your way into Onyxia's Lair. Every raider needs their own.",
		say = "The one attunement that really matters at 60. It's long, so start early.", bring = "Needs Blackrock Depths and Upper Blackrock Spire groups." },

	-- fun
	{ key = "linken", kind = "fun", name = "Linken's Adventure", icon = "INV_Weapon_ShortBlade_06", level = 47, last = { 3961 }, verdict = "fun",
		gives = "Linken's boomerang or his sword.", say = "A long Zelda joke through Un'Goro and Winterspring. Fair XP, great story." },
	{ key = "compass", kind = "fun", name = "Smotts' Compass", icon = "INV_Misc_Spyglass_02", level = 35, last = { 8554 }, before = { 8551 }, verdict = "fun",
		gives = "A compass that points to treasure chests near you.", say = "Handy forever once you have it. The chests pay for the trouble.", bring = "Two big elites on the way: bring friends." },
	{ key = "dartol", kind = "fun", name = "Raene's Cleansing", icon = "INV_Wand_12", level = 18, upto = 36, side = A, last = { 1046 }, verdict = "fun",
		gives = "A rod that turns you into a furbolg.", say = "Eleven steps through Ashenvale, most of them on your way there. Good XP in your twenties." },
}
