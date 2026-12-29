-- Marching Orders Journal: "Level this", one page for one profession, opened from its card on the Professions page (Core/LevelThis.lua works it out).
-- Four parts, one main pick each and the other ways below it: do this now, what it takes, the best for you, what sells.
local _, ns = ...
local U, K, J, X = ns.Util, ns.Kit, ns.Journal, ns.LevelThis
local Icon = K.Path

local GRAY, GOLD, GREEN, RED = "|cffa89a86", "|cffffd100", "|cff66dd66", "|cffff8a73"
local function Coins(c) return ns.Shop.About(math.max(1, c)) end
local function Arrow(at, what, label) return at and { label = label or "Arrow", tip = at.name, fn = function() J.PointAt(at.mapID or at.m, at.x, at.y, at.name .. " (" .. what .. ")") end } or nil end
local function ItemIcon(id, name) return id and K.ItemIcon(id, name) or K.DOT end

local prof
function J.OpenLevel(name)
	prof = name
	J.Open("level")
end
J.Aside.level = function()
	return { key = "level", under = "professions", label = "Level " .. (prof or "a profession"), sub = "What to do now, what it takes, what's in it for you, and what sells", art = J.Continent }
end

local function Trip(p, to)
	return { label = "Make it a trip", tip = "Bank, auction house, vendor and trainer in the quickest order, with the arrow. Your quests wait.", fn = function()
		ns.Trip.SetTarget(p.name, to)
		if not ns.Trip.On() then ns.Trip.Start() end
		J.Open("professions")
	end }
end

------------------------------------------------------------------------
-- 1. Do this now
------------------------------------------------------------------------
local VERB = { Skinning = "Start skinning", Mining = "Start mining", Herbalism = "Start picking herbs" }

local function RankCard(p)
	local r = ns.ProfGuide.NextRank(p)
	local line = r and ns.ProfGuide.RankLine({ name = p.name, rank = math.max(p.rank, r.learnAt - 15), max = p.max }) or "There's nothing more to learn on file."
	local src = ns.Professions.Source(p.name, p.max)
	local at = src and src.x and { m = src.mapID, x = src.x, y = src.y, name = src.npc } or r and r.trainer and not src and { m = r.trainer.mapID, x = r.trainer.x, y = r.trainer.y, name = r.trainer.npc } or nil
	return { icon = Icon("INV_Misc_Book_11"), title = r and "Learn " .. r.name .. " " .. p.name or p.name .. " " .. p.rank, accent = K.gold, body = string.format("You're at %d of %d. %s", p.rank, p.max, line), buttons = at and { Arrow(at, p.name) } or nil }
end

local function GatherNow(p)
	local list = ns.Climb.List(p.name, p.rank, 300)
	local best = list[1]
	local more = {}
	if ns.Climb.On() == p.name then
		local run, k = ns.Gold.Run(), ns.char.gold.climb
		K.Card({ icon = J.ProfIcon(p.name), title = "You're at it", accent = K.green, body = string.format("%d point%s in %s, %s of loot. The arrow moves on by itself as your skill goes up.", p.rank - k.from, p.rank - k.from == 1 and "" or "s",
			run.seconds >= 60 and U.FormatDuration(run.seconds) or "under a minute", ns.Helpers.Money(math.floor(run.made))), buttons = { { label = "Next spot", fn = ns.Gold.Next, tip = "This one's crowded, or you've had enough of it." }, { label = "Done", fn = function() ns.Gold.Stop() J.Render() end } } })
	elseif best then
		local s = best.spot
		K.Card({ icon = s.path and ns.Gold.ItemIcon(s.nodes[1][2]) or J.ProfIcon(p.name), title = string.format("%s in %s", ns.Climb.Names(s, p.rank), ns.MapName(s[1])), accent = K.green,
			body = s.path and string.format("A circle of %d stops, about %d min once round, %s. The best points for %s %d.", #s.path, ns.Gold.RoundTime(s), ns.Climb.About(best), p.name, p.rank)
				or string.format("Level %s, %d of them close together, %s. Nearly every skin is a point.", ns.Climb.Levels(s), s[6], ns.Climb.About(best)),
			buttons = { { label = VERB[p.name], fn = function() ns.Climb.Start(p.name, best) J.Render() end, tip = "The arrow takes you there, and on by itself as your skill goes up. Your quests wait." } } })
	else
		K.Card({ icon = J.ProfIcon(p.name), title = "Keep questing", body = "Nothing on file fits your skill and your level right now. Take what you pass.", accent = K.gold })
	end
	for i = 2, math.min(4, #list) do
		local e = list[i]
		more[#more + 1] = { small = true, icon = e.spot.path and ns.Gold.ItemIcon(e.spot.nodes[1][2]) or J.ProfIcon(p.name), title = ns.MapName(e.spot[1]), body = ns.Climb.Names(e.spot, p.rank) .. ", " .. ns.Climb.About(e) .. ".",
			onClick = function() ns.Climb.Start(p.name, e) J.Render() end, tooltip = "Click: take me there instead." }
	end
	if p.name == "Mining" then
		for _, s in ipairs(X.Smelting(p)) do
			if #more < 4 then more[#more + 1] = { small = true, icon = ItemIcon(s.id, s.name), title = "Smelt " .. s.n .. " " .. s.name, body = "At any forge, from what's in your bags. Smelting gives points too." } end
		end
	end
	if #more > 0 then K.Grid(more, math.min(3, #more)) end
	local zones, till = X.Zones(p.name, p.rank)
	if zones then K.Quiet(string.format("By the book, until %d: %s.", till, zones)) end
end

local function FishNow(p)
	local w = X.Water(p)
	local names = {}
	for i = 1, math.min(4, #w.spots) do names[i] = ns.MapName(w.spots[i].m) end
	if w.some then
		K.Card({ icon = J.ProfIcon("Fishing"), title = "Fish in " .. (w.here == "some" and ns.MapName((ns.GetPlayerMapPos())) or names[1]), accent = K.green,
			body = "At your skill some get away everywhere, and that's fine: every catch can be a point. Cities and starting zones will do, and so will " .. table.concat(names, ", ") .. "." })
		return
	end
	local here = ns.MapName((ns.GetPlayerMapPos()))
	local others = #names > 0 and " Also good for you: " .. table.concat(names, ", ") .. "." or ""
	local body = w.here == "good" and "Nothing gets away from you in " .. here .. "." .. others
		or w.here == "some" and string.format("You can fish in %s, but some get away until %d.%s", here, w.need, others:gsub("Also good for you", "Nothing gets away in"))
		or w.here == "no" and string.format("%s needs Fishing %d.%s", here, w.need, others:gsub("Also good for you", "Go to"))
		or #names > 0 and "Nothing gets away from you in " .. table.concat(names, ", ") .. "." or "Any water in a starting zone or a city will do."
	K.Card({ icon = J.ProfIcon("Fishing"), title = w.here == "good" and "Fish right here" or #names > 0 and (w.here == nil or w.here == "no") and "Fish in " .. names[1] or "Fish where you are", accent = w.here == "no" and K.gold or K.green,
		body = body .. " Your skill goes up the same in every water, so take the one that's on your way." })
end

-- One way to make points: a card. small: one of the others.
local function MakeCard(p, w, small)
	local lines = {}
	lines[1] = string.format("From %d to about %d.%s%s", p.rank, w.to, w.per and (" About " .. Coins(w.per) .. " a point" .. (w.guess and ", some of it guessed" or "") .. ".") or "",
		w.can > 0 and string.format(" Your bags have enough for %s%d|r.", GREEN, w.can) or "")
	local at
	if w.learn then
		local text
		if w.source and w.source ~= "trainer" and w.source ~= "?" and w.source ~= "known" and not (w.book and X.Seller(w.book)) then text, at = "it's from " .. w.source, X.Person(p.name, w.source)
		elseif w.book then text, at = X.Source(p.name, w.book) end
		text = text or (w.source == "trainer" and "your trainer teaches it") or w.source and w.source ~= "?" and "the recipe is from " .. w.source or "no guide says where the recipe is"
		lines[#lines + 1] = GOLD .. "Learn it first:|r " .. text .. "."
	elseif w.by == "plan" and w.source and w.source ~= "trainer" and w.source ~= "known" then lines[#lines + 1] = "The recipe is from " .. w.source .. "." end
	if w.note and not small then lines[#lines + 1] = GRAY .. w.note .. ".|r" end
	local card = { icon = w.icon or ItemIcon(w.out, w.recipe), title = string.format("Make %d: %s", w.n, w.recipe), small = small, body = table.concat(lines, "\n"), accent = not small and K.green or nil, buttons = {} }
	if not small then
		card.chips = {}
		local count = (C_Item and C_Item.GetItemCount) or GetItemCount
		for i, m in ipairs(w.mats) do
			local ok, n = pcall(count or error, m[1], true)
			local have = ok and K.Num(n) or 0
			card.chips[i] = { icon = ItemIcon(m[1], m[3]), count = tostring(have), short = have < m[2], tip = { m[3], string.format("You have %d in bags and bank. %d of these take %d.", have, w.n, m[2]) } }
		end
		if w.trip then card.buttons[1] = Trip(p, w.to) end
	end
	if at then card.buttons[#card.buttons + 1] = Arrow(at, "recipe", "Arrow to the recipe") end
	return card
end

------------------------------------------------------------------------
-- 2. What it takes
------------------------------------------------------------------------
local HOW = { vendor = "vendor", auction = "buy", gather = "gather", make = "make", smelt = "smelt" }
-- "18 Wool Cloth (you have 40)" for something you make yourself
local function From(way, count)
	local parts, bag = {}, ns.Helpers.BagCounts()
	for i, m in ipairs(way.from) do
		local n = math.ceil(count * m[2] / (way.n or 1))
		parts[i] = string.format("%d %s%s", n, m[3] or ns.Gold.ItemName(m[1]), (bag[m[1]] or 0) > 0 and " (you have " .. bag[m[1]] .. ")" or "")
	end
	return table.concat(parts, " and ")
end
local function Takes(make)
	local goods, coin = X.Goods(make)
	if #goods == 0 then return end
	local rows, search, farm, missing = {}, {}, nil, 0
	for _, g in ipairs(goods) do
		local right, tip = GREEN .. "ready|r", { string.format("You have %d in bags and bank.", g.have) }
		if g.missing > 0 then
			missing = missing + 1
			local w = g.way
			right = w and string.format("%s%s %d|r", RED, HOW[w.how], g.missing) or RED .. g.missing .. " short|r"
			for _, o in ipairs(g.ways or {}) do
				tip[#tip + 1] = o.how == "vendor" and "A vendor sells it: about " .. Coins(o.coin * g.missing) .. "."
					or o.how == "auction" and string.format("Auction house: about %s for %d%s.", Coins(o.coin * g.missing), g.missing, (o.days or 0) >= 2 and string.format(", as of %d days ago", o.days) or "")
					or o.how == "gather" and "Gather it: " .. X.FarmText(o.farm, g.missing) .. string.format(". That time is worth about %s.", Coins(o.each * g.missing))
					or string.format("%s it yourself from %s: about %s with your time.", o.how == "smelt" and "Smelt" or "Make", From(o, g.missing), Coins(math.max(1, o.each * g.missing)))
			end
			if not w then tip[#tip + 1] = "No price and no place on file. A look at the auction house settles it." end
			if w and w.how == "auction" then search[#search + 1] = { id = g.id } end
			if w and w.how == "gather" and (not farm or w.each * g.missing > farm.worth) then farm = { worth = w.each * g.missing, g = g } end
		end
		rows[#rows + 1] = { string.format("%s %s%d of %d|r", g.name, GRAY, math.min(g.have, g.need), g.need), ItemIcon(g.id, g.name), right = right, tip = { g.name, tip } }
	end
	K.Header("2. What it takes", missing == 0 and "you have it all" or string.format("%d of %d ready", #goods - missing, #goods))
	if missing > 0 then
		local said, buttons = {}, {}
		if #search > 0 then
			said[1] = string.format("Buying is the cheaper way for %s today.", #search == missing and "all of it" or #search == 1 and "one thing" or #search .. " things")
			buttons[1] = { label = "Search the auction house", tip = "With the auction house open: all of it by exact name.", fn = function()
				if not ns.Shop.Search(search) then ns.Notify("Open the auction house first", "With Auctionator on, this looks for everything on the list at once.", Icon("INV_Misc_Coin_02"), "professions") end
			end }
		end
		if farm then
			local f = farm.g.way.farm
			said[#said + 1] = string.format("Gather the %s yourself: %s. %s", farm.g.name, X.FarmText(f, farm.g.missing), farm.g.ways[2] and "Buying costs more than your time." or "You have no auction price for it.")
			buttons[#buttons + 1] = { label = "Gather " .. farm.g.name, tip = "The arrow takes you there and counts what you get.", fn = function() ns.Gold.Start({ spot = f.spot, key = f.key }) J.Open("gold") end }
		end
		if #said == 0 then said[1] = "The rest comes from a vendor, or you make it yourself. Point at a line to see how." end
		K.Card({ icon = Icon("INV_Misc_Bag_08"), small = true, title = coin > 0 and "About " .. Coins(coin) .. " out of your purse" or "Nothing to pay for", body = table.concat(said, " "), buttons = buttons, accent = K.gold })
	end
	K.Rows(rows, 2)
end

-- The next rank, when it's close, and the recipes a trainer has for you by now.
local function Next(p)
	local r = ns.ProfGuide.NextRank(p)
	local cards = {}
	if r and p.rank < p.max and p.rank >= r.learnAt - 15 then local c = RankCard(p) c.small, c.accent = true, nil cards[1] = c end
	local known = X.Known(p.name)
	if known then
		local new, cost = {}, 0
		for _, b in ipairs(X.Book(p.name)) do
			if not known[b.id] and b.how:find("t") and not b.spec and (not b.side or b.side == (UnitFactionGroup("player") or ""):sub(1, 1)) and b.skill <= p.rank and b.skill > p.rank - 40 and X.Name(b) then new[#new + 1], cost = X.Name(b), cost + (b.cost or 0) end
		end
		if #new > 0 then
			local rank = p.rank >= 225 and 4 or p.rank >= 150 and 3 or p.rank >= 75 and 2 or 1
			local t = ns.ProfGuide.TrainerFor(p.name, rank)
			local most = {}
			for i = #new, math.max(1, #new - 3), -1 do most[#most + 1] = new[i] end
			cards[#cards + 1] = { small = true, icon = Icon("INV_Misc_Book_09"), title = string.format("%d recipe%s at your trainer", #new, #new == 1 and "" or "s"), badge = cost > 0 and Coins(cost) or nil, badgeColor = K.gold,
				body = table.concat(most, ", ") .. (#new > #most and string.format(" and %d more", #new - #most) or "") .. ".", buttons = t and { Arrow({ m = t.mapID, x = t.x, y = t.y, name = t.npc }, p.name) } or nil }
		end
	end
	if #cards > 0 then K.Grid(cards, #cards) end
end

------------------------------------------------------------------------
-- 3. The best for you
------------------------------------------------------------------------
local FEEDS = { Skinning = { "Leatherworking", "leather for armor, armor kits and quivers" }, Mining = { "Blacksmithing", "bars for weapons and armor, and stones that sharpen them; Engineering wants them too" }, Herbalism = { "Alchemy", "herbs for your potions and elixirs" }, Fishing = { "Cooking", "fish for food that lasts" } }
local again = 0
local function Best(p)
	K.Header("3. Best for you", "a level " .. ns.PlayerLevel() .. " " .. ((UnitClass("player")) or ""):lower())
	local cards, any = {}, false
	local function State(e)
		if e.state == "make" then return GREEN .. "You can make it.|r" end
		local text, at = X.Source(p.name, e.r)
		if e.state == "find" then return GRAY .. (text:gsub("^%l", string.upper)) .. ".|r", at end
		return (e.state == "soon" and string.format("%sAt %s %d:|r ", GOLD, p.name, e.r.skill) or GOLD .. "Learn it:|r ") .. text .. ".", at
	end
	local wear, waiting = {}, 0
	if not X.GATHER[p.name] and p.name ~= "Fishing" then wear, waiting = X.Wear(p) end
	for i = 1, math.min(6, #wear) do
		local e = wear[i]
		local say, at = State(e)
		any = true
		cards[#cards + 1] = { small = i > 1, icon = ItemIcon(e.r.out, X.Name(e.r)), title = X.Name(e.r) or "?", badge = e.need > ns.PlayerLevel() and "level " .. e.need or ns.Gear.SLOT_NAMES[e.c.slot], badgeColor = e.need > ns.PlayerLevel() and K.gold or K.dim,
			accent = i == 1 and K.green or nil, body = ns.Gear.Line(e.c) .. "\n" .. say, item = e.c.link, buttons = at and { Arrow(at, "recipe") } or nil }
	end
	if cards[1] then
		K.Card(table.remove(cards, 1))
		if #cards > 0 then K.Grid(cards, 2) end
	end
	local rows = {}
	for i, e in ipairs(X.Enchants(p)) do
		any = true
		if i <= 6 then rows[i] = { string.format("%s: %s", e.slot, e.what), Icon("Trade_Engraving"), right = e.state == "make" and GREEN .. "yours|r" or GOLD .. "learn|r", tip = { e.name, e.state == "make" and "You know it: put it on your own gear." or (X.Source(p.name, e.r):gsub("^%l", string.upper)) .. "." } } end
	end
	for i, e in ipairs(not X.GATHER[p.name] and p.name ~= "Fishing" and X.Use(p) or {}) do
		any = true
		if #rows < 12 and i <= 8 then
			rows[#rows + 1] = { string.format("%s %s%s|r", e.name, GRAY, e.kind), ItemIcon(e.r.out, e.name), right = e.state == "make" and GREEN .. "yours|r" or GOLD .. "learn|r",
				tip = { e.name, e.state == "make" and "The best you can make of its kind." or (X.Source(p.name, e.r):gsub("^%l", string.upper)) .. "." } }
		end
	end
	if #rows > 0 then K.Rows(rows, 2) end
	if waiting > 0 then
		K.Quiet(string.format("The game is still loading %d thing%s to compare...", waiting, waiting == 1 and "" or "s"))
		if again < 6 then again = again + 1 ns.After(1.5, function() if J.IsShown() and J.Current() == "level" then J.Soon() end end) end
	else again = 0 end
	local f = FEEDS[p.name]
	if f then
		K.Quiet(X.Mine(f[1]) and string.format("For your %s: %s.", f[1], f[2]) or string.format("With %s next to it: %s. Without, it's all for sale.", f[1], f[2]))
	elseif not any and waiting == 0 then
		K.Quiet(X.Known(p.name) and "Nothing you can make right now beats what you have." or string.format("Nothing from the book beats what you have. Open your %s window once, so this knows what you know.", p.name))
	end
	local now, more = X.Camp(p)
	if now then
		local body = p.rank >= 20 and string.format("Takes %s. %s", now[3], now[4] and "At the camp it gives " .. now[4] .. "." or "The fire every camp starts with, with room for 3 objects.") or string.format("From skill 20, from your trainer or the quest Camping 101. It gives %s.", now[4] or "the camp its fire")
		if more then body = body .. string.format("\n%sNext: %s at %d. The recipe drops from %s, or look at the auction house.%s|r", GRAY, more[2], more[3], more[4], more[2]:find("Campfire Kit") and (more[3] == 90 and " Room for 5 objects." or " Room for 10 objects.") or "") end
		K.Card({ small = true, icon = J.ProfIcon(p.name), title = "For your camp: " .. now[2], body = body })
	end
end

------------------------------------------------------------------------
-- 4. What sells
------------------------------------------------------------------------
local SEEN = { Skinning = 1, Mining = 2, Herbalism = 3 }
local function Sells(p)
	local s = X.Sell(p)
	local gather = X.GATHER[p.name] or p.name == "Fishing"
	K.Header("4. What sells", s.state == "yes" and "by your last scan of the auction house" or nil)
	if s.state == "none" or s.state == "old" then
		local seen = ns.SeenPrices and SEEN[p.name] and ns.SeenPrices[SEEN[p.name]]
		K.Card({ icon = Icon("INV_Misc_Coin_02"), small = true, title = s.state == "none" and "No auction prices yet" or "Your auction prices are old", accent = K.yellow,
			body = (s.state == "none" and "The free addon Auctionator scans the auction house for you. With one scan, this shows what's worth making and selling." or "No price from the last ten days. Open the auction house and let Auctionator scan once, and this fills in.")
				.. (seen and string.format("\n%sWhat others saw in December, each: %s.|r", GRAY, seen[2]) or "") })
	elseif s.state == "window" then
		K.Card({ icon = Icon("INV_Misc_Coin_02"), small = true, title = "Open your " .. p.name .. " window once", body = "Then this compares everything you can make with what goes into it.", accent = K.yellow })
	elseif #s.list == 0 then
		K.Card({ icon = Icon("INV_Misc_Coin_02"), small = true, title = "Nothing today", body = "Nothing you can make sells for more than what goes into it. Sell the materials you don't need instead, or make only what levels you." })
	else
		local e = s.list[1]
		K.Card({ icon = ItemIcon(e.id, e.name), title = e.name, badge = gather and Coins(e.price) .. " each" or "+" .. Coins(e.profit), badgeColor = K.green, accent = K.green,
			body = (gather and "The best price of what you gather." or string.format("Sells for about %s, takes about %s of materials. What's left is after the house's cut.%s", Coins(e.price), Coins(e.cost), e.can > 0 and string.format(" Your bags have enough for %d.", e.can) or ""))
				.. ((e.days or 0) >= 2 and string.format(" Price from %d days ago.", e.days) or "") .. " Put up a few at a time.",
			buttons = gather and p.name ~= "Fishing" and { { label = "Where it pays best", fn = function() J.Open("gold") end } } or nil })
		local rows = {}
		for i = 2, math.min(9, #s.list) do
			local o = s.list[i]
			rows[#rows + 1] = { o.name, ItemIcon(o.id, o.name), right = gather and Coins(o.price) or GREEN .. "+" .. Coins(o.profit) .. "|r", tip = { o.name, gather and "Auction price for one." or string.format("Sells for about %s, takes about %s.", Coins(o.price), Coins(o.cost)) } }
		end
		if #rows > 0 then K.Rows(rows, 2) end
	end
	if p.name == "Enchanting" then
		local rows = {}
		for _, g in ipairs(ns.Greens.List()) do if g.v.what == "disenchant" and #rows < 8 then rows[#rows + 1] = { g.name, g.icon or K.DOT, right = GOLD .. "disenchant|r", tip = { g.name, g.v.text .. "." } } end end
		if #rows > 0 then K.Header("In your bags to disenchant", "dust levels you, or sells") K.Rows(rows, 2) end
	end
	-- the camp's supply company: writs and crates
	local writs, crates = X.Writs(p), X.Crates(p)
	local side = (UnitFactionGroup("player") or ""):sub(1, 1) == "H" and "H" or "A"
	local camp = ns.FavorCamp and ns.FavorCamp[side]
	if #writs > 0 or #crates > 0 then K.Header("Writs and crates", "found on enemies, in chests, or bought") end
	local first = writs[1]
	if first and first.log then
		K.Card({ icon = Icon("INV_Scroll_03"), title = "In your log: a writ for " .. first.item, accent = K.green, badge = "up to " .. Coins(first.pays), badgeColor = K.gold, body = string.format("Take one to %s in %s. It must never have been worn, and may come from the auction house.", first.who, ns.MapName(first.m)), buttons = { Arrow({ m = first.m, x = first.x, y = first.y, name = first.who }, "writ") } })
	end
	local cards = {}
	if #writs > (first and first.log and 1 or 0) then
		local names = {}
		for i, w in ipairs(writs) do if not w.log and #names < 5 then names[#names + 1] = w.item end if i > 12 then break end end
		if #names > 0 then
			cards[1] = { small = true, icon = Icon("INV_Scroll_03"), title = "Writs you can fill", badge = "up to " .. Coins(writs[#writs > 1 and first.log and 2 or 1].pays), badgeColor = K.gold,
				body = "A Craftsman's Writ for one of these is worth picking up or buying: " .. table.concat(names, ", ") .. (#writs > #names and string.format(" and %d more", #writs - #names) or "") .. ". Each pays once." }
		end
	end
	if #crates > 0 and camp then
		local lines = {}
		for i = 1, math.min(3, #crates) do
			local c = crates[i]
			lines[i] = string.format("%s: %d %s%s, %d Favor", c.name, c.n, c.what, c.have >= c.n and " " .. GREEN .. "(you have them)|r" or c.cost and " (about " .. Coins(c.cost) .. ")" or "", c.favor)
		end
		local sells = camp[p.name]
		cards[#cards + 1] = { small = true, icon = Icon("INV_Crate_01"), title = "Waylaid Crates", body = "The cheapest filling:\n" .. table.concat(lines, "\n") .. string.format("\n%s%s takes them, %s.%s|r", GRAY, camp.camp[4], camp.camp[5], sells and " " .. sells[1] .. " sells recipes for Favor." or ""),
			buttons = { Arrow({ m = camp.camp[1], x = camp.camp[2], y = camp.camp[3], name = camp.camp[4] }, "crates"), sells and Arrow({ m = sells[2], x = sells[3], y = sells[4], name = sells[1] }, "recipes for Favor", "Recipes") or nil } }
	end
	if #cards > 0 then K.Grid(cards, #cards) end
	if #crates > 0 and ns.PlayerLevel() >= 10 then
		for _, q in ipairs(ns.FavorQuests or {}) do
			local id = side == "H" and q[2] or q[1]
			if not ns.QuestDone(id) then K.Quiet(string.format("Next there: \"%s\" (%s) pays %s.", q[3], q[4], q[5])) break end
		end
	end
end

------------------------------------------------------------------------
J.Pages.level = function()
	local list = ns.ProfGuide.Sorted()
	local p = prof and X.Mine(prof) or list[1]
	if not p then
		K.Quiet("You haven't learned a profession yet. The Professions page says which two suit you.")
		return
	end
	prof = p.name
	local tabs = {}
	for _, o in ipairs((ns.Professions.List())) do tabs[#tabs + 1] = { label = o.name .. " " .. o.rank, icon = o.icon or J.ProfIcon(o.name), on = o.name == prof, fn = function() again = 0 J.OpenLevel(o.name) J.Render() end } end
	if #tabs > 1 then K.Switches(tabs) end
	local make
	K.Header("1. Do this now", string.format("%d of %d", p.rank, p.max))
	if p.rank >= 300 then
		K.Card({ icon = J.ProfIcon(p.name), title = "Maxed: 300", body = "Nothing left to level. What it's good for is below.", accent = K.green })
	elseif p.rank >= p.max then
		K.Card(RankCard(p))
		local r, q = ns.ProfGuide.NextRank(p), p.max == 225 and ns.Trip.QUESTS[p.name]
		local fee, items = r and r.trainer and ns.ProfRankCost and ns.ProfRankCost[r.rank], {}
		for i, it in ipairs(q and q.items or {}) do items[i] = it[2] .. " " .. it[3] end
		K.Header("2. What it takes", "to go on")
		K.Quiet(#items > 0 and "The quest wants " .. table.concat(items, ", ") .. "." or q and "The quest wants nothing from you but a steady hand." or fee and "About " .. Coins(fee) .. " for the trainer." or "A look at the seller: the price is on the book.")
	elseif X.GATHER[p.name] then GatherNow(p)
	elseif p.name == "Fishing" then FishNow(p)
	else
		local others
		make, others = X.Make(p)
		if make then
			K.Card(MakeCard(p, make))
			local cards = {}
			for i = 1, math.min(4, #others) do cards[i] = MakeCard(p, others[i], true) end
			if #cards > 0 then K.Grid(cards, 2) end
			if make.by == "plan" and not X.Known(p.name) then K.Quiet(string.format("Open your %s window once: then this goes by the recipes you know and their real colors, not by a written plan.", p.name)) end
		else
			K.Card({ icon = J.ProfIcon(p.name), title = "Nothing on file from here", body = "Ask your trainer what's new, and open your " .. p.name .. " window once: this then picks from what you know.", accent = K.gold })
		end
	end
	if make then Takes(make) elseif X.GATHER[p.name] or p.name == "Fishing" then
		K.Header("2. What it takes", "nothing to buy")
		K.Quiet(p.name == "Skinning" and "A Skinning Knife in your bags. A trade supplies vendor has one." or p.name == "Mining" and "A Mining Pick in your bags, and a forge to smelt. A trade supplies vendor has the pick." or p.name == "Fishing" and "A Fishing Pole. Shiny Baubles from the same vendor make up for missing skill for a while." or "Nothing but free bag slots.")
	end
	Next(p)
	Best(p)
	Sells(p)
	K.Card({ body = "", buttons = { { label = "Back to all professions", fn = function() J.Open("professions") end } } })
end
