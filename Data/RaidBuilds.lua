-- Raid builds for every spec, and what to press on a boss with each
-- trees (tests/trees.lua), and that check settled the few points a page left unnamed:
--   WarcraftMaps' raid builds (they weigh Wowhead, Icy Veins, LePrestore, WoW Forever Builds and others against each other):
--     all but the ones below. MetaMMO: Affliction, Destruction, and the druid's cat, bear and healer. timesaver.gg: Balance.
--   Demonology: no raid build found that I'd trust, so there's none here. The page says so.
-- Hit against a boss, 17% for spells and 8% for weapons: classicwowforever.com's raid guides, timesaver.gg agrees on spells.
local _, ns = ...

-- "Fireball 5, Pyroblast 1*": the order to take them in; * = the moment its row opens.
local function Order(text)
	local out = {}
	for name, rank, star in text:gmatch("%s*([^,]-)%s+(%d+)(%*?)%s*,?") do out[#out + 1] = { name, tonumber(rank), first = star == "*" or nil } end
	return out
end

local MAPS, META = "WarcraftMaps", "MetaMMO"

-- agree: most guides give (nearly) the same points; without it they differ on the last few. hit = { needed, from talents }.
local function Build(spec, role, source, o)
	o.spec, o.role, o.source, o.raid = spec, role, source, true
	o.order = Order(o[1])
	o[1] = nil
	return o
end

ns.RaidBuilds = {
	MAGE = {
		Build("Arcane", "damage", MAPS, { "Improved Channeling 5, Arcane Concentration 5, Arcane Blast 1, Missile Barrage 2, Arcane Impact 3, Arcane Wrath 1, Arcane Meditation 3, Presence of Mind 1, Arcane Mind 5, Arcane Instability 3, Arcane Subtlety 2, Arcane Power 1*, Precision 3, Incineration 5, Ignite 5, Pyroblast 1, Improved Fire Blast 2, Accelerant 2, Heating Up 1",
			agree = true, hit = { 17, 6, "Precision" }, flask = "Supreme Power", play = {
				{ "The heart of it", { "Arcane Blast" }, "Each Arcane Blast makes the next one hit harder and cost more, up to four times. The stack is gone 18 seconds after the first one: build it again.", accent = "green" },
				{ "On cooldown", { "Arcane Wrath" }, "Every time it's ready, best with four Arcane Blasts stacked. Presence of Mind makes it instant.", accent = "green" },
				{ "When it lights up", { "Arcane Missiles" }, "Missile Barrage makes your next Arcane Missiles twice as fast and free. The best way to spend the end of a stack.", accent = "yellow" },
				{ "Burst", { "Arcane Power", "Presence of Mind", "Evocation" }, "Arcane Power early in a stack: 30% more damage for 15 seconds, and 30% more mana. Evocation once you're empty.", accent = "yellow" },
			} }),
		Build("Fire", "damage", MAPS, { "Accelerant 5, Ignite 5, Pyroblast 1, Improved Fire Blast 2, Incineration 2, Heating Up 1, Master of Elements 3, Incineration 3, Critical Mass 3, Incineration 5, Fire Power 3, Improved Scorch 2, Combustion 1*, Improved Scorch 3, Precision 3, Improved Channeling 5, Arcane Concentration 5, Missile Barrage 2, Arcane Subtlety 2, Arcane Impact 1, Arcane Blast 1",
			agree = true, hit = { 17, 6, "Precision" }, flask = "Supreme Power", play = {
				{ "First", { "Scorch" }, "Five Scorches. Each makes the boss take 3% more fire damage from you, up to 15%. One more before the 30 seconds run out.", accent = "green" },
				{ "Then", { "Fireball", "Fire Blast" }, "Fireball until something lights up. Fire Blast while you move.", accent = "green" },
				{ "When it lights up", { "Pyroblast" }, "Heating Up: every crit makes your next Pyroblast 25% faster, up to three times. Send it at three.", accent = "yellow" },
				{ "Burst", { "Combustion" }, "Combustion with five Scorches on the boss: your crit chance climbs with every hit until you've had three crits.", accent = "yellow" },
			} }),
		Build("Frost", "damage", MAPS, { "Improved Frostbolt 5, Precision 3, Ice Shards 5, Frost Channeling 2, Ice Lance 1, Shatter 3, Ice Block 1, Fingers of Frost 2, Cold Snap 1, Improved Cone of Cold 2, Winter's Chill 5, Ice Barrier 1*, Improved Cone of Cold 3, Frost Channeling 3, Improved Channeling 5, Arcane Concentration 5, Missile Barrage 2, Arcane Blast 1, Arcane Subtlety 2, Arcane Meditation 3",
			hit = { 17, 6, "Precision" }, flask = "Supreme Power", play = {
				{ "Always on", { "Ice Barrier" }, "Ice Barrier is more than a shield: 15% more frost damage for a minute, 20% while it holds. Put it back before it runs out.", accent = "blue" },
				{ "The heart of it", { "Frostbolt" }, "Frostbolt, again and again. It builds Winter's Chill on the boss.", accent = "green" },
				{ "When it lights up", { "Ice Lance", "Frostbolt" }, "Fingers of Frost: your next two spells hit as if the boss were frozen. Frostbolt first, Ice Lance last.", accent = "yellow" },
				{ "At five Winter's Chill", { "Cone of Cold" }, "Step in for a Cone of Cold: at five stacks it hits twice as hard. Then back out.", accent = "yellow" },
			} }),
	},
	WARRIOR = {
		Build("Arms", "damage", MAPS, { "Improved Rend 3, Deflection 2, Improved Overpower 2, Improved Tactical Mastery 3, Anger Management 1, Deep Wounds 3, Improved Heroic Strike 1, Spearing Strike 1, Impale 2, Two-Handed Weapon Specialization 3, Sweeping Strikes 1, Bloodthrill 2, Weaponmaster 5, Improved Slam 2, Mortal Strike 1*, Cruelty 5, Unbridled Wrath 5, Enrage 4, Booming Voice 5",
			hit = { 8 }, flask = "Titans", play = {
				{ "Always on the boss", { "Rend" }, "Rend, all fight long: your hits on a bleeding boss can light up Overpower.", accent = "green" },
				{ "On cooldown", { "Mortal Strike", "Overpower", "Spearing Strike" }, "Mortal Strike first, Overpower the moment it lights up, Spearing Strike when you're short: it gives you 15 rage.", accent = "green" },
				{ "Rage to spare", { "Slam", "Heroic Strike" }, "Slam in between. Heroic Strike only with rage you'd waste.", accent = "yellow" },
				{ "Under 20%", { "Execute", "Recklessness" }, "Save Recklessness for this part.", accent = "yellow" },
			} }),
		Build("Fury", "damage", MAPS, { "Cruelty 5, Unbridled Wrath 5, Furious Precision 3, Enrage 2, Dual Wield Specialization 5, Death Wish 1, Reckless Swings 1, Enrage 4, Improved Execute 1, Improved Whirlwind 2, Flurry 3, Bloodthirst 1*, Improved Execute 2, Improved Berserker Rage 2, Improved Heroic Strike 3, Improved Rend 3, Improved Tactical Mastery 3, Improved Overpower 2, Anger Management 1, Deep Wounds 3, Impale 2",
			agree = true, hit = { 8 }, flask = "Titans", play = {
				{ "On cooldown", { "Bloodthirst", "Whirlwind" }, "Berserker Stance. Bloodthirst every time it's ready, Whirlwind right after.", accent = "green" },
				{ "Rage to spare", { "Heroic Strike" }, "Heroic Strike only when both are down and your rage would overflow.", accent = "yellow" },
				{ "Burst", { "Death Wish", "Reckless Swings", "Recklessness" }, "Death Wish is 20% more damage for 30 seconds. Reckless Swings when you're short on rage.", accent = "yellow" },
				{ "Under 20%", { "Execute", "Bloodthirst" }, "Execute, and Bloodthirst when it's ready.", accent = "yellow" },
			} }),
		Build("Protection", "tank", MAPS, { "Shield Specialization 5, Improved Revenge 3, Anticipation 2, Last Stand 1, Defiance 3, Master of Defense 2, Vanguard 1, Anticipation 5, Concussion Blow 1, Focused Rage 3, Improved Shield Wall 1, Bastion 5, Shield Slam 1*, Improved Shield Wall 2, Cruelty 5, Unbridled Wrath 5, Enrage 5, Deflection 4",
			hit = { 8 }, flask = "Titans", note = "For dungeons, take Improved Thunder Clap to 3 and leave Anticipation at 2.", play = {
				{ "The heart of it", { "Shield Slam", "Revenge", "Sunder Armor" }, "Shield Slam every time, Revenge when it lights up, Sunder Armor to five and keep it there.", accent = "green" },
				{ "Every few seconds", { "Shield Block", "Demoralizing Shout", "Thunder Clap" }, "Every block gives you 5 rage. Keep the shout and Thunder Clap on the boss.", accent = "blue" },
				{ "Rage to spare", { "Heroic Strike", "Cleave" }, "Heroic Strike on one, Cleave on two.", accent = "yellow" },
				{ "In trouble", { "Last Stand", "Shield Wall" }, "Early, and say it out loud, so the healers know what comes after.", accent = "red" },
			} }),
	},
	PALADIN = {
		Build("Holy", "healer", MAPS, { "Spiritual Focus 5, Healing Light 3, Reverence 2, Illumination 5, Oath of Light 1, Infusion of Light 2, Divine Precision 2, Holy Shock 1, Purifying Power 1, Holy Conduit 1, Consecrated Ground 2, Holy Power 5, Light's Vigil 1*, Divine Intellect 5, Sacred Duty 2, Benediction 5, Sanctified Judgement 3, Conviction 3, Pursuit of Justice 2",
			agree = true, flask = "Distilled Wisdom", note = "For dungeons, Divine Favor and Boundless Light are worth it over the Retribution points.", play = {
				{ "Before the pull", { "Oath of Light", "Blessing of Wisdom" }, "Oath of Light on the tank you heal: every heal on them is bigger for an hour.", accent = "blue" },
				{ "Most of the time", { "Flash of Light", "Holy Light" }, "Flash of Light. When one crits, Holy Light is a second faster: use it then.", accent = "green" },
				{ "Before a big hit", { "Light's Vigil", "Holy Shock" }, "Light's Vigil on the tank first: your next Holy Shock on them heals the whole party.", accent = "yellow" },
				{ "Help out", { "Cleanse", "Blessing of Protection", "Lay on Hands" }, "Cleanse fast. Blessing of Protection on anyone but the tank. Lay on Hands before it's too late.", accent = "red" },
			} }),
		Build("Protection", "tank", MAPS, { "Redoubt 5, Precision 3, Sacred Duty 2, Toughness 2, Templar's Bulwark 1, Shield Specialization 2, Swift Judgement 1, Anticipation 1, Improved Righteous Fury 3, Holy Shield 1, Reckoning 3, Toughness 5, Iron Creed 3, Anticipation 4, Shieldsworn 1*, Anticipation 5, Benediction 5, Improved Judgement 2, Sanctified Judgement 3, Conviction 3, Pursuit of Justice 2, Sacred Arbiter 1",
			hit = { 8, 3, "Precision" }, flask = "Titans", play = {
				{ "Always on", { "Righteous Fury", "Seal of Fury", "Holy Shield" }, "Without Righteous Fury nothing sticks to you. Holy Shield before the hits come.", accent = "blue" },
				{ "On cooldown", { "Holy Strike", "Judgement", "Swift Judgement", "Consecration" }, "Holy Strike hits with your shield, and you take 6% less for the next 6 seconds. Consecration when there's more than the boss.", accent = "green" },
				{ "In trouble", { "Templar's Bulwark", "Lay on Hands" }, "Templar's Bulwark soaks as much as your whole health bar for 8 seconds.", accent = "red" },
			} }),
		Build("Retribution", "damage", MAPS, { "Benediction 5, Conviction 3, Sanctified Judgement 2, Seal of Command 1, Pursuit of Justice 2, Sanctified Judgement 3, Improved Judgement 1, Two-Handed Weapon Specialization 3, Sacred Arbiter 1, Improved Judgement 2, Vengeance 3, Repentance 1, Vindication 1, Champion of the Light 5, Unsealed Wrath 1*, Divine Strength 5, Improved Seals 5, Holy Conduit 2, Divine Intellect 5, Precision 3",
			agree = true, hit = { 8, 3, "Precision" }, flask = "Titans", play = {
				{ "The trick", { "Seal of Command", "Seal of Righteousness" }, "Unsealed Wrath: your swings store up to three copies of the seal you have on. Switch seals and your next hit sets them all off.", accent = "green" },
				{ "On cooldown", { "Judgement", "Holy Strike" }, "Judge once at the start. Holy Strike keeps that Judgement on the boss for you.", accent = "green" },
				{ "Under 20%", { "Hammer of Wrath" }, "Hammer of Wrath, every time it's ready.", accent = "yellow" },
				{ "Help out", { "Blessing of Might", "Cleanse", "Blessing of Protection" }, "Might on the fighters, Cleanse when the healers are busy, Protection on a caster in trouble.", accent = "blue" },
			} }),
	},
	HUNTER = {
		Build("Beast Mastery", "damage", MAPS, { "Deadly Aspects 5, Focused Fire 2, Endurance Training 3, Bestial Swiftness 1, Unleashed Fury 5, Summon Hawk 1, Ferocity 5, Intimidation 1, Bestial Discipline 2, Frenzy 5, Bestial Wrath 1*, Lethal Attacks 5, Careful Aim 5, Efficiency 3, Rapid Killing 2, Trueshot Aura 1, Mortal Shots 4",
			hit = { 8 }, flask = "Titans", play = {
				{ "Keep up", { "Hunter's Mark", "Serpent Sting", "Summon Hawk" }, "Mark and Serpent Sting on the boss, two hawks out all fight long (18 seconds each).", accent = "green" },
				{ "On cooldown", { "Aimed Shot", "Multi-Shot", "Arcane Shot" }, "Right after an Auto Shot, so you don't lose one. Arcane Shot only once both hawks are out: they share a cooldown.", accent = "green" },
				{ "Burst", { "Bestial Wrath", "Rapid Fire" }, "Bestial Wrath and Rapid Fire together, as soon as the tank has a lead.", accent = "yellow" },
				{ "Your pet, your threat", { "Mend Pet", "Feign Death" }, "Growl off. Call the pet back when the floor burns. Feign Death before you pass the tank.", accent = "red" },
			} }),
		Build("Marksmanship", "damage", MAPS, { "Lethal Attacks 5, Careful Aim 5, Rapid Killing 2, Improved Stings 3, Trueshot Aura 1, Mortal Shots 5, Improved Arcane Shot 4, Ranged Weapon Specialization 5, Sniper Shot 1*, Improved Arcane Shot 5, Lone Wolf 1, Efficiency 5, Rapid Recuperation 2, Barrage 1, Deadly Aspects 5, Improved Tracking 5",
			hit = { 8 }, flask = "Titans", play = {
				{ "Before the pull", { "Dismiss Pet", "Hunter's Mark" }, "Send the pet away: Lone Wolf is 15% more damage without one.", accent = "blue" },
				{ "Keep up", { "Serpent Sting" }, "Serpent Sting again when it drops. It also keeps your mana coming while you shoot.", accent = "green" },
				{ "On cooldown", { "Arcane Shot", "Aimed Shot", "Sniper Shot" }, "Open with Sniper Shot. Then Arcane Shot and Aimed Shot whenever they're ready, and Sniper Shot again only while both are cooling down.", accent = "green" },
				{ "Burst, and your threat", { "Rapid Fire", "Feign Death" }, "Rapid Fire once the tank has a lead. Feign Death before you pass them.", accent = "yellow" },
			} }),
		Build("Survival", "damage", MAPS, { "Improved Tracking 5, Savage Strikes 2, Survivalist 3, Surefooted 3, Clever Traps 2, Predator's Edge 5, Expose Prey 2, Strider Kick 1, Resourcefulness 2, Lightning Reflexes 5, Lacerating Strikes 1*, Lethal Attacks 5, Careful Aim 5, Improved Stings 3, Rapid Killing 2, Trueshot Aura 1, Mortal Shots 4",
			hit = { 8, 3, "Surefooted" }, flask = "Titans", play = {
				{ "Keep up", { "Hunter's Mark", "Serpent Sting" }, "The Mark counts twice for you: hits on a marked boss can light up Mongoose Bite.", accent = "green" },
				{ "When it lights up", { "Mongoose Bite", "Raptor Strike" }, "Step in and bite: it bleeds for another 21 seconds. Raptor Strike, then step back out for your next Auto Shot.", accent = "yellow" },
				{ "On cooldown", { "Strider Kick", "Aimed Shot" }, "They share a cooldown: Strider Kick when you're in close, Aimed Shot when you're not.", accent = "green" },
				{ "Your threat", { "Feign Death", "Aspect of the Hawk" }, "Feign Death before you pass the tank. Track what you're fighting: it's 5% more damage.", accent = "red" },
			} }),
	},
	ROGUE = {
		Build("Assassination", "damage", MAPS, { "Malice 5, Ruthlessness 3, Improved Slice and Dice 3, Lethality 2, Vigor 1, Blood Splatter 1, Cold Blood 1, Vile Poisons 3, Improved Poisons 2, Venom 1, Relentless Strikes 5, Seal Fate 3, Mutilate 1*, Efficient Strikes 2, Coup de Grace 3, Precision 3, Puncturing Wounds 3, Endurance 2, Composure 2, Flawless Execution 1, Weapon Expertise 2, Aggression 1, Opportunity 1",
			agree = true, hit = { 8, 3, "Precision" }, flask = "Titans", play = {
				{ "Keep up", { "Slice and Dice", "Rupture" }, "Slice and Dice first and always. Then Rupture.", accent = "green" },
				{ "Combo points", { "Mutilate", "Shank" }, "Mutilate gives two at a time and hits half again as hard on a poisoned target. Shank strengthens your poisons for 6 seconds.", accent = "green" },
				{ "Burst", { "Cold Blood", "Eviscerate" }, "Cold Blood makes the next one a crit. Eviscerate when Rupture is up anyway.", accent = "yellow" },
				{ "Before and during", { "Instant Poison", "Deadly Poison", "Kick", "Feint" }, "Poison on both weapons, always. Feint before you pass the tank.", accent = "red" },
			} }),
		Build("Combat", "damage", MAPS, { "Efficient Strikes 2, Coup de Grace 3, Precision 3, Deflection 3, Endurance 2, Composure 2, Aggression 3, Flawless Execution 1, Weapon Expertise 2, Blade Flurry 1, Dual Wield Specialization 2, Hack and Slash 5, Flash of Steel 5, Adrenaline Rush 1*, Malice 5, Ruthlessness 3, Improved Slice and Dice 3, Lethality 2, Vigor 2, Cold Blood 1",
			agree = true, hit = { 8, 3, "Precision" }, flask = "Titans", play = {
				{ "Keep up", { "Slice and Dice" }, "Slice and Dice first, and all fight long: everything else rides on it.", accent = "green" },
				{ "Combo points", { "Shank", "Sinister Strike" }, "Shank whenever it's ready: it gives energy back. Sinister Strike for the rest.", accent = "green" },
				{ "Finishers", { "Eviscerate", "Rupture" }, "At five points, with Slice and Dice still running.", accent = "yellow" },
				{ "Burst", { "Adrenaline Rush", "Blade Flurry" }, "Adrenaline Rush and Blade Flurry together. Blade Flurry also hits a second target: save it for when there is one.", accent = "yellow" },
			} }),
		Build("Subtlety", "damage", MAPS, { "Opportunity 5, Improved Ambush 3, Dirty Deeds 2, Serrated Blades 3, Initiative 3, Premeditation 1, Ghostly Strike 1, Elusiveness 2, Hemorrhage 1, Preparation 1, Master of Deception 3, Boot Knife 5, Death Mark 1*, Malice 5, Ruthlessness 3, Improved Slice and Dice 3, Lethality 2, Vigor 2, Blood Splatter 1, Vile Poisons 3, Cold Blood 1",
			hit = { 8 }, flask = "Titans", play = {
				{ "Keep up", { "Hemorrhage", "Rupture", "Slice and Dice" }, "Hemorrhage makes the boss take 40% more from your Rupture and Garrote for 15 seconds.", accent = "green" },
				{ "Combo points", { "Shank", "Ghostly Strike", "Ambush" }, "Shank gives two extra and a cheaper finisher. After Ghostly Strike you can Ambush without Stealth.", accent = "green" },
				{ "Burst", { "Death Mark", "Preparation" }, "Death Mark stores what you deal for 6 seconds and deals it again: start it with full energy and a fresh Rupture. Preparation gives you a second one.", accent = "yellow" },
				{ "Your threat", { "Feint", "Vanish" }, "Feint before you pass the tank.", accent = "red" },
			} }),
	},
	PRIEST = {
		Build("Discipline", "healer", MAPS, { "Twin Disciplines 5, Mental Strength 5, Improved Power Word: Shield 3, Meditation 3, Soul Warding 1, Inner Focus 1, Mental Agility 2, Penance 1, Renewed Hope 5, Divine Aegis 3, Mental Agility 3, Power Infusion 1*, Holy Specialization 5, Divine Fury 5, Inspiration 3, Improved Renew 3, Improved Healing 3, Holy Binding 1",
			agree = true, flask = "Distilled Wisdom", play = {
				{ "First", { "Power Word: Shield" }, "The shield goes on before the damage lands. For a while after it, your heals on that target crit more.", accent = "green" },
				{ "Then", { "Penance", "Flash Heal", "Greater Heal" }, "Penance every time it's ready. Your crits leave a second shield behind.", accent = "green" },
				{ "Help out", { "Power Infusion", "Dispel Magic" }, "Power Infusion on your best caster: 20% more for both of you, for 15 seconds.", accent = "blue" },
				{ "Mana and threat", { "Inner Focus", "Fade" }, "Inner Focus on your most expensive heal. Stop casting for a few seconds when you can: your mana comes back.", accent = "yellow" },
			} }),
		Build("Holy", "healer", MAPS, { "Improved Renew 3, Holy Specialization 2, Divine Fury 5, Inspiration 3, Twilight Focus 3, Improved Healing 3, Holy Binding 1, Litany of Light 1, Spirit of Redemption 1, Spiritual Guidance 5, Spiritual Healing 3, Prayer of Mending 1*, Twin Disciplines 5, Mental Strength 5, Meditation 3, Improved Power Word: Shield 3, Inner Focus 1, Soul Warding 1, Mental Agility 2",
			agree = true, flask = "Distilled Wisdom", play = {
				{ "Always going", { "Prayer of Mending", "Renew" }, "Prayer of Mending on the tank: it heals on the next hit and jumps on, up to five times.", accent = "green" },
				{ "Mix your heals", { "Flash Heal", "Greater Heal", "Heal" }, "Litany of Light pays a little mana back when a heal isn't the same as the one before. Try not to cast the same one twice in a row.", accent = "green" },
				{ "The whole group", { "Prayer of Healing", "Holy Nova" }, "When several are hurt. Holy Nova while you're moving with them.", accent = "yellow" },
				{ "Mana and threat", { "Inner Focus", "Fade" }, "Inner Focus on your most expensive heal, Fade when something looks at you.", accent = "yellow" },
			} }),
		Build("Shadow", "damage", MAPS, { "Shadow Focus 5, Improved Shadow Word: Pain 2, Improved Mind Blast 3, Mind Flay 1, Improved Mind Flay 2, Improved Mind Blast 4, Shadow Reach 1, Vampiric Embrace 1, Shadow Weaving 3, Shadow Reach 2, Dark Inspiration 5, Darkness 5, Shadowform 1*, Devouring Contagion 2, Silence 1, Twin Disciplines 5, Silent Resolve 3, Mental Strength 2, Meditation 3, Inner Focus 1, Twilight Focus 3",
			agree = true, hit = { 17, 5, "Shadow Focus" }, flask = "Supreme Power", play = {
				{ "Always on", { "Shadowform", "Vampiric Embrace", "Shadow Word: Pain" }, "Vampiric Embrace heals your party for 10% of what you do. Shadow Word: Pain again only when it's gone.", accent = "green" },
				{ "On cooldown", { "Mind Blast", "Mind Flay" }, "Mind Blast every time. Mind Flay in between, all the way to the end: each tick hits harder than the last.", accent = "green" },
				{ "With mana to spare", { "Devouring Plague" }, "Devouring Plague costs you half in this build.", accent = "yellow" },
				{ "Your threat", { "Fade" }, "Give the tank a few seconds before the first Mind Blast.", accent = "red" },
			} }),
	},
	SHAMAN = {
		Build("Elemental", "damage", MAPS, { "Concussion 5, Elemental Alacrity 3, Convection 5, Elemental Focus 1, Call of Flame 1, Eye of the Storm 3, Call of Flame 3, Call of Thunder 1, Lightning Overload 3, Trial by Fire 1, Elemental Fury 5, Lightning Mastery 1*, Tidal Focus 5, Mindfulness 3, Totemic Focus 2, Water Shield 1, Totemic Focus 5, Natural Grace 1, Mana Tide Totem 1, Thundering Strikes 4",
			hit = { 17, 5, "Tidal Focus" }, flask = "Supreme Power", play = {
				{ "Keep up", { "Flame Shock", "Water Shield" }, "Flame Shock lasts 9 seconds longer for you: put it back when it drops.", accent = "green" },
				{ "The heart of it", { "Lightning Bolt", "Chain Lightning" }, "Lightning Bolt on one, Chain Lightning on two or more.", accent = "green" },
				{ "Burst", { "Lightning Mastery" }, "Lightning Mastery: 15 seconds of faster Lightning Bolts, and Chain Lightning without a cooldown.", accent = "yellow" },
				{ "For the group", { "Mana Spring Totem", "Searing Totem", "Windfury Totem", "Mana Tide Totem" }, "Totems where your party stands. Mana Tide when they're at half.", accent = "blue" },
			} }),
		Build("Enhancement", "damage", MAPS, { "Thundering Strikes 5, Mental Dexterity 3, Ancestral Knowledge 2, Shamanistic Focus 1, Elemental Weapons 3, Ancestral Knowledge 3, Stormstrike 1, Flurry 5, Improved Stormstrike 2, Mental Quickness 2, Maelstrom Weapon 5, Rage of the Farseer 1*, Ancestral Knowledge 5, Spirit Weapons 1, Concussion 5, Convection 5, Elemental Devastation 3, Elemental Focus 1, Reverberation 3",
			hit = { 8 }, flask = "Titans", play = {
				{ "Always on", { "Windfury Weapon", "Lightning Shield", "Strength of Earth Totem", "Windfury Totem" }, "Imbue your weapon before the pull. Never Rockbiter in a raid: it makes threat.", accent = "blue" },
				{ "On cooldown", { "Stormstrike", "Earth Shock" }, "Stormstrike first: your next Lightning Bolt or Earth Shock hits 20% harder.", accent = "green" },
				{ "When it lights up", { "Lightning Bolt" }, "Five stacks of Maelstrom Weapon make Lightning Bolt instant, free and 75% stronger. Your best rank.", accent = "yellow" },
				{ "Burst", { "Rage of the Farseer" }, "Rage of the Farseer: 30% faster swings for 25 seconds.", accent = "yellow" },
			} }),
		Build("Restoration", "healer", MAPS, { "Improved Healing Wave 5, Tidal Focus 5, Mindfulness 3, Water Shield 1, Ancestral Healing 3, Mana Tide Totem 1, Tidal Mastery 2, Healing Way 3, Nature's Swiftness 1, Tidal Mastery 3, Purification 5, Riptide 1*, Tidal Mastery 5, Healing Focus 3, Restorative Totems 5, Ancestral Knowledge 5, Thundering Strikes 5",
			agree = true, flask = "Distilled Wisdom", play = {
				{ "Always going", { "Riptide" }, "Riptide on the tank, all fight long: Chain Heal that lands on them first heals half again as much.", accent = "green" },
				{ "Most of the time", { "Chain Heal", "Healing Wave", "Lesser Healing Wave" }, "Chain Heal when several are hurt, Healing Wave on the tank, Lesser Healing Wave in a hurry.", accent = "green" },
				{ "Totems", { "Mana Spring Totem", "Healing Stream Totem", "Mana Tide Totem", "Tremor Totem" }, "Mana Tide when the healers are at half. Tremor when the boss scares people.", accent = "blue" },
				{ "In trouble", { "Nature's Swiftness", "Reincarnation" }, "Nature's Swiftness, then Healing Wave: instant. Keep an Ankh on you.", accent = "red" },
			} }),
	},
	WARLOCK = {
		Build("Affliction", "damage", META, { "Suppression 5, Improved Corruption 5, Improved Bane of Agony 2, Pandemic 3, Malevolence 3, Nightfall 2, Siphon Life 1, Malevolence 4, Soul Siphon 3, Malevolence 5, Shadow Mastery 5, Wrack 1*, Improved Life Tap 2, Improved Drains 3, Demonic Embrace 5, Demonic Aegis 2, Fel Vitality 3, Demonic Sacrifice 1, Bane 3",
			hit = { 17, 5, "Suppression" }, flask = "Supreme Power", play = {
				{ "Before the pull", { "Demonic Sacrifice", "Create Healthstone", "Create Soulstone" }, "Sacrifice the Imp: 15% more shadow damage for two hours, as long as you don't summon again.", accent = "blue" },
				{ "Keep up", { "Corruption", "Bane of Agony", "Siphon Life" }, "All three, and each one again when it runs out, not before.", accent = "green" },
				{ "While they tick", { "Wrack" }, "Wrack: while you channel it, all three tick twice as fast.", accent = "green" },
				{ "When it lights up", { "Shadow Bolt", "Life Tap" }, "Nightfall makes one Shadow Bolt instant. Life Tap while you're moving anyway.", accent = "yellow" },
			} }),
		Build("Destruction", "damage", META, { "Improved Shadow Bolt 5, Bane 5, Ruin 5, Conflagrate 1, Agonizing Flames 3, Shadowburn 1, Bane of Havoc 1, Fire and Brimstone 3, Cataclysm 1, Shadow and Flame 5, Incinerate 1*, Cataclysm 3, Aftermath 2, Demonic Embrace 5, Demonic Aegis 2, Fel Vitality 3, Demonic Sacrifice 1, Suppression 5",
			hit = { 17, 5, "Suppression" }, flask = "Supreme Power", play = {
				{ "Before the pull", { "Demonic Sacrifice", "Create Healthstone", "Create Soulstone" }, "Demonic Sacrifice lasts two hours, as long as you don't summon again. The Imp is 15% more shadow damage; the tooltip names the demon for fire.", accent = "blue" },
				{ "Keep up", { "Immolate" }, "Incinerate hits 25% harder while it burns.", accent = "green" },
				{ "On cooldown", { "Conflagrate", "Shadowburn" }, "Conflagrate: 20% more shadow damage for 20 seconds, and your Immolate stays on. Shadowburn: 20% more fire damage.", accent = "green" },
				{ "In between", { "Incinerate", "Shadow Bolt" }, "Whichever the last one made stronger.", accent = "green" },
				{ "Two targets", { "Bane of Havoc" }, "Bane of Havoc on the second one: it takes 15% of everything you do to the first.", accent = "yellow" },
			} }),
	},
	DRUID = {
		Build("Balance", "damage", "timesaver.gg", { "Starlight Wrath 5, Moonglow 3, Nature's Reach 2, Nature's Majesty 2, Nature's Splendor 1, Moon and Stars 2, Insect Swarm 1, Genesis 4, Nature's Grace 1, Eclipse 3, Vengeance 5, Genesis 5, Moonkin Form 1*, Dreamstate 4, Nature's Focus 5, Naturalist 5, Reflection 3, Subtlety 3",
			hit = { 17, 4, "Nature's Reach" }, flask = "Supreme Power", play = {
				{ "Always on", { "Moonkin Form", "Moonfire", "Insect Swarm" }, "Moonkin Form gives everyone near you 3% crit. Moonfire and Insect Swarm again only when they're gone.", accent = "blue" },
				{ "The heart of it", { "Wrath", "Starfire" }, "Each Wrath makes your next two Starfires half a second faster, up to four. So two Wraths, then four Starfires, and again.", accent = "green" },
				{ "Help out", { "Innervate", "Rebirth" }, "Innervate a healer: you get most of it yourself. Rebirth brings someone back in the middle of the fight.", accent = "blue" },
				{ "Your threat", { "Barkskin" }, "This build takes 30% off it. Still, give the tank a few seconds. Barkskin if something hits you.", accent = "red" },
			} }),
		Build("Feral", "damage", META, { "Ferocity 5, Furor 5, Feral Swiftness 2, Feral Instinct 3, Shredding Attacks 3, Savage Fury 2, Predatory Strikes 3, Predatory Discipline 1, Sharpened Claws 2, Blood Frenzy 2, Leader of the Pack 1, Natural Instinct 2, Rend and Tear 5, Shifting Power 1*, Feral Charge 1, Thick Hide 1, Genesis 5, Nature's Majesty 2, Nature's Reach 2, Moon and Stars 2, Nature's Splendor 1",
			name = "Cat", hit = { 8, 4, "Nature's Reach" }, flask = "Titans", play = {
				{ "Keep up", { "Rake", "Rip" }, "Rake and Rip, always: you hit 15% harder while the boss bleeds.", accent = "green" },
				{ "Combo points", { "Shred" }, "Shred from behind, always.", accent = "green" },
				{ "Out of energy", { "Shifting Power" }, "Shifting Power turns mana into 40 energy on the spot.", accent = "yellow" },
				{ "Help out, and your threat", { "Innervate", "Rebirth", "Cower" }, "Innervate a healer, Rebirth a tank. Cower before you pass them.", accent = "blue" },
			} }),
		Build("Feral tank", "tank", META, { "Ferocity 5, Feral Instinct 3, Thick Hide 3, Feral Swiftness 2, Savage Fury 2, Sharpened Claws 2, Lacerate 1, Blood Frenzy 2, Leader of the Pack 1, Natural Instinct 2, Predatory Strikes 3, Natural Reaction 4, Primal Bite 1*, Natural Reaction 5, Rend and Tear 5, Feral Charge 1, Shredding Attacks 1, Heart of the Wild 5, Genesis 5, Nature's Reach 2",
			tree = "Feral Combat", name = "Bear", hit = { 8, 4, "Nature's Reach" }, flask = "Titans", play = {
				{ "Pull", { "Enrage", "Faerie Fire (Feral)" }, "Enrage before the pull, Faerie Fire to bring the boss to you.", accent = "blue" },
				{ "The heart of it", { "Primal Bite", "Lacerate" }, "Primal Bite every time it's ready. Lacerate to five and keep it there: you hit 15% harder while the boss bleeds.", accent = "green" },
				{ "Rage to spare", { "Maul", "Swipe" }, "Maul on one, Swipe on more.", accent = "yellow" },
				{ "Live longer", { "Demoralizing Roar", "Frenzied Regeneration" }, "Demoralizing Roar on the boss all fight long. Frenzied Regeneration early, and say so.", accent = "red" },
			} }),
		Build("Restoration", "healer", META, { "Nature's Focus 5, Reflection 3, Naturalist 2, Gift of Nature 5, Swiftmend 1, Improved Rejuvenation 3, Bloom 1, Living Spirit 3, Naturalist 5, Improved Regrowth 4, Wild Growth 1*, Improved Regrowth 5, Nature's Swiftness 1, Subtlety 3, Tranquil Spirit 2, Improved Tranquility 2, Genesis 5, Moonglow 3, Nature's Majesty 2, Nature's Splendor 1",
			agree = true, flask = "Distilled Wisdom", play = {
				{ "Always going", { "Rejuvenation", "Regrowth" }, "Rejuvenation on the tank, all fight long. Let them run out: Bloom heals once more at the end.", accent = "green" },
				{ "The whole group", { "Wild Growth", "Tranquility" }, "Wild Growth on the party that's hurt. Tranquility when it's the whole room.", accent = "green" },
				{ "Someone drops", { "Swiftmend", "Nature's Swiftness", "Healing Touch" }, "Swiftmend on anyone with Rejuvenation or Regrowth. Nature's Swiftness, then Healing Touch: instant.", accent = "red" },
				{ "Help out", { "Innervate", "Rebirth", "Remove Curse", "Abolish Poison" }, "Rebirth brings someone back in the middle of the fight.", accent = "blue" },
			} }),
	},
}

-- Below 60 these are plans too, for the specs that have no leveling plan of their own: a healer or a tank who levels in
-- dungeons, a mage who wants Fire. Same points, main tree first.
for class, builds in pairs(ns.RaidBuilds) do
	local plans, has = ns.TalentPlans[class], {}
	for _, p in ipairs(plans) do has[p.spec] = true end
	for _, b in ipairs(builds) do if not has[b.spec] and not b.tree then plans[#plans + 1] = b end end
end
