-- Marching Orders: what to do with a green. One answer for each: wear it when it's better,
-- keep it when it will be in a few levels, else whatever pays the most: the auction house by your own last scan, the dust and essence it breaks
-- into (when you're an enchanter), or the vendor. Without a scan it says so and doesn't guess.
local _, ns = ...
local U = ns.Util

local V = {}
ns.Greens = V

local function Num(v) return U.AreNumbers(v) and v or nil end

-- What greens break into, by item level: { up to, dust, least, most, essence, least, most, shard, share of shards }. Armor: 75% dust, 20% essence;
local BREAKS = {
	{ 15, 10940, 1, 2, 10938, 1, 2 }, { 20, 10940, 2, 3, 10939, 1, 2, 10978, 0.05 }, { 25, 10940, 4, 6, 10998, 1, 2, 10978, 0.10 },
	{ 30, 11083, 1, 2, 11082, 1, 2, 11084, 0.05 }, { 35, 11083, 2, 5, 11134, 1, 2, 11138, 0.05 }, { 40, 11137, 1, 2, 11135, 1, 2, 11139, 0.05 },
	{ 45, 11137, 2, 5, 11174, 1, 2, 11177, 0.05 }, { 50, 11176, 1, 2, 11175, 1, 2, 11178, 0.05 }, { 55, 11176, 2, 5, 16202, 1, 2, 14343, 0.05 },
	{ 60, 16204, 1, 2, 16203, 1, 2, 14344, 0.05 }, { 65, 16204, 2, 5, 16203, 2, 3, 14344, 0.05 },
}
V.BREAKS = BREAKS

-- What it breaks into, on average: { { id, count } }, or nil. Blues: one shard.
function V.Breaks(level, weapon, blue)
	if not Num(level) or level < 5 then return nil end
	for _, b in ipairs(BREAKS) do
		if level <= b[1] then
			if blue then return b[8] and { { b[8], 1 } } or nil end
			local dust, essence = weapon and 0.2 or 0.75, weapon and 0.75 or 0.2
			local out = { { b[2], (b[3] + b[4]) / 2 * dust }, { b[5], (b[6] + b[7]) / 2 * essence } }
			if b[8] then out[3] = { b[8], b[9] } end
			return out
		end
	end
	return nil
end

local function Enchanter()
	for _, p in ipairs(ns.Professions and (ns.Professions.List()) or {}) do if p.name == "Enchanting" then return true end end
	return false
end

-- { what = "wear" | "keep" | "auction" | "disenchant" | "vendor", text, copper = what that brings, vendor, auction, dust }. nil: not gear, gray or
-- white, or the game is still loading it. bound: it's yours for good.
function V.Judge(link, bound)
	link = U.SafeString(link)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local got = link and { pcall(info or error, link) }
	if not (got and got[1] and U.SafeString(got[2])) then return nil end
	local quality, ilvl, sell, class, bind = Num(got[4]) or 1, Num(got[5]) or 0, Num(got[12]) or 0, Num(got[13]), Num(got[15])
	if quality < 2 or quality > 4 or class ~= 2 and class ~= 4 then return nil end
	local id = tonumber(link:match("item:(%d+)"))
	local level = ns.PlayerLevel()
	local need = ns.Gear.Wearable(link)
	local c = need and ns.Gear.Compare(link)
	local out = { vendor = sell }
	if c and ns.Gear.Better(c) and need <= level + 5 then
		out.what, out.need, out.up = need <= level and "wear" or "keep", need, c
		out.text = need <= level and "Wear it" or "Keep it: better than what you have, from level " .. need
		return out
	end
	if id and not bound and bind ~= 1 and bind ~= 4 then
		local api = Auctionator and Auctionator.API and Auctionator.API.v1
		local each = ns.Shop.Auction(id)
		if each and api and api.GetAuctionPriceByItemLink then -- "of the Bear" and "of the Whale" aren't the same thing
			local ok, price = pcall(api.GetAuctionPriceByItemLink, "MarchingOrders", link)
			each = ok and Num(price) or each
		end
		out.auction = each and math.floor(each * 0.95) or nil
	end
	out.enchanter = Enchanter()
	if out.enchanter and quality <= 3 then
		local sum, priced = 0, true
		for _, b in ipairs(V.Breaks(ilvl, class == 2, quality == 3) or {}) do
			local price, ah = ns.Gold.Price(b[1])
			sum, priced = sum + price * b[2], priced and ah
		end
		out.dust, out.priced = sum > 0 and math.floor(sum) or nil, priced
	end
	-- a listing may not sell, and the deposit is gone then: it has to pay clearly more
	local auction, dust = out.auction and out.auction * 0.8 or 0, out.priced and out.dust or 0
	if auction > sell * 1.15 and auction >= dust then
		out.what, out.copper, out.text = "auction", out.auction, "Auction house: about " .. ns.Shop.About(out.auction)
	elseif out.enchanter and quality <= 3 and (dust > sell or not out.priced and ilvl >= 5) then
		out.what, out.copper, out.text = "disenchant", out.dust, "Disenchant it" .. (out.priced and ": about " .. ns.Shop.About(out.dust) .. " in dust and essence" or ": the dust levels your Enchanting")
	else
		out.what, out.copper, out.text = "vendor", sell, sell > 0 and "Sell it to a vendor: " .. ns.Shop.About(sell) or "Nothing a vendor pays for"
	end
	return out
end

-- For the tooltip: one line, only for something in your bags (not what others wear or link).
local bags, bagsAt = {}, nil
local function Bags()
	if bagsAt and GetTime() - bagsAt < 3 and GetTime() >= bagsAt then return bags end
	bags, bagsAt = {}, GetTime()
	local C = C_Container or {}
	local size, info = C.GetContainerNumSlots or GetContainerNumSlots, C.GetContainerItemInfo
	for bag = 0, 4 do
		local ok, n = pcall(size or error, bag)
		for slot = 1, ok and Num(n) or 0 do
			local fine, i = pcall(info or error, bag, slot)
			if fine and type(i) == "table" and U.SafeString(i.hyperlink) and (Num(i.quality) or 0) >= 2 then bags[#bags + 1] = { link = i.hyperlink, bound = i.isBound == true, icon = i.iconFileID } end
		end
	end
	return bags
end
local function Same(link) return link:match("item:(%d+)"), link:match("item:%d+:[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:([^:|]*)") or "" end -- the item, and its "of the Bear"
function V.Line(link)
	local id, suffix = Same(link)
	for _, b in ipairs(Bags()) do
		local i, s = Same(b.link)
		if i and i == id and s == suffix then
			local v = V.Judge(link, b.bound)
			return v and v.what ~= "wear" and v.text .. "." or nil -- (what's better already says so in the line above)
		end
	end
	return nil
end

local ORDER = { wear = 1, keep = 2, auction = 3, disenchant = 4, vendor = 5 }
-- Every green, blue and purple in your bags with its answer, the ones to wear first: { { link, name, icon, v } }.
function V.List()
	local out = {}
	bagsAt = nil
	for _, b in ipairs(Bags()) do
		local v = V.Judge(b.link, b.bound)
		if v then out[#out + 1] = { link = b.link, name = b.link:match("%[(.-)%]") or "?", icon = b.icon, v = v } end
	end
	table.sort(out, function(a, b)
		if a.v.what ~= b.v.what then return ORDER[a.v.what] < ORDER[b.v.what] end
		if (a.v.copper or 0) ~= (b.v.copper or 0) then return (a.v.copper or 0) > (b.v.copper or 0) end
		return a.name < b.name
	end)
	return out
end
function V.Reset() bags, bagsAt = {}, nil end -- tests
