-- Leveling talent plans by class and spec: { talent name, rank to reach }, in the order to spend points.
-- The first plan of each class is the default. Marching Orders picks the plan your spent points match best,
-- or the one you chose in the menu. Talent names the client doesn't have are skipped, never suggested.
local _, ns = ...

local function Plan(spec, source, order, fill)
	return { spec = spec, source = source, order = order, fill = fill }
end

-- A plan that names the talents that matter, in order, as the guide gives them. The points in between go where the
-- next one needs them: to `fill` first, else to whatever that tree has open (Core/Talents.lua checks every step against the
-- game's own tree, so a row that's shut or a rank that doesn't exist is never suggested). must = never taken for one you left
-- out on purpose; late = not before its turn, even when a point is needed in that tree.
local function Key(spec, source, order, fill)
	return { spec = spec, source = source, order = order, fill = fill, key = true }
end

local function Worth(plan, worth)
	plan.worth = worth
	return plan
end

ns.TalentPlans = {
	WARLOCK = {
		-- Icy Veins' Forever leveling orders, each checked row by row against the
		-- Affliction takes Demonology at 31-41 and Wrack at 51. Worked out against Shadow Mastery and Wrack first (40) on Dec
		-- 21: within 1% from 31 to 60, and the guide's way has 15% more health on top. It stays.
		Plan("Affliction", "Icy Veins", {
			{ "Suppression", 4 }, { "Improved Corruption", 5 }, { "Grim Reach", 1 }, { "Improved Bane of Agony", 2 },
			{ "Grim Reach", 2 }, { "Improved Life Tap", 2 }, { "Nightfall", 2 }, { "Pandemic", 3 }, { "Siphon Life", 1 },
			{ "Demonic Embrace", 5 }, { "Demonic Aegis", 2 }, { "Fel Vitality", 3 }, { "Demonic Sacrifice", 1 },
			{ "Malevolence", 4 }, { "Shadow Mastery", 5 }, { "Wrack", 1 }, { "Malevolence", 5 }, { "Soul Siphon", 3 },
			{ "Improved Drains", 3 }, { "Fel Concentration", 2 },
		}),
		Plan("Demonology", "Icy Veins", {
			{ "Unholy Power", 5 }, { "Demonic Energies", 2 }, { "Fel Vitality", 3 }, { "Improved Voidwalker", 3 },
			{ "Master Summoner", 2 }, { "Demonic Brand", 3 }, { "Fel Domination", 1 }, { "Demonic Sacrifice", 1 },
			{ "Soul Link", 1 }, { "Demonic Knowledge", 3 }, { "Demonic Aegis", 1 }, { "Master Demonologist", 5 },
			{ "Demonic Pact", 1 }, { "Suppression", 4 }, { "Improved Corruption", 5 }, { "Improved Life Tap", 1 },
			{ "Improved Bane of Agony", 2 }, { "Pandemic", 3 }, { "Nightfall", 2 }, { "Improved Life Tap", 2 },
			{ "Amplify Curse", 1 }, { "Curse of Exhaustion", 1 },
		}),
		Plan("Destruction", "Icy Veins", {
			{ "Bane", 5 }, { "Aftermath", 5 }, { "Shadowburn", 1 }, { "Destructive Reach", 2 }, { "Ruin", 2 },
			{ "Conflagrate", 1 }, { "Agonizing Flames", 3 }, { "Intensity", 3 }, { "Fire and Brimstone", 2 },
			{ "Bane of Havoc", 1 }, { "Shadow and Flame", 5 }, { "Incinerate", 1 }, { "Suppression", 4 },
			{ "Demonic Embrace", 5 }, { "Demonic Aegis", 2 }, { "Fel Vitality", 3 }, { "Demonic Sacrifice", 1 },
			{ "Improved Life Tap", 2 }, { "Fire and Brimstone", 3 }, { "Ruin", 4 },
		}),
	},
	DRUID = {
		Plan("Feral", "Marching Orders research (Nov 15)", {
			{ "Ferocity", 5 }, { "Feral Swiftness", 2 }, { "Furor", 3 }, { "Feral Charge", 1 }, { "Sharpened Claws", 2 },
			{ "Savage Fury", 2 }, { "Predatory Discipline", 1 }, { "Predatory Strikes", 3 }, { "Blood Frenzy", 1 },
			{ "Leader of the Pack", 1 }, { "Natural Instinct", 2 }, { "Blood Frenzy", 2 }, { "Lacerate", 1 },
			{ "Rend and Tear", 5 }, { "Shifting Power", 1 }, { "Primal Bite", 1 }, { "Heart of the Wild", 5 },
			{ "Naturalist", 5 }, { "Genesis", 5 }, { "Nature's Majesty", 2 }, { "Nature's Reach", 2 },
		}),
		-- now: Improved Wrath is Starlight Wrath (faster Wrath and Starfire), Improved Moonfire is Moon and Stars,
		-- Improved Starfire is a 2-point stun, and Moonfury's row holds Dreamstate, which does nothing for leveling. The
		-- guide's milestones stand: Insect Swarm 25, Eclipse done 34, Vengeance 39, Moonkin Form 40.
		Plan("Balance", "Method", {
			{ "Starlight Wrath", 5 }, { "Moonglow", 3 }, { "Nature's Reach", 2 }, { "Nature's Majesty", 2 },
			{ "Nature's Splendor", 1 }, { "Moon and Stars", 2 }, { "Insect Swarm", 1 }, { "Genesis", 4 },
			{ "Nature's Grace", 1 }, { "Eclipse", 3 }, { "Vengeance", 5 }, { "Genesis", 5 },
			{ "Moonkin Form", 1 }, { "Nature's Focus", 5 }, { "Naturalist", 5 }, { "Reflection", 3 },
			{ "Improved Starfire", 2 }, { "Heart of the Wild", 5 },
		}),
	},
	PALADIN = {
		Plan("Retribution", "Maxroll", {
			{ "Benediction", 5 }, { "Conviction", 3 }, { "Sanctified Judgement", 2 }, { "Seal of Command", 1 },
			{ "Pursuit of Justice", 2 }, { "Sanctified Judgement", 3 }, { "Improved Judgement", 1 },
			{ "Two-Handed Weapon Specialization", 3 }, { "Sacred Arbiter", 1 }, { "Improved Judgement", 2 },
			{ "Vengeance", 3 }, { "Repentance", 1 }, { "Deflection", 1 }, { "Champion of the Light", 5 },
			{ "Unsealed Wrath", 1 }, { "Divine Strength", 5 }, { "Reverence", 2 }, { "Improved Seals", 5 },
			{ "Divine Intellect", 5 }, { "Precision", 3 },
		}),
		-- with its exact levels (Pursuit of Justice to 21, Redoubt from 22, Holy Shield 42, Reckoning to 47).
		Plan("Protection", "Icy Veins", {
			{ "Benediction", 5 }, { "Conviction", 3 }, { "Improved Judgement", 2 }, { "Pursuit of Justice", 2 },
			{ "Redoubt", 5 }, { "Precision", 3 }, { "Sacred Duty", 2 }, { "Shield Specialization", 2 },
			{ "Templar's Bulwark", 1 }, { "Toughness", 2 }, { "Swift Judgement", 1 }, { "Improved Righteous Fury", 3 },
			{ "Anticipation", 1 }, { "Holy Shield", 1 }, { "Reckoning", 5 }, { "Iron Creed", 3 }, { "Anticipation", 5 },
			{ "Shieldsworn", 1 }, { "Toughness", 3 }, { "Sanctified Judgement", 3 }, { "Sacred Arbiter", 1 },
		}),
	},
	HUNTER = {
		-- numbers. A simulated fight, set to the damage split of a real hunter's
		-- (pet 47%, Auto Shot 23%, Serpent Sting 8.5%, hawks 8%, Claw 6%), run through the game's own tree:
		--   * Unleashed Fury and Frenzy to 5/5 (1.9% and 1.8% damage a point) where Method stops at 4 and takes Pathfinding
		--     (6% faster Cheetah): even until your mount, 3% more damage from then on.
		--   * Improved Stings (0.5% a point) where Method takes Efficiency, which adds no damage.
		-- Everything else in the guide held up: nothing else in reach beats it by more than half a percent.
		-- at = points spent before the row opens (Intimidation 20, Frenzy 25, Bestial Wrath 30), so a
		-- character off the order never gets a talent it can't take yet; first = take it the moment
		-- its row opens (a hunter with Unleashed Fury at 5/5 from the old order still gets Bestial Wrath at 40).
		Worth(Plan("Beast Mastery", "Method, tuned by our own math", {
			{ "Deadly Aspects", 5 }, { "Focused Fire", 2 }, { "Improved Revive Pet", 2 }, { "Endurance Training", 1 },
			{ "Bestial Swiftness", 1 }, { "Unleashed Fury", 4 }, { "Summon Hawk", 1 }, { "Unleashed Fury", 5 },
			{ "Ferocity", 5 }, { "Intimidation", 1, at = 20 }, { "Bestial Discipline", 2 }, { "Frenzy", 5, at = 25 },
			{ "Bestial Wrath", 1, at = 30, first = true },
			{ "Lethal Attacks", 5 }, { "Careful Aim", 5 }, { "Improved Stings", 3 }, { "Rapid Killing", 2 },
			{ "Trueshot Aura", 1 }, { "Mortal Shots", 4 },
		}, { { "Frenzy", 5 }, { "Unleashed Fury", 5 }, { "Pathfinding", 2 }, { "Improved Revive Pet", 2 } }), { -- a point short of a row: these first
			["Deadly Aspects"] = 0.3, ["Focused Fire"] = 1.0, ["Unleashed Fury"] = 1.9, ["Ferocity"] = 1.6, ["Frenzy"] = 1.8, ["Bestial Wrath"] = 7,
			["Bestial Discipline"] = 0.5, ["Lethal Attacks"] = 0.9, ["Careful Aim"] = 0.6, ["Improved Stings"] = 0.5, ["Rapid Killing"] = 0.3,
			["Trueshot Aura"] = 0.8, ["Mortal Shots"] = 0.1, ["Summon Hawk"] = 9,
		}),
	},
}

-- The other five. Read that day in Icy Veins' Forever leveling guides,
-- Method's mage guide, gamingcy's mage table and wow4evernews' roundup of the nine builds; the levels they give agree with
-- five points a row. Every name, rank and row of all nine is checked against the game's own trees (tests/trees.lua).
ns.TalentPlans.MAGE = {
	-- Frostbite 15-17, Ice Lance 20, Ice Shards 3 before Shatter 25-27, Ice Block 29, Fingers of Frost 30-31, Cold Snap 32,
	-- Ice Barrier 40, Winter's Chill 41-45, then Arcane. Improved Frostbolt first: each point is 4 to 5% more
	-- Frostbolts, a point of Precision 2% fewer misses. Arcane Focus and Piercing Ice, which the guides name, aren't in the
	-- game's tree; ten Arcane points buy Arcane Concentration (one spell in ten is free).
	Key("Frost", "Icy Veins, Method", {
		{ "Improved Frostbolt", 5 }, { "Frostbite", 3 }, { "Precision", 2 }, { "Ice Lance", 1, must = true },
		{ "Ice Shards", 3 }, { "Shatter", 3, must = true }, { "Ice Shards", 5 }, { "Ice Block", 1, must = true }, { "Fingers of Frost", 2, must = true },
		{ "Cold Snap", 1 }, { "Improved Cone of Cold", 3 }, { "Frost Channeling", 3 }, { "Improved Blizzard", 1 }, { "Ice Barrier", 1, must = true },
		{ "Winter's Chill", 5 }, { "Arctic Reach", 2 }, { "Wand Specialization", 2 }, { "Arcane Resilience", 3 }, { "Arcane Concentration", 5 },
		{ "Permafrost", 3 },
	}, { "Improved Frost Nova", "Permafrost", "Frost Warding", "Improved Blizzard" }),
}
ns.TalentPlans.WARRIOR = {
	-- Improved Rend 10-12, Improved Overpower 15-16, Spearing Strike 25, Sweeping Strikes 30, Mortal Strike 40.
	Key("Arms", "Icy Veins", {
		{ "Improved Rend", 3 }, { "Improved Overpower", 2, must = true }, { "Improved Charge", 2 }, { "Improved Tactical Mastery", 3 }, { "Anger Management", 1 },
		{ "Spearing Strike", 1, must = true }, { "Sweeping Strikes", 1, must = true }, { "Bloodthrill", 2, must = true }, { "Weaponmaster", 2 },
		{ "Improved Slam", 2 }, { "Weaponmaster", 5 }, { "Mortal Strike", 1, must = true }, { "Lingering Rage", 5 }, { "Reckless Swings", 1 }, { "Improved Bloodrage", 2 },
	}, { "Improved Heroic Strike", "Deep Wounds", "Impale", "Two-Handed Weapon Specialization", "Deflection", "Cruelty", "Unbridled Wrath" }),
	-- Death Wish 30, Improved Whirlwind 35-36, Flurry 37-39, Bloodthirst 40.
	Key("Fury", "Icy Veins", {
		{ "Death Wish", 1, must = true }, { "Improved Whirlwind", 2, must = true }, { "Flurry", 3, must = true }, { "Bloodthirst", 1, must = true }, { "Enrage", 5 },
		{ "Reckless Swings", 1 }, { "Gore Drinker", 2 }, { "Improved Heroic Strike", 3 }, { "Improved Rend", 2 }, { "Deflection", 5 }, { "Improved Tactical Mastery", 3 },
	}, { "Cruelty", "Unbridled Wrath", "Dual Wield Specialization", "Improved Execute", "Furious Precision", "Improved Berserker Rage", "Lingering Rage", "Blood Craze" }),
}
ns.TalentPlans.ROGUE = {
	-- Riposte 20, Blade Flurry 30, Flash of Steel 35-39, Adrenaline Rush 40, then Assassination. Improved Sinister Strike and
	-- Murder, which the guide names, aren't in the game's tree: Efficient Strikes is the same 5 Energy off Sinister
	-- Strike. The points in between by what they add (3 to 4% a point: Efficient Strikes, Flawless Execution, Dual Wield
	-- Specialization, Aggression; about 1%: the rest).
	Key("Combat", "Icy Veins", {
		{ "Efficient Strikes", 2, must = true }, { "Riposte", 1 }, { "Flawless Execution", 1, must = true }, { "Aggression", 3, must = true },
		{ "Blade Flurry", 1, must = true }, { "Dual Wield Specialization", 2, must = true }, { "Flash of Steel", 5 }, { "Adrenaline Rush", 1, must = true },
		{ "Malice", 5 }, { "Ruthlessness", 3 }, { "Remorseless Attacks", 2 }, { "Lethality", 2 }, { "Improved Slice and Dice", 3 }, { "Cold Blood", 1 },
		{ "Improved Poisons", 4 },
	}, { "Precision", "Deflection", "Coup de Grace", "Weapon Expertise", "Endurance", "Hack and Slash", "Lightning Reflexes" }),
}
ns.TalentPlans.PRIEST = {
	-- Wand Specialization first, Mind Flay 22, Vampiric Embrace 27, Darkness 37-41, Shadowform 42, Meditation, then Silence.
	-- Between them by what they add: Improved Shadow Word: Pain (a third more damage for the same mana), Improved
	-- Mind Flay and Shadow Weaving (3 to 4% a point) before Improved Mind Blast. Shadow Affinity and Improved Power Word:
	-- Fortitude, which the guide names, aren't in the game's tree.
	Key("Shadow", "Icy Veins", {
		{ "Wand Specialization", 2 }, { "Spirit Tap", 5 }, { "Improved Shadow Word: Pain", 2 }, { "Mind Flay", 1, must = true }, { "Improved Mind Flay", 2 },
		{ "Vampiric Embrace", 1, must = true }, { "Shadow Weaving", 3, must = true }, { "Devouring Contagion", 2 }, { "Darkness", 5 }, { "Shadowform", 1, must = true },
		{ "Twin Disciplines", 5 }, { "Meditation", 3 }, { "Silence", 1, late = true },
	}, { "Shadow Focus", "Improved Mind Blast", "Mental Strength", "Shadow Reach", "Improved Power Word: Shield" }),
}
ns.TalentPlans.SHAMAN = {
	-- Shamanistic Focus 20, Stormstrike 25, Improved Stormstrike 30, Tidal Focus and Mindfulness 33-40, Water Shield 46,
	Key("Enhancement", "Icy Veins", {
		{ "Shamanistic Focus", 1, must = true }, { "Stormstrike", 1, must = true }, { "Improved Stormstrike", 2, must = true }, { "Tidal Focus", 5 }, { "Mindfulness", 3, must = true },
		{ "Maelstrom Weapon", 1 }, { "Water Shield", 1, must = true }, { "Elemental Focus", 1, must = true }, { "Flurry", 5, late = true },
	}, { "Thundering Strikes", "Mental Dexterity", "Ancestral Knowledge", "Elemental Weapons", "Improved Ghost Wolf", "Mental Quickness", "Convection", "Concussion", "Totemic Focus", "Improved Healing Wave" }),
}

-- The default plan's order for each class (older code and tests read this).
ns.TalentOrders = {}
for class, plans in pairs(ns.TalentPlans) do
	ns.TalentOrders[class] = plans[1].order
end
