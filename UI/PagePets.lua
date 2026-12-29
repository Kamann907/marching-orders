-- Marching Orders Journal: Pets (hunters) and Demons (warlocks). The list on the left, the beast itself in 3D on
-- the right.
local _, ns = ...
local K, J = ns.Kit, ns.Journal
local Icon = K.Path

local FAMILY_ICONS = {
	Cat = "Cat", Wolf = "Wolf", Bear = "Bear", Boar = "Boar", ["Bird of Prey"] = "Owl", ["Carrion Bird"] = "Vulture",
	Crab = "Crab", Crocolisk = "Crocolisk", Gorilla = "Gorilla", Hyena = "Hyena", Raptor = "Raptor", Scorpid = "Scorpid",
	Spider = "Spider", Tallstrider = "TallStrider", Turtle = "Turtle", Bat = "Bat", ["Wind Serpent"] = "WindSerpent",
}
local function FamilyIcon(family, tiger)
	if tiger then return Icon("Ability_Mount_JungleTiger") end
	return Icon("Ability_Hunter_Pet_" .. (FAMILY_ICONS[family or ""] or "Cat"))
end
J.FamilyIcon = FamilyIcon

local LIST_W = 226
local picked -- the name picked on the left, or nil: your own pet

-- Two columns: entries on the left, `draw(x, y, w)` on the right returning how tall it came out.
local function Columns(entries, draw)
	local top = K.Page.y
	local listH = K.List(entries, 8, top, LIST_W)
	local x = 8 + LIST_W + 10
	local used = draw(x, top, K.Page.width - x - 8)
	K.Page.y = top - math.max(listH, used) - 6
end

local function StageHeight()
	return math.max(230, math.min(360, K.Page.height - 260))
end

------------------------------------------------------------------------
-- Hunters
------------------------------------------------------------------------
local function OwnPet(x, y, w)
	local out = UnitExists and UnitExists("pet")
	local family, level = ns.Pet.Family(), ns.Pet.Level()
	local h = StageHeight()
	local mood = ({ "Unhappy", "Content", "Happy" })[ns.Pet.Mood() or 0]
	local sub = {}
	if level then sub[#sub + 1] = "Level " .. level end
	if family then sub[#sub + 1] = family end
	if mood then sub[#sub + 1] = mood end
	K.Stage({ unit = out and "pet" or nil, name = out and UnitName("pet") or "No pet out", sub = table.concat(sub, "  ·  ") }, x, y, w, h)
	local ranks = {}
	for name, r in pairs(ns.Pet.Ranks() or {}) do if r and r > 0 then ranks[#ranks + 1] = name .. " " .. r end end
	table.sort(ranks)
	local xp, most
	if GetPetExperience then xp, most = GetPetExperience() end
	local food = ns.Macros.PetFood()
	local used = h + 7
	used = used + 7 + K.CardAt({ title = "Your pet",
		body = (#ranks > 0 and ("Knows " .. table.concat(ranks, ", ") .. ".") or "Open the Beast Training window once and Marching Orders lists what it knows.")
			.. (out and (food and "\nMO Feed has food ready." or "\nNo food in your bags for it. A happy pet does the most damage.") or ""),
		progress = K.Num(xp) and K.Num(most) and most > 0 and { value = xp, max = most, color = K.xp, text = "Pet XP " .. math.floor(xp / most * 100) .. "%" } or nil,
	}, x, y - used, w)
	local T, plv = ns.PetTraining, level or 0
	local rank = 0
	for i, at in ipairs(T and T.levels or {}) do if plv >= at then rank = i end end
	if rank > 0 then
		local own = ns.Pet.Ranks() or {}
		local s, a = own["Great Stamina"] or 0, own["Natural Armor"] or 0
		local nextAt = T.levels[rank + 1]
		if s < rank or a < rank then
			used = used + 7 + K.CardAt({ icon = Icon("Ability_Hunter_BeastTraining"), small = true, title = "Training points", badge = "rank " .. rank .. " now",
				body = string.format("Great Stamina %d costs %d points, Natural Armor %d costs %d%s. Growl and the skills only its family has are free. A faster pet doesn't do more damage over time, it only hits more often.",
					rank, T["Great Stamina"][rank], rank, T["Natural Armor"][rank], nextAt and string.format("; the next ranks at pet level %d", nextAt) or "") }, x, y - used, w)
		end
	end
	for _, t in ipairs(ns.Pet.SkillTips()) do
		used = used + 7 + K.CardAt({ icon = Icon("Ability_Hunter_BeastCall"), small = true, title = string.format("%s %d", t.ability, t.rank), badge = t.zone,
			body = ns.Pet.SkillLine(t):gsub("^Pet skill: ", ""), buttons = t.x and { { label = "Arrow", fn = function()
				J.PointAt(t.mapID, t.x, t.y, string.format("%s (%s %d)", t.beast, t.ability, t.rank), 40)
			end } } or nil }, x, y - used, w)
	end
	return used
end

local function FindPet(p, x, y, w)
	local level = ns.PlayerLevel()
	local h = StageHeight()
	local lv = p.levelMax and p.levelMax ~= p.level and (p.level .. "-" .. p.levelMax) or tostring(p.level)
	K.Stage({ npc = p.npc, name = p.name, sub = string.format("%s  ·  level %s  ·  %s%s", p.family, lv, p.zone, p.rare and "  ·  rare" or "") }, x, y, w, h)
	local lines = { (p.why:gsub("^%l", string.upper)) .. "." }
	if p.look then lines[1] = lines[1] .. " Looks: " .. p.look .. "." end
	if p.where then lines[#lines + 1] = p.where end
	for i, step in ipairs(p.how or {}) do lines[#lines + 1] = (#p.how > 1 and ("|cffffd100" .. i .. ".|r ") or "") .. step end
	local spot = p.camp or (p.spots and p.spots[1])
	local buttons = {}
	if spot then
		buttons[#buttons + 1] = { label = "Point the arrow", fn = function()
			J.PointAt(p.mapID, spot[1], spot[2], string.format("%s (%s, level %d)", p.name, p.family:lower(), p.level), 40)
		end }
	end
	if J.OpenMap and ns.ZoneLevels[p.mapID] then buttons[#buttons + 1] = { label = "Show the map", fn = function() J.OpenMap(p.mapID) end } end
	local ready = p.level <= level
	return h + 7 + K.CardAt({ title = ready and "You can tame it now" or string.format("You can tame it at level %d", p.level), accent = ready and K.green or K.bronze,
		badge = not ready and string.format("%d level%s to go", p.level - level, p.level - level == 1 and "" or "s") or nil,
		body = table.concat(lines, "\n"), buttons = #buttons > 0 and buttons or nil }, x, y - h - 7, w)
end

J.Pages.pets = function()
	local lists = ns.PetFinder.Lists(ns.PlayerLevel())
	local entries = { { icon = FamilyIcon(ns.Pet.Family()), title = UnitExists and UnitExists("pet") and UnitName("pet") or "Your pet",
		sub = "out with you", on = picked == nil, fn = function() picked = nil J.Render() end } }
	local current
	local function Add(p, color)
		local on = picked == p.name
		if on then current = p end
		entries[#entries + 1] = { icon = FamilyIcon(p.family, p.tiger), title = p.name, gray = color ~= K.green, color = color,
			sub = (color == K.green and "tame it now" or ("level " .. p.level)) .. ", " .. p.zone, on = on, fn = function() picked = p.name J.Render() end }
	end
	if #lists.now > 0 then
		entries[#entries + 1] = { label = "YOU CAN TAME" }
		for _, p in ipairs(lists.now) do Add(p, K.green) end
	end
	if #lists.later > 0 then
		entries[#entries + 1] = { label = "COMING UP" }
		for _, p in ipairs(lists.later) do Add(p, K.dim) end
	end
	Columns(entries, function(x, y, w)
		if current then return FindPet(current, x, y, w) end
		return OwnPet(x, y, w)
	end)
	K.Quiet("You can't tame a beast above your level. Stable your pet first: one out, two in the stable. A new pet may know no attack: teach it Claw from a cat that knows it.")
end

-- Open the page on one pet (pop-up cards and the road use it).
function J.OpenPet(name)
	picked = name
	J.Open("pets")
end

------------------------------------------------------------------------
-- Warlocks
------------------------------------------------------------------------
local DEMONS = {
	{ "Imp", 416, "Spell_Shadow_SummonImp", 1, "For groups: Blood Pact gives everyone Stamina, and it hits hard from range. Alone it dies fast.", "talents-background-warlock-destruction" },
	{ "Voidwalker", 1860, "Spell_Shadow_SummonVoidWalker", 10, "Your demon for leveling alone: it holds the mob while your curses and DoTs work, and Sacrifice shields you in a bad pull." },
	{ "Succubus", 1863, "Spell_Shadow_SummonSuccubus", 20, "Hits harder than the Voidwalker and Seduction locks down a second humanoid. She can't take a beating." },
	{ "Felhunter", 417, "Spell_Shadow_SummonFelHunter", 30, "For casters: Spell Lock silences them and Devour Magic eats their buffs. Strong in dungeons and against other players." },
}

J.Pages.demons = function()
	local W = ns.Warlock
	local have, out = W.KnownDemons(), W.Demon()
	local current
	local entries = { { label = "YOUR DEMONS" } }
	for _, d in ipairs(DEMONS) do
		if (picked or out or "Voidwalker") == d[1] then current = d end
	end
	current = current or DEMONS[2]
	local level = ns.PlayerLevel()
	for _, d in ipairs(DEMONS) do
		local yours = have[d[1]] or (d[1] == "Succubus" and have.Incubus)
		entries[#entries + 1] = { icon = Icon(d[3]), title = d[1] == "Succubus" and "Succubus or Incubus" or d[1], gray = not yours,
			color = out == d[1] and K.green or yours and K.body or K.dim, sub = out == d[1] and "out with you" or yours and "yours" or ("class quest at " .. d[4]),
			on = current == d, fn = function() picked = d[1] J.Render() end }
	end
	Columns(entries, function(x, y, w)
		local h = StageHeight()
		K.Stage({ npc = current[2], name = current[1], sub = "from level " .. current[4], floor = "talents-background-warlock-demonology" }, x, y, w, h)
		local used = h + 7
		used = used + 7 + K.CardAt({ title = "When to use it", accent = K.bronze, body = current[5] }, x, y - used, w)
		-- the next grimoire for this demon
		local soon
		for lvl = level + 1, 60 do
			for _, g in ipairs(not soon and (ns.WarlockTomes or {})[lvl] or {}) do
				if g[3] == current[1] and not soon then soon = { lvl, g[2], W.GrimoireName({ item = g[1], spell = g[4] }) } end
			end
		end
		local trainer = ns.Helpers.NearestTrainer("DEMON")
		local missing = {}
		for _, g in ipairs(W.MissingGrimoires() or {}) do if g.family == current[1] then missing[#missing + 1] = g end end
		if #missing > 0 then
			local names, cost = {}, 0
			for _, g in ipairs(missing) do names[#names + 1] = W.GrimoireName(g); cost = cost + (g.cost or 0) end
			used = used + 7 + K.CardAt({ icon = Icon("INV_Misc_Book_06"), small = true, title = "Grimoires it hasn't learned", badge = ns.Helpers.Money(cost), badgeColor = K.body,
				accent = K.yellow, body = table.concat(names, ", ") .. ". The demon trainer sells them.",
				buttons = trainer and { { label = "Arrow", fn = function() J.PointAt(trainer.mapID, trainer.x, trainer.y, trainer.name .. " (demon trainer)") end } } or nil }, x, y - used, w)
		end
		if soon then
			used = used + 7 + K.CardAt({ icon = Icon("INV_Misc_Book_09"), small = true, title = "Next grimoire", badge = "level " .. soon[1], badgeColor = K.body,
				body = string.format("%s, %s, from the demon trainer.", (soon[3]:gsub("^%l", string.upper)), ns.Helpers.Money(soon[2])) }, x, y - used, w)
		end
		return used
	end)
	local line = W.DemonLine()
	if line then K.Quiet(line) end
end
