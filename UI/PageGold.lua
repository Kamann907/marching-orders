-- Marching Orders Journal: Gold. What you have and what it's for, the best spot for you with one
-- Start button and a live count, the other spots with a map, and what in your bags is worth selling. Core/Gold.lua does
-- the counting.
local _, ns = ...
local U, K, J = ns.Util, ns.Kit, ns.Journal
local Icon, Num = K.Path, K.Num

local LIST_W = 306
local picked = 1

local function Money(copper) return ns.Helpers.Money(math.floor(copper + 0.5)) end
-- Rounded for estimates: nobody needs the copper.
local function About(copper) return ns.Helpers.Money(copper >= 10000 and math.floor(copper / 1000 + 0.5) * 1000 or math.floor(copper / 100 + 0.5) * 100) end

-- What the camp is good for, as a picture: the drop that's worth the most.
local function SpotIcon(s)
	local top = ns.Gold.Drops(s)[1]
	return top and ns.Gold.ItemIcon(top[1]) or Icon("INV_Misc_Coin_01")
end

local function Purse()
	local have = Num(GetMoney and GetMoney()) or 0
	local m = ns.Road.Mount()
	local lines = {}
	local earn, keep = ns.Road.Pace()
	if earn then lines[1] = string.format("Lately you earn about %s an hour while you play, and %s.", About(earn), ns.Road.KeepLine(earn, keep, About)) end
	local cost = ns.Road.Price(m)
	local need = cost - have
	if m.free then lines[#lines + 1] = m.text
	elseif need > 0 then
		local best = ns.Gold.List()[1]
		if best and best.perHour > 0 then
			local hours = need / best.perHour
			lines[#lines + 1] = string.format("%s to go for %s: about %s of farming the best spot below.", Money(need), m.name:lower(), hours < 1.5 and "an hour" or string.format("%d hours", math.ceil(hours)))
		else lines[#lines + 1] = string.format("%s to go for %s.", Money(need), m.name:lower()) end
	else lines[#lines + 1] = m.name .. " is paid for." end
	return { icon = m.icon, title = Money(have), body = table.concat(lines, "\n"),
		progress = cost > 0 and { value = math.min(have, cost), max = cost, color = K.gold, text = string.format("%s of %s for %s", Money(math.min(have, cost)), Money(cost), m.name:lower()) } or nil }
end

local function LootChips(items)
	local chips = {}
	for i, it in ipairs(items) do
		if i <= 12 then chips[i] = { icon = ns.Gold.ItemIcon(it.id), count = tostring(it.count), tip = { ns.Gold.ItemName(it.id), it.copper > 0 and ("Worth about " .. Money(it.copper) .. ".") or "Not worth selling." } } end
	end
	return chips
end

local function RunCard()
	local run = ns.Gold.Run()
	local s = run.spot
	local free = ns.Insight.FreeSlots()
	return { icon = Icon("INV_Misc_Coin_01"), title = (s.path and "Going round: " or "Gold run: ") .. ns.Gold.Title(s), badge = run.perHour and (About(run.perHour) .. " an hour") or "counting...", badgeColor = K.gold, accent = K.green,
		body = string.format("|cffffffff%s|r in %s: %s in coins, %s in loot.%s\nThe clock stops when you do: a trip to town doesn't count against the spot.", Money(run.made), run.seconds >= 60 and U.FormatDuration(run.seconds) or "under a minute",
			Money(run.coins), Money(run.loot), free and free < 4 and string.format(" |cffff8a73Only %d bag slot%s left.|r", free, free == 1 and "" or "s") or ""),
		chips = LootChips(run.items),
		buttons = { { label = "Done", fn = function() ns.Gold.Stop() end, tip = ns.Loop.On() and "Ends the run and puts the arrow back on your quest stop." or "Ends the run and remembers what this spot pays." },
			{ label = "Next spot", fn = ns.Gold.Next }, { label = "Sell and repair", fn = J.Cmd("inn"), tip = "Points the arrow at the nearest inn: there's a vendor next door." } } }
end

local function Pays(e)
	return e.minutes > 0 and string.format("%s an hour, yours over %d min", About(e.perHour), e.minutes) or "about " .. About(e.perHour) .. " an hour"
end

local function WayThere(e)
	if not e.seconds then return "" end
	local leg = ns.Loop.LegLine(e.leg)
	if e.seconds < 90 and not leg then return "right here" end
	return (leg and (leg:sub(1, 1):lower() .. leg:sub(2) .. ", ") or "") .. "about " .. math.max(1, math.floor(e.seconds * 1.2 / 60 + 0.5)) .. " min away"
end

-- One button and you're off (the same idea as the Quests page).
local function BestCard(e)
	local way = WayThere(e)
	local drops = {}
	for i, d in ipairs(ns.Gold.Drops(e.spot)) do if i <= 2 then drops[i] = ns.Gold.ItemName(d[1]) end end
	return { icon = SpotIcon(e.spot), title = "Best for you: " .. ns.Gold.Title(e.spot) .. ", " .. ns.MapName(e.spot[1]), badge = Pays(e), badgeColor = e.minutes > 0 and K.green or K.gold, accent = K.gold,
		body = e.spot.path and string.format("%d stops, about %d min once round%s.", #e.spot.path, ns.Gold.RoundTime(e.spot), way ~= "" and (", " .. way) or "")
			or string.format("%s%s.", #drops > 0 and "Coins and " .. table.concat(drops, " and ") or "About " .. Money(e.spot.pay or 0) .. " a kill, by somebody who farmed there", way ~= "" and (", " .. way) or ""),
		buttons = { { label = "Start", fn = function() ns.Gold.Start(e) end, tip = "The arrow takes you there and the count starts with your first kill. Your quests wait where you left them." } } }
end

local function Details(e)
	local s = e.spot
	local lines = { s.path and string.format("|cffffffff%s|r. %d stops in the shortest circle, about %d minutes once round. The arrow moves on by itself, and cutting a corner is fine.", s[8], #s.path, ns.Gold.RoundTime(s))
		or string.format("|cffffffff%s|r, level %s. %d of them stand close together, so you clear in a circle and never wait.", s[8], s[4] == s[5] and s[4] or (s[4] .. "-" .. s[5]), s[6]) }
	local chips = {}
	for i, d in ipairs(ns.Gold.Drops(s)) do
		local price, ah = ns.Gold.Price(d[1])
		chips[i] = { icon = ns.Gold.ItemIcon(d[1]), count = d[2] .. "%", tip = { ns.Gold.ItemName(d[1]), s.path and string.format("%d%% of the nodes on the way, %s each %s.", d[2], Money(price), ah and "at the auction house" or "at a vendor")
			or string.format("%s on %d%% of them, %s each %s.", s[7] == "b" and "Skinned" or "Drops", d[2], Money(price), ah and "at the auction house" or "at a vendor") } }
	end
	if s.new then lines[#lines + 1] = "|cff8fc7ffNew on Forever: nobody has written down yet whether they're elite. Look before you pull.|r" end
	if e.minutes == 0 then lines[#lines + 1] = s.path and "|cffa89a86An estimate from your speed and prices, with about half the stops up. After ten minutes it's your own number.|r"
		or "|cffa89a86An estimate from your kill speed, their drops and your prices. After ten minutes there it's your own number.|r" end
	return { icon = SpotIcon(s), title = ns.Gold.Title(s), badge = Pays(e), badgeColor = e.minutes > 0 and K.green or K.gold,
		body = table.concat(lines, "\n"), chips = chips,
		buttons = { { label = "Start", fn = function() ns.Gold.Start(e) end, tip = "The arrow takes you there and the count starts with your first kill." } } }
end

local function Spots()
	local list = ns.Gold.List()
	if #list == 0 then
		K.Card({ icon = Icon("INV_Misc_Coin_02"), title = "No farming spots at your level yet", body = "From about level 14 there are camps worth clearing in circles. Until then, sell what you find and keep questing: it pays better." })
		return
	end
	if not list[picked] then picked = 1 end
	K.Header("Where it pays", "best first, the trip counted in")
	local entries = {}
	for i, e in ipairs(list) do
		if i <= 8 then
			entries[i] = { icon = SpotIcon(e.spot), title = i .. ". " .. ns.Gold.Title(e.spot), sub = string.format("%s%s an hour, %s", e.minutes > 0 and "yours: " or "", About(e.perHour), ns.MapName(e.spot[1])), color = e.minutes > 0 and K.green or K.dim,
				on = i == picked, fn = function() picked = i J.Render() end }
		end
	end
	local top = K.Page.y
	local listH = K.List(entries, 8, top, LIST_W)
	local x = 8 + LIST_W + 8
	local w = K.Page.width - x - 8
	local e = list[picked]
	local pins, path = {}, nil
	if e.spot.path then
		path = {}
		for i, p in ipairs(e.spot.path) do path[i] = { x = p[1], y = p[2] } end
		path[#path + 1] = path[1]
	end
	for i, o in ipairs(list) do
		if i <= 8 and o.spot[1] == e.spot[1] and (o == e or not path) then
			pins[#pins + 1] = { kind = "stop", num = i, on = i == picked, x = o.spot[2] / 100, y = o.spot[3] / 100, label = ns.Gold.Title(o.spot), detail = Pays(o), hint = "Click to see it", fn = function() picked = i J.Render() end }
		end
	end
	local _, mapH = K.MapAt(e.spot[1], pins, nil, path, x, top, w)
	local card = Details(e)
	card.body = card.body .. (WayThere(e) ~= "" and ("\n" .. ns.MapName(e.spot[1]) .. ", " .. WayThere(e) .. ".") or "")
	local cardH = K.CardAt(card, x, top - mapH - 7, w)
	K.Page.y = top - math.max(listH, mapH + 7 + cardH) - 8
end

local function Selling()
	local items, total, anyAH = ns.Helpers.TradeGoods()
	if #items == 0 then return end
	K.Header("In your bags", string.format("trade goods worth about %s", About(total)))
	local rows = {}
	for i, it in ipairs(items) do
		if i <= 8 then rows[#rows + 1] = { string.format("%s x%d  |cffffd100%s|r  |cffa89a86%s|r", it.name, it.count, Money(it.total), it.ah and "auction house" or "vendor"), ns.Gold.ItemIcon(it.id) } end
	end
	K.Rows(rows, 2)
	if not anyAH then K.Quiet("Vendor prices. Open the auction house once with Auctionator and Marching Orders uses the real ones, here and for ranking the spots.") end
end

-- The loop you're going round: what stands on it, and the way drawn on the map with your next stop.
local function LoopMap()
	local s, at = ns.char.gold.spot, ns.char.gold.at or 1
	local skill
	for _, p in ipairs(ns.Professions.List()) do if p.name == s.prof then skill = p.rank end end
	K.Header(s.prof .. " loop, " .. ns.MapName(s[1]), string.format("stop %d of %d", at, #s.path))
	local entries = {}
	for i, n in ipairs(s.nodes or {}) do
		local can = not skill or skill >= n[3]
		entries[i] = { icon = ns.Gold.ItemIcon(n[2]), title = n[1], sub = can and string.format("%d%% of the nodes on the way", n[4]) or ("needs " .. s.prof .. " " .. n[3]), color = can and K.dim or K.red, gray = not can,
			fn = function() end }
	end
	local top = K.Page.y
	local listH = K.List(entries, 8, top, LIST_W)
	local x = 8 + LIST_W + 8
	local path = {}
	for i, p in ipairs(s.path) do path[i] = { x = p[1], y = p[2] } end
	path[#path + 1] = path[1]
	local pins = {}
	for ahead = 2, 0, -1 do
		local i = (at - 1 + ahead) % #s.path + 1
		pins[#pins + 1] = { kind = "stop", num = i, on = ahead == 0, x = s.path[i][1], y = s.path[i][2], label = "Stop " .. i, detail = ahead == 0 and "Your next one" or nil, fn = function() end }
	end
	local _, mapH = K.MapAt(s[1], pins, nil, path, x, top, K.Page.width - x - 8)
	K.Page.y = top - math.max(listH, mapH) - 8
end

J.Pages.gold = function()
	if not ns.GoldSpots then
		K.Card({ icon = Icon("INV_Misc_Coin_01"), title = "No gold data", body = "The list of spots didn't load. Close the game completely and start it again." })
		return
	end
	local best = ns.Gold.List()[1]
	local climb = ns.Climb.On()
	if climb then
		K.Card({ icon = Icon(ns.Climb.PROFS[climb]), title = "You're on a " .. climb:lower() .. " run", accent = K.green, body = "It's on the Professions page. A gold run ends it.", onClick = function() J.Open("professions") end,
			buttons = { { label = "Open", fn = function() J.Open("professions") end }, { label = "Done", fn = function() ns.Gold.Stop() end } } })
	elseif ns.Gold.On() then
		K.Card(RunCard())
		if ns.char.gold.spot.path then LoopMap() end
	elseif best then K.Card(BestCard(best)) end
	K.Card(Purse())
	Spots()
	Selling()
	ns.Safe(J.GreensCard)
	local lines = ns.ProfGuide and ns.ProfGuide.GoldLines(ns.Professions.List()) or {}
	local tips = {}
	for _, l in ipairs(lines) do if not l:find("^Riding") and not l:find("^Your mounts") then tips[#tips + 1] = l end end
	if #tips > 0 then
		K.Header("What your professions add")
		for _, l in ipairs(tips) do K.Quiet(l) end
	end
end

local function Watching() return J.IsShown() and (J.Current() == "gold" or J.Current() == "professions" and ns.Climb.On()) end
ns:On("MarchingOrders_Gold", function() if Watching() then J.Soon() end end)
local ticks = 0
ns:On("MarchingOrders_GoldTick", function()
	ticks = ticks + 1
	if ticks % 5 == 0 and Watching() then J.Soon() end
end)
