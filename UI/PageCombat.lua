-- Marching Orders Journal: Combat. What does your damage, what hurts you, what killed you, and what stands out,
-- from the small summary Marching Orders saves after each fight (Core/Fights.lua).
local _, ns = ...
local U, K, J = ns.Util, ns.Kit, ns.Journal
local Icon = K.Path
local SKULL = Icon("INV_Misc_Bone_HumanSkull_01")

local function Ago(t)
	local s = time() - (t or 0)
	if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min ago" end
	if s < 86400 then
		local h = math.floor(s / 3600)
		return h .. (h == 1 and " hour ago" or " hours ago")
	end
	local d = math.floor(s / 86400)
	return d .. (d == 1 and " day ago" or " days ago")
end
J.Ago = Ago

-- By name the game only answers for spells you know. For the rest: everything your class can train, by its number, and the
-- talents, so a spell you'll have at 40 shows its real picture at 20.
local art, artOf, artAgain
local function Trainable(name)
	local class = select(2, UnitClass("player"))
	if artOf ~= class or (artAgain and GetTime() > artAgain) then
		local nameOf, n = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo, 0
		art = {}
		for _, list in pairs(nameOf and ns.TrainerSpells and ns.TrainerSpells[class] or {}) do
			for _, s in ipairs(list) do
				local ok, known = pcall(nameOf, s[1])
				known = ok and U.SafeString(known)
				if known and not art[known] then art[known], n = s[1], n + 1 end
			end
		end
		artOf, artAgain = class, n == 0 and GetTime() + 30 or nil -- (names not loaded yet: ask again in a while)
	end
	if art[name] then return art[name] end
	for _, t in ipairs(ns.Talents.Trees() or {}) do for _, node in ipairs(t.nodes) do if node.name == name then return node.spell end end end
end

-- An icon for a spell named in a tip.
local function SpellByName(name)
	local ok, info = pcall(function() return C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name) end)
	local id = ok and type(info) == "table" and (info.iconID or info.originalIconID)
	if id then return id end
	local spell = Trainable(name)
	local pic = spell and K.SpellIcon(spell)
	if pic and pic ~= Icon("INV_Misc_QuestionMark") then return pic end
	return ns.SpellArt and ns.SpellArt[name] and Icon(ns.SpellArt[name]) or Icon("INV_Misc_QuestionMark")
end
J.SpellByName = SpellByName

local function Foe(name, level, elite)
	return (name or "Something") .. (level and level > 0 and string.format(" (%d%s)", level, elite and " elite" or "") or "")
end

local function Hits(list)
	local parts = {}
	for i = 1, math.min(4, #list) do
		local h = list[i]
		parts[i] = string.format("%s for |cffff8a73%s|r%s", h[2], U.Commas(h[1]), h[4] and string.format(" (left you at %d%%)", h[4]) or "")
	end
	return "Last hits, newest first: " .. table.concat(parts, ", ") .. "."
end

local function DeathCard(d)
	local where = d.inst and "in a dungeon" or (d.m and ns.MapName(d.m) ~= "Unknown" and ns.MapName(d.m)) or nil
	local by, level, elite = ns.Deaths.Killer(d)
	local high = level and (level > 0 and string.format("Level %d%s. ", level, elite and " elite" or "") or level < 0 and "Far above you. ") or ""
	local lines = { string.format("%sYou were level %d%s.%s", high, d.l or 0, where and (", " .. where) or "", d.pvp and " Another player." or "") }
	if d.unused and d.unused ~= "none" and d.unused ~= "cooldowns hidden" then lines[#lines + 1] = "Ready and not used: |cffffd100" .. d.unused .. "|r." end
	if d.e6 then lines[#lines + 1] = Hits(d.e6) end
	if not by then lines[1] = lines[1] .. " The game didn't say what killed you." end
	return { icon = SKULL, small = true, title = by or (where and "Died " .. (d.inst and where or "in " .. where)) or "Died", badge = Ago(d.t), body = table.concat(lines, "\n"),
		onClick = d.m and d.x and function() J.OpenMap(d.m) end or nil, tooltip = d.x and "Click: see it on the map." or nil }
end

J.Pages.combat = function()
	local F = ns.Fights
	local sum = F.Sum(30)
	local class = select(2, UnitClass("player"))
	if sum and sum.measured > 0 then
		local span = string.format("Your last %d fights near your level.", sum.measured)
		local tiles = {
			{ value = string.format("%.0f", sum.dps or 0), label = "damage a second", color = K.gold, tip = { "Damage a second", "You and your pet. " .. span } },
			{ value = string.format("%.0f s", sum.length or 0), label = "a fight", tip = { "How long a fight lasts", span } },
			{ value = U.FormatNumber(sum.takenEach or 0), label = "damage taken a fight", tip = { "What a fight costs you", span } },
			{ value = tostring(sum.x), label = sum.x == 1 and "death in those" or "deaths in those", color = sum.x > 0 and K.red or K.green, tip = { "Deaths", span } },
		}
		if sum.between then
			table.insert(tiles, 3, { value = string.format("%.0f s", sum.between), label = "between fights", tip = { "From one fight to the next", "Looting, eating, drinking and running. Gaps over two minutes don't count." } })
		end
		K.Tiles(tiles)
	else
		K.Card({ icon = Icon("Ability_DualWield"), title = "Go fight something", accent = K.gold,
			body = F.On() and "A second after each fight, Marching Orders reads the game's own damage numbers and saves a short summary with your character. After a few fights this page shows what does your damage, what hurts you, and what to change."
				or "The fight coach is off. Turn it on in Settings, under What it watches for you." })
	end
	local tips = F.Coach(sum)
	if #tips > 0 then
		K.Header("What stands out")
		for i = 1, math.min(3, #tips) do
			local t = tips[i]
			local spell = t.icon:match("^spell:(.+)")
			K.Card({ icon = spell and SpellByName(spell) or Icon(t.icon), title = t.title, body = t.body, accent = K[t.tone] or K.yellow })
		end
	elseif sum and sum.n >= 10 then
		K.Header("What stands out")
		K.Card({ icon = Icon("Ability_Hunter_BeastCall"), title = "Nothing to fix", body = "Your buttons, pet and pace all look right in the last " .. sum.n .. " fights.", accent = K.green })
	end
	if sum and #sum.spells > 0 then
		K.Header("Your damage", sum.p > 0 and string.format("%s does %d%%", class == "WARLOCK" and "your demon" or "your pet", math.floor(sum.p / sum.d * 100 + 0.5)) or nil)
		local list, top = {}, sum.spells[1].amount
		for i = 1, math.min(8, #sum.spells) do
			local e = sum.spells[i]
			if e.amount < sum.d * 0.01 then break end -- under 1%: noise
			list[i] = { icon = K.SpellIcon(e.id) or SpellByName(e.name), name = e.name .. (e.pet and ("  |cffa89a86" .. e.pet .. "|r") or ""), value = e.amount / top,
				text = string.format("%d%%", math.floor(e.amount / sum.d * 100 + 0.5)), color = e.pet and K.green or K.blue,
				tip = { e.name, string.format("%s damage in %d of your last %d fights.", U.Commas(e.amount), e.fights, sum.measured) } }
		end
		K.Meters(list)
	end
	if sum and #sum.hurt > 0 and sum.k > 0 then
		K.Header("What hurts you")
		local list, top = {}, sum.hurt[1].amount
		for i = 1, math.min(6, #sum.hurt) do
			local e = sum.hurt[i]
			if e.amount < sum.k * 0.01 then break end
			list[i] = { icon = K.SpellIcon(e.id) or Icon("Ability_MeleeDamage"), name = e.who .. "  |cffa89a86" .. e.what .. "|r", value = e.amount / top,
				text = string.format("%d%%", math.floor(e.amount / sum.k * 100 + 0.5)), color = K.red,
				tip = { e.who, string.format("%s: %s damage over %d fight%s.", e.what, U.Commas(e.amount), e.fights, e.fights == 1 and "" or "s") } }
		end
		K.Meters(list)
	end
	local by = F.ByLevel()
	if #by >= 2 then
		local list = {}
		for i = math.max(1, #by - 14), #by do
			local b = by[i]
			list[#list + 1] = { value = b[2], foot = tostring(b[1]), top = string.format("%.0f", b[2]), color = b[1] == ns.PlayerLevel() and K.gold or K.blue,
				tip = { "Level " .. b[1], string.format("%.0f damage a second over %d fights, %s taken a fight.", b[2], b[3], U.FormatNumber(b[4])) } }
		end
		K.Header("Getting stronger")
		K.Chart("Damage a second at each level", list, 150)
	end
	local fights = ns.char.fights or {}
	if #fights > 0 then
		K.Header("Last fights")
		local rows = {}
		for i = #fights, math.max(1, #fights - 9), -1 do
			local f = fights[i]
			local who = Foe(f.foe, f.fl, f.fe) .. ((f.n or 1) > 1 and (" +" .. (f.n - 1)) or "")
			local lines = { string.format("%d seconds%s.", f.s, f.x and ", and it killed you" or "") }
			if f.d then lines[2] = string.format("%s damage, %.0f a second.", U.Commas(f.d), f.d / math.max(1, f.s)) end
			if f.k then lines[#lines + 1] = "You took " .. U.Commas(f.k) .. "." end
			rows[#rows + 1] = { who, f.x and "Interface\\RaidFrame\\ReadyCheck-NotReady" or "Interface\\RaidFrame\\ReadyCheck-Ready", f.x and K.red or K.body,
				right = f.s .. " s" .. (f.k and ", took " .. U.FormatNumber(f.k) or ""), tip = { who, lines } }
		end
		K.Rows(rows, 2)
	end
	local deaths, calls = ns.char.deaths or {}, ns.char.closeCalls or {}
	local total = 0
	for _, l in pairs(ns.Levels.History() or {}) do total = total + (l.d or 0) end
	total = math.max(total, #deaths)
	K.Header("Where you fell", string.format("%d death%s, %d close call%s", total, total == 1 and "" or "s", #calls, #calls == 1 and "" or "s"))
	if #deaths == 0 then
		K.Card({ icon = Icon("Spell_Holy_Resurrection"), title = "Not once", body = "When it happens, Marching Orders remembers the spot, warns you before you walk back in, and shows the last hits here.", accent = K.green })
	end
	local cards = {}
	for i = #deaths, math.max(1, #deaths - 5), -1 do cards[#cards + 1] = DeathCard(deaths[i]) end
	if #cards > 0 then K.Grid(cards, 2) end
	-- the same thing killing you over and over is worth knowing
	local killers, order = {}, {}
	for _, d in ipairs(deaths) do
		local by = not d.pvp and ns.Deaths.Killer(d)
		if by then
			if not killers[by] then order[#order + 1] = by end
			killers[by] = (killers[by] or 0) + 1
		end
	end
	table.sort(order, function(a, b) if killers[a] ~= killers[b] then return killers[a] > killers[b] end return a < b end)
	local again = {}
	for i = 1, math.min(3, #order) do if killers[order[i]] >= 2 then again[#again + 1] = order[i] .. " (" .. killers[order[i]] .. " times)" end end
	if #again > 0 then K.Quiet("Killed you more than once: " .. table.concat(again, ", ") .. ".") end
end
