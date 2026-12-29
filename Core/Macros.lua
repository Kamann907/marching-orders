-- Marching Orders: ready-made class macros. /mo macros creates (or updates) them as character
-- macros, so they show in Esc > Macros > the character tab, ready to drag onto your bars.
--
-- Each macro is built from the spells this character actually knows, so a level 3 hunter gets
-- working buttons instead of question marks. When you learn a new spell the macros are rebuilt
-- (out of combat), and a macro that had nothing to do yet is added as soon as it has.
local _, ns = ...
local U = ns.Util

local Macros = {}
ns.Macros = Macros

------------------------------------------------------------------------
-- Which spells does the character know?
------------------------------------------------------------------------
local known -- name -> true, or nil when the spellbook can't be read (then everything counts)

local function Add(name)
	if type(name) == "string" and not (issecretvalue and issecretvalue(name)) then
		known[name] = true
	end
end

function Macros.ScanSpellbook()
	known = {}
	local SB = C_SpellBook
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
	local future = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
	if SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemName and bank then
		local ok = pcall(function()
			for line = 1, SB.GetNumSpellBookSkillLines() do
				local info = SB.GetSpellBookSkillLineInfo(line)
				if info and info.itemIndexOffset and info.numSpellBookItems then
					for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
						local item = SB.GetSpellBookItemInfo and SB.GetSpellBookItemInfo(i, bank)
						-- Spells you'll learn later can be listed too; they don't count yet.
						if not (item and future and item.itemType == future) then
							Add(SB.GetSpellBookItemName(i, bank))
						end
					end
				end
			end
		end)
		if ok then
			return true
		end
	end
	if GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
		local ok = pcall(function()
			for tab = 1, GetNumSpellTabs() do
				local _, _, offset, num = GetSpellTabInfo(tab)
				for i = offset + 1, offset + num do
					Add(GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell"))
				end
			end
		end)
		if ok then
			return true
		end
	end
	known = nil
	return false
end

-- Read the spellbook again after it changes (a new spell, a talent, a demon), at most once
-- per change, the next time someone asks.
local dirty = true
local function Fresh()
	if dirty then
		dirty = false
		Macros.ScanSpellbook()
	end
end
for _, event in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "LEARNED_SPELL_IN_TAB", "PLAYER_LOGIN" }) do
	ns:On(event, function() dirty = true end)
end

-- The first known spell whose name starts with `prefix` ("Call Pet" is "Call Pet 1" on some clients).
function Macros.KnownLike(prefix)
	Fresh()
	local best
	for name in pairs(known or {}) do
		if name:sub(1, #prefix) == prefix and (not best or name < best) then best = name end
	end
	return best
end

-- Known spell names containing any of the words, for diagnostics.
function Macros.Matching(words)
	Fresh()
	local out = {}
	for name in pairs(known or {}) do
		for _, w in ipairs(words) do
			if name:find(w, 1, true) then out[#out + 1] = name break end
		end
	end
	table.sort(out)
	return table.concat(out, ", "):sub(1, 600)
end

-- Is this spell ID known? (Names in the modern spellbook don't always match; IDs do.)
function Macros.KnownID(id)
	local function Try(f)
		if not f then return false end
		local ok, v = pcall(f, id)
		return ok and v == true
	end
	return Try(C_SpellBook and C_SpellBook.IsSpellKnown) or Try(IsPlayerSpell) or Try(IsSpellKnown)
end
local CALL_PET = 883

-- Does this hunter have a pet, whatever the client calls the summon spell?
local function HasPet(k)
	return k("Call Pet") or Macros.KnownLike("Call Pet") ~= nil or Macros.KnownID(CALL_PET) or k("Mend Pet") or k("Revive Pet")
		or (ns.char and ns.char.hadPet) or false
end

local function Knows(name)
	Fresh()
	if not known then
		return true
	end
	return known[name] == true
end
Macros.Knows = Knows

-- Known for certain: false when the spellbook can't be read.
function Macros.KnowsSure(name)
	Fresh()
	return known ~= nil and known[name] == true
end

------------------------------------------------------------------------
-- Hunter, leveling (Beast Mastery). Each build returns the macro body for the spells you
-- know, or nil when the macro has nothing to do yet. Each fits Blizzard's 255-character limit.
------------------------------------------------------------------------
Macros.HUNTER = {
	{
		name = "MO Pull",
		about = "Hunter's Mark the target and send your pet in (Auto Shot until you have Hunter's Mark).",
		waits = "Auto Shot",
		build = function(k)
			if k("Hunter's Mark") then
				return "#showtooltip Hunter's Mark\n/petdefensive\n/cast Hunter's Mark\n/petattack"
			end
			if not k("Auto Shot") then return nil end
			return "#showtooltip Auto Shot\n/petdefensive\n/petattack\n/cast !Auto Shot"
		end,
	},
	{
		-- be out at once, so hawk, hawk, Arcane Shot repeats exactly. Until then this button only ever fired
		-- Arcane Shot, which kept the better spell on cooldown.
		name = "MO Shoot",
		about = "Your main button: pet attacks, Auto Shot starts (never toggles off), then hawk, hawk, Arcane Shot. Just Arcane Shot until you have Summon Hawk.",
		waits = "Auto Shot",
		build = function(k)
			if not k("Auto Shot") then return nil end
			local arcane, hawk = k("Arcane Shot"), k("Summon Hawk")
			local top = "\n/petdefensive\n/petattack\n/cast !Auto Shot"
			if hawk then
				return "#showtooltip Summon Hawk" .. top .. (arcane and "\n/castsequence reset=18/combat Summon Hawk, Summon Hawk, Arcane Shot" or "\n/cast Summon Hawk")
			end
			return "#showtooltip " .. (arcane and "Arcane Shot" or "Auto Shot") .. top .. (arcane and "\n/cast Arcane Shot" or "")
		end,
	},
	{
		name = "MO Sting",
		about = "Serpent Sting plus Auto Shot. Use once per mob on longer fights.",
		waits = "Serpent Sting",
		build = function(k)
			if not k("Serpent Sting") then return nil end
			return "#showtooltip Serpent Sting\n/petattack\n/cast !Auto Shot\n/cast Serpent Sting"
		end,
	},
	{
		name = "MO Melee",
		about = "When a mob is on you: Mongoose Bite if it's lit up, otherwise Raptor Strike.",
		waits = "Raptor Strike",
		build = function(k)
			if not k("Raptor Strike") then return nil end
			return "#showtooltip Raptor Strike\n/startattack\n/petattack"
				.. (k("Mongoose Bite") and "\n/cast Mongoose Bite" or "") .. "\n/cast Raptor Strike"
		end,
	},
	{
		name = "MO Pet",
		about = "Mend Pet. If your pet is gone it calls it; hold Shift to Revive Pet.",
		waits = "Call Pet",
		build = function(k)
			local opts = {}
			if k("Revive Pet") then opts[#opts + 1] = "[mod:shift] Revive Pet" end
			local call = k("Call Pet") and "Call Pet" or Macros.KnownLike("Call Pet") or Macros.KnownLike("Call ")
				or ((Macros.KnownID(CALL_PET) or (ns.char and ns.char.hadPet and k("Mend Pet"))) and "Call Pet") or nil
			if call then opts[#opts + 1] = (k("Mend Pet") and "[nopet] " or "") .. call end
			if k("Mend Pet") then opts[#opts + 1] = "Mend Pet" end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Aspect",
		about = "Hawk in combat, Cheetah out of combat for running. Hold Shift for Monkey.",
		waits = "Aspect of the Monkey",
		build = function(k)
			local monkey, hawk, cheetah = k("Aspect of the Monkey"), k("Aspect of the Hawk"), k("Aspect of the Cheetah")
			local fight = hawk and "Aspect of the Hawk" or (monkey and "Aspect of the Monkey") or nil
			local opts = {}
			if monkey and hawk then opts[#opts + 1] = "[mod:shift] Aspect of the Monkey" end
			if fight and cheetah then
				opts[#opts + 1] = "[combat] " .. fight
				opts[#opts + 1] = "Aspect of the Cheetah"
			elseif cheetah then
				opts[#opts + 1] = "Aspect of the Cheetah"
			elseif fight then
				opts[#opts + 1] = fight
			end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Pet Back",
		about = "Pull your pet back to you. It stays out of fights until your next MO Pull or MO Shoot.",
		waits = "Call Pet",
		build = function(k)
			if not HasPet(k) then return nil end
			return "#showtooltip Dismiss Pet\n/petfollow\n/petpassive\n/stopattack"
		end,
	},
	{
		-- Beast Mastery from 40: the two big cooldowns on one button.
		name = "MO Burst",
		about = "Bestial Wrath, then Rapid Fire: press it twice at the start of a hard fight (an elite, two at once).",
		waits = "Bestial Wrath",
		build = function(k)
			if not k("Bestial Wrath") then return nil end
			return "#showtooltip Bestial Wrath\n/petattack\n/cast Bestial Wrath" .. (k("Rapid Fire") and "\n/cast Rapid Fire" or "")
		end,
	},
	{
		-- you lay a trap in the middle of a fight.
		name = "MO Escape",
		about = "Feign Death: the mobs lose interest and the fight ends. Hold Shift for Freezing Trap, which holds one mob while you get away or heal.",
		waits = "Freezing Trap",
		build = function(k)
			local feign, trap = k("Feign Death"), k("Freezing Trap")
			if not (feign or trap) then return nil end
			if feign and trap then return "#showtooltip\n/stopattack\n/cast [mod:shift] Freezing Trap; Feign Death" end
			return "#showtooltip\n/stopattack\n/cast " .. (feign and "Feign Death" or "Freezing Trap")
		end,
	},
	{
		name = "MO Slow",
		about = "Concussive Shot to slow a runner or kite, and keep the pet on it.",
		waits = "Concussive Shot",
		build = function(k)
			if not k("Concussive Shot") then return nil end
			return "#showtooltip Concussive Shot\n/cast Concussive Shot\n/petattack"
		end,
	},
}

-- Paladin, leveling (Retribution or Holy). In Forever, Judgement is off the global cooldown and
-- doesn't use up your Seal, so one button can Judge and strike together.
Macros.PALADIN = {
	{
		name = "MO Attack",
		about = "Your main button: start attacking, Judgement when it's ready, then Crusader Strike or Holy Strike.",
		waits = "Seal of Righteousness",
		build = function(k)
			local lines = { "/startattack" }
			if k("Judgement") then lines[#lines + 1] = "/cast Judgement" end
			if k("Crusader Strike") then lines[#lines + 1] = "/cast Crusader Strike" end
			if k("Holy Strike") then lines[#lines + 1] = "/cast Holy Strike" end
			if #lines == 1 then return nil end
			local tip = k("Crusader Strike") and "Crusader Strike" or (k("Holy Strike") and "Holy Strike") or "Judgement"
			return "#showtooltip " .. tip .. "\n" .. table.concat(lines, "\n")
		end,
	},
	{
		name = "MO Seal",
		about = "Seal of Righteousness. Hold Shift for Seal of the Crusader, Ctrl for Seal of Fury (tanking).",
		waits = "Seal of Righteousness",
		build = function(k)
			local opts = {}
			if k("Seal of Fury") then opts[#opts + 1] = "[mod:ctrl] Seal of Fury" end
			if k("Seal of the Crusader") then opts[#opts + 1] = "[mod:shift] Seal of the Crusader" end
			if k("Seal of Righteousness") then opts[#opts + 1] = "Seal of Righteousness" end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Heal",
		about = "Heals the friend under your mouse, else your friendly target, else you. Flash of Light once you have it.",
		waits = "Holy Light",
		build = function(k)
			local spell = k("Flash of Light") and "Flash of Light" or (k("Holy Light") and "Holy Light") or nil
			if not spell then return nil end
			return "#showtooltip " .. spell .. "\n/cast [@mouseover,help,nodead][help,nodead][@player] " .. spell
		end,
	},
	{
		name = "MO Big Heal",
		about = "Holy Light on the friend under your mouse, your friendly target, or you. Shift: Lay on Hands.",
		waits = "Holy Light",
		build = function(k)
			if not k("Holy Light") then return nil end
			local loh = k("Lay on Hands")
				and "[mod:shift,@mouseover,help,nodead][mod:shift,help,nodead][mod:shift,@player] Lay on Hands; " or ""
			return "#showtooltip Holy Light\n/cast " .. loh .. "[@mouseover,help,nodead][help,nodead][@player] Holy Light"
		end,
	},
	{
		name = "MO Save Me",
		about = "Divine Shield (or Divine Protection before you have it). Shift: Blessing of Protection on the friend under your mouse.",
		waits = "Divine Protection",
		build = function(k)
			local self = k("Divine Shield") and "Divine Shield" or (k("Divine Protection") and "Divine Protection") or nil
			if not self then return nil end
			local bop = k("Blessing of Protection") and "[mod:shift,@mouseover,help,nodead][mod:shift] Blessing of Protection; " or ""
			return "#showtooltip " .. self .. "\n/cast " .. bop .. self
		end,
	},
	{
		name = "MO Stun",
		about = "Hammer of Justice on your target. Interrupts casters and stops runners.",
		waits = "Hammer of Justice",
		build = function(k)
			if not k("Hammer of Justice") then return nil end
			return "#showtooltip Hammer of Justice\n/cast Hammer of Justice"
		end,
	},
	{
		name = "MO Bless",
		about = "Blessing of Might on you (Shift: Wisdom, Ctrl: Kings). Mouse over a friend to bless them instead.",
		waits = "Blessing of Might",
		build = function(k)
			local opts = {}
			if k("Blessing of Kings") then opts[#opts + 1] = "[mod:ctrl,@mouseover,help,nodead][mod:ctrl,@player] Blessing of Kings" end
			if k("Blessing of Wisdom") then opts[#opts + 1] = "[mod:shift,@mouseover,help,nodead][mod:shift,@player] Blessing of Wisdom" end
			if k("Blessing of Might") then opts[#opts + 1] = "[@mouseover,help,nodead][@player] Blessing of Might" end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Cleanse",
		about = "Removes poison and disease (Cleanse also removes magic) from the friend under your mouse, else you.",
		waits = "Purify",
		build = function(k)
			local spell = k("Cleanse") and "Cleanse" or (k("Purify") and "Purify") or nil
			if not spell then return nil end
			return "#showtooltip " .. spell .. "\n/cast [@mouseover,help,nodead][help,nodead][@player] " .. spell
		end,
	},
}

-- Warlock, leveling (Affliction). Plain modifier macros: no /castsequence, whose resets are
-- unreliable on the modern client. Forever renamed Curse of Agony to Bane of Agony.
local function Agony(k)
	return k("Bane of Agony") and "Bane of Agony" or (k("Curse of Agony") and "Curse of Agony") or nil
end

Macros.WARLOCK = {
	{
		name = "MO Pull",
		about = "Sends your demon in and casts Corruption. Hold Shift for Bane of Agony, Ctrl for Immolate.",
		waits = "Immolate",
		build = function(k)
			local opts = {}
			local agony = Agony(k)
			if k("Immolate") then opts[#opts + 1] = "[mod:ctrl] Immolate" end
			if agony then opts[#opts + 1] = "[mod:shift] " .. agony end
			if k("Corruption") then
				opts[#opts + 1] = "Corruption"
			elseif k("Immolate") then
				opts[#opts + 1] = "Immolate"
			end
			if #opts == 0 then return nil end
			return "#showtooltip\n/petattack\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Drain",
		about = "Drain Life to heal while your DoTs tick. Hold Shift for Drain Soul on a dying mob: it gives a Soul Shard.",
		waits = "Drain Life",
		build = function(k)
			local life, soul = k("Drain Life"), k("Drain Soul")
			if not (life or soul) then return nil end
			local cast = (life and soul) and "[mod:shift] Drain Soul; Drain Life" or (life and "Drain Life" or "Drain Soul")
			return "#showtooltip\n/petattack\n/cast " .. cast
		end,
	},
	{
		name = "MO Wand",
		about = "Wand to finish a mob and save mana. Never toggles itself off.",
		waits = "Shoot",
		build = function(k)
			if not k("Shoot") then return nil end
			return "#showtooltip Shoot\n/petattack\n/cast !Shoot"
		end,
	},
	{
		name = "MO Pet",
		about = "Summons your Voidwalker when no demon is out or the Imp is (the Imp before you have a Voidwalker), otherwise Health Funnel. Hold Shift for the Imp.",
		waits = "Summon Imp",
		build = function(k)
			local opts = {}
			local void, imp = k("Summon Voidwalker"), k("Summon Imp")
			if void and imp then opts[#opts + 1] = "[mod:shift] Summon Imp" end
			local summon = void and "Summon Voidwalker" or (imp and "Summon Imp") or nil
			-- With the Imp out, a press swaps in the Voidwalker instead of funneling health into the Imp
			--.
			if summon then
				local when = k("Health Funnel") and (void and imp and "[nopet][pet:Imp] " or "[nopet] ") or ""
				opts[#opts + 1] = when .. summon
			end
			if k("Health Funnel") then opts[#opts + 1] = "Health Funnel" end
			if #opts == 0 then return nil end
			return "#showtooltip\n/cast " .. table.concat(opts, "; ")
		end,
	},
	{
		name = "MO Fear",
		about = "Fear the mob under your mouse (or your target) so you fight one at a time.",
		waits = "Fear",
		build = function(k)
			if not k("Fear") then return nil end
			return "#showtooltip Fear\n/cast [@mouseover,harm,nodead][] Fear"
		end,
	},
	{
		name = "MO Tap",
		about = "Life Tap: health into mana between pulls. Hold Shift for Dark Pact if you have it.",
		waits = "Life Tap",
		build = function(k)
			if not k("Life Tap") then return nil end
			return "#showtooltip\n/cast " .. (k("Dark Pact") and "[mod:shift] Dark Pact; " or "") .. "Life Tap"
		end,
	},
}

local ICON = "INV_MISC_QUESTIONMARK" -- with #showtooltip the button shows the spell's icon

function Macros.Placeholder(m)
	return string.format('/run print("|cffffd100MarchingOrders:|r %s works once you learn %s.")', m.name, m.waits)
end

-- The class's macros plus the step macros every class gets (Core/StepMacros.lua).
function Macros.ForPlayer()
	local list = Macros[select(2, UnitClass("player"))]
	if not list then
		return nil
	end
	local all = {}
	for _, m in ipairs(list) do all[#all + 1] = m end
	local class = select(2, UnitClass("player"))
	-- Next to RestedXP the route-following MO Target and MO Item aren't made (RestedXP has its own).
	local helper = ns.HelperMode and ns.HelperMode()
	for _, m in ipairs(Macros.COMMON or {}) do
		if (not m.class or m.class == class) and not (helper and m.route) then all[#all + 1] = m end
	end
	return all
end

function Macros.CurrentBody(index)
	if not GetMacroInfo then
		return nil
	end
	local ok, _, _, body = pcall(GetMacroInfo, index)
	return ok and body or nil
end

-- Where a macro is in your list (0: you don't have it). One that still has the short name from before the
-- addon had its real one counts too, and says so: Install renames it in place, so your buttons keep working.
local FORMER = "W" .. "F "
local function Index(name)
	local index = GetMacroIndexByName(name) or 0
	if index > 0 then return index end
	local was = FORMER .. name:gsub("^%u+ ", "")
	index = was ~= name and GetMacroIndexByName(was) or 0
	return index, index > 0
end

-- Create or update this class's macros from the spells you know.
-- Returns created, updated, waiting (list of macros with nothing to do yet), problem;
-- or nil and a reason.
function Macros.Install(quiet)
	local list = Macros.ForPlayer()
	if not list then
		return nil, "There are no ready-made macros for your class yet."
	end
	if InCombatLockdown and InCombatLockdown() then
		return nil, "Can't make macros in combat. Try again after the fight."
	end
	if not (CreateMacro and GetMacroIndexByName and GetNumMacros) then
		return nil, "This game client doesn't let addons make macros."
	end
	Macros.ScanSpellbook()
	local created, updated, waiting, newNames = 0, 0, {}, {}
	local problem
	local _, perChar = GetNumMacros()
	local limit = MAX_CHARACTER_MACROS or 18
	for _, m in ipairs(list) do
		local body = m.build(Knows)
		local index, former = Index(m.name)
		if not body then
			waiting[#waiting + 1] = m
			-- Already on your bars from an older version: keep the button, say what it's waiting for.
			-- It turns into the real macro by itself when you learn the spell.
			body = index > 0 and Macros.Placeholder(m) or nil
		end
		if not body then
			-- nothing to make yet
		elseif index > 0 then
			if (former or Macros.CurrentBody(index) ~= body) and EditMacro and pcall(EditMacro, index, m.name, ICON, body) then
				updated = updated + 1
			end
		elseif perChar < limit then
			if pcall(CreateMacro, m.name, ICON, body, true) then
				created, perChar = created + 1, perChar + 1
				newNames[#newNames + 1] = m.name
			end
		else
			problem = "Your character macro slots are full, so some weren't added."
		end
	end
	if ns.char then
		ns.char.macros = true -- this character uses Marching Orders' macros: keep them current
	end
	return created, updated, waiting, problem, newNames
end

function Macros.Command()
	local created, updated, waiting, problem = Macros.Install()
	if not created then
		ns.Print(updated) -- the reason
		return
	end
	ns.Print("%s macros ready: %d new, %d updated. Open Esc > Macros > the character tab and drag "
		.. "them onto your bars.", UnitClass("player") or "Class", created, updated)
	local waitingSet = {}
	for _, m in ipairs(waiting) do waitingSet[m] = true end
	for _, m in ipairs(Macros.ForPlayer()) do
		if not waitingSet[m] then
			ns.Line(string.format("|cffffd100%s|r  %s", m.name, m.about))
		end
	end
	if #waiting > 0 then
		local names = {}
		for _, m in ipairs(waiting) do
			names[#names + 1] = string.format("%s (when you learn %s)", m.name, m.waits)
		end
		ns.Line("|cff999999Coming later: " .. table.concat(names, ", ") .. ".|r")
	end
	if problem then
		ns.Print(problem)
	end
	if ShowMacroFrame then
		pcall(ShowMacroFrame)
	end
end

-- Keep the macros current: at login, and whenever you learn a spell. Only for characters that
-- have used /mo macros (or already have a MO macro), and never in combat.
function Macros.HasMacros()
	local list = Macros.ForPlayer()
	if not list then
		return false
	end
	if ns.char and ns.char.macros then
		return true
	end
	if not GetMacroIndexByName then
		return false
	end
	for _, m in ipairs(list) do
		if Index(m.name) > 0 then
			return true
		end
	end
	return false
end

local pending, waitingForCombat
function Macros.Refresh()
	pending = false
	if not Macros.HasMacros() then
		return
	end
	if InCombatLockdown and InCombatLockdown() then
		waitingForCombat = true
		return
	end
	local created, _, _, _, newNames = Macros.Install(true)
	if created and created > 0 then
		ns.Print("New macro%s ready: %s. Drag %s from Esc > Macros onto your bars.",
			created == 1 and "" or "s", table.concat(newNames, ", "), created == 1 and "it" or "them")
	end
end

local function Soon()
	if not pending then
		pending = true
		ns.After(2, Macros.Refresh)
	end
end

ns:On("MarchingOrders_Ready", function()
	ns.After(5, Macros.Refresh)
	ns.After(8, Macros.FirstTime)
end)

-- A character that never had Marching Orders' macros gets them on its own, once: nobody should have
-- to know there's a menu item for it. (Deleting them later is fine: ns.char.macros keeps them current.)
function Macros.FirstTime()
	if not ns.char or ns.char.macros or ns.char.macrosOff or not Macros.ForPlayer() then return end
	if InCombatLockdown and InCombatLockdown() then
		ns.After(10, Macros.FirstTime)
		return
	end
	local created, _, _, problem = Macros.Install(true)
	if type(created) == "number" and created > 0 then
		ns.Print("Made your %s macros (Esc > Macros, character tab). To put them on your bars: Marching Orders menu "
			.. "(minimap button) > My macros > Put my macros on my bars.", UnitClass("player") or "class")
	end
	if problem then ns.Print(problem) end
end

------------------------------------------------------------------------
-- Putting the macros on your bars: only into EMPTY slots, never replacing anything, never in combat.
-- Bars are tried in this order: bottom left, bottom right, right, left, then the main bar.
------------------------------------------------------------------------
local BARS = {
	{ frame = "MultiBarBottomLeft", from = 61 },
	{ frame = "MultiBarBottomRight", from = 49 },
	{ frame = "MultiBarRight", from = 25 },
	{ frame = "MultiBarLeft", from = 37 },
	{ from = 1 }, -- main bar (always shown)
}

-- The macros worth a button: the class's, plus the class's own step macros and potions (ForPlayer
-- already leaves out the route macros next to RestedXP).
function Macros.ForBars()
	local out = {}
	for _, m in ipairs(Macros.ForPlayer() or {}) do out[#out + 1] = m end
	return out
end

-- Returns placed, left (macros that found no empty slot), or nil and a reason.
-- The name of the macro in an action slot, or nil. GetActionText gives the macro's name; on newer
-- clients GetActionInfo's id for a macro is the spell it shows, not the macro index
-- .
local function MacroInSlot(slot)
	local ok, kind, id = pcall(GetActionInfo, slot)
	if not (ok and kind == "macro") then return nil end
	if GetActionText then
		local ok2, text = pcall(GetActionText, slot)
		text = ok2 and U.SafeString(text) or nil
		if text and text ~= "" then return text end
	end
	if id and GetMacroInfo then
		local ok3, name = pcall(GetMacroInfo, id)
		if ok3 and type(name) == "string" then return name end
	end
end
Macros.MacroInSlot = MacroInSlot

-- Names of the macros on your action bars (nil when the game won't say).
function Macros.OnBars()
	if not GetActionInfo then return nil end
	local out = {}
	for slot = 1, 180 do
		local name = MacroInSlot(slot)
		if name then out[name] = out[name] or slot end
	end
	return out
end

-- The key for a spell or one of your macros, as it's written on the button ("5", "S-F"), or nil: not on your bars, or no key.
local KEYS = { { 1, "ACTIONBUTTON" }, { 61, "MULTIACTIONBAR1BUTTON" }, { 49, "MULTIACTIONBAR2BUTTON" }, { 25, "MULTIACTIONBAR3BUTTON" }, { 37, "MULTIACTIONBAR4BUTTON" },
	{ 145, "MULTIACTIONBAR5BUTTON" }, { 157, "MULTIACTIONBAR6BUTTON" }, { 169, "MULTIACTIONBAR7BUTTON" } }
function Macros.Key(spell, macro, item)
	if not (GetActionInfo and GetBindingKey) then return nil end
	for _, bar in ipairs(KEYS) do
		for i = 0, 11 do
			local slot = bar[1] + i
			local ok, kind, id = pcall(GetActionInfo, slot)
			local hit = false
			if ok and kind == "macro" then hit = macro ~= nil and MacroInSlot(slot) == macro
			elseif ok and kind == "spell" and spell and id then
				local okN, name = pcall(C_Spell and C_Spell.GetSpellName or GetSpellInfo or error, id)
				hit = okN and U.SafeString(name) == spell
			elseif ok and kind == "item" then hit = item ~= nil and id == item
			end
			if hit then
				local okK, key = pcall(GetBindingKey, bar[2] .. (i + 1))
				if okK and type(key) == "string" and key ~= "" then
					local okT, short = pcall(GetBindingText or error, key, true)
					return okT and U.SafeString(short) or key
				end
			end
		end
	end
end

function Macros.PlaceOnBars()
	if InCombatLockdown and InCombatLockdown() then
		return nil, "Can't move buttons in combat. Try again after the fight."
	end
	if not (PickupMacro and PlaceAction and HasAction and GetMacroIndexByName) then
		return nil, "This game client doesn't let addons place buttons. Drag them from Esc > Macros."
	end
	local onBar = Macros.OnBars() or {}
	local wanted = {}
	for _, m in ipairs(Macros.ForBars()) do
		local index = GetMacroIndexByName(m.name)
		if index and index > 0 and not onBar[m.name] then wanted[#wanted + 1] = index end
	end
	local placed = 0
	if ClearCursor then ClearCursor() end -- whatever you were holding goes back, not onto a bar
	for _, bar in ipairs(BARS) do
		local f = bar.frame and _G[bar.frame]
		if not bar.frame or (f and f.IsShown and f:IsShown()) then
			for slot = bar.from, bar.from + 11 do
				if placed >= #wanted then break end
				if not HasAction(slot) then
					placed = placed + 1
					PickupMacro(wanted[placed])
					PlaceAction(slot)
					if ClearCursor then ClearCursor() end
				end
			end
		end
	end
	return placed, #wanted - placed
end

function Macros.PlaceCommand()
	if not Macros.HasMacros() then
		local created, reason = Macros.Install(true)
		if not created then ns.Print(reason) return end
	end
	local placed, left = Macros.PlaceOnBars()
	if not placed then
		ns.Print(left)
	elseif placed == 0 and left == 0 then
		ns.Print("Your Marching Orders macros are already on your bars.")
	else
		ns.Print("Put %d Marching Orders macro%s on empty slots of your bars (nothing was replaced).%s", placed, placed == 1 and "" or "s",
			left > 0 and string.format(" %d didn't fit: drag %s from Esc > Macros.", left, left == 1 and "it" or "them") or "")
	end
end

-- What each of your macros does, in chat.
function Macros.Explain()
	local list = Macros.ForBars()
	if #list == 0 then
		ns.Print("No Marching Orders macros for your class yet.")
		return
	end
	ns.Print("Your Marching Orders macros:")
	for _, m in ipairs(list) do
		local have = GetMacroIndexByName and (GetMacroIndexByName(m.name) or 0) > 0
		ns.Line(string.format("|cffffd100%s|r  %s%s", m.name, m.about or "",
			have and "" or ("  |cff999999(comes when you learn " .. (m.waits or "it") .. ")|r")))
	end
end
ns:On("SPELLS_CHANGED", Soon)
ns:On("PLAYER_REGEN_ENABLED", function()
	if waitingForCombat then
		waitingForCombat = false
		Soon()
	end
end)
