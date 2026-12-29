-- Marching Orders Journal pages: Today, Professions, your class, Settings. (Road, Zone map, Pets, Talents and
-- Combat have files of their own.) Each page only decides what to say; UI/Kit.lua draws it.
local _, ns = ...
local T, U, K, J = ns.Theme, ns.Util, ns.Kit, ns.Journal

local Icon, Num = K.Path, K.Num
local function Cmd(c) return function() if SlashCmdList and SlashCmdList.MARCHINGORDERS then SlashCmdList.MARCHINGORDERS(c) end end end
J.Cmd = Cmd

local function Plural(n, word) return string.format("%d %s%s", n, word, n == 1 and "" or "s") end
local function Money(copper) return ns.Helpers.Money(copper) end
local function Purse()
	local c = Num(GetMoney and GetMoney()) or 0
	local round = c >= 10000000 and 10000 or c >= 100 and 100 or 1
	return Money(c - c % round)
end

local function SpellName(id)
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local ok, n = pcall(nameOf, id)
	return ok and type(n) == "string" and n or nil
end

-- Spell chips for a list of spell IDs.
local function SpellChips(ids, most, line)
	local chips = {}
	for i = 1, math.min(#ids, most or 12) do
		chips[i] = { icon = K.SpellIcon(ids[i]), spell = ids[i], tip = { SpellName(ids[i]) or "New spell", line } }
	end
	return chips
end
J.SpellChips = SpellChips

------------------------------------------------------------------------
-- Today
------------------------------------------------------------------------
-- What to do about each kind of bar piece, as a card.
local function NeedCard(seg)
	local kind = J.KINDS[seg.kind or ""] or {}
	local red = seg.text:find("|cffff6666", 1, true)
	local card = { icon = kind[1] or Icon("INV_Misc_Note_01"), title = U.StripColors(seg.text), body = seg.tip, accent = red and K.red or K.yellow }
	if seg.kind == "trainer" then
		local due = ns.Helpers.TrainableSplit(ns.PlayerLevel())
		local cost = ns.Helpers.CostOf(due)
		card.title = Plural(#due, "new spell") .. " to train"
		card.badge = cost and cost > 0 and Money(cost) or nil
		card.badgeColor = K.body
		local names, seen = {}, {}
		for _, id in ipairs(due) do
			local n = SpellName(id)
			if n and not seen[n] then seen[n], names[#names + 1] = true, n end
		end
		card.body = #names > 0 and #names <= 6 and (table.concat(names, ", ") .. ".") or nil
		local wait = ns.Helpers.WaitLine()
		if wait then card.body = (card.body and card.body .. " " or "") .. wait end
		card.chips = SpellChips(due, 14)
		card.buttons = { { label = "Arrow to trainer", fn = Cmd("trainer") } }
	elseif seg.kind == "talent" then
		card.title = "Talent point: " .. (ns.Talents.Line() or "")
		card.buttons = { { label = "Show the tree", fn = function() J.Open("talents") end } }
	elseif seg.kind == "bags" then
		card.buttons = { { label = "What it's worth", fn = Cmd("worth") } }
	elseif seg.kind == "quests" then
		card.buttons = { { label = "Clean up", fn = function() J.Open("cleanup") end } }
	elseif kind[2] and kind[2] ~= "today" then
		card.onClick = function() J.Open(kind[2]) end
		card.buttons = { { label = "Open", fn = card.onClick } }
	end
	return card
end

J.Pages.today = function()
	local level = ns.PlayerLevel()
	local news = ns.char.news
	if news then
		local lines, v = {}, nil
		for _, n in ipairs(news) do
			v = n.v or v
			lines[#lines + 1] = n.text
		end
		K.Card({ icon = Icon("INV_Misc_Note_02"), title = "What's new" .. (v and (" in " .. v) or ""), body = table.concat(lines, "\n"), accent = K.blue,
			buttons = { { label = "Got it", fn = function() ns.char.news = nil J.Render() end } } })
	end
	local s = ns.Session.Stats() or {}
	local here = (ns.Levels.History() or {})[level] or {}
	local most = Num(UnitXPMax("player"))
	local rested = s.rested and most and most > 0 and math.floor(s.rested / most * 100) or 0
	-- before you've earned XP this session: what your last levels made an hour (the hours they took say too little: each level
	local usual = ns.Loop.Usual()
	local xp = Num(UnitXP("player")) or 0
	local toLevel, perHour = s.timeToLevel, s.xpPerHour
	local guess = not toLevel and usual and most and most > 0
	if guess then toLevel, perHour = (most - xp) / usual * 3600, usual end
	if level >= 60 then
		local earn, keep = ns.Road.Pace()
		local free, slots = ns.Insight.FreeSlots()
		local gear = ns.Ready.Durability()
		K.Tiles({
			{ value = Purse(), label = "gold", color = K.gold, tip = { "Your money", ns.Road.GoldLine() } },
			{ value = earn and Money(math.floor(earn / 100) * 100) or "...", label = "earned an hour", tip = { "What you've earned lately", earn and string.format("You keep about %s of it.", Money(math.floor(math.max(0, keep)))) or "Shows after half an hour of play." } },
			{ value = gear and (gear .. "%") or "...", label = "worst gear", color = gear and gear < 40 and K.red or K.body, tip = { "Repairs", "Your most worn piece." } },
			{ value = tostring(free), label = "bag slots free", color = free < 4 and K.red or K.body, tip = { "Bags", string.format("%d of %d slots free.", free, slots) } },
			{ value = tostring(here.d or 0), label = (here.d or 0) == 1 and "death at 60" or "deaths at 60", color = K.body, tip = { "Deaths", "The Combat page says what got you." } },
		})
	else K.Tiles({
		{ value = toLevel and ((guess and "~" or "") .. U.FormatDuration(toLevel)) or "...", label = "to level " .. math.min(60, level + 1),
			tip = { "Time to level", guess and "Going by your last levels, until you've earned some XP this session." or toLevel and (s.byLoop and "With the quests of your loop." or "At this session's pace.") or "Shows once you've earned a bit of XP this session." } },
		{ value = perHour and ((guess and "~" or "") .. U.FormatNumber(perHour)) or "...", label = "XP an hour",
			tip = { "XP an hour", guess and "Your last levels." or ns.Insight.SourcesLine() or "This session." } },
		{ value = rested .. "%", label = "rested", color = rested > 0 and K.blue or K.dim,
			tip = { "Rested XP", ns.Upkeep.RestLine() or "Log out at an inn or in a city to build it." } },
		{ value = Purse(), label = "gold", color = K.gold, tip = { "Your money", ns.Road and ns.Road.GoldLine() or "" } },
		{ value = tostring(here.d or 0), label = (here.d or 0) == 1 and "death this level" or "deaths this level", color = (here.d or 0) >= 3 and K.red or K.body,
			tip = { "This level", string.format("%s, %s.", here.t and U.FormatDuration(here.t) or "just started", Plural(here.q or 0, "quest")) } },
	}) end
	ns.Loop.Fresh()
	local p, _, building = ns.Loop.Plan()
	if ns.QuestLines and level < 60 and (p and #p.stops > 0 or building) then
		local on = ns.Loop.On()
		local hub = p and ns.Loop.Hubs(1)[1]
		local a = hub and (on and ns.Loop.Ahead(p) or { quests = p.quests, seconds = p.seconds })
		K.Card(hub and { icon = Icon("INV_Misc_Map_01"), title = (on and "Your loop: " or "Level here now: ") .. (p.goal and ns.Goals.ByKey(p.goal).name or ns.Loop.Where(p)), accent = on and K.green or K.gold,
			badge = "about " .. U.FormatNumber(math.floor(p.rate + 0.5)) .. " XP an hour", badgeColor = K.gold,
			body = string.format("%s%s in about %s. %s: |cffffffff%s|r.", Plural(a.quests, "quest"), on and " to go" or "", U.FormatDuration(a.seconds), on and "Next" or "First", ns.Loop.HubTitle(hub)),
			onClick = function() J.Open("quests") end,
			buttons = on and { { label = "See the loop", fn = function() J.Open("quests") end } }
				or { { label = "Start", fn = function() ns.Loop.Start() J.Render() end, tip = "The arrow takes you from stop to stop and moves on by itself." }, { label = "See the loop", fn = function() J.Open("quests") end } } }
			or { icon = Icon("INV_Misc_Map_01"), title = "Finding your best zone...", body = "A few seconds: Marching Orders builds a loop in each zone that suits you and compares them." })
	end
	-- the mount you can pay for, a profession stuck at its cap: worth a trip of its own
	if ns.Trip.On() or ns.Trip.Due() then
		local card = J.TripCard(true)
		if card then K.Card(card) end
	end
	local climb = ns.Climb.On()
	if climb then
		local p, k = ns.Climb.Mine(climb), ns.char.gold.climb
		K.Card({ icon = Icon(ns.Climb.PROFS[climb]), title = climb .. " run: " .. (p and p.rank or k.rank), badge = p and p.rank > k.from and string.format("+%d so far", p.rank - k.from) or nil, badgeColor = K.gold, accent = K.green,
			body = string.format("%s, %s.", ns.Climb.Names(ns.char.gold.spot, p and p.rank), ns.MapName(ns.char.gold.spot[1])), onClick = function() J.Open("professions") end, buttons = { { label = "Done", fn = function() ns.Gold.Stop() end }, { label = "Open", fn = function() J.Open("professions") end } } })
	elseif ns.Gold.On() then
		local run = ns.Gold.Run()
		K.Card({ icon = Icon("INV_Misc_Coin_01"), title = "Gold run: " .. ns.Gold.Title(run.spot), badge = run.perHour and (Money(math.floor(run.perHour)) .. " an hour") or "counting...", badgeColor = K.gold, accent = K.green,
			body = string.format("%s so far.", Money(math.floor(run.made))), onClick = function() J.Open("gold") end, buttons = { { label = "Done", fn = function() ns.Gold.Stop() end }, { label = "Open", fn = function() J.Open("gold") end } } })
	elseif level >= 60 and ns.GoldSpots then
		-- no more levels: gold, gear and getting ready
		local best = ns.Gold.List()[1]
		if best then
			K.Card({ icon = Icon("INV_Misc_Coin_01"), title = "Gold: " .. ns.Gold.Who(best.spot) .. ", " .. ns.MapName(best.spot[1]), badge = "about " .. Money(math.floor(best.perHour / 1000 + 0.5) * 1000) .. " an hour", badgeColor = K.gold,
				body = "The best farm for you right now, by your kill speed and prices.", onClick = function() J.Open("gold") end,
				buttons = { { label = "Start", fn = function() ns.Gold.Start(best) end }, { label = "Other spots", fn = function() J.Open("gold") end } } })
		end
		if ns.Ready then K.Card(ns.Ready.Card()) end
	end
	local needs, status = {}, {}
	for _, seg in ipairs(ns.Bar.Segments()) do
		if seg.kind ~= "level" and seg.kind ~= "rested" then
			if J.Needs(seg) then needs[#needs + 1] = NeedCard(seg) else status[#status + 1] = seg end
		end
	end
	if #needs > 0 then
		K.Header("Do this next", Plural(#needs, "thing"))
		for _, card in ipairs(needs) do K.Card(card) end
	else
		K.Header("Do this next")
		K.Card({ icon = Icon("Ability_Hunter_BeastCall"), title = "Nothing needs you", body = "Spells trained, talents spent, bags fine. Go play.", accent = K.green })
	end
	if ns.QuestLines and level < 60 and ns.Cleanup.Count() >= 10 then
		local spare = ns.Cleanup.CanGo()
		if not spare then ns.Cleanup.Look()
		elseif spare >= 3 then
			K.Card({ icon = Icon("INV_Misc_Note_01"), small = true, title = spare .. " quests in your log aren't worth it any more", body = "Skipped, outgrown, or too little for the way. See which, and drop them in one go.",
				onClick = function() J.Open("cleanup") end, buttons = { { label = "Clean up", fn = function() J.Open("cleanup") end } } })
		end
	end
	if ns.db.options.gearTips ~= false then
		local bags, waiting = ns.Gear.InBags(), ns.Gear.Waiting()
		if #bags + #waiting > 0 then
			K.Header("Better gear for you", #waiting > 0 and "from your quest log" or nil)
			local cards = {}
			for _, c in ipairs(bags) do
				if #cards < 4 then
					cards[#cards + 1] = { icon = c.icon, small = true, title = c.name, badge = "in your bags", badgeColor = K.green, accent = K.green, body = ns.Gear.Line(c), item = c.link }
				end
			end
			for _, e in ipairs(waiting) do
				if #cards < 6 then
					local how = e.ready and "|cff66dd66Ready to hand in:|r " or "From "
					local group = not e.ready and (e.group or 0) > 1 and ", for a group" or ""
					cards[#cards + 1] = { icon = e.up.icon, small = true, title = e.up.name, badge = ns.Gear.SLOT_NAMES[e.up.slot], accent = e.ready and K.green or nil,
						body = ns.Gear.Line(e.up) .. "\n" .. how .. "|cffffffff" .. e.title .. "|r" .. group .. ".", item = e.up.link }
				end
			end
			K.Grid(cards, #cards > 1 and 2 or 1)
		end
	end
	-- the next thing worth looking forward to
	if ns.Road then
		local stop = ns.Road.Next(level)
		if stop then
			K.Header("Coming up")
			K.Card({ icon = stop.icon, title = stop.title, badge = "Level " .. stop.level, badgeColor = K.body, body = stop.body, chips = stop.chips,
				onClick = function() J.Open("road") end, art = stop.art })
		end
	end
	ns.Safe(J.PackCard)
	if #status > 0 then
		K.Header("Right now")
		local cards = {}
		for _, seg in ipairs(status) do
			local kind = J.KINDS[seg.kind or ""] or {}
			cards[#cards + 1] = { icon = kind[1] or Icon("INV_Misc_Note_01"), small = true, title = U.StripColors(seg.text), body = seg.tip,
				onClick = kind[2] and kind[2] ~= "today" and function() J.Open(kind[2]) end or nil }
		end
		K.Grid(cards, #cards > 1 and 2 or 1)
	end
	local last = ns.Session.LastLine()
	if last then K.Quiet(last) end
end

------------------------------------------------------------------------
-- Professions
------------------------------------------------------------------------
local PROF_ICONS = {
	Leatherworking = "INV_Misc_ArmorKit_17", Tailoring = "Trade_Tailoring", Enchanting = "Trade_Engraving", Skinning = "INV_Misc_Pelt_Wolf_01",
	Cooking = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSacrifice", Fishing = "Trade_Fishing", Herbalism = "Trade_Herbalism",
	Mining = "Trade_Mining", Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Engineering = "Trade_Engineering",
}
local function ProfIcon(name) return Icon(PROF_ICONS[name] or "INV_Misc_Gear_01") end
J.ProfIcon = ProfIcon

-- Nothing learned yet: which two, and who teaches them.
local MAIN = { Leatherworking = true, Tailoring = true, Enchanting = true, Skinning = true, Herbalism = true, Mining = true, Alchemy = true, Blacksmithing = true, Engineering = true }
local LEATHER = { "Skinning", "Leatherworking", "Every beast you kill anyway pays a second time, and the leather becomes your own armor, armor kits and quivers." }
local PLATE = { "Mining", "Blacksmithing", "Ore along your way becomes weapons, armor and stones that sharpen them." }
local CLOTH = { "Tailoring", "Enchanting", "Nothing to gather: humanoids drop the cloth. You make your own gear, bags and wands, and turn what you can't use into enchants." }
local PAIR = { HUNTER = LEATHER, ROGUE = LEATHER, DRUID = LEATHER, SHAMAN = LEATHER, WARRIOR = PLATE, PALADIN = PLATE, MAGE = CLOTH, WARLOCK = CLOTH, PRIEST = CLOTH }
local WhichTwo -- (needs TrainerButton, further down)

-- The game's own drawing for a profession, faded into the right side of its card.
local function ProfArt(name)
	return { atlas = "professions-recipe-background-" .. name:lower():gsub(" ", ""), width = 340, height = 276, y = 14, alpha = 0.95, shadeRight = 0.1 }
end

local function TrainerButton(name, t, label)
	return { label = label, tip = string.format("%s, %s", t.npc, t.place),
		fn = function() J.PointAt(t.mapID, t.x, t.y, t.npc .. " (" .. name .. " trainer)") end }
end

local TINT = { orange = "|cffff8040", yellow = "|cffffff40", green = "|cff40c040" }
local function ProfCard(p, bag)
	local G = ns.ProfGuide
	local pct = p.max > 0 and p.rank / p.max or 0
	local card = {
		icon = p.icon or ProfIcon(p.name), title = p.name, art = ProfArt(p.name), badge = string.format("%d / %d", p.rank, p.max), badgeColor = K.body,
		progress = p.rank < 300 and { value = p.rank, max = p.max, color = pct >= 0.93 and K.red or K.blue } or nil, buttons = {},
	}
	local lines = {}
	local step, index = G.Step(p.name, p.rank)
	if p.rank >= 300 then
		lines[1] = "Maxed: 300."
	elseif ns.Climb.PROFS[p.name] then
		local best = ns.Climb.List(p.name, p.rank, 300)[1]
		if p.name == "Skinning" then
			local top = ns.Professions.SkinUpTo(p.rank)
			local from = top
			while from > 1 and ns.Climb.Color(from - 1, p.rank) == "orange" do from = from - 1 end
			lines[1] = string.format("Beasts of level |cffff8040%s|r are orange for you: nearly every skin is a point. Green ones: about one in four.", from < top and from .. "-" .. top or top)
		elseif best then
			local c = ns.Climb.SpotColor(best.spot, p.rank)
			lines[1] = string.format("Best for your skill: %s%s|r in %s, |cffa89a86%d stops, about %d min once round|r.", TINT[c] or "|cffffffff", ns.Climb.Names(best.spot, p.rank), ns.MapName(best.spot[1]), #best.spot.path, ns.Gold.RoundTime(best.spot))
		else lines[1] = "Nothing on file fits your skill and level yet: take what you pass while questing." end
		if ns.Climb.On() == p.name then
			local run, k = ns.Gold.Run(), ns.char.gold.climb
			lines[#lines + 1] = string.format("|cff66dd66You're at it:|r %d point%s in %s, %s of loot.", p.rank - k.from, p.rank - k.from == 1 and "" or "s", run.seconds >= 60 and U.FormatDuration(run.seconds) or "under a minute", Money(math.floor(run.made)))
			card.accent = K.green
			card.buttons[1] = { label = "Next spot", fn = ns.Gold.Next, tip = "This one's crowded, or you've had enough of it." }
			card.buttons[2] = { label = "Done", fn = function() ns.Gold.Stop() end, tip = ns.Loop.On() and "Ends the run and puts the arrow back on your quest stop." or "Ends the run." }
		elseif p.rank < p.max and best or ns.Climb.Due(p) then
			card.buttons[1] = { label = ({ Skinning = "Start skinning", Mining = "Start mining", Herbalism = "Start picking herbs" })[p.name], fn = function() ns.Climb.Start(p.name) end,
				tip = "The arrow takes you to what's orange for your skill and moves you on by itself as it goes up. Your quests wait where you left them." }
		end
	elseif p.name == "Fishing" then
		lines[1] = "On Forever every water counts the same, so fish wherever you stop."
	elseif step then
		local can, short = G.CanMake(step, bag)
		lines[1] = string.format("Make |cffffffff%s|r until %d.%s%s", step[3], step[2],
			can and can > 0 and string.format(" You have enough for |cff66dd66%d|r.", can) or "", step.note and (" " .. step.note .. ".") or "")
		local cheap, plan = G.Cheaper(p.name, p.rank, step[3])
		if cheap and not (can and can > 0) then
			lines[1] = string.format("Make |cffffffff%s|r%s: %s a point, the cheapest way right now.", cheap.name, cheap.untilRank and " until " .. cheap.untilRank or "", Money(math.floor(cheap.per + 0.5)))
			lines[2] = string.format("|cffa89a86The written plan says %s, but what goes into it makes that %s a point.|r", step[3], Money(math.floor(plan.per + 0.5)))
			card.chips = {}
			for _, m in ipairs(cheap.mats) do
				local have = ns.Helpers.BagCounts()[m[1]] or 0
				card.chips[#card.chips + 1] = { icon = K.ItemIcon(m[1]), count = tostring(have), short = have < m[2], tip = { ns.Gold.ItemName(m[1]) or "Material", string.format("You have %d. Each %s takes %d.", have, cheap.name, m[2]) } }
			end
			step, short = nil, nil
		end
		if step then
		if step[5] and step[5] ~= "trainer" and step[5] ~= "known" then
			lines[#lines + 1] = step[5] == "?" and "No guide says yet where its pattern is sold." or ("The recipe is from " .. step[5] .. ".")
		end
		local after = G.After(p.name, index)
		if after then lines[#lines + 1] = string.format("|cffa89a86Then, at %d: %s.|r", after[1], after[3]) end
		if step[4] then
			card.chips = {}
			for _, m in ipairs(step[4]) do
				local have = bag[m[1]] or 0
				local vendor = ns.ProfVendorMats and ns.ProfVendorMats[m[1]]
				card.chips[#card.chips + 1] = { icon = K.ItemIcon(G.ItemID(m[1]), m[1]), count = tostring(have), short = have < m[2],
					tip = { m[1], string.format("You have %d. Each %s takes %d.%s", have, step[3], m[2], vendor and " A trade supplies vendor sells it." or "") } }
			end
		end
		end
		if short and not (can and can > 0) then card.shortOf = short end
	end
	local rank = G.RankLine(p)
	if rank then
		local r = G.NextRank(p)
		local cost = ns.ProfRankCost and r and r.trainer and ns.ProfRankCost[r.rank]
		if rank:find("^Learn ") then table.insert(lines, 1, "|cffffd100" .. rank .. "|r") else lines[#lines + 1] = rank end
		if r and r.trainer then card.buttons[#card.buttons + 1] = TrainerButton(p.name, r.trainer, r.name .. " trainer" .. (cost and (" (" .. Money(cost) .. ")") or "")) end
	end
	table.insert(card.buttons, 1, { label = "Level this", fn = function() J.OpenLevel(p.name) end, tip = "What to do now, what it takes, the best things to make for you, and what sells." })
	card.body = table.concat(lines, "\n")
	return card
end

local CheapestRows
-- What a point costs with the recipes you know, from your own window (Core/Crafts.lua).
local GATHERED = { Skinning = true, Mining = true, Herbalism = true, Fishing = true }
function CheapestRows(p)
	if GATHERED[p.name] or p.rank >= 300 then return nil end
	local list = ns.Crafts.For(p.name, p.rank)
	if not list or #list == 0 then return p.name end -- its window needs a look first
	K.Header("Cheapest points in " .. p.name, "what one point costs, from your own window")
	local rows = {}
	for i, r in ipairs(list) do
		if i <= 6 then
			local per = r.per < 1 and "free" or (r.guess and "about " or "") .. Money(math.floor(r.per + 0.5))
			rows[i] = { string.format("%s%s|r  |cffffd100%s|r%s%s", TINT[r.color] or "", r.name, per, r.can > 0 and string.format("  |cff66dd66bags: %d|r", r.can) or "", r.untilRank and string.format("  |cffa89a86until %d|r", r.untilRank) or ""),
				r.icon or (r.out and K.ItemIcon(r.out, r.name)) or K.DOT }
		end
	end
	K.Rows(rows, 2)
end

function WhichTwo(G)
	local class, token = UnitClass("player")
	K.Header("Which two professions?", "you can always switch later")
	local function Pair(pair, title, color)
		local buttons = {}
		for i = 1, 2 do
			local t = G.TrainerFor(pair[i], 1)
			if t then buttons[#buttons + 1] = TrainerButton(pair[i], t, pair[i] .. " trainer") end
		end
		K.Card({ icon = ProfIcon(pair[2]), title = pair[1] .. " and " .. pair[2], badge = title, badgeColor = color or K.gold, body = pair[3], accent = color, buttons = buttons, art = ProfArt(pair[2]) })
	end
	Pair(PAIR[token or ""] or LEATHER, "Best for a " .. (U.SafeString(class) or "adventurer"):lower(), K.green)
	Pair({ "Skinning", "Mining", "Two gathering skills and nothing to pay for: sell it all on the auction house. The quickest way to your mount." }, "Most gold")
	Pair({ "Herbalism", "Alchemy", "Your own potions while leveling, and what raiders buy every week at 60." }, "For later")
	K.Quiet("Cooking, First Aid and Fishing come on top of these two: learn all three when you pass a trainer.")
end

-- The way up from here: where until which skill, the next rank in between (Core/Gold.lua works it out for your exact skill).
local function ClimbRoad(p)
	local cards = {}
	local function At(i, text) return (i == 1 and "|cffffd100" or "|cffc8b48c") .. text .. ":|r " end
	for i, r in ipairs(ns.Climb.Road(p, 6)) do
		if r.entry then
			local s = r.entry.spot
			cards[i] = { small = true, icon = s.path and ns.Gold.ItemIcon(s.nodes[1][2]) or ProfIcon(p.name), title = ns.MapName(s[1]), accent = i == 1 and K.green or nil,
				body = At(i, string.format("%d to %d", r.from, r.to)) .. (s.path and string.format("%s. %d stops in a circle, %s.", ns.Climb.Names(s, r.from), #s.path, ns.Climb.About(r.entry, i > 1)) or string.format("%s, level %s. %d of them close together, %s.", ns.Climb.Names(s, r.from), ns.Climb.Levels(s), s[6], ns.Climb.About(r.entry, i > 1))),
				onClick = function() ns.Climb.Start(p.name, r.entry) J.Render() end, tooltip = s.new and "Click: take me there. They're new on Forever: beasts of their kind can be skinned, but nobody has written it down for these yet." or "Click: take me there." }
		elseif r.train then
			local t = r.train.trainer
			cards[i] = { small = true, icon = Icon("INV_Misc_Book_11"), title = "Learn " .. r.train.name, body = At(i, "At " .. r.from) .. (t and string.format("%s, %s. Without it you stop at %d.", t.npc, t.place, r.from) or "Any " .. p.name .. " trainer in a city. Without it you stop at " .. r.from .. "."),
				onClick = t and function() J.PointAt(t.mapID, t.x, t.y, t.npc .. " (" .. p.name .. " trainer)") end or nil, tooltip = t and "Click: point the arrow there." or nil }
		elseif r.wall then
			cards[i] = { small = true, icon = Icon("Ability_Hunter_BeastTaming"), title = "Then keep questing", body = At(i, "At " .. r.from) .. (p.name == "Skinning" and "Beasts that would still teach you something are above your level by then. What you skin while questing keeps you going." or "Nothing on file teaches you more at your level by then. Take what you pass while questing.") }
		elseif type(r.gate) == "table" then
			cards[i] = { small = true, icon = Icon("INV_Misc_Book_11"), title = r.gate.name .. " " .. p.name, body = At(i, "At " .. r.from) .. string.format("You can learn it from level %d.", r.gate.level or 0) }
		end
	end
	if #cards > 0 then K.Grid(cards, math.min(3, #cards)) end
end

J.Pages.professions = function()
	local G = ns.ProfGuide
	local plan = G.Plan()
	local bag = G.BagByName()
	if plan.switch then
		local buttons = {}
		for _, name in ipairs(plan.want) do
			local t = G.TrainerFor(name, 1)
			if t then buttons[#buttons + 1] = TrainerButton(name, t, name .. " trainer") end
		end
		K.Card({ icon = ProfIcon("Tailoring"), title = "Switch to Tailoring and Enchanting", body = plan.switch, accent = K.yellow, buttons = buttons, art = ProfArt("Tailoring") })
	end
	local main = false
	for _, e in ipairs(plan.list) do main = main or MAIN[e.name or (e.p and e.p.name) or ""] end
	if not main and not plan.switch then WhichTwo(G) end
	ns.Safe(J.TripSection)
	if #plan.list == 0 then return end
	local unread = {}
	K.Header(plan.switch and "Keep leveling" or "Your professions")
	for _, p in ipairs(G.Sorted()) do
		K.Card(ProfCard(p, bag))
		unread[#unread + 1] = CheapestRows(p)
		if ns.Climb.PROFS[p.name] and p.rank < 300 then ClimbRoad(p) end
	end
	if #unread > 0 then
		local last = table.remove(unread)
		K.Quiet(string.format("Open your %s window%s once and Marching Orders works out the cheapest way up from the recipes you know, your bags and your auction prices.",
			#unread > 0 and (table.concat(unread, ", ") .. " and " .. last) or last, #unread > 0 and "s" or ""))
	end
	local camp = {}
	for _, p in ipairs(plan.keep) do
		for _, c in ipairs(ns.CampObjects or {}) do
			if c[1] == p.name and p.rank >= 20 then
				camp[#camp + 1] = { icon = ProfIcon(p.name), small = true, title = c[2], badge = p.name, body = "Takes " .. c[3] .. "."
					.. (c[4] and (" At the camp: " .. c[4] .. ".") or " The fire every camp starts with."), accent = (bag[c[2]] or 0) > 0 and K.green or nil }
			end
		end
	end
	if #camp > 0 then
		K.Header("Your camp")
		K.Grid(camp, 2)
		K.Quiet("Each player puts down one object an hour. Sit at the fire for a minute and you get every object's buff for an hour.")
	end
	local planned = {}
	for _, p in ipairs(plan.keep) do planned[#planned + 1] = p end
	for _, name in ipairs(plan.want) do planned[#planned + 1] = { name = name, rank = 0, max = 75 } end
	local gold, gear = G.GoldLines(planned), G.GearLines(planned)
	if #gold > 0 or #gear > 0 then
		K.Header("Gold and gear")
		local cards = {}
		if #gold > 0 then cards[#cards + 1] = { icon = Icon("INV_Misc_Coin_02"), small = true, title = "Gold", body = table.concat(gold, "\n\n") } end
		if #gear > 0 then cards[#cards + 1] = { icon = Icon("INV_Misc_ArmorKit_17"), small = true, title = "Gear you can make", body = table.concat(gear, "\n\n") } end
		K.Grid(cards, #cards)
	end
end

------------------------------------------------------------------------
-- Your class: what to press, upkeep, macros
------------------------------------------------------------------------
-- The spell's own icon, in color when you know it and gray when you don't yet.
local PETS = { Growl = "One of your pet's.", Seduction = "One of the Succubus's." }
local function PressChips(names)
	local chips = {}
	for _, n in ipairs(names) do
		local has = PETS[n] or ns.Macros.KnownLike(n) ~= nil
		chips[#chips + 1] = { icon = J.SpellByName(n), gray = not has, tip = { n, PETS[n] or has and "In your spellbook." or "You don't have it yet." } }
	end
	return chips
end
J.PressChips = PressChips

------------------------------------------------------------------------
-- What to press, on your own, in a dungeon group and on a boss
-- . Opens on what you're doing; the chips show the rest.
------------------------------------------------------------------------
local ROLES = { { "damage", "Damage" }, { "healer", "Healer" }, { "tank", "Tank" } }
local mode, asRole, asSpec -- picked with the chips, until you close the window

table.insert(J.Forget, function() mode, asRole, asSpec = nil, nil, nil end)

-- Your part in a group: what the group finder says, else what your talents are for.
function J.Role()
	local class = select(2, UnitClass("player")) or ""
	local jobs = ns.GroupGuide and ns.GroupGuide[class] or {}
	local ok, given = pcall(function() return UnitGroupRolesAssigned and UnitGroupRolesAssigned("player") end)
	local said = ok and ({ TANK = "tank", HEALER = "healer", DAMAGER = "damage" })[given]
	if said and jobs[said] then return said end
	local b = ns.Talents.RaidBuild()
	return b and jobs[b.role] and b.role or "damage"
end

local function Doing()
	local ok, inside, kind = pcall(function() if IsInInstance then return IsInInstance() end end)
	if (ok and inside and kind == "raid") or (IsInRaid and IsInRaid()) then return "raid" end
	-- (two of you out questing press what you press alone)
	if (ok and inside and kind == "party") or (IsInGroup and IsInGroup() and (GetNumGroupMembers and GetNumGroupMembers() or 1) >= 3) then return "dungeon" end
	return ns.PlayerLevel() >= 60 and "raid" or "solo"
end

local function PressCards(lines, extra)
	local cards = {}
	for _, g in ipairs(lines) do cards[#cards + 1] = { title = g[1], body = g[3], chips = PressChips(g[2]), accent = g.accent and K[g.accent] or K.bronze } end
	if extra then cards[#cards + 1] = extra end
	K.Grid(cards, 2)
end

-- Opens the page on one of the three: "solo", "dungeon" or "raid" (with a raid build's spec, or a role).
function J.Press(what, which)
	mode, asRole, asSpec = what, what == "dungeon" and which or nil, what == "raid" and which or nil
	J.Open("class")
	J.ScrollTo(0)
end

local function Press()
	local class = select(2, UnitClass("player")) or ""
	local solo, builds, jobs = ns.Fights.Guide(), ns.RaidBuilds and ns.RaidBuilds[class], ns.GroupGuide and ns.GroupGuide[class]
	local own = ns.Talents.RaidBuild()
	local now = mode or Doing()
	if not mode and now == "solo" and not solo and own and own.role ~= "damage" then now = "dungeon" end -- a healer or a tank levels in groups
	if now == "raid" and not builds or now == "dungeon" and not jobs then now = "solo" end
	local function Chip(key, label, tip) return { label = label, on = now == key, tip = tip, fn = function() mode, asRole, asSpec = key, nil, nil J.Render() end } end
	local source
	local build
	if now == "raid" then
		for _, b in ipairs(builds) do if b.spec == asSpec then build = b end end
		build = build or own
		source = build and build.source
	elseif now == "solo" then source = solo and solo.source end
	K.Header("What to press", source)
	K.Switches({ Chip("solo", "On your own"), Chip("dungeon", "In a dungeon", "Your job in a group of five, at any level."), Chip("raid", "On a raid boss", "For the raid build of your spec.") })
	if now == "dungeon" then
		local role = asRole or J.Role()
		if not jobs[role] then role = "damage" end
		local chips = {}
		for _, r in ipairs(ROLES) do if jobs[r[1]] then chips[#chips + 1] = { label = r[2], on = r[1] == role, fn = function() mode, asRole = "dungeon", r[1] J.Render() end } end end
		if #chips > 1 then K.Switches(chips) end
		PressCards(jobs[role])
	elseif now == "raid" then
		local chips = {}
		for _, b in ipairs(builds) do chips[#chips + 1] = { label = b.name or b.spec, on = b == build, fn = function() mode, asSpec = "raid", b.spec J.Render() end } end
		K.Switches(chips)
		if build then
			local hit = J.HitLine and J.HitLine(build)
			PressCards(build.play, { title = "On your gear and in your bags", accent = K.bronze,
				body = (hit and (hit .. " ") or "Healers don't need hit: spell power, crit and mana back. ") .. (build.flask and ("Take a Flask of " .. (build.flask == "Titans" and "the Titans" or build.flask) .. ".") or "") })
		else
			K.Quiet("Pick the build you raid with.")
		end
	elseif solo then
		PressCards(solo)
	elseif own and own.role ~= "damage" then
		K.Quiet((own.name or own.spec) .. " is made for groups, and there's no guide yet for playing it alone. \"In a dungeon\" is the one for you.")
	elseif own then
		K.Quiet("There's no guide yet for leveling alone as " .. (own.name or own.spec) .. ". This is how it plays on anything that lives a while.")
		PressCards(own.play)
	else
		K.Quiet("Spend a few talent points and this shows how your spec plays.")
	end
end

J.Pages.class = function()
	local class = select(2, UnitClass("player"))
	Press()
	if ns.Warlock and ns.Warlock.Is() then
		local shards = ns.Warlock.Shards() or 0
		local hs, ss = ns.Warlock.Healthstone(), ns.Warlock.Soulstone()
		K.Header("Your stones")
		K.Card({ icon = Icon("INV_Misc_Gem_Amethyst_02"), title = "Soul Shards", badge = tostring(shards), badgeColor = shards == 0 and K.red or K.body,
			body = (ns.Warlock.DemonLine() or "") .. ((ns.Warlock.GrimoireLine() and ("\n" .. ns.Warlock.GrimoireLine())) or ""),
			chips = {
				{ icon = Icon("INV_Misc_Gem_Amethyst_02"), count = tostring(shards), short = shards == 0, tip = { "Soul Shards", "From Drain Soul on a kill that gives XP." } },
				{ icon = Icon("INV_Stone_04"), count = hs and "1" or "0", short = not hs, tip = { "Healthstone", hs and "In your bags." or "Make one: it's a free heal in a pinch." } },
				{ icon = Icon("Spell_Shadow_SoulGem"), count = ss and "1" or "0", short = not ss, tip = { "Soulstone", ss and "In your bags." or "Make one and use it on yourself before a risky pull." } },
			} })
	elseif class == "HUNTER" then
		local ammo = ns.Helpers.AmmoCount() or 0
		local fights = ns.Upkeep.FightsLeft()
		K.Header("Ammo")
		K.Card({ icon = J.KINDS.ammo[1], small = true, title = U.Commas(ammo) .. " left", badge = fights and ("about " .. fights .. " fights") or nil, badgeColor = K.body,
			body = (ns.Upkeep.MismatchLine() or "Marching Orders tops you up to about 1,000 at ammo vendors."),
			progress = { value = math.min(ammo, 2000), max = 2000, color = ammo < 400 and K.red or K.green } })
	end
	ns.Safe(J.NextWeapon)
	local quests = ns.ClassQuests.Cards()
	if #quests > 0 then
		K.Header("From a quest, not your trainer")
		K.Grid(quests, 2)
	end
	if ns.PlayerLevel() >= 15 and ns.Ready then
		K.Header("Before you go in")
		K.Card(ns.Ready.Card())
	end
	local list = ns.Macros.ForPlayer()
	if list and #list > 0 then
		local on = ns.Macros.OnBars() or {}
		local missing = 0
		for _, m in ipairs(list) do if not on[m.name] then missing = missing + 1 end end
		K.Header("Your MO macros", missing > 0 and (missing .. " not on your bars yet") or "all on your bars")
		K.Card({ icon = Icon("INV_Misc_Note_02"), small = true, title = "Drag one onto a bar, or place them all",
			body = "Marching Orders rewrites them as you learn spells, so they always use your best ranks.",
			buttons = {
				{ label = "Put them on my bars", fn = Cmd("macros bars"), tip = "Fills empty slots only. Nothing you placed moves." },
				{ label = "Update macros", fn = Cmd("macros"), tip = "Makes any that are missing and refreshes the rest." },
			} })
		local cards = {}
		for _, m in ipairs(list) do
			local icon
			if GetMacroInfo then
				local ok, _, tex = pcall(GetMacroInfo, m.name)
				icon = ok and tex or nil
			end
			cards[#cards + 1] = { icon = icon or Icon("INV_Misc_QuestionMark"), small = true, title = m.name,
				badge = on[m.name] and "on your bars" or "not placed", badgeColor = on[m.name] and K.green or K.dim, body = m.about,
				tooltip = "Drag this card onto an action bar.",
				onDrag = function()
					if InCombatLockdown and InCombatLockdown() then return end
					if PickupMacro then PickupMacro(m.name) end
				end }
		end
		K.Grid(cards, 2)
	end
end

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------
local function MakeSetting(owner)
	local r = CreateFrame("Button", nil, owner)
	r:SetHeight(40)
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.10 }, { 1, 0.8, 0.4, 0 })
	r.box = T.Create("CheckButton", nil, r, "UICheckButtonTemplate")
	r.box:SetSize(26, 26)
	r.box:SetPoint("LEFT", 6, 0)
	r.box:EnableMouse(false) -- the whole row is the button
	r.name = T.Text(r, "GameFontHighlight")
	r.name:SetPoint("TOPLEFT", 40, -5)
	r.name:SetPoint("RIGHT", r, "RIGHT", -6, 0)
	r.name:SetWordWrap(false)
	r.about = T.Text(r, "GameFontHighlightSmall")
	r.about:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
	r.about:SetPoint("RIGHT", r, "RIGHT", -6, 0)
	r.about:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	r.about:SetWordWrap(false)
	r:SetScript("OnClick", ns.Protect(function(self)
		self.opt.set(not self.opt.get())
		K.Sound(self.opt.get() and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		J.Render()
	end))
	r:SetScript("OnEnter", ns.Protect(function(self) if self.opt.tip then K.Tip(self, self.opt.name, self.opt.tip) end end))
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return r
end

local function Settings(list)
	local colW = (K.Page.width - 16) / 2
	for i, opt in ipairs(list) do
		local r = K.Take("setting", MakeSetting)
		r.opt = opt
		r:SetWidth(colW - 4)
		r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", 8 + ((i - 1) % 2) * colW, K.Page.y - math.floor((i - 1) / 2) * 42)
		r.name:SetText(opt.name)
		r.about:SetText(opt.about or "")
		local on = opt.get() and true or false
		if r.box.SetChecked then r.box:SetChecked(on) end
		local c = on and K.body or K.dim
		r.name:SetTextColor(c[1], c[2], c[3])
	end
	K.Page.y = K.Page.y - math.ceil(#list / 2) * 42 - 4
	K.Note({ settings = #list })
end

local function MakeSlide(owner)
	local r = CreateFrame("Frame", nil, owner)
	r:SetHeight(28)
	r.name = T.Text(r, "GameFontHighlight")
	r.name:SetPoint("LEFT", 12, 0)
	r.plus = T.Button(r, "+", 26, nil, nil, true)
	r.plus:SetPoint("RIGHT", -8, 0)
	r.value = T.Text(r, "GameFontNormal")
	r.value:SetJustifyH("CENTER")
	r.value:SetWidth(130)
	r.value:SetPoint("RIGHT", r.plus, "LEFT", -2, 0)
	r.minus = T.Button(r, "-", 26, nil, nil, true)
	r.minus:SetPoint("RIGHT", r.value, "LEFT", -2, 0)
	return r
end

-- { name, get, set, min, max, step, text = function(v) }
local function Steppers(list)
	local colW = (K.Page.width - 16) / 2
	for i, o in ipairs(list) do
		local r = K.Take("stepper", MakeSlide)
		r:SetWidth(colW - 8)
		r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", 8 + ((i - 1) % 2) * colW, K.Page.y - math.floor((i - 1) / 2) * 32)
		r.name:SetText(o.name)
		r.value:SetText(o.text(o.get()))
		local function Step(d)
			return function()
				local v = math.floor((o.get() + d * o.step) / o.step + 0.5) * o.step
				o.set(math.max(o.min, math.min(o.max, v)))
				K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
				J.Render()
			end
		end
		r.minus:SetScript("OnClick", Step(-1))
		r.plus:SetScript("OnClick", Step(1))
	end
	K.Page.y = K.Page.y - math.ceil(#list / 2) * 32 - 6
	K.Note({ steppers = #list })
end

local function Percent(v) return math.floor(v * 100 + 0.5) .. "%" end

J.Pages.settings = function()
	local o = ns.db.options
	local function Opt(key, name, about, tip, after)
		return { name = name, about = about, tip = tip or about, get = function() return o[key] end, set = function(v)
			o[key] = v
			if after then after(v) end
		end }
	end
	local hunter = select(2, UnitClass("player")) == "HUNTER"
	local helper = ns.HelperMode and ns.HelperMode()

	K.Header("On your screen")
	local screen = {
		{ name = "Companion bar", about = "What needs you, pet, ammo, talent point, time to level.", get = function() return o.bar end, set = function(v) ns.Bar.SetShown(v) end },
		Opt("barIcons", "Bar as icons", "Icons that glow when they need you. Off: one line of text.", nil, function() ns.Bar.Refresh() end),
		Opt("toasts", "Pop-up cards", "News slides in as a card you can click."),
		Opt("toastSound", "Sound with pop-up cards", "A soft chime when a card slides in."),
		Opt("levelCard", "Level-up card", "New spells, what to train first, your talent point."),
		{ name = "Minimap button", about = "Click: this window. Right-click: the menu.", get = function() return not (ns.db.minimap and ns.db.minimap.hide) end,
			set = function(v) ns.MinimapButton.SetShown(v) end },
		{ name = "Waypoint arrow", about = "Points at the spot you asked for.", get = function() return o.arrow end, set = function(v) ns.Arrow.SetShown(v) end },
		Opt("mapPin", "Map pin", "The game's own gold pin on the arrow's target, too.", "Also marks the arrow's target with the game's own gold pin. It sits on top of the spot; Marching Orders' badge is there without it.", function() ns.Waypoint.UpdateMapPin() end),
		Opt("locked", "Lock windows", "Stops the bar, quest box and arrow from being dragged."),
		Opt("chatReports", "Reports in chat", "Off: they open in this window instead."),
	}
	Settings(screen)

	K.Header("What it watches for you")
	local watch = {
		Opt("deathSense", "Death sense", "Warns near spots that killed you, and before a bad pull.", "Remembers where you died and warns you before you walk back in. "
			.. "Also warns when you target something too strong, or pull while hurt, out of mana, or with an unhappy pet."),
		Opt("fights", "Fight coach", "Saves a small summary of each fight for the Combat page.", "After each fight, keeps what did your damage and what hurt you. "
			.. "It's a few numbers per fight, saved on this PC with your character."),
		Opt("scout", "Worth a stop", "A pop-up when a flight path you don't have is close.", "Also your trainer when spells are waiting, a trainer for your next profession rank, and for a hunter a pet worth taming. "
			.. "One card at a time, each thing once a session. Click the card for the arrow."),
		Opt("trainerReminder", "Trainer reminders", "New spells, class quests, profession ranks."),
		Opt("talentHints", "Talent point hints", "Where each point goes, from your plan."),
		Opt("profTips", "Profession tips", "The recipe to make, and beasts too high to skin."),
		Opt("gearTips", "Better gear", "Quest rewards and drops that beat what you wear."),
		Opt("gearHover", "Better or worse, on hover", "Point at any gear: against what you wear.", "And for the greens in your bags: wear, keep, auction, disenchant or vendor."),
		Opt("packTips", "Before you leave town", "Bandages, food and potions your bags can make."),
		Opt("upkeep", "Upkeep checks", "Quest log, bags, missing buffs, ammo that doesn't fit."),
		Opt("sellJunk", "Sell junk at vendors", "Sells gray items when you talk to a vendor."),
		Opt("autoRepair", "Repair at vendors", "Repairs your gear when the vendor can."),
	}
	if hunter then
		watch[#watch + 1] = Opt("buyAmmo", "Restock ammo", "Tops you up to about 1,000 at ammo vendors.", "Buys the best ammo you can use, never for more than 30% of your money.")
		watch[#watch + 1] = Opt("supplyWarn", "Ammo and pet food warnings", "When you leave town low, or your pet is unhappy.")
	end
	if ns.Tour.Tester() then
		watch[#watch + 1] = Opt("fieldPictures", "Pictures while you play", "For Claude's review: a few after each update.")
	end
	Settings(watch)

	K.Header("The guide", helper and not ns.Loop.On() and "resting while RestedXP guides you" or nil)
	local guide = {
		Opt("autoQuest", "Accept and hand in quests", "The ones on your loop. Hold Shift at an NPC to do it by hand."),
		Opt("useFlights", "Use flight paths", "When flying is clearly faster."),
		Opt("lure", "Past herbs and ore", "Of two ways as long, the one with something to gather.", "Only when you know Herbalism or Mining, only what you can take, and never more than a twentieth longer.", function() ns.Ways.Lure() end),
		Opt("autoFly", "Fly for me", "Takes the flight the arrow sent you to. Shift: you pick.", "At the flight master the arrow points to, Marching Orders takes the flight by itself, if you have that path and the money for it. Hold Shift while you talk to him to pick one yourself. Time left and what comes next are where the arrow was."),
		Opt("skipTalk", "Skip the small talk", "Straight to the wares, the training or the flights.", "A vendor, trainer, banker or flight master with nothing else to say opens right away. Never one with a quest for you. Hold Shift to talk to them."),
		Opt("ways", "Show me the way", "Around a cliff, not into it.", "The arrow holds the next big turn until you're there. Off: it always points straight at the target.", function()
			ns.Ways.Forget()
			ns.Ways.Prepare()
			ns.Loop.Make(nil, "hold")
		end),
		Opt("together", "Quest with friends", "One loop for all of you who have the addon.", "In a party, everybody's addon tells the others what's in the quest log, so one plan suits all of you. "
			.. "Nothing about your quests is sent before you click. Off: yours says nothing at all.", function() ns.Party.Toggle() end),
		Opt("errands", "Town stops", "Trainer, repairs, a better weapon: when it's on your way.", nil, function() ns.Loop.Make(nil, "hold") end),
		Opt("road", "Main road (trial)", "A fixed way from 1 to 60 for your starting zone.", "Worked out ahead of time, so the next hour doesn't change unless something happened. Your own quests, trainer and gear are worked in, "
			.. "and where the road has nothing for you the planner plans as before. Only where a road has been made for your starting zone.", function() ns.Loop.Make(nil, "hold") end),
		Opt("shopping", "Buy quest items", "When the auction house beats the grind. Needs Auctionator.", nil, function() ns.Loop.Make(nil, "hold") end),
		Opt("mapMarkers", "Stops on the map", "Your next stops, numbered, on the map and minimap.", nil, function() ns.Markers.Refresh() end),
		Opt("spots", "Dots for what you're after", "Every known place on the map and minimap.", "Red for mobs, green for things on the ground, faded where you've just been. They go with the stops on the map."),
		Opt("targets", "Target buttons", "Next to the quest box: click one to target who you need.", "One for everybody your stop needs, mobs and people. A key for the first one: Options, Keybindings, Marching Orders.", function() ns.Tracker.Update() end),
		Opt("mark", "Mark the target", "The click puts a skull or a star over its head.", "Your group sees the marks too. Not in dungeons and raids, where a skull means something else.", function()
			ns.Tracker.Update()
			ns.Macros.RefreshStep()
		end),
		Opt("fadeInCombat", "Fade the quest box in fights", "It stays where it is, a little see-through."),
	}
	if ns.Route.Steps() then -- these belong to a fixed list of steps, and only somebody who loaded one has it
		local function Again() ns.Route.Evaluate() ns:Fire("MarchingOrders_StepChanged") end
		guide[#guide + 1] = Opt("smart", "Smart mode", "Picks the best next step from where you stand.", nil, function() ns:Fire("MarchingOrders_StepChanged") end)
		guide[#guide + 1] = Opt("skipGray", "Skip quests too low for you", "Unless a later quest needs them.", nil, Again)
		guide[#guide + 1] = Opt("skipGroupQuests", "Skip group quests when solo", "They come back when you're in a group.", nil, Again)
		guide[#guide + 1] = Opt("helperMode", "Step back for RestedXP", "Hides your list of steps while RestedXP runs.", nil, function() ns.Compat.ApplyHelperMode(true) end)
	end
	if ns.Tour.Tester() then
		guide[#guide + 1] = { name = "Record my play", about = "Quests, places and where you run. Stays on this PC.", get = function() return ns.Recorder.IsActive() end, set = function(v) ns.Recorder.SetActive(v) end }
	end
	Settings(guide)

	K.Header("Sizes")
	local sizes = {
		{ name = "This window", get = function() return o.journalScale or 1 end, set = J.SetScale, min = 0.7, max = 1.5, step = 0.05, text = Percent },
		{ name = "Bar, quest box, arrow", get = function() return o.scale or 1 end, set = function(v)
			o.scale = v
			ns.StepBox.ApplyLook()
			ns.Tracker.ApplyLook()
			ns.Arrow.ApplyLook()
			ns.Bar.Refresh()
		end, min = 0.6, max = 1.6, step = 0.1, text = Percent },
		{ name = "Background", get = function() return o.opacity or 0.9 end, set = function(v)
			o.opacity = v
			ns.StepBox.ApplyLook()
			ns.Tracker.ApplyLook()
			ns.Bar.Refresh()
		end, min = 0.2, max = 1, step = 0.1, text = Percent },
	}
	local plans = ns.Talents.Plans()
	if #plans > 1 then
		sizes[#sizes + 1] = { name = "Talent plan", min = 0, max = #plans, step = 1,
			get = function() for i, p in ipairs(plans) do if ns.char.spec == p.spec then return i end end return 0 end,
			set = function(v) ns.char.spec = v > 0 and plans[v].spec or nil end,
			text = function(v) return v == 0 and "Auto" or plans[v].spec end }
	end
	Steppers(sizes)

	local tester = ns.Tour.Tester()
	local buttons = {
		{ label = "Move the pop-up cards", fn = function() ns.Toast.Sample() end, tip = "Shows a sample card: drag it where you want them." },
		{ label = "Reset positions", fn = Cmd("reset"), tip = "Every window back to its default spot." },
		{ label = "Report a problem", fn = function() ns.Export.Report() end, tip = "A short text to copy: your version, class, points and what went wrong. No names in it, and it goes nowhere by itself." },
	}
	if tester then table.insert(buttons, 1, { label = "Take pictures for Claude", fn = function() ns.Tour.Start() end }) end
	K.Card({ icon = Icon("INV_Misc_Spyglass_03"), title = tester and "Help Claude see it" or "Where things sit", accent = K.gold,
		body = tester and "Opens every page and pop-up once and takes a screenshot of each: hands off for about a minute. One more click saves it, then ask Claude for a review."
			or "Drag any window where you want it. Lost one? Reset positions brings them all back.", buttons = buttons })
	K.Quiet("Marching Orders " .. ns.version .. ". Everything it saves stays on this PC.")
end
