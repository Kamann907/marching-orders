-- Marching Orders: ready-made macros for the rest of the classes (Hunter, Paladin and Warlock are in Macros.lua). Same rules: each build gets k(spellName) -> known?, returns the macro body
-- for the spells you know, or nil when the macro has nothing to do yet. Bodies stay under 255.
local _, ns = ...
local Macros = ns.Macros

-- On the friend under your mouse, else your friendly target, else yourself.
local FRIEND = "[@mouseover,help,nodead][help,nodead][@player] "

local function First(k, ...)
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if k(name) then return name end
	end
end

-- A one-spell macro on your target.
local function One(name, spell, about)
	return {
		name = name, about = about, waits = spell,
		build = function(k)
			if not k(spell) then return nil end
			return "#showtooltip " .. spell .. "\n/cast " .. spell
		end,
	}
end

-- A helpful spell on a friend (mouseover / friendly target / you). Several spells = best known.
local function Friendly(name, about, ...)
	local spells = { ... }
	return {
		name = name, about = about, waits = spells[#spells],
		build = function(k)
			local spell = First(k, unpack(spells))
			if not spell then return nil end
			return "#showtooltip " .. spell .. "\n/cast " .. FRIEND .. spell
		end,
	}
end

Macros.WARRIOR = {
	{
		-- one press, one ability: the first one that's ready and lit up goes off
		name = "MO Strike", waits = "Heroic Strike",
		about = "Your main button: Overpower when it lights up, then Mortal Strike, then Spearing Strike. Heroic Strike until you have any of them.",
		build = function(k)
			if not k("Heroic Strike") then return nil end
			local list = {}
			for _, s in ipairs({ "Overpower", "Mortal Strike", "Bloodthirst", "Spearing Strike" }) do if k(s) then list[#list + 1] = s end end
			if #list == 0 or (#list == 1 and list[1] == "Overpower") then list[#list + 1] = "Heroic Strike" end
			return "#showtooltip " .. list[#list] .. "\n/startattack\n/cast " .. table.concat(list, "\n/cast ")
		end,
	},
	{
		name = "MO Charge", waits = "Charge",
		about = "Charge out of combat, Intercept in combat once you have it.",
		build = function(k)
			if not k("Charge") then return nil end
			local body = k("Intercept") and "[nocombat] Charge; Intercept" or "Charge"
			return "#showtooltip\n/startattack\n/cast " .. body
		end,
	},
	One("MO Rend", "Rend", "Rend on mobs that live a while (not on undead or elementals)."),
	{
		name = "MO Dump", waits = "a better main attack",
		about = "Heroic Strike with your next swing, for rage you'd waste. Hold Shift for Cleave.",
		build = function(k)
			if not (k("Heroic Strike") and (k("Mortal Strike") or k("Spearing Strike") or k("Bloodthirst") or k("Cleave"))) then return nil end
			return "#showtooltip\n/cast " .. (k("Cleave") and "[mod:shift] Cleave; " or "") .. "Heroic Strike"
		end,
	},
	{
		name = "MO Execute", waits = "Execute",
		about = "Execute under 20% health. Hold Shift for Slam.",
		build = function(k)
			if not k("Execute") then return nil end
			return "#showtooltip\n/cast " .. (k("Slam") and "[mod:shift] Slam; " or "") .. "Execute"
		end,
	},
	One("MO Victory", "Victory Rush", "Victory Rush: a free hit that heals you, right after a kill."),
	{
		name = "MO Shout", waits = "Battle Shout",
		about = "Battle Shout. Hold Shift for Demoralizing Shout.",
		build = function(k)
			if not k("Battle Shout") then return nil end
			return "#showtooltip\n/cast " .. (k("Demoralizing Shout") and "[mod:shift] Demoralizing Shout; " or "") .. "Battle Shout"
		end,
	},
	{
		name = "MO Group", waits = "Thunder Clap",
		about = "For two or more: Thunder Clap, or Sweeping Strikes once you have it. Hold Shift for Whirlwind (Berserker Stance).",
		build = function(k)
			local main = First(k, "Sweeping Strikes", "Thunder Clap")
			if not main then return nil end
			return "#showtooltip\n/cast " .. (k("Whirlwind") and "[mod:shift] Whirlwind; " or "") .. main
		end,
	},
	{
		name = "MO Kick", waits = "Shield Bash",
		about = "Stops a spell: Pummel in Berserker Stance, Shield Bash with a shield otherwise.",
		build = function(k)
			if not (k("Shield Bash") or k("Pummel")) then return nil end
			if k("Pummel") and k("Shield Bash") then return "#showtooltip\n/cast [stance:3] Pummel; Shield Bash" end
			local one = First(k, "Pummel", "Shield Bash")
			return "#showtooltip " .. one .. "\n/cast " .. one
		end,
	},
	{
		name = "MO Stance", waits = "Defensive Stance",
		about = "Swap Battle and Defensive Stance (Shift: Berserker Stance once you have it).",
		build = function(k)
			if not k("Defensive Stance") then return nil end
			return "#showtooltip\n/cast " .. (k("Berserker Stance") and "[mod:shift] Berserker Stance; " or "")
				.. "[stance:1] Defensive Stance; Battle Stance"
		end,
	},
	{
		name = "MO Save", waits = "Retaliation",
		about = "When it goes wrong: Retaliation with them in front of you. Hold Shift for Intimidating Shout.",
		build = function(k)
			local ret, shout = k("Retaliation"), k("Intimidating Shout")
			if not (ret or shout) then return nil end
			if not (ret and shout) then return "#showtooltip\n/cast " .. (ret and "Retaliation" or "Intimidating Shout") end
			return "#showtooltip\n/cast [mod:shift] Intimidating Shout; Retaliation"
		end,
	},
}

Macros.ROGUE = {
	{
		name = "MO Strike", waits = "Sinister Strike",
		about = "Your main button: Riposte when it lights up, otherwise Sinister Strike.",
		build = function(k)
			if not k("Sinister Strike") then return nil end
			return "#showtooltip Sinister Strike\n/startattack" .. (k("Riposte") and "\n/cast Riposte" or "") .. "\n/cast Sinister Strike"
		end,
	},
	{
		name = "MO Finish", waits = "Eviscerate",
		about = "Eviscerate. Hold Shift for Slice and Dice.",
		build = function(k)
			if not k("Eviscerate") then return nil end
			return "#showtooltip\n/cast " .. (k("Slice and Dice") and "[mod:shift] Slice and Dice; " or "") .. "Eviscerate"
		end,
	},
	{
		name = "MO Opener", waits = "Stealth",
		about = "Out of combat: Stealth. In Stealth: Cheap Shot (or Sinister Strike before you have it).",
		build = function(k)
			if not k("Stealth") then return nil end
			local open = First(k, "Cheap Shot", "Sinister Strike")
			return "#showtooltip\n/cast [nostealth,nocombat] Stealth" .. (open and ("; [stealth] " .. open) or "")
		end,
	},
	One("MO Kick", "Kick", "Kick: interrupts a spell."),
	{
		name = "MO Burst", waits = "Blade Flurry",
		about = "Blade Flurry: every hit lands on a second mob too. Hold Shift for Adrenaline Rush.",
		build = function(k)
			if not k("Blade Flurry") then return nil end
			return "#showtooltip\n/cast " .. (k("Adrenaline Rush") and "[mod:shift] Adrenaline Rush; " or "") .. "Blade Flurry"
		end,
	},
	{
		name = "MO Stop", waits = "Gouge",
		about = "Takes one out of the fight for a moment: Gouge, or Sap while you're in Stealth.",
		build = function(k)
			if not k("Gouge") then return nil end
			return "#showtooltip\n/cast " .. (k("Sap") and "[stealth] Sap; " or "") .. "Gouge"
		end,
	},
	{
		name = "MO Escape", waits = "Evasion",
		about = "Evasion when a fight goes bad. Shift: Sprint. Ctrl: Vanish once you have it.",
		build = function(k)
			local opts = {}
			if k("Vanish") then opts[#opts + 1] = "[mod:ctrl] Vanish" end
			if k("Sprint") then opts[#opts + 1] = "[mod:shift] Sprint" end
			if k("Evasion") then opts[#opts + 1] = "Evasion" end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
}

Macros.PRIEST = {
	Friendly("MO Heal", "Your best quick heal on the friend under your mouse, your friendly target, or you.",
		"Flash Heal", "Heal", "Lesser Heal"),
	Friendly("MO Shield", "Power Word: Shield on the friend under your mouse, your friendly target, or you.",
		"Power Word: Shield"),
	Friendly("MO Renew", "Renew on the friend under your mouse, your friendly target, or you.", "Renew"),
	{
		name = "MO Nuke", waits = "Smite",
		about = "Mind Blast when it's ready, otherwise Mind Flay (Smite until you have it).",
		build = function(k)
			if not k("Smite") then return nil end
			local flay = k("Mind Flay")
			local free = flay and "[nochanneling] " or "" -- pressing again doesn't cut Mind Flay short
			return "#showtooltip\n" .. (k("Mind Blast") and ("/cast " .. free .. "Mind Blast\n") or "") .. "/cast " .. free .. (flay and "Mind Flay" or "Smite")
		end,
	},
	{
		name = "MO Pain", waits = "Shadow Word: Pain",
		about = "Shadow Word: Pain. Hold Shift for Devouring Plague.",
		build = function(k)
			if not k("Shadow Word: Pain") then return nil end
			return "#showtooltip\n/cast " .. (k("Devouring Plague") and "[mod:shift] Devouring Plague; " or "") .. "Shadow Word: Pain"
		end,
	},
	{
		name = "MO Wand", waits = "Shoot",
		about = "Wand to finish a mob and get your mana back. Never toggles itself off.",
		build = function(k) return k("Shoot") and "#showtooltip Shoot\n/cast !Shoot" or nil end,
	},
	{
		name = "MO Scream", waits = "Psychic Scream",
		about = "Psychic Scream when several are on you. Hold Shift for Fade.",
		build = function(k)
			if not k("Psychic Scream") then return nil end
			return "#showtooltip\n/cast " .. (k("Fade") and "[mod:shift] Fade; " or "") .. "Psychic Scream"
		end,
	},
	{
		name = "MO Fort", waits = "Power Word: Fortitude",
		about = "Power Word: Fortitude on the friend under your mouse, or you. Hold Shift for Inner Fire.",
		build = function(k)
			if not k("Power Word: Fortitude") then return nil end
			return "#showtooltip\n/cast " .. (k("Inner Fire") and "[mod:shift] Inner Fire; " or "") .. FRIEND .. "Power Word: Fortitude"
		end,
	},
}

Macros.MAGE = {
	{
		name = "MO Nuke", waits = "Fireball",
		about = "Frostbolt (Fireball before you have it). Hold Shift for Fireball.",
		build = function(k)
			if k("Frostbolt") then
				return "#showtooltip\n/cast " .. (k("Fireball") and "[mod:shift] Fireball; " or "") .. "Frostbolt"
			end
			if not k("Fireball") then return nil end
			return "#showtooltip Fireball\n/cast Fireball"
		end,
	},
	{
		name = "MO Lance", waits = "Ice Lance",
		about = "Ice Lance, for a frozen mob: press it while your Frostbolt is still casting. Hold Shift for Cone of Cold.",
		build = function(k)
			local lance, cone = k("Ice Lance"), k("Cone of Cold")
			if not (lance or cone) then return nil end
			if not (lance and cone) then return "#showtooltip\n/cast " .. (lance and "Ice Lance" or "Cone of Cold") end
			return "#showtooltip\n/cast [mod:shift] Cone of Cold; Ice Lance"
		end,
	},
	One("MO Nova", "Frost Nova", "Frost Nova: freezes everything near you. Step back and nuke."),
	{
		name = "MO AoE", waits = "Arcane Explosion",
		about = "Arcane Explosion around you. Hold Shift for Blizzard where your mouse points.",
		build = function(k)
			if not k("Arcane Explosion") then return nil end
			return "#showtooltip\n/cast " .. (k("Blizzard") and "[mod:shift,@cursor] Blizzard; " or "") .. "Arcane Explosion"
		end,
	},
	{
		name = "MO Save", waits = "Mana Shield",
		about = "Ice Barrier (Mana Shield until you have it). Hold Shift for Mana Shield, Ctrl for Ice Block.",
		build = function(k)
			local opts = {}
			local main = First(k, "Ice Barrier", "Mana Shield")
			if k("Ice Block") then opts[#opts + 1] = main and "[mod:ctrl] Ice Block" or "Ice Block" end
			if main == "Ice Barrier" and k("Mana Shield") then opts[#opts + 1] = "[mod:shift] Mana Shield" end
			opts[#opts + 1] = main
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		-- the gems by item number, best first: whichever you made gets used
		name = "MO Mana", waits = "Evocation",
		about = "Your mana gem. Hold Shift for Evocation.",
		build = function(k)
			if not k("Evocation") then return nil end
			if ns.PlayerLevel() < 28 then return "#showtooltip Evocation\n/cast Evocation" end
			return "#showtooltip [mod:shift] Evocation\n/cast [mod:shift] Evocation\n/stopmacro [mod:shift]\n/use item:8008\n/use item:8007\n/use item:5513\n/use item:5514"
		end,
	},
	{
		name = "MO Armor", waits = "Frost Armor",
		about = "Your armor spell. Hold Shift for Arcane Intellect on the friend under your mouse, or you.",
		build = function(k)
			local armor = First(k, "Ice Armor", "Frost Armor")
			if not armor then return nil end
			local ai = k("Arcane Intellect") and "[mod:shift,@mouseover,help,nodead][mod:shift,@player] Arcane Intellect; " or ""
			return "#showtooltip\n/cast " .. ai .. armor
		end,
	},
	{
		name = "MO Drink", waits = "Conjure Water",
		about = "Conjure Water. Hold Shift for Conjure Food.",
		build = function(k)
			if not k("Conjure Water") then return nil end
			return "#showtooltip\n/cast " .. (k("Conjure Food") and "[mod:shift] Conjure Food; " or "") .. "Conjure Water"
		end,
	},
	One("MO Blink", "Blink", "Blink away from melee."),
	{
		name = "MO Sheep", waits = "Polymorph",
		about = "Polymorph the mob under your mouse, or your target, so you fight one at a time.",
		build = function(k) return k("Polymorph") and "#showtooltip Polymorph\n/cast [@mouseover,harm,nodead][] Polymorph" or nil end,
	},
	{
		name = "MO Counter", waits = "Counterspell",
		about = "Counterspell on the mob under your mouse, or your target.",
		build = function(k) return k("Counterspell") and "#showtooltip Counterspell\n/cast [@mouseover,harm,nodead][] Counterspell" or nil end,
	},
}

-- Warlock: see Macros.lua (built for Forever's Bane of Agony, no /castsequence).

Macros.DRUID = {
	{
		name = "MO Attack", waits = "Wrath",
		about = "Your main button: Maul in Bear Form, Claw in Cat Form, Wrath otherwise.",
		build = function(k)
			if not k("Wrath") then return nil end
			local opts = {}
			if k("Maul") then opts[#opts + 1] = "[form:1] Maul" end
			if k("Claw") then opts[#opts + 1] = "[form:3] Claw" end
			opts[#opts + 1] = "Wrath"
			return "#showtooltip\n/startattack [form:1/3]\n/cast " .. table.concat(opts, "; ")
		end,
	},
	Friendly("MO Heal", "Healing Touch on the friend under your mouse, your friendly target, or you.", "Healing Touch"),
	Friendly("MO Rejuv", "Rejuvenation on the friend under your mouse, your friendly target, or you.", "Rejuvenation"),
	One("MO Moonfire", "Moonfire", "Moonfire on your target."),
	{
		name = "MO Forms", waits = "Bear Form",
		about = "Bear Form. Shift: Cat Form. Ctrl: Travel Form outdoors.",
		build = function(k)
			local bear = First(k, "Dire Bear Form", "Bear Form")
			if not bear then return nil end
			local opts = {}
			if k("Travel Form") then opts[#opts + 1] = "[mod:ctrl,outdoors] Travel Form" end
			if k("Cat Form") then opts[#opts + 1] = "[mod:shift] Cat Form" end
			opts[#opts + 1] = bear
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Buff", waits = "Mark of the Wild",
		about = "Mark of the Wild on the friend under your mouse, or you. Shift: Thorns.",
		build = function(k)
			if not k("Mark of the Wild") then return nil end
			local thorns = k("Thorns") and "[mod:shift,@mouseover,help,nodead][mod:shift,@player] Thorns; " or ""
			return "#showtooltip\n/cast " .. thorns .. "[@mouseover,help,nodead][@player] Mark of the Wild"
		end,
	},
}

Macros.SHAMAN = {
	{
		name = "MO Nuke", waits = "Lightning Bolt",
		about = "Lightning Bolt. Hold Shift for Earth Shock.",
		build = function(k)
			if not k("Lightning Bolt") then return nil end
			return "#showtooltip\n/cast " .. (k("Earth Shock") and "[mod:shift] Earth Shock; " or "") .. "Lightning Bolt"
		end,
	},
	{
		name = "MO Strike", waits = "Stormstrike",
		about = "Your main button in melee: starts attacking, Stormstrike whenever it's ready.",
		build = function(k) return k("Stormstrike") and "#showtooltip Stormstrike\n/startattack\n/cast Stormstrike" or nil end,
	},
	{
		name = "MO Shock", waits = "Earth Shock",
		about = "Earth Shock: instant damage and an interrupt. Hold Shift for Flame Shock, Ctrl for Frost Shock.",
		build = function(k)
			if not k("Earth Shock") then return nil end
			return "#showtooltip\n/cast " .. (k("Frost Shock") and "[mod:ctrl] Frost Shock; " or "") .. (k("Flame Shock") and "[mod:shift] Flame Shock; " or "") .. "Earth Shock"
		end,
	},
	Friendly("MO Heal", "Your best heal on the friend under your mouse, your friendly target, or you.",
		"Lesser Healing Wave", "Healing Wave"),
	{
		name = "MO Weapon", waits = "Rockbiter Weapon",
		about = "Your weapon enchant: Rockbiter until you have Windfury at 30.",
		build = function(k)
			local spell = First(k, "Windfury Weapon", "Rockbiter Weapon", "Flametongue Weapon")
			if not spell then return nil end
			return "#showtooltip " .. spell .. "\n/cast " .. spell
		end,
	},
	{
		-- (no /castsequence: its reset conditions are reported broken on Forever's client)
		name = "MO Totems", waits = "Strength of Earth Totem",
		about = "Strength of Earth Totem. Hold Shift for Searing Totem, Ctrl for Mana Spring Totem, Alt for Windfury Totem.",
		build = function(k)
			local opts = {}
			if k("Windfury Totem") then opts[#opts + 1] = "[mod:alt] Windfury Totem" end
			if k("Mana Spring Totem") then opts[#opts + 1] = "[mod:ctrl] Mana Spring Totem" end
			if k("Searing Totem") then opts[#opts + 1] = "[mod:shift] Searing Totem" end
			opts[#opts + 1] = First(k, "Strength of Earth Totem", "Stoneskin Totem", "Searing Totem")
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Shield", waits = "Lightning Shield",
		about = "Lightning Shield. Hold Shift for Water Shield once you have it.",
		build = function(k)
			if not k("Lightning Shield") then return nil end
			return "#showtooltip\n/cast " .. (k("Water Shield") and "[mod:shift] Water Shield; " or "") .. "Lightning Shield"
		end,
	},
	{
		name = "MO Escape", waits = "Earthbind Totem",
		about = "Earthbind Totem slows them. Hold Shift for Stoneclaw Totem, Ctrl for Ghost Wolf.",
		build = function(k)
			local opts = {}
			if k("Ghost Wolf") then opts[#opts + 1] = "[mod:ctrl] Ghost Wolf" end
			if k("Stoneclaw Totem") then opts[#opts + 1] = "[mod:shift] Stoneclaw Totem" end
			if k("Earthbind Totem") then opts[#opts + 1] = "Earthbind Totem" end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
}
