-- of every line). No leveling page for a Holy paladin exists: they get none rather than an old habit.
local _, ns = ...

local function More(class, spec, guide)
	ns.PressGuide[class] = ns.PressGuide[class] or {}
	if not ns.PressGuide[class][spec] then ns.PressGuide[class][spec] = guide end
end

More("WARLOCK", "Demonology", {
	source = "leveling guides, Dec 2026",
	every = { { "Corruption" } },
	{ "Every mob", { "Searing Pain", "Corruption", "Bane of Agony", "Drain Life", "Shoot" }, "Your demon goes first. Searing Pain brands the target from 25: the demon's next hits are stronger. Corruption and Bane of Agony on what lives long enough, the wand to finish.", accent = "green" },
	{ "Which demon", { "Summon Imp", "Summon Voidwalker", "Summon Succubus", "Summon Felhunter" }, "Imp to 10, Voidwalker to 20 and for elites, then the Succubus or Incubus for most quests, the Felhunter against casters from 30. Keep Demonic Sacrifice until you have Demonic Pact at 40.", accent = "blue" },
	{ "Two or more", { "Corruption", "Bane of Agony", "Rain of Fire" }, "The demon on one, Corruption and Bane of Agony on the others. Rain of Fire from range, from 20.", accent = "yellow" },
	{ "In trouble", { "Fear", "Howl of Terror", "Death Coil" }, "Healthstone, the Voidwalker's Sacrifice, Fear, then Howl of Terror from 40 and Death Coil from 42.", accent = "red" },
})
More("WARLOCK", "Destruction", {
	source = "leveling guides, Dec 2026",
	every = { { "Immolate" } },
	{ "Every mob", { "Shadow Bolt", "Immolate", "Conflagrate", "Shadowburn", "Shoot" }, "Your demon first. Shadow Bolt from far away, then Immolate, and keep it up. Conflagrate just before it ends, Shadowburn on what's about to die. Incinerate from 40 while Immolate burns.", accent = "green" },
	{ "Two or more", { "Bane of Havoc", "Rain of Fire" }, "Bane of Havoc from 33 on the one that lasts, never together with Bane of Agony. Rain of Fire from range.", accent = "yellow" },
	{ "Before 40", { "Corruption", "Bane of Agony" }, "Even its own guide says so: Affliction or Demonology are quicker until 40.", accent = "blue" },
})
More("WARRIOR", "Fury", {
	source = "leveling guides, Dec 2026",
	every = { { "Battle Shout" } },
	{ "Every mob", { "Charge", "Rend", "Overpower", "Victory Rush", "Execute", "Heroic Strike" }, "Charge, Rend on what lasts, Overpower after a dodge, Victory Rush after a kill, Execute to finish. Heroic Strike with spare rage.", accent = "green" },
	{ "From 30", { "Berserker Stance", "Berserker Rage", "Whirlwind", "Bloodthirst" }, "Charge in Battle Stance, then Berserker Stance and Berserker Rage. Whirlwind from 36, Bloodthirst every time it's ready from 40.", accent = "green" },
	{ "Two or more", { "Demoralizing Shout", "Whirlwind", "Cleave" }, "Demoralizing Shout first, Whirlwind, Cleave in place of Heroic Strike. Death Wish makes you take more damage.", accent = "yellow" },
	{ "In trouble", { "Retaliation", "Intimidating Shout", "Disarm", "Pummel" }, "Retaliation when several hit you, Intimidating Shout and walk away, Disarm the big hitter. Pummel stops a caster from 38.", accent = "red" },
})
More("WARRIOR", "Protection", {
	source = "leveling guides, Dec 2026",
	every = { { "Rend" } },
	{ "Every mob", { "Rend", "Revenge", "Shield Slam", "Sunder Armor", "Victory Rush" }, "Rend early, Revenge every time it lights up, Shield Slam from 40. Sunder Armor on tough ones, Victory Rush when you're hurt.", accent = "green" },
	{ "Two or more", { "Thunder Clap", "Demoralizing Shout", "Revenge", "Cleave" }, "Thunder Clap as they arrive, Demoralizing Shout, Revenge and Shield Slam. Cleave with spare rage.", accent = "yellow" },
})
More("PALADIN", "Protection", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Seal of Fury", "Holy Strike", "Consecration", "Exorcism" }, "Seal of Fury always up: its Judgement taunts. Holy Strike every time it's ready, Consecration when there's mana, Exorcism on undead and demons.", accent = "green" },
	{ "Always on", { "Retribution Aura", "Blessing of Kings", "Swift Judgement" }, "Retribution Aura while you level, and Blessing of Kings. Swift Judgement is your spare taunt.", accent = "blue" },
})
More("ROGUE", "Assassination", {
	source = "leveling guides, Dec 2026",
	every = { { "Slice and Dice" } },
	{ "Every mob", { "Mutilate", "Slice and Dice", "Shank", "Cold Blood", "Eviscerate" }, "Sinister Strike or Backstab until 40, then Mutilate with a dagger in each hand. Slice and Dice up, Shank every time it's ready, Eviscerate at five points with Cold Blood on it.", accent = "green" },
})
More("ROGUE", "Subtlety", {
	source = "leveling guides, Dec 2026",
	every = { { "Slice and Dice" } },
	{ "Every mob", { "Premeditation", "Ambush", "Ghostly Strike", "Hemorrhage", "Eviscerate" }, "Open from stealth: Premeditation, then Ambush, Garrote or Cheap Shot. Ghostly Strike, and Hemorrhage in place of Sinister Strike. Slice and Dice up, Eviscerate at five points.", accent = "green" },
	{ "Two or more", { "Cheap Shot", "Evasion", "Blade Flurry" }, "Cheap Shot one, Evasion, and Blade Flurry if you have it.", accent = "yellow" },
	{ "In trouble", { "Vanish", "Gouge", "Blind", "Kidney Shot" }, "Vanish. Or Gouge, Blind or Kidney Shot, and bandage.", accent = "red" },
})
do -- (the leveling page of the combat rogue leaves both out)
	local combat = ns.PressGuide.ROGUE and ns.PressGuide.ROGUE.Combat
	if combat then
		table.insert(combat, 2, { "In between", { "Slice and Dice", "Shank" }, "Slice and Dice on anything that lasts. Shank from 24 every time it's ready: 5 Energy, it can't miss and gives 15 back.", accent = "green" })
	end
end
More("HUNTER", "Marksmanship", {
	source = "leveling guides, Dec 2026",
	every = { { "Serpent Sting" } },
	{ "Every mob", { "Hunter's Mark", "Serpent Sting", "Aimed Shot", "Arcane Shot" }, "Hunter's Mark, Serpent Sting, Aimed Shot, Arcane Shot. Keep a pet: Lone Wolf isn't for leveling, and Sniper Shot not before 60.", accent = "green" },
	{ "Two or more", { "Volley", "Multi-Shot" }, "Volley has a 30-second wait and only hits what its middle can see.", accent = "yellow" },
})
More("SHAMAN", "Elemental", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Lightning Bolt", "Flame Shock", "Earth Shock" }, "Lightning Bolt from far away, Flame Shock on what lasts, Earth Shock when it reaches you. Chain Lightning from 32 only when it's free or you have mana to spare.", accent = "green" },
	{ "Two or more", { "Fire Nova", "Magma Totem", "Chain Lightning" }, "Fire Nova and Magma Totem on groups.", accent = "yellow" },
})
More("SHAMAN", "Restoration", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Lightning Shield", "Lightning Bolt", "Healing Wave", "Riptide" }, "Totems first, Lightning Shield, from 20 Water Shield, Lightning Bolt from far away. Heal with Healing Wave and Riptide.", accent = "green" },
	{ "In trouble", { "Frost Shock", "Earthbind Totem", "Grounding Totem", "Nature's Swiftness" }, "Frost Shock and Earthbind Totem to get away, Grounding Totem against a cast, Nature's Swiftness with a big heal from 30.", accent = "red" },
	{ "Alone or not", { "Chain Heal" }, "Slow alone, says its own guide: level as Enhancement or Elemental and heal dungeons.", accent = "blue" },
})
More("PRIEST", "Holy", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Power Word: Shield", "Holy Fire", "Smite", "Shadow Word: Pain", "Shoot" }, "Power Word: Shield, Holy Fire or Mind Blast, Smite, Shadow Word: Pain, then the wand.", accent = "green" },
	{ "Two or more", { "Holy Nova" }, "Holy Nova on groups only once Searing Light makes it cheap.", accent = "yellow" },
})
More("PRIEST", "Discipline", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Power Word: Shield", "Holy Fire", "Smite", "Penance", "Mind Blast", "Shoot" }, "Power Word: Shield, Holy Fire, Smite. From 30 Penance while Holy Fire burns, Mind Blast, Shadow Word: Pain, then the wand.", accent = "green" },
})
More("DRUID", "Restoration", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Thorns", "Moonfire", "Insect Swarm", "Wrath", "Rejuvenation" }, "Thorns, Moonfire or Insect Swarm, Wrath, and Rejuvenation on yourself. One of the harder ways to level.", accent = "green" },
	{ "Two or more", { "Entangling Roots" }, "Entangling Roots on the extra one.", accent = "yellow" },
})
More("MAGE", "Fire", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Pyroblast", "Fireball", "Fire Blast", "Blast Wave" }, "Fireball to 20. Then open with Pyroblast from far away and press Fire Blast every time it's ready: it feeds Heating Up from 25. Blast Wave when they reach you.", accent = "green" },
})
More("MAGE", "Arcane", {
	source = "leveling guides, Dec 2026",
	{ "Every mob", { "Arcane Missiles", "Arcane Blast", "Arcane Wrath" }, "Arcane Missiles when Missile Barrage lights up: they're free. One or two Arcane Blasts from 20, then other spells. Arcane Wrath from 25.", accent = "green" },
})
