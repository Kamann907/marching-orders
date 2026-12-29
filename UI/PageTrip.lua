-- Marching Orders Journal: the town trip (Core/Trip.lua), on top of the Professions page, and its card on Today and Road to 60.
local _, ns = ...
local U, K, J = ns.Util, ns.Kit, ns.Journal

local function Coins(c) return ns.Shop.About(c) end

-- The card: what it's for, in which order, how long. small: on the other pages, without the order.
function J.TripCard(small)
	local T = ns.Trip
	local on, line = T.On(), T.Line()
	if not on and not line then return nil end
	local p, looking = T.Preview()
	local lines, icon = {}, K.Path("INV_Misc_Map_01")
	local hubs = p and p.stops and p.stops[1] and ns.Loop.Hubs(nil, p) or {}
	if on then
		lines[1] = hubs[1] and string.format("Next: |cffffffff%s|r.", ns.Loop.Describe(hubs[1].acts[1])) or "Working out the way..."
	else
		lines[1] = "For " .. line .. "."
	end
	if not small then
		local order = {}
		for i, h in ipairs(hubs) do
			local what = {}
			for k, s in ipairs(h.acts) do
				local text = ns.Loop.Describe(s)
				what[k] = k > 1 and not (s.work and s.work.errand and s.work.errand.prof) and text:gsub("^%u", string.lower) or text
			end
			order[i] = string.format("|cffffd100%d.|r %s |cffa89a86(%s)|r", i, table.concat(what, ", then "), ns.MapName(h.at.m))
		end
		if #order > 0 then lines[#lines + 1] = table.concat(order, "\n") elseif looking then lines[#lines + 1] = "|cffa89a86Working out the quickest order...|r" end
	end
	return { icon = icon, title = on and "You're on a town trip" or "Town trip", accent = on and K.green or K.gold, body = table.concat(lines, "\n"),
		badge = p and (p.seconds or 0) > 0 and "about " .. U.FormatDuration(math.max(60, p.seconds)) or nil, badgeColor = K.gold,
		onClick = small and function() J.Open("professions") end or nil,
		buttons = on and { { label = "Stop the trip", fn = function() T.Stop() J.Render() end, tip = "Back to your quests." }, small and { label = "See it", fn = function() J.Open("professions") end } or nil }
			or { { label = "Take me there", fn = function() T.Start() J.Render() end, tip = "Only these stops, in the quickest order, with the arrow on the first one. Your quests wait, and go on by themselves when it's done." },
				small and { label = "What it takes", fn = function() J.Open("professions") end } or nil } }
end

-- Everything the trip takes: how many you have, and where the rest is.
local function Materials()
	local T = ns.Trip
	local need = T.Need()
	if #need == 0 then return end
	local rows, missing = {}, 0
	for _, m in ipairs(need) do
		local have = m.bag + m.bank
		local where, color
		if m.missing > 0 then
			missing = missing + 1
			color = K.red
			where = string.format("|cffff8a73%s %d|r", m.from and "vendor" or "buy", m.missing)
		elseif m.bag < m.need then where, color = "|cff8fc7ffin the bank|r", K.body
		else where, color = "|cff66dd66ready|r", K.body end
		rows[#rows + 1] = { string.format("%s |cffa89a86%d of %d|r", m.name, math.min(have, m.need), m.need), K.ItemIcon(m.id, m.name), color, right = where,
			tip = { m.name, { string.format("Bags %d, bank %d. The trip takes %d.", m.bag, m.bank, m.need), m.missing > 0 and (m.from and "A trade supplies vendor sells it: don't pay auction prices." or "From the auction house, about " .. Coins(m.cost) .. ".") or nil } } }
	end
	K.Header("What it takes", missing == 0 and "you have it all" or string.format("%d of %d ready", #need - missing, #need))
	K.Rows(rows, 2)
	for _, x in ipairs(T.Mixed()) do
		K.Quiet(string.format("You have %d %s: that's the finished dish. Your skill goes up from making it, so you need the raw one: %s.", x.count, x.name, x.raw))
	end
	local goods, cost = T.ToBuy("a")
	if #goods > 0 then
		K.Card({ icon = K.Path("INV_Misc_Coin_02"), small = true, title = string.format("%d thing%s from the auction house", #goods, #goods == 1 and "" or "s"), badge = "about " .. Coins(cost), badgeColor = K.gold,
			body = "With the auction house open, one click looks for all of them by their exact names.",
			buttons = { { label = "Search", fn = function()
				if not ns.Shop.Search(T.Goods()) then ns.Notify("Open the auction house first", "With Auctionator on, this looks for everything on your list at once.", K.Path("INV_Misc_Coin_02"), "professions") end
			end } } })
	end
end

function J.TripSection()
	local T = ns.Trip
	local parts = T.Parts()
	if #parts == 0 then return end
	K.Header("Town trip", "one route for all of it")
	local list = {}
	for _, part in ipairs(parts) do
		list[#list + 1] = { label = part.label, icon = part.icon, on = part.on, fn = function() T.Switch(part.key, not part.on) J.Render() end,
			tip = part.on and "On your trip. Click to leave it out." or "Not on your trip. Click to take it along." }
	end
	K.Switches(list)
	local card = J.TripCard()
	if card then K.Card(card) else K.Quiet("Switch something on, and the quickest way through all of it shows here.") end
	for _, part in ipairs(parts) do
		if part.on and part.p then
			local stops = {}
			for _, rank in ipairs(T.Stops(part.p)) do
				stops[#stops + 1] = { label = tostring(rank), on = rank == part.target, fn = function() T.SetTarget(part.key, rank) J.Render() end, tip = string.format("Take %s to %d on this trip.", part.key, rank) }
			end
			if #stops > 1 then
				K.Quiet(string.format("How far with %s?%s", part.key, part.blocked and " |cffff8a73(" .. part.blocked .. ")|r" or ""))
				K.Switches(stops)
			end
		end
	end
	Materials()
end
