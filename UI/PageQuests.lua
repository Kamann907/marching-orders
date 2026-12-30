-- Marching Orders Journal: Quests, the planner's page. The recommended zone with a
-- Start button, the loop through it stop by stop next to a map with the way drawn in, other ways to play and zones of
-- your own behind "Switch it up", and the road to 60. Core/Loop.lua does the thinking.
local _, ns = ...
local U, K, J = ns.Util, ns.Kit, ns.Journal
local Icon, Num = K.Path, K.Num

local LIST_W = 286
local MOST = 9 -- stops listed at a time
local picked, from = nil, 1 -- the stop picked on the left, and the first one listed

local GET, HAND = "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\GossipFrame\\ActiveQuestIcon"

local function Plural(n, word) return string.format("%d %s%s", n, word, n == 1 and "" or "s") end

-- The way from stop to stop on one map: around the hills, not through them (Core/Ways.lua). A flight or a boat leaves a gap.
local function Way(path, hubs, mapID)
	for i, h in ipairs(hubs) do
		local a, fade = i > 1 and hubs[i - 1].at or nil, math.max(0.45, 0.95 - (i - 2) * 0.06)
		if a and not h.leg and (a.m == mapID or h.at.m == mapID) then
			local line = ns.Ways and ns.Ways.Path(a, h.at) or a.m == mapID and h.at.m == mapID and { false }
			local gap = true
			for k = 1, line and #line or 0, 2 do
				local x, y
				if line[1] then x, y = ns.WorldToMap(mapID, a.c, line[k], line[k + 1]) end
				if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
					path[#path + 1] = { x = x, y = y, gap = gap, fade = fade }
					gap = false
				else gap = true end
			end
			if line and not line[1] then -- no walking map: a straight line from pin to pin
				path[#path + 1] = { x = a.mx, y = a.my, gap = true }
				path[#path + 1] = { x = h.at.mx, y = h.at.my, fade = fade }
			end
		end
	end
end

local function HubIcon(h)
	local s = h.acts[1]
	if s.kind == "get" then return GET elseif s.kind == "hand" then return HAND elseif s.kind == "run" then return Icon("INV_Misc_Key_03") end
	if s.kind == "town" then return s.work.errand.icon elseif s.kind == "buy" then return Icon("INV_Misc_Coin_02") end
	local k = s.part and s.part.kind
	if k == "i" then return Icon("INV_Misc_Bag_10") elseif k == "o" then return Icon("INV_Misc_Bag_CenarionHerbBag") elseif k == "v" then return Icon("INV_Misc_Coin_02") end
	if k == "e" or not s.part then return Icon("INV_Misc_Map_01") end
	return Icon("Ability_DualWield")
end
J.HubIcon = HubIcon

local function Rate(p) return U.FormatNumber(math.floor(p.rate + 0.5)) .. " XP an hour" end

-- "Hearth to Theramore, then 12 min" style line for getting to a plan's first stop.
local function WayThere(p)
	local mins = math.max(1, math.floor((p.travel or 0) * (p.slack or 1) / 60 + 0.5))
	local leg = ns.Loop.LegLine(p.leg)
	local first = p.stops and p.stops[1]
	local other = first and first.at and first.at.m and first.at.m ~= p.zone and first.at.m -- (on the way there: something worth it in another zone)
	if (p.travel or 0) < 90 and not leg then return "starts right here" end
	return (other and "starts in " .. ns.MapName(other) .. ": " or "") .. (leg and (leg:sub(1, 1):lower() .. leg:sub(2) .. ", ") or "") .. "about " .. mins .. " min away"
end

local function Group(p)
	if (p.group or 1) < 2 then return nil end
	if p.team then return "Everything here is per person: what one of you holds the others can get, and each of you hands in your own." end
	return string.format("Planned for your group of %d: shared kills count for all of you, item quests take longer, and elites you can handle together are in.", p.group)
end

-- The others in your party: one list for all of you, how far everybody is, and what they could get from you.
local function Mate(m)
	local bits = { string.format("%s, level %d", ns.Party.Color(m), m.level or 0) }
	local _, yards = ns.Party.Near(m)
	if not m.online then bits[#bits + 1] = "offline"
	elseif yards and yards > 60 then bits[#bits + 1] = U.FormatDistance(yards) .. " away" end
	if m.online and m.has and m.now and ns.Party.In(m) then bits[#bits + 1] = "going for " .. m.now end
	return table.concat(bits, ", ")
end
local function Together()
	local mates = ns.Party.Mates()
	if #mates == 0 or ns.db.options.together == false then return end
	local shared, host = ns.Party.Partners(), ns.Party.Follows()
	local offers = ns.Party.ToShare(true)
	local lines, buttons = {}, {}
	for _, m in ipairs(mates) do lines[#lines + 1] = Mate(m) end
	local title, accent
	if #shared > 0 then
		title, accent = "One loop for you and " .. ns.Party.Names(shared), K.green
		lines[#lines + 1] = "|cffa89a86" .. (host and host.name .. "'s Marching Orders plans it. Picking a zone here makes yours the one that plans." or "Yours plans it.")
			.. " Quests that help more of you come first, and the arrow waits for whoever is close by and not done yet.|r"
		buttons[1] = { label = "Go my own way", fn = ns.Party.Leave, tip = "Back to a loop for you alone. The others keep theirs." }
	else
		local able, asked, old = {}, nil, nil
		for _, m in ipairs(mates) do
			if m.has and m.same then able[#able + 1] = m asked = asked or m.join and m elseif m.has then old = old or m end
		end
		if asked then title, accent = asked.name .. " wants to quest together", K.gold
		elseif #able > 0 then title, accent = ns.Party.Names(able) .. (#able == 1 and " has" or " have") .. " Marching Orders too", K.gold
		else title = "In your party: " .. ns.Party.Names(mates) end
		if #able > 0 then
			lines[#lines + 1] = "|cffa89a86" .. (ns.Party.Joined() and "Waiting for a yes." or "One loop for all of you: quests that help more of you come first, and the arrow waits for whoever isn't done yet.") .. "|r"
			if not ns.Party.Joined() then buttons[1] = { label = asked and "Go along" or "Quest together", fn = ns.Party.Join } end
		elseif old then
			lines[#lines + 1] = "|cffa89a86" .. string.format("%s has another version of Marching Orders (%s, yours is %s). With the same one on both sides you can follow one loop.", old.name, old.has, ns.version) .. "|r"
		else
			lines[#lines + 1] = "|cffa89a86Without Marching Orders on their side you still see how far they are with the quests you both have, in the box on your screen.|r"
		end
	end
	if #offers > 0 then
		local names, seen = {}, {}
		for _, e in ipairs(offers) do if not seen[e.id] then seen[e.id] = true names[#names + 1] = e.q.name end end
		lines[#lines + 1] = "|cffffd100They could get from you:|r " .. table.concat(names, ", ", 1, math.min(4, #names)) .. (#names > 4 and string.format(" and %d more", #names - 4) or "") .. "."
		buttons[#buttons + 1] = { label = #names == 1 and "Share it" or "Share them", fn = function() ns.Party.Share(offers[1].id, true) end, tip = "From your quest log to theirs, one after the other. They say yes to each. Stand close together." }
	end
	K.Card({ icon = #mates == 1 and ns.Party.Icon(mates[1]) or Icon("INV_Misc_GroupLooking"), title = title, body = table.concat(lines, "\n"), accent = accent, buttons = buttons })
end

-- Too much for one, worth it for a few (Core/Quick.lua).
local function BetterTogether()
	local list = ns.Quick.List()
	if #list == 0 then return end
	K.Header("Better with company", "elites, left out of your loop")
	local cards = {}
	for i = 1, math.min(2, #list) do
		local e = list[i]
		local need = e.people - ns.Loop.Group()
		local near = ""
		if #e.near == 1 then near = " " .. e.near[1].name .. " is right there too."
		elseif #e.near > 1 then near = string.format(" %d of your other quests are right there too.", #e.near) end
		cards[i] = { icon = Icon("INV_Misc_GroupNeedMore"), small = true, title = e.q.name, badge = string.format("%d more", need), badgeColor = K.gold,
			body = string.format("%sLevel %d, %s. |cffffffff%s XP|r in about %d minutes for %d of you.%s%s", e.mob and e.mob .. ". " or "", e.q.level, ns.MapName(e.spot.m), U.Commas(e.xp), e.minutes, e.people, near,
				e.held and "" or " Not in your log yet."),
			buttons = { { label = "Show me", fn = function()
				local at = e.held and e.spot or e.q.giver or e.spot
				J.PointAt(at.m, at.x, at.y, e.held and (e.mob or e.q.name) or e.q.giver and e.q.giver.name or e.q.name, e.held and 40 or nil)
			end, tip = "The arrow goes there now." }, { label = "Ask in chat", fn = function() ns.Quick.Ask(e) end, tip = "Types this into your chat line, you press Enter:\n" .. ns.Quick.Message(e) } } }
	end
	K.Grid(cards, 2)
end

local open -- "Switch it up" is folded out

local function PlanCard(p, on, looking)
	local lines = {}
	local a = on and ns.Loop.Ahead(p) or { quests = p.quests, xp = p.xp, kills = p.kills, seconds = p.seconds } -- running: what's left of it
	lines[1] = string.format("|cffffffff%s%s|r in about |cffffffff%s|r: %s XP from quests and %s from kills%s.", Plural(a.quests, "quest"), on and " to go" or "", U.FormatDuration(a.seconds),
		U.Commas(a.xp), U.Commas(a.kills), (Num(GetXPExhaustion and GetXPExhaustion()) or 0) > 2000 and " (your rested XP doubles them)" or "")
	local way = WayThere(p)
	lines[2] = way:gsub("^%l", string.upper) .. "."
	if looking and not on then lines[2] = "|cffa89a86Looking again from where you are now...|r" end
	local town, seen = {}, {}
	for _, s in ipairs(p.stops) do
		local key = s.kind == "town" and s.work.errand.key or s.kind == "buy" and "buy"
		if key and not seen[key] then
			seen[key] = true
			town[#town + 1] = s.kind == "buy" and "shop for quests" or (s.work.errand.title:gsub("^%u", string.lower))
		end
	end
	if #town > 0 then lines[2] = lines[2] .. " |cff8fc7ffOn the way:|r " .. table.concat(town, ", ") .. "." end
	lines[#lines + 1] = Group(p)
	local now, usual = ns.Loop.Score(2700)
	if now then
		local better = usual and usual > 0 and (now / usual - 1) * 100
		lines[#lines + 1] = string.format("|cffffd100Your last hour:|r %s XP an hour%s.", U.Commas(math.floor(now)),
			better and string.format(", your last levels made %s (%s%d%%)", U.Commas(math.floor(usual)), better >= 0 and "|cff66dd66+" or "|cffff8a73", better) .. "|r" or "")
	end
	local level, need = ns.PlayerLevel(), Num(UnitXPMax("player"))
	local gain = need and need > 0 and ((Num(UnitXP("player")) or 0) + a.xp + a.kills) / need or nil
	local goal = p.goal and ns.Goals.ByKey(p.goal)
	local title = goal and ("Going for: " .. goal.name) or p.fixed and ("Your pick: " .. ns.MapName(p.zone)) or ("Recommended: " .. ns.Loop.Where(p))
	local buttons = { { label = open and "Fold in" or "Switch it up", fn = function() open = not open J.Render() end, tip = "Another way to play, or a zone of your own." } }
	if on and ns.Gold.On() then
		buttons[2] = { label = "Back to questing", fn = function() ns.Gold.Stop() end, tip = ("Ends the " .. (ns.Climb.On() or "Gold"):lower() .. " run.") .. " The arrow goes back to the stop you left." }
	elseif on then
		local first = p.stops[1]
		buttons[2] = first and first.kind == "town" and { label = "Not now", fn = ns.Loop.Skip, tip = "Leaves this stop out for today." } or { label = first and first.kind == "buy" and "Skip the shopping" or "Skip this quest", fn = ns.Loop.Skip, tip = "Leaves the quest you're on out. It comes back in two levels, or when you ask for it at the bottom of this page." }
		buttons[3] = { label = "Stop", fn = ns.Loop.Stop }
	else
		buttons[2] = { label = "Start", fn = function() ns.Loop.Start() end, tip = "The arrow takes you from stop to stop and moves on by itself. Log out whenever you like: you'll be on the same stop when you're back." }
	end
	return { icon = goal and Icon(goal.icon) or Icon("INV_Misc_Map_01"), title = title, badge = "about " .. Rate(p), badgeColor = K.gold,
		body = table.concat(lines, "\n"), accent = on and K.green or K.gold,
		progress = gain and level < 60 and { value = math.min(1, gain), max = 1, color = K.xp, text = gain >= 1 and "Level " .. (level + 1) .. " and more" or string.format("Takes you to %d%% of level %d", math.floor(gain * 100), level) } or nil,
		buttons = buttons }
end

-- Nobody wants questions before they play: the recommended zone and the fastest way are already picked.
-- This is for when you want something else.
local function Switches(p)
	K.Header("How do you want to play?")
	local cards = {}
	local style = ns.Loop.Style().key
	local art = { fast = "Ability_Rogue_Sprint", dungeons = "INV_Misc_Key_03", all = "INV_Misc_Book_09" }
	for _, s in ipairs(ns.Loop.STYLES) do
		local on = s.key == style
		cards[#cards + 1] = { icon = Icon(art[s.key]), small = true, title = s.name, body = s.about, accent = on and K.green or nil, badge = on and "on" or nil, badgeColor = K.green,
			onClick = function() picked, from = nil, 1 ns.Loop.SetStyle(s.key) end }
	end
	cards[#cards + 1] = { icon = Icon("INV_Misc_Coin_01"), small = true, title = "Make gold", body = "Farm the best spot for your level, with a live count. Your quests wait right where you left them.",
		accent = ns.Gold.On() and not ns.Climb.On() and K.green or nil, badge = ns.Gold.On() and not ns.Climb.On() and "on" or nil, badgeColor = K.green, onClick = function() J.Open("gold") end }
	K.Grid(cards, 2)
	K.Header("Where?", "XP an hour, trip included")
	local chosen = ns.Loop.ZonePick()
	local list = { { label = "Recommended", icon = "Interface\\COMMON\\FavoritesIcon", on = not chosen and not ns.Loop.GoalPick(), fn = function() picked, from = nil, 1 ns.Loop.Choose(nil) end,
		tip = "The zone that pays best for you right now. Moves you on by itself." } }
	local shown = {}
	local function Add(zone, rate, n)
		if shown[zone] or ns.MapName(zone) == "Unknown" then return end
		shown[zone] = true
		list[#list + 1] = { label = ns.MapName(zone) .. (rate and ("  |cffffd100" .. U.FormatNumber(math.floor(rate + 0.5)) .. "|r") or ""), on = chosen == zone,
			fn = function() picked, from = nil, 1 ns.Loop.Choose(zone) end, tip = (n and (Plural(n, "quest") .. " for you. ") or "") .. "Stays on this zone until it's done." }
	end
	if p then
		if not p.goal then Add(p.zone, p.rate, p.quests) end
		for _, o in ipairs(p.others or {}) do if o.rate >= 0.3 * p.rate then Add(o.zone, o.rate, o.quests) end end
		for _, z in ipairs(p.zones or {}) do if z.n >= 4 and #list < 12 then Add(z.zone, nil, z.n) end end
	end
	if chosen then Add(chosen) end
	K.Switches(list)
end

-- What to buy at the auction house, what for, and how to find it.
local function ShoppingLines(s)
	local names, count = {}, (C_Item and C_Item.GetItemCount) or GetItemCount
	for _, g in ipairs(s.goods or {}) do
		local ok, have = pcall(count or error, g.id)
		have = ok and Num(have) or 0
		if have < g.count then names[#names + 1] = (g.count > 1 and (g.count - have) .. " " or "") .. (ns.Shop.Name(g.id) or "?") end
	end
	local quests = {}
	for _, q in ipairs(s.work.runs or { s.q }) do quests[#quests + 1] = q.name end
	local shown = {}
	for i = 1, math.min(6, #names) do shown[i] = names[i] end
	return ":  |cffffffff" .. table.concat(shown, ", ") .. (#names > 6 and string.format(" and %d more", #names - 6) or "") .. "|r\n|cffa89a86For:|r " .. table.concat(quests, ", ")
		.. ".\n|cffa89a86MarchingOrders has Auctionator search for all of it when you open the auction house. What you buy is in the mailbox next door.|r"
end

local function Details(h, n)
	local lines = {}
	for _, s in ipairs(h.acts) do
		local text = ns.Loop.Describe(s)
		if s.kind == "do" then
			text = text .. "  |cffa89a86" .. s.q.name .. "|r"
		elseif s.kind == "run" then
			text = text .. "  |cffa89a86" .. Plural(#(s.work.runs or {}), "quest") .. " in one go|r"
		elseif s.kind == "town" then
			local e = s.work.errand
			text = (#h.acts > 1 and ("|cffffffff" .. e.title .. ".|r ") or "") .. (e.text and (e.text .. ".") or "") .. "  |cffa89a86" .. ns.Errands.Who(e, { name = s.at.who }) .. "|r" .. (e.note and ("\n|cffa89a86" .. e.note .. "|r") or "")
		elseif s.kind == "buy" then
			text = text .. ShoppingLines(s)
		else
			local w = s.work
			text = string.format("%s  |cffa89a86%s%s%s|r", text, s.kind == "hand" and not w.runs and ((s.q.guess and "about " or "") .. U.Commas(w.xp) .. " XP") or "level " .. s.q.level, s.q.elite and ", elite" or "",
				s.kind == "get" and w.opens and w.opens > 0 and (", opens " .. Plural(w.opens, "more quest")) or "")
		end
		lines[#lines + 1] = text
	end
	local leg = ns.Loop.LegLine(h.leg)
	if leg then table.insert(lines, 1, "|cff8fc7ff" .. leg .. " first.|r") end
	local told = {}
	for _, s in ipairs(h.acts) do
		local g = s.work and s.work.goal
		if g and not told[g.key] then
			told[g.key] = true
			lines[#lines + 1] = "|cff66dd66Goal: " .. g.name .. ".|r"
		end
		if s.kind == "run" and s.work.runs then
			local names = {}
			for _, q in ipairs(s.work.runs) do names[#names + 1] = q.name end
			lines[#lines + 1] = "|cffa89a86For:|r " .. table.concat(names, ", ") .. ". Find a group from here (Group Finder), you don't have to walk in alone."
		end
	end
	for _, s in ipairs(h.acts) do
		local up = s.kind ~= "run" and s.kind ~= "town" and s.kind ~= "buy" and not told[s.q.id] and ns.Gear.Quest(s.q.id)
		if up then
			told[s.q.id] = true
			lines[#lines + 1] = "|cff66dd66Pays an upgrade: " .. up.name .. ".|r |cffa89a86" .. ns.Gear.Line(up) .. "|r"
		end
	end
	local s = h.acts[1]
	return { icon = HubIcon(h), title = n .. ". " .. ns.Loop.HubTitle(h, true), badge = ns.MapName(h.at.m), body = table.concat(lines, "\n"),
		buttons = { { label = "Arrow here", fn = function() J.PointAt(h.at.m, h.at.mx, h.at.my, ns.Loop.HubTitle(h), s.kind == "do" and 40 or nil) end } } }
end

-- A stop that isn't for you: whose is it?
local function OnlyFor(h)
	local names, seen = {}, {}
	for _, s in ipairs(h.acts) do
		if not s.who or s.who[ns.Party.Me()] then return nil end
		for _, m in ipairs(ns.Party.Partners()) do if s.who[m.key] and not seen[m.key] then seen[m.key] = true names[#names + 1] = m end end
	end
	return #names > 0 and ns.Party.Names(names) or nil
end

local function LoopView()
	local hubs = ns.Loop.Hubs()
	if not picked or not hubs[picked] then picked = 1 end
	if from > #hubs then from = 1 end
	if picked < from or picked >= from + MOST then from = math.max(1, math.min(picked, #hubs - MOST + 1)) end
	K.Header(ns.Trip.On() and "Your town trip" or "The loop", Plural(#hubs, "stop"))
	local entries = {}
	for i = from, math.min(#hubs, from + MOST - 1) do
		local h = hubs[i]
		local sub = ns.Loop.LegLine(h.leg)
		if not sub then
			local what = h.acts[1].kind
			local parts = {}
			if h.town then
				for _, s in ipairs(h.acts) do parts[#parts + 1] = #h.acts == 1 and ns.Errands.Who(s.work.errand, { name = s.at.who }) or s.work.errand.title:lower() end
			elseif h.buy then
				parts[1] = Plural(#(h.acts[1].goods or {}), "thing") .. " for " .. Plural(#(h.acts[1].work.runs or { 1 }), "quest")
			elseif #h.acts > 1 then
				local get, hand = 0, 0
				for _, s in ipairs(h.acts) do if s.kind == "get" then get = get + 1 elseif s.kind == "hand" then hand = hand + 1 end end
				if hand > 0 then parts[#parts + 1] = "hand in " .. hand end
				if get > 0 then parts[#parts + 1] = "pick up " .. get end
				if #parts == 0 then parts[1] = Plural(#h.acts, "thing") .. " to do here" end
			else
				parts[1] = what == "do" and h.acts[1].q.name or (what == "get" and "pick up " or "hand in ") .. h.acts[1].q.name
			end
			sub = table.concat(parts, ", ")
		end
		local only = OnlyFor(h)
		if only then sub = "for " .. only .. ": " .. sub end
		entries[#entries + 1] = { icon = HubIcon(h), title = i .. ". " .. ns.Loop.HubTitle(h, true), sub = sub, color = h.leg and K.blue or K.dim, on = i == picked,
			fn = function() picked = i J.Render() end }
	end
	local top = K.Page.y
	local listH = K.List(entries, 8, top, LIST_W)
	if #hubs > MOST then
		local buttons = {}
		if from > 1 then buttons[#buttons + 1] = { label = "Earlier", fn = function() from = math.max(1, from - MOST) picked = from J.Render() end } end
		if from + MOST <= #hubs then buttons[#buttons + 1] = { label = string.format("Next %d", math.min(MOST, #hubs - from - MOST + 1)), fn = function() from = from + MOST picked = from J.Render() end } end
		listH = listH + 8 + K.ButtonsAt(buttons, 8, top - listH - 4, LIST_W)
	end
	local x = 8 + LIST_W + 8
	local w = K.Page.width - x - 8
	local mapID = hubs[picked].at.m
	local pins, path = {}, {}
	for i, h in ipairs(hubs) do
		if h.at.m == mapID then
			pins[#pins + 1] = { kind = "stop", num = i, on = i == picked, x = h.at.mx, y = h.at.my, label = i .. ". " .. ns.Loop.HubTitle(h), detail = ns.Loop.Describe(h.acts[1]),
				hint = "Click: what to do here", fn = function() picked = i J.Render() end }
		end
	end
	Way(path, hubs, mapID)
	local _, mapH = K.MapAt(mapID, pins, nil, path, x, top, w)
	local cardH = K.CardAt(Details(hubs[picked], picked), x, top - mapH - 7, w)
	K.Page.y = top - math.max(listH, mapH + 7 + cardH) - 8
end

-- Unfold "Switch it up" (the picture tour).
function J.SwitchItUp(v) open = v end

local function RoadTo60()
	if ns.PlayerLevel() >= 59 then return end
	local legs, working = ns.Loop.Road()
	K.Header("Your road to 60", legs and #legs > 0 and "zones in the order that pays best for you" or nil)
	if not legs then
		K.Quiet(working and "Working it out in the background, a little at a time. It takes a minute or two." or "Marching Orders works this out once per level, in the background.")
		if not working then ns.Loop.MakeRoad() end
		return
	end
	local rows, hours, xp, camps = {}, 0, 0, nil
	for _, leg in ipairs(legs) do
		hours, xp = hours + leg.seconds / 3600, xp + leg.xp
		camps = camps or leg.camp
		-- (a column has room for about 50 letters: "Venture Co. Strip Miners, 16 h..." -> "Strip Miners")
		local name, who = ns.MapName(leg.zone), leg.camp and U.Many(leg.camp)
		while who and #name + #who > 38 and who:find(" ") do who = who:gsub("^%S+%s+", "", 1) end
		rows[#rows + 1] = { string.format("|cffffd100%s|r   %s  |cffa89a86%s, %s|r", leg.from == leg.to and tostring(leg.from) or (leg.from .. "-" .. leg.to), name,
			who or Plural(leg.quests, "quest"), leg.seconds >= 5400 and string.format("%d hours", math.floor(leg.seconds / 3600 + 0.5)) or U.FormatDuration(leg.seconds)),
			Icon(leg.camp and "Ability_DualWield" or "INV_Misc_Map_01") }
	end
	K.Rows(rows, 2)
	local usual = ns.Loop.Usual()
	local slower = usual and xp / usual > hours * 1.08 and string.format(" At the pace of your last levels it would be about %d.", math.floor(xp / usual + 0.5)) or ""
	K.Quiet(string.format("About %d hours of play by this plan.%s%s It's planned again each level, so jumping around or skipping quests never breaks it.", math.floor(hours + 0.5), slower,
		camps and " Swords mean quests run thin there and clearing a camp pays more: a good time for dungeons too." or ""))
end

local WHY = {
	dungeon = "in a dungeon", nowhere = "no spot known yet", unknown = "a brand-new quest nobody has mapped yet",
	high = "too high for now", elite = "elite: bring a friend", water = "underwater: bring an Elixir of Water Breathing",
	skip = "not worth its time, say those who did it", danger = "too dangerous for now", died = "you died there twice: back at the next level", after = "other quests first",
}
-- Its zone when that's somewhere else, else why this loop does without it.
local function Waits(p, l)
	if l.why == "buy" then return "auction house, " .. ns.Shop.About(l.cost or 0) end
	if l.why == "room" then return string.format("needs %d free bag slots", (l.slots or 0) + 2) end
	if l.why == "skill" then return "needs " .. (ns.Quests.Lacks(l.q) or "a profession") .. ", and you don't have it" end
	if l.why ~= "later" then return WHY[l.why] or "not this time" end
	if l.zone ~= p.zone then return "waiting in " .. ns.MapName(l.zone) end
	if (l.sec or 0) >= 2400 then return string.format("rare drops: about %d hour%s of it", math.max(1, math.floor(l.sec / 3600 + 0.5)), l.sec >= 5400 and "s" or "") end
	return "pays less: next time around"
end
local function LeftOut(p)
	local rows = {}
	for _, l in ipairs(p.left or {}) do
		rows[#rows + 1] = { string.format("%s  |cffa89a86%s|r", l.q.name or "?", Waits(p, l)), l.why == "later" and Icon("INV_Misc_Note_01") or (l.why == "buy" or l.why == "room") and Icon("INV_Misc_Coin_02") or K.DOT }
	end
	if #rows == 0 then return end
	K.Header("In your log, not in this loop", Plural(#rows, "quest"))
	K.Rows(rows, 2)
end

local function SkippedOnes()
	local list = ns.Loop.Skipped()
	if #list == 0 then return end
	local names, gone, inLog = {}, 0, 0
	for _, e in ipairs(list) do
		names[#names + 1] = e.name
		if e.gone then gone = gone + 1 elseif e.id > 0 and ns.OnQuest(e.id) then inLog = inLog + 1 end
	end
	K.Header(gone == #list and "You dropped" or gone > 0 and "You skipped or dropped" or "You skipped", Plural(#list, "quest"))
	local stays = gone == #list and "They stay gone until you want them back." or "They come back by themselves two levels after you skipped them." .. (gone > 0 and " What you dropped from your log stays gone." or "")
	local buttons = { { label = "Bring them back", fn = function() ns.Loop.Unskip() end } }
	if inLog > 0 then buttons[2] = { label = "Clean up", fn = function() J.Open("cleanup") end, tip = Plural(inLog, "one") .. " of them still in your quest log." } end
	K.Card({ icon = Icon("Ability_Rogue_Sprint"), small = true, body = "|cffffffff" .. table.concat(names, ", ", 1, math.min(12, #names)) .. (#names > 12 and string.format(" and %d more", #names - 12) or "") .. ".|r\n" .. stays, buttons = buttons })
end

-- What you could drop (Core/Cleanup.lua).
local function CleanUp()
	local n, go = ns.Cleanup.Count(), ns.Cleanup.CanGo()
	if n > 0 and not go then ns.Cleanup.Look() end -- (in the background: the card says how many in a moment)
	if n < 6 and not (go and go > 0) then return end
	K.Card({ icon = Icon("INV_Misc_Note_01"), small = true, title = "Clean up your quest log", badge = string.format("%d of %d", n, ns.Cleanup.MAX), badgeColor = n >= ns.Cleanup.MAX - 4 and K.red or nil,
		accent = go and go > 0 and K.gold or nil,
		body = go and go > 0 and Plural(go, "quest") .. (go == 1 and " isn't" or " aren't") .. " worth it for you any more. See which, and drop " .. (go == 1 and "it" or "them") .. " in one go."
			or go and "Nothing in it needs to go right now." or "Which quests to drop, and why. Quest items they leave in your bags can go too.",
		onClick = function() J.Open("cleanup") end, buttons = { { label = "Clean up", fn = function() J.Open("cleanup") end } } })
end

J.Pages.quests = function()
	ns.Loop.Fresh()
	local p, why, building = ns.Loop.Plan()
	local on = ns.Loop.On()
	if not ns.QuestLines then
		K.Card({ icon = Icon("INV_Misc_Map_01"), title = "No quest data", body = "The quest data didn't load. Close the game completely and start it again." })
		return
	end
	if p and #p.stops > 0 then
		K.Card(p.trip and J.TripCard(true) or PlanCard(p, on, building))
	else
		K.Card({ icon = Icon("INV_Misc_Map_01"), title = building and "Looking at every zone..." or "Your best zone",
			body = building and "A few seconds: Marching Orders looks at every zone that suits you and lays out the way through yours, town by town." or why or "Marching Orders finds the zone that fits your level and the way through it, town by town.",
			buttons = not building and { { label = "Find it", fn = function() ns.Loop.Make() end } } or nil })
	end
	Together()
	if open then Switches(p) end
	if not (p and #p.stops > 0) then return end
	LoopView()
	if p.trip then return K.Quiet("Your quests wait where you left them. They're back by themselves when the trip is done.") end
	BetterTogether()
	LeftOut(p)
	CleanUp()
	SkippedOnes()
	RoadTo60()
end

ns:On("MarchingOrders_Party", function() if J.IsShown() and J.Current() == "quests" then J.Soon() end end)
ns:On("MarchingOrders_Loop", function()
	if J.IsShown() and (J.Current() == "quests" or J.Current() == "today" or J.Current() == "goals") then J.Soon() end
end)
