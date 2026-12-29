-- Tips for specific quests and route sections, from Forever's launch. Shown in the step box.
-- Sources: RestedXP's Forever guide update notes and Marching Orders' own playtests.
local _, ns = ...

local CAMPING = "If sitting by the campfire doesn't give credit, abandon the quest and accept it again."
local UNDEAD = "Hunters: the new \"Lost\" mobs in Duskwood are Undead in Forever. Use Track Undead."

ns.StepNotes = {
	-- by quest ID: shown on every step of that quest
	-- by class and level: shown once on the level-up card
	levels = {
		DRUID = {
			[10] = "Do the Bear Form quest now: your trainer sends you to Darnassus, then Moonglade and Darkshore.",
			[16] = "Aquatic Form quest opens (start with Mathrengyl Bearwalker in Darnassus). Fine to leave until 18-20.",
			[20] = "Cat Form is a quest on Forever, not a trainer spell: see Mathrengyl Bearwalker in Darnassus today.",
			[30] = "Travel Form is at your trainer.",
			[40] = "Dire Bear Form is at your trainer.",
		},
		HUNTER = {
			[10] = "Do the pet quest chain from your trainer now: it gives Tame Beast and your first pet.",
		},
		-- Notes for one spec only, keyed "CLASS:Spec" (the talent plan Marching Orders follows).
		["HUNTER:Beast Mastery"] = {
			[40] = "Bestial Wrath is your talent point this level: your pet does 50% more damage and can't be crowd controlled for 18 seconds. Save it for elites and pulls of two or more (MO Burst has it with Rapid Fire).",
		},
		["DRUID:Balance"] = {
			[40] = "Moonkin Form is your talent point this level: fight in it.",
		},
		["PALADIN:Protection"] = {
			[10] = "Protection leveling starts in Retribution (Benediction, Conviction) and moves into Protection at 20.",
			[20] = "From here your points go into Protection: keep Righteous Fury on, a shield in your off hand, and pull a few mobs at a time.",
		},
		-- Warlock milestones: Icy Veins' and Method's Forever leveling guides, What's Training data.
		WARLOCK = {
			[10] = "Voidwalker quest now (Gakin the Darkbinder, Stormwind Mage Quarter; Orgrimmar or Undercity for Horde). Alone, let it tank. Drain Soul the last seconds of a mob for Soul Shards and keep a Healthstone (MO Stone).",
			[14] = "Drain Life is here: channel it on whatever is hitting you while your DoTs tick, and Life Tap back the mana between pulls.",
			[16] = "The demon trainer's Sacrifice Grimoire gives your Voidwalker an emergency shield.",
			[18] = "Create Soulstone: use one on yourself before risky pulls, so a death puts you back where you fell.",
			[20] = "Succubus or Incubus quest (same quest giver as the Voidwalker). Demon Armor replaces Demon Skin: train it. The Voidwalker still tanks best alone.",
			[30] = "Felhunter quest: Strahad Farsan near Ratchet (The Barrens), the Tome of the Cabal chain. Its Spell Lock silences casters.",
			[40] = "Felsteed is a class quest on Forever: free mount speed. Ask your warlock trainer to start it.",
		},
	},
	quests = {
		[95998] = CAMPING, -- The Great Outdoors (Northshire)
		[96608] = CAMPING, -- The Great Outdoors (Coldridge Valley)
		[96606] = CAMPING, -- The Great Outdoors (Shadowglen)
		[96607] = CAMPING, -- The Great Outdoors (Deathknell)
		[96605] = CAMPING, -- The Great Outdoors (Camp Narache)
		[96604] = CAMPING, -- The Great Outdoors (Valley of Trials)
	},
	-- by route chapter name: shown on every step of that chapter, optionally for one class
	chapters = {
		["Duskwood & Redridge Mountains"] = { class = "HUNTER", text = UNDEAD },
		["Duskwood & Stranglethorn Vale"] = { class = "HUNTER", text = UNDEAD },
	},
}
