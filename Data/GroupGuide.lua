-- Your job in a dungeon group, by class and role, at any level. What five
-- strangers expect of you, in the spells you have: the ones you don't have yet show gray. Plain Classic group play plus what
local _, ns = ...

-- each line: { when, { spells }, how, accent = kit color }
ns.GroupGuide = {
	WARRIOR = {
		tank = {
			{ "Pull", { "Charge", "Bloodrage", "Defensive Stance" }, "Look at the healer's mana first. Charge in or shoot one, Defensive Stance, and bring them back to the group.", accent = "blue" },
			{ "Hold them all", { "Demoralizing Shout", "Thunder Clap", "Revenge", "Sunder Armor" }, "Demoralizing Shout and Thunder Clap reach the whole pack. Revenge whenever it lights up, and a Sunder Armor on each.", accent = "green" },
			{ "One gets away", { "Taunt", "Mocking Blow", "Challenging Shout" }, "Taunt the one running for the healer. Challenging Shout when it's several.", accent = "yellow" },
			{ "In trouble", { "Shield Block", "Last Stand", "Shield Wall" }, "Shield Block against the big hitter. Last Stand and Shield Wall early, not at 10%.", accent = "red" },
		},
		damage = {
			{ "Let the tank go first", { "Battle Shout" }, "Battle Shout, count to three, then hit what the tank hits. No Charge ahead of them.", accent = "blue" },
			{ "On a pack", { "Sweeping Strikes", "Cleave", "Whirlwind" }, "Once the tank has them all. Sweeping Strikes and Cleave on two, Whirlwind on more.", accent = "green" },
			{ "Help out", { "Pummel", "Shield Bash", "Hamstring" }, "Stop heals and big casts. Hamstring runners before they fetch friends.", accent = "yellow" },
			{ "Leave it out", { "Intimidating Shout" }, "Not in a dungeon: scared mobs come back with the next pack.", accent = "red" },
		},
	},
	PALADIN = {
		tank = {
			{ "Before the pull", { "Righteous Fury", "Devotion Aura", "Blessing of Kings" }, "Righteous Fury on, always: without it nothing sticks to you.", accent = "blue" },
			{ "Hold them all", { "Consecration", "Holy Shield", "Holy Strike", "Judgement" }, "Pull them together and stand on Consecration. Holy Strike and Judgement on the one the others are killing.", accent = "green" },
			{ "One gets away", { "Hammer of Justice", "Judgement", "Blessing of Protection" }, "Stun it, then Judgement. Blessing of Protection on the healer sends it back to you.", accent = "yellow" },
			{ "In trouble", { "Templar's Bulwark", "Divine Protection", "Lay on Hands" }, "Templar's Bulwark first: it soaks a whole health bar. Lay on Hands takes all your mana.", accent = "red" },
		},
		healer = {
			{ "Before the pull", { "Oath of Light", "Blessing of Wisdom", "Blessing of Kings", "Concentration Aura" }, "A blessing on everyone. Oath of Light on the tank once you have it.", accent = "blue" },
			{ "Keep them up", { "Flash of Light", "Holy Light", "Holy Shock" }, "Flash of Light for most of it, Holy Light when the tank drops under half, Holy Shock while you move.", accent = "green" },
			{ "Clean them up", { "Purify", "Cleanse" }, "Poison and disease from Purify, magic too once you have Cleanse.", accent = "yellow" },
			{ "In trouble", { "Blessing of Protection", "Lay on Hands", "Hammer of Justice" }, "Blessing of Protection on a caster that's being hit, never on the tank. Lay on Hands on the tank.", accent = "red" },
		},
		damage = {
			{ "Let the tank go first", { "Blessing of Might", "Blessing of Wisdom" }, "Righteous Fury off. Might on the fighters, Wisdom on the casters, then the tank's target.", accent = "blue" },
			{ "On a pack", { "Consecration" }, "Only once the tank has them all.", accent = "green" },
			{ "Help out", { "Hammer of Justice", "Cleanse", "Blessing of Protection" }, "Stun the healer mob. Cleanse poison and disease. Blessing of Protection on whoever pulled it off the tank.", accent = "yellow" },
			{ "In trouble", { "Lay on Hands", "Holy Light" }, "You can heal: when the healer is down or dry, do it.", accent = "red" },
		},
	},
	HUNTER = {
		damage = {
			{ "Let the tank go first", { "Hunter's Mark", "Auto Shot", "Aimed Shot" }, "Mark the first target, count to three, then shoot what the tank hits.", accent = "green" },
			{ "Your pet", { "Growl", "Mend Pet" }, "Growl off: it takes mobs from the tank. Keep the pet on the tank's target, and call it back from fire.", accent = "yellow" },
			{ "Keep one out of the fight", { "Freezing Trap" }, "Lay it in front of you, shoot the marked mob and let it run in. No Multi-Shot near it.", accent = "blue" },
			{ "On a pack", { "Multi-Shot", "Volley", "Explosive Trap" }, "Once the tank has them all.", accent = "green" },
			{ "If it turns to you", { "Feign Death", "Concussive Shot" }, "Feign Death. And no Aspect of the Pack in a fight: one hit dazes the whole group.", accent = "red" },
		},
	},
	ROGUE = {
		damage = {
			{ "Before the pull", { "Stealth", "Sap" }, "Sap a humanoid before the tank goes in: agree on which one. You open the locked doors and chests, too.", accent = "blue" },
			{ "Every fight", { "Slice and Dice", "Sinister Strike", "Eviscerate" }, "Stand behind the mob: it can't parry there. Slice and Dice first, then Eviscerate at five points.", accent = "green" },
			{ "Stop the casters", { "Kick", "Gouge", "Kidney Shot", "Blind" }, "Every heal and every big cast. Kick first, then the stuns.", accent = "yellow" },
			{ "If it turns to you", { "Feint", "Evasion", "Vanish" }, "Feint early, Evasion if you're too late.", accent = "red" },
		},
	},
	PRIEST = {
		healer = {
			{ "Before the pull", { "Power Word: Fortitude", "Inner Fire" }, "Fortitude on everyone. Drink whenever you're under half: they'll wait.", accent = "blue" },
			{ "Keep them up", { "Renew", "Heal", "Greater Heal", "Flash Heal" }, "Renew early, Heal or Greater Heal on the tank. Flash Heal only when someone's about to drop: it eats your mana.", accent = "green" },
			{ "Several are hurt", { "Prayer of Healing", "Holy Nova", "Power Word: Shield" }, "Prayer of Healing for the group. The shield for whoever pulled by accident.", accent = "green" },
			{ "Clean them up", { "Dispel Magic", "Cure Disease", "Abolish Disease", "Shackle Undead" }, "Dispel fast. Shackle Undead keeps one undead out of the fight.", accent = "yellow" },
			{ "It looks at you", { "Fade", "Psychic Scream" }, "Fade, and stand next to the tank. Psychic Scream only when all is lost: they come back with more.", accent = "red" },
		},
		damage = {
			{ "Let the tank go first", { "Shadow Word: Pain", "Vampiric Embrace", "Mind Flay" }, "A few seconds for the tank, then Shadow Word: Pain on what will live a while. Mind Blast last: it makes the most threat.", accent = "green" },
			{ "Help the healer", { "Vampiric Embrace", "Power Word: Shield", "Power Word: Fortitude" }, "Vampiric Embrace heals your party for a part of what you do. Fortitude on everyone.", accent = "blue" },
			{ "Stop and hold", { "Silence", "Shackle Undead", "Dispel Magic" }, "Silence a healer or a big cast. Shackle one undead out of the fight.", accent = "yellow" },
			{ "Leave it out", { "Psychic Scream" }, "Not in a dungeon: scared mobs come back with the next pack. Fade instead.", accent = "red" },
		},
	},
	SHAMAN = {
		healer = {
			{ "Keep them up", { "Healing Wave", "Lesser Healing Wave", "Chain Heal", "Riptide" }, "Healing Wave on the tank, Lesser Healing Wave in a hurry, Chain Heal when several are hurt.", accent = "green" },
			{ "Totems", { "Mana Spring Totem", "Healing Stream Totem", "Strength of Earth Totem", "Tremor Totem" }, "One of each element, where the group stands. Tremor against mobs that scare people.", accent = "blue" },
			{ "Clean up and stop", { "Cure Poison", "Cure Disease", "Purge", "Earth Shock" }, "Earth Shock stops a cast, and the lowest rank does it for next to no mana.", accent = "yellow" },
			{ "In trouble", { "Nature's Swiftness", "Earthbind Totem", "Reincarnation" }, "Carry an Ankh: if everyone dies you get up and bring them back.", accent = "red" },
		},
		damage = {
			{ "Let the tank go first", { "Windfury Weapon", "Stormstrike", "Lightning Bolt" }, "Never Rockbiter in a group: it makes threat. A few seconds for the tank, then their target.", accent = "green" },
			{ "Totems", { "Strength of Earth Totem", "Windfury Totem", "Mana Spring Totem", "Grounding Totem" }, "Strength and Windfury where the fighters stand, Mana Spring for the healer.", accent = "blue" },
			{ "Stop and strip", { "Earth Shock", "Purge" }, "Earth Shock on every heal and big cast. Purge takes the good magic off a mob.", accent = "yellow" },
			{ "Save the run", { "Lesser Healing Wave", "Earthbind Totem", "Reincarnation" }, "You can heal: help when it gets close. An Ankh in your bags saves everyone the run back.", accent = "red" },
		},
	},
	MAGE = {
		damage = {
			{ "Before the pull", { "Arcane Intellect", "Conjure Water", "Conjure Food" }, "Intellect on everyone with a mana bar, and water for them. The less they wait, the faster you all go.", accent = "blue" },
			{ "Keep one out of the fight", { "Polymorph" }, "The marked one, as the tank pulls, and again before it wakes. Keep your area damage away from it.", accent = "yellow" },
			{ "On the tank's target", { "Frostbolt", "Fireball", "Scorch" }, "A few seconds for the tank, then one mob at a time.", accent = "green" },
			{ "On a pack", { "Blizzard", "Flamestrike", "Cone of Cold", "Arcane Explosion" }, "Once the tank has hit them all. From far away: Blizzard or Flamestrike.", accent = "green" },
			{ "Stop casts, lift curses", { "Counterspell", "Remove Lesser Curse" }, "Counterspell the healer mob. You're one of two classes that can lift a curse.", accent = "yellow" },
			{ "If it turns to you", { "Ice Block", "Blink", "Frost Nova" }, "Walk to the tank, not away. Frost Nova holds them, but they hit whoever is closest.", accent = "red" },
		},
	},
	WARLOCK = {
		damage = {
			{ "Before the pull", { "Create Healthstone", "Create Soulstone", "Ritual of Summoning" }, "A Healthstone for everyone, a Soulstone on the healer. With two helpers you bring the last one in.", accent = "blue" },
			{ "Your demon", { "Summon Imp", "Summon Felhunter", "Summon Voidwalker" }, "The Imp: its Blood Pact is health for the whole group. The Voidwalker only with Torment off, or it takes mobs from the tank.", accent = "yellow" },
			{ "Every fight", { "Corruption", "Bane of Agony", "Shadow Bolt", "Shoot" }, "Damage over time on what will live ten seconds, Shadow Bolt on the tank's target. Life Tap between pulls, not when the healer is dry.", accent = "green" },
			{ "On a pack", { "Rain of Fire", "Hellfire" }, "Once the tank has them all. Hellfire hurts you, too: tell the healer.", accent = "green" },
			{ "Keep one out of the fight", { "Banish", "Seduction", "Enslave Demon" }, "Banish a demon or an elemental, the Succubus holds a humanoid. No Fear in here: they come back with the next pack.", accent = "red" },
		},
	},
	DRUID = {
		tank = {
			{ "Pull", { "Mark of the Wild", "Thorns", "Enrage", "Faerie Fire (Feral)" }, "Mark on everyone, Thorns on you: that's threat for free. Enrage, then Faerie Fire to bring them in.", accent = "blue" },
			{ "Hold them all", { "Demoralizing Roar", "Swipe", "Maul", "Lacerate" }, "Demoralizing Roar and Swipe for the pack, Maul and Lacerate on the one the others are killing.", accent = "green" },
			{ "One gets away", { "Growl", "Challenging Roar", "Bash" }, "Growl at the one running for the healer. Challenging Roar when it's several.", accent = "yellow" },
			{ "In trouble", { "Frenzied Regeneration", "Bash" }, "Frenzied Regeneration early, not at 10%. Bash buys the healer a few seconds.", accent = "red" },
		},
		healer = {
			{ "Before the pull", { "Mark of the Wild", "Thorns" }, "Mark on everyone, Thorns on the tank.", accent = "blue" },
			{ "Keep them up", { "Rejuvenation", "Regrowth", "Healing Touch", "Swiftmend", "Wild Growth" }, "Rejuvenation on the tank before the first hit lands. Regrowth in a hurry, Healing Touch for the big holes.", accent = "green" },
			{ "Clean them up", { "Remove Curse", "Cure Poison", "Abolish Poison" }, "You're one of two classes that can lift a curse.", accent = "yellow" },
			{ "Keep one out of the fight", { "Hibernate", "Entangling Roots" }, "Hibernate puts a beast or a dragonkin to sleep. Entangling Roots holds one in place, away from you.", accent = "yellow" },
			{ "In trouble", { "Nature's Swiftness", "Tranquility", "Rebirth", "Innervate" }, "Rebirth brings someone back in the middle of the fight: the tank first.", accent = "red" },
		},
		damage = {
			{ "Let the tank go first", { "Prowl", "Rake", "Shred", "Moonfire", "Wrath" }, "A few seconds for the tank, then their target. As a cat, stay behind the mob.", accent = "green" },
			{ "On a pack", { "Hurricane", "Swipe" }, "Once the tank has them all.", accent = "green" },
			{ "Help out", { "Mark of the Wild", "Innervate", "Rebirth", "Remove Curse" }, "Innervate the healer when they're dry. Rebirth brings someone back in the middle of the fight.", accent = "blue" },
			{ "If it turns to you", { "Cower", "Bear Form" }, "Cower as a cat. Bear Form when the tank is down: you can hold one long enough.", accent = "red" },
		},
	},
}

-- Pictures for the spells above and in Data/RaidBuilds.lua, for when the game hasn't handed over its own (UI/PageCombat.lua asks it first).
for name, icon in pairs({
	["Abolish Disease"] = "Spell_Nature_NullifyDisease", ["Abolish Poison"] = "Spell_Nature_NullifyPoison_02", Ambush = "Ability_Rogue_Ambush", ["Arcane Blast"] = "Spell_Arcane_Blast",
	["Arcane Intellect"] = "Spell_Holy_MagicalSentry", ["Arcane Missiles"] = "Spell_Nature_StarFall", ["Arcane Power"] = "Spell_Nature_Lightning", ["Arcane Wrath"] = "Spell_Arcane_Blast", ["Aspect of the Hawk"] = "Spell_Nature_RavenForm",
	["Bane of Havoc"] = "Ability_Warlock_BaneofHavoc", Banish = "Spell_Shadow_Cripple", Barkskin = "Spell_Nature_StoneClawTotem", Bash = "Ability_Druid_Bash", ["Bear Form"] = "Ability_Racial_BearForm",
	["Blessing of Protection"] = "Spell_Holy_SealOfProtection", ["Blessing of Wisdom"] = "Spell_Holy_SealOfWisdom", Blind = "Spell_Shadow_MindSteal", Bloodthirst = "Spell_Nature_BloodLust",
	["Chain Heal"] = "Spell_Nature_HealingWaveGreater", ["Chain Lightning"] = "Spell_Nature_ChainLightning", ["Challenging Roar"] = "Ability_Druid_ChallangingRoar", ["Challenging Shout"] = "Ability_BullRush",
	Cleanse = "Spell_Holy_Renew", Cleave = "Ability_Warrior_Cleave", ["Cold Blood"] = "Spell_Ice_Lament", Combustion = "Spell_Fire_SealOfFire", ["Concentration Aura"] = "Spell_Holy_MindSooth",
	Conflagrate = "Spell_Fire_Fireball", ["Conjure Food"] = "INV_Misc_Food_10", Counterspell = "Spell_Frost_IceShock", Cower = "Ability_Druid_Cower", ["Create Healthstone"] = "INV_Stone_04",
	["Create Soulstone"] = "Spell_Shadow_SoulGem", ["Cure Disease"] = "Spell_Holy_NullifyDisease", ["Cure Poison"] = "Spell_Nature_NullifyPoison", ["Deadly Poison"] = "Ability_Rogue_DualWeild",
	["Death Mark"] = "Ability_Hunter_MarkedForDeath", ["Death Wish"] = "Spell_Shadow_DeathPact", ["Demonic Sacrifice"] = "Spell_Shadow_PsychicScream", ["Dismiss Pet"] = "Spell_Nature_SpiritWolf",
	["Dispel Magic"] = "Spell_Holy_DispelMagic", ["Enslave Demon"] = "Spell_Shadow_EnslaveDemon", Fade = "Spell_Magic_LesserInvisibilty", ["Faerie Fire (Feral)"] = "Spell_Nature_FaerieFire",
	Feint = "Ability_Rogue_Feint", ["Fire Blast"] = "Spell_Fire_Fireball", Fireball = "Spell_Fire_FlameBolt", ["Flame Shock"] = "Spell_Fire_FlameShock", Flamestrike = "Spell_Fire_SelfDestruct",
	["Flash of Light"] = "Spell_Holy_FlashHeal", ["Frenzied Regeneration"] = "Ability_BullRush", ["Ghostly Strike"] = "Spell_Shadow_Curse", ["Greater Heal"] = "Spell_Holy_GreaterHeal",
	["Grounding Totem"] = "Spell_Nature_GroundingTotem", Growl = "Ability_Physical_Taunt", Hamstring = "Ability_ShockWave", Heal = "Spell_Holy_Heal", ["Healing Stream Totem"] = "INV_Spear_04",
	["Healing Touch"] = "Spell_Nature_HealingTouch", ["Healing Wave"] = "Spell_Nature_MagicImmunity", Hellfire = "Spell_Fire_Incinerate", Hemorrhage = "Spell_Shadow_LifeDrain", Hibernate = "Spell_Nature_Sleep",
	["Holy Nova"] = "Spell_Holy_HolyNova", ["Holy Shield"] = "Spell_Holy_BlessingOfProtection", ["Holy Shock"] = "Spell_Holy_SearingLight", Incinerate = "Spell_Fire_Burnout",
	["Inner Fire"] = "Spell_Holy_InnerFire", ["Inner Focus"] = "Spell_Frost_WindWalkOn", Innervate = "Spell_Nature_Lightning", ["Instant Poison"] = "Ability_Poisons", ["Kidney Shot"] = "Ability_Rogue_KidneyShot",
	["Last Stand"] = "Spell_Holy_AshesToAshes", ["Light's Vigil"] = "Spell_Holy_SurgeOfLight", ["Lightning Mastery"] = "Spell_Lightning_LightningBolt01", ["Mana Tide Totem"] = "Spell_Frost_SummonWaterElemental",
	["Mocking Blow"] = "Ability_Warrior_PunishingBlow", ["Mongoose Bite"] = "Ability_Hunter_SwiftStrike", ["Moonkin Form"] = "Spell_Nature_ForceOfNature", Mutilate = "Ability_Rogue_ShadowStrikes",
	["Nature's Swiftness"] = "Spell_Nature_RavenForm", ["Oath of Light"] = "Ability_Paladin_BeaconofLight", Penance = "Spell_Holy_Penance", ["Power Infusion"] = "Spell_Holy_PowerInfusion",
	["Power Word: Fortitude"] = "Spell_Holy_WordFortitude", ["Prayer of Healing"] = "Spell_Holy_PrayerOfHealing02", ["Prayer of Mending"] = "Spell_Holy_PrayerOfMendingtga", Preparation = "Spell_Shadow_AntiShadow",
	["Presence of Mind"] = "Spell_Nature_EnchantArmor", ["Primal Bite"] = "Ability_Druid_Mangle2", Pummel = "INV_Gauntlets_04", Purge = "Spell_Nature_Purge", Purify = "Spell_Holy_Purify",
	Pyroblast = "Spell_Fire_Fireball02", ["Rage of the Farseer"] = "Spell_Nature_BloodLust", ["Raptor Strike"] = "Ability_MeleeDamage", Rebirth = "Spell_Nature_Reincarnation",
	["Reckless Swings"] = "Ability_CriticalStrike", Recklessness = "Ability_CriticalStrike", Reincarnation = "Spell_Nature_Reincarnation", Rejuvenation = "Spell_Nature_Rejuvenation",
	["Remove Curse"] = "Spell_Holy_RemoveCurse", ["Remove Lesser Curse"] = "Spell_Nature_RemoveCurse", Renew = "Spell_Holy_Renew", Revenge = "Ability_Warrior_Revenge", ["Righteous Fury"] = "Spell_Holy_SealOfFury",
	Riptide = "Spell_Nature_Riptide", ["Ritual of Summoning"] = "Spell_Shadow_Twilight", Rupture = "Ability_Rogue_Rupture", Sap = "Ability_Sap", Scorch = "Spell_Fire_SoulBurn",
	["Seal of Fury"] = "Spell_Holy_SealOfFury", Seduction = "Spell_Shadow_MindSteal", ["Shackle Undead"] = "Spell_Nature_Slow", Shadowburn = "Spell_Shadow_ScourgeBuild", Shadowform = "Spell_Shadow_Shadowform",
	Shank = "INV_Weapon_ShortBlade_05", ["Shield Block"] = "Ability_Defend", ["Shield Slam"] = "INV_Shield_05", ["Shield Wall"] = "Ability_Warrior_ShieldWall", ["Shifting Power"] = "Ability_Druid_Dash",
	Silence = "Spell_Shadow_ImpPhaseShift", ["Slice and Dice"] = "Ability_Rogue_SliceDice", ["Sniper Shot"] = "Ability_Hunter_SniperShot", Stealth = "Ability_Stealth",
	["Strider Kick"] = "Ability_Hunter_Pet_TallStrider", ["Summon Felhunter"] = "Spell_Shadow_SummonFelHunter", ["Summon Imp"] = "Spell_Shadow_SummonImp", ["Summon Voidwalker"] = "Spell_Shadow_SummonVoidWalker",
	["Sunder Armor"] = "Ability_Warrior_Sunder", ["Swift Judgement"] = "Spell_Holy_RighteousFury", Swiftmend = "INV_Relics_IdolofRejuvenation", Taunt = "Spell_Nature_Reincarnation",
	["Templar's Bulwark"] = "Spell_Holy_BlessingOfProtection", Tranquility = "Spell_Nature_Tranquility", ["Tremor Totem"] = "Spell_Nature_TremorTotem", ["Vampiric Embrace"] = "Spell_Shadow_UnsummonBuilding",
	Volley = "Ability_Marksmanship", ["Wild Growth"] = "Ability_Druid_Flourish",
}) do ns.SpellArt[name] = ns.SpellArt[name] or icon end
