-- Marching Orders: making gold. Where clearing a camp pays best for
-- your level, your professions and your own auction house, the arrow there, and a counter that runs while you're at it:
-- coins, what you picked up and what it's worth, gold an hour. What you really made at a spot beats any estimate the next
-- time, and teaches the estimates for the others. The run is kept with the character, so a logout doesn't end it.
local _, ns = ...
local U = ns.Util

local G = {}
ns.Gold = G

local function Num(v) return U.AreNumbers(v) and v or nil end
local function Icon(n) return "Interface\\Icons\\" .. n end

-- What a vendor pays, for when the game hasn't loaded the item yet.
local VENDOR = { [2770] = 5, [2771] = 25, [2772] = 150, [3858] = 250, [10620] = 250, [2775] = 75, [2776] = 500, [7911] = 500, [11370] = 500, [765] = 10, [2447] = 10, [2449] = 20, [785] = 25, [2450] = 25, [2453] = 25, [3820] = 10, [3355] = 50, [3356] = 30, [3357] = 75, [3369] = 25,
	[3818] = 100, [3821] = 100, [3358] = 175, [3819] = 125, [4625] = 250, [8831] = 250, [8836] = 95, [8838] = 150, [8839] = 375, [8845] = 375, [8846] = 250, [13464] = 100, [13463] = 100, [13465] = 125, [13466] = 125, [13467] = 125,
	 [2589] = 13, [2592] = 33, [4306] = 150, [4338] = 250, [14047] = 400, [2318] = 15, [2319] = 50, [4234] = 150, [4304] = 300, [8170] = 500 }
local NAMES = { [2589] = "Linen Cloth", [2592] = "Wool Cloth", [4306] = "Silk Cloth", [4338] = "Mageweave Cloth", [14047] = "Runecloth", [2318] = "Light Leather", [2319] = "Medium Leather",
	[4234] = "Heavy Leather", [4304] = "Thick Leather", [8170] = "Rugged Leather", [7078] = "Essence of Fire", [7080] = "Essence of Water", [7067] = "Elemental Earth", [7068] = "Elemental Fire",
	[2770] = "Copper Ore", [2771] = "Tin Ore", [2775] = "Silver Ore", [2772] = "Iron Ore", [2776] = "Gold Ore", [3858] = "Mithril Ore", [7911] = "Truesilver Ore", [11370] = "Dark Iron Ore", [10620] = "Thorium Ore", [2447] = "Peacebloom", [765] = "Silverleaf",
	[2449] = "Earthroot", [785] = "Mageroyal", [2450] = "Briarthorn", [3820] = "Stranglekelp", [2453] = "Bruiseweed", [3355] = "Wild Steelbloom", [3369] = "Grave Moss", [3356] = "Kingsblood", [3357] = "Liferoot", [3818] = "Fadeleaf", [3821] = "Goldthorn",
	[3358] = "Khadgar's Whisker", [3819] = "Wintersbite", [4625] = "Firebloom", [8831] = "Purple Lotus", [8836] = "Arthas' Tears", [8838] = "Sungrass", [8839] = "Blindweed", [8845] = "Ghost Mushroom", [8846] = "Gromsblood", [13464] = "Golden Sansam",
	[13463] = "Dreamfoil", [13465] = "Mountain Silversage", [13466] = "Plaguebloom", [13467] = "Icecap",
	[7069] = "Elemental Air", [7070] = "Elemental Water", [14256] = "Felcloth", [20404] = "Encrypted Twilight Text" }
local ART = { [2770] = "INV_Ore_Copper_01", [2771] = "INV_Ore_Tin_01", [2775] = "INV_Stone_16", [2772] = "INV_Ore_Iron_01", [2776] = "INV_Ore_Copper_01", [3858] = "INV_Ore_Mithril_02", [7911] = "INV_Ore_TrueSilver_01", [11370] = "INV_Ore_Mithril_01",
	[10620] = "INV_Ore_Thorium_02", [2447] = "INV_Misc_Flower_02", [765] = "INV_Misc_Herb_10", [2449] = "INV_Misc_Herb_07", [785] = "INV_Jewelry_Talisman_03", [2450] = "INV_Misc_Root_01", [3820] = "INV_Misc_Herb_11", [2453] = "INV_Misc_Herb_01",
	[3355] = "INV_Misc_Flower_01", [3369] = "INV_Misc_Dust_02", [3356] = "INV_Misc_Herb_03", [3357] = "INV_Misc_Root_02", [3818] = "INV_Misc_Herb_12", [3821] = "INV_Misc_Herb_15", [3358] = "INV_Misc_Herb_08", [3819] = "INV_Misc_Flower_03",
	[4625] = "INV_Misc_Herb_19", [8831] = "INV_Misc_Herb_17", [8836] = "INV_Misc_Herb_13", [8838] = "INV_Misc_Herb_18", [8839] = "INV_Misc_Herb_14", [8845] = "INV_Mushroom_08", [8846] = "INV_Misc_Herb_16", [13464] = "INV_Misc_Herb_SansamRoot",
	[13463] = "INV_Misc_Herb_DreamFoil", [13465] = "INV_Misc_Herb_MountainSilverSage", [13466] = "INV_Misc_Herb_PlagueBloom", [13467] = "INV_Misc_Herb_IceCap", [2589] = "INV_Fabric_Linen_01", [2592] = "INV_Fabric_Wool_01", [4306] = "INV_Fabric_Silk_01", [4338] = "INV_Fabric_Mageweave_01", [14047] = "INV_Fabric_PurpleFire_01" }
local CUT = 0.95 -- the auction house keeps a twentieth
local COUNTS, SURE = 600, 1800 -- seconds at a spot before your own numbers count, and before they're all that counts
local QUIET = 180 -- seconds without a fight or a find: you're off doing something else

function G.ItemName(id)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, name = pcall(info or error, id)
	return ok and U.SafeString(name) or NAMES[id] or ("item " .. id)
end
function G.ItemIcon(id)
	local fn = C_Item and C_Item.GetItemIconByID or GetItemIcon
	local ok, tex = pcall(fn or error, id)
	return ok and tex or (ART[id] and Icon(ART[id])) or Icon("INV_Misc_Bag_10")
end

-- What one is worth in copper, and true when that's an auction price (Auctionator's, the house's cut taken off).
function G.Price(id)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	local ah
	if api and api.GetAuctionPriceByItemID then
		local ok, p = pcall(api.GetAuctionPriceByItemID, "MarchingOrders", id)
		ah = ok and Num(p) and p * CUT or nil
	end
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, vendor = pcall(function() return (select(11, info(id))) end)
	vendor = ok and Num(vendor) or VENDOR[id] or 0
	if ah and ah > vendor then return ah, true end
	return vendor, false
end

------------------------------------------------------------------------
-- The spots
------------------------------------------------------------------------
local function Key(s)
	if s.skin then return string.format("skin:%d:%.1f:%.1f", s[1], s[2], s[3]) end
	if s.path then return string.format("%s:%d:%d", s.prof, s[1], s.need) end
	return string.format("%d:%d:%d", s[1], math.floor(s[2] + 0.5), math.floor(s[3] + 0.5))
end

local function Skill(name)
	for _, p in ipairs(ns.Professions and ns.Professions.List() or {}) do if p.name == name then return p.rank end end
end

-- A loop through a zone's ore or herbs (Data/GatherRuns.lua) as a spot: the same fields, plus the way round. nodes = { { name, item,
-- skill, share in percent, how many you'll meet once round } }. The data lists where each kind can stand. Herbs have places of their
-- own; ore takes turns in the same ones, and silver, gold and truesilver only turn up now and then (CMaNGOS classic-db: 6% of their
-- places are filled at a time, 10 to 18% of the others').
local runs = {}
local RARE = { [2775] = 0.4, [2776] = 0.5, [7911] = 0.4 }
local function RunSpot(i)
	if runs[i] then return runs[i] end
	local r = ns.GatherRuns[i]
	local names, gives, path, nodes = {}, {}, {}, {}
	for x, y in r[7]:gmatch("(%d+),(%d+)") do path[#path + 1] = { tonumber(x) / 1000, tonumber(y) / 1000 } end
	local most, sum = 100, 0
	if r[2] == "Mining" then
		most = 0
		for _, n in ipairs(r[6]) do most = math.max(most, n[4]) end
	end
	for k, n in ipairs(r[6]) do -- (about half the stops have something standing there)
		nodes[k] = { n[1], n[2], n[3], 0, #path * 0.45 * n[4] / most * (RARE[n[2]] or 1) }
		sum = sum + nodes[k][5]
	end
	local fit = math.min(1, #path * 0.8 / math.max(1, sum))
	for _, n in ipairs(nodes) do n[4], n[5] = math.floor(n[5] / sum * 100 + 0.5), n[5] * fit end
	table.sort(nodes, function(a, b) if a[5] ~= b[5] then return a[5] > b[5] end return a[3] > b[3] end)
	for _, n in ipairs(nodes) do
		names[#names + 1] = n[1]
		gives[#gives + 1], gives[#gives + 2] = n[2], n[4]
	end
	local z = ns.ZoneLevels and ns.ZoneLevels[r[1]]
	local lo, hi = z and (z[1] or z.min) or 1, z and (z[2] or z.max) or 60
	runs[i] = { r[1], path[1][1] * 100, path[1][2] * 100, lo, hi, r[4], "r", table.concat(names, ", "), gives, path = path, prof = r[2], need = r[3], length = r[5], nodes = nodes }
	return runs[i]
end

-- Whose land it is: the other side's guards and players leave nobody of your level alone there.

local LAND = { A = " 1426 1429 1432 1433 1436 1438 1439 ", H = " 1411 1412 1413 1420 1421 " }
function G.Foreign(map)
	local other = UnitFactionGroup and UnitFactionGroup("player") == "Horde" and LAND.A or LAND.H
	local z = ns.ZoneLevels and ns.ZoneLevels[map]
	return other:find(" " .. map .. " ", 1, true) ~= nil and ns.PlayerLevel() < (z and z[2] or 20) + 15
end

-- The loops of a gathering skill you can do: { spot }, the ones that still give points first when `points` is set.
function G.Runs(prof, skill, points)
	local out, level = {}, ns.PlayerLevel()
	for i, r in ipairs(ns.GatherRuns or {}) do
		if r[2] == prof and r[3] <= skill and not G.Foreign(r[1]) then
			local s = RunSpot(i)
			local gain, can = 0, 0
			for _, n in ipairs(s.nodes) do
				if n[3] <= skill then
					can = can + n[4]
					gain = gain + n[4] * (skill < n[3] + 25 and 1 or skill < n[3] + 50 and 0.6 or skill < n[3] + 100 and 0.2 or 0)
				end
			end
			if s[4] <= level + 3 and can >= 40 and (not points or gain >= 25) then out[#out + 1] = { spot = s, gain = gain, can = can } end
		end
	end
	return out
end

G.YIELD = { Mining = 2.2, Herbalism = 4.4 }
-- Copper an hour by the sums: one kill after another at your own pace, with coins, vendor trash and what they drop.
function G.Estimate(s)
	if s.path then
		-- two or so from each node; the way round is most of the time
		local skill, worth, found = Skill(s.prof) or 0, 0, 0
		for _, n in ipairs(s.nodes) do if n[3] <= skill then worth, found = worth + G.Price(n[2]) * n[5], found + n[5] end end
		if found == 0 then return 0 end
		return worth * G.YIELD[s.prof] / (s.length * 1.25 / ns.Loop.Speed() + found * 12) * 3600 * (ns.char.goldRatio or 1)
	end
	local mob = (s[4] + s[5]) / 2
	local kill = ns.Loop.KillTime() * math.max(0.6, math.min(1.6, 1 + 0.06 * (mob - ns.PlayerLevel()))) + (s[7] == "b" and 4 or 0)
	local each = 0.36 * mob * mob * (s[7] == "b" and 0.3 or 1)
	for i = 1, #s[9], 2 do each = each + G.Price(s[9][i]) * s[9][i + 1] / 100 end
	each = math.max(each, s.pay or 0) -- (somebody farmed there and counted)
	return 3600 / kill * each * math.min(1, s[6] / 18) ^ 0.7 * (ns.char.goldRatio or 1)
end

-- Copper an hour at a spot, and the minutes of yours behind it (0: only an estimate).
function G.PerHour(s)
	local mine = ns.char.goldSpots and ns.char.goldSpots[Key(s)]
	local guess = G.Estimate(s)
	if not mine or mine.t < COUNTS then return guess, 0 end
	local sure = math.min(1, mine.t / SURE)
	return mine.c / mine.t * 3600 * sure + guess * (1 - sure), math.floor(mine.t / 60)
end

-- The spots for you, best first, the trip there counted in: { { spot, key, perHour, minutes, seconds, leg, score } }.
local listed, listedAt
function G.List(most)
	if listed and GetTime() - listedAt < 10 and GetTime() >= listedAt then return listed end
	local level, skin, side = ns.PlayerLevel(), Skill("Skinning"), UnitFactionGroup and UnitFactionGroup("player")
	local above = ns.Loop.Group() >= 3 and 2 or 1
	local pMap, px, py = ns.GetPlayerMapPos()
	local all = {}
	local function Add(s)
		local perHour, minutes = G.PerHour(s)
		local seconds, leg
		if px then seconds, leg = ns.Loop.TravelBetween(pMap, px, py, s[1], s[2] / 100, s[3] / 100) end
		all[#all + 1] = { spot = s, key = Key(s), perHour = perHour, minutes = minutes, seconds = seconds, leg = leg, score = perHour * 3600 / (3600 + (seconds or 1200)) }
	end
	for _, s in ipairs(ns.GoldSpots or {}) do
		local fits = s[5] <= level + above and s[5] >= level - 9 and (not s.side or s.side == side)
		if fits and s[7] == "b" then fits = skin ~= nil and skin >= (s[5] >= 20 and s[5] * 5 or (s[5] - 10) * 10) end
		if fits then Add(s) end
	end
	for _, prof in ipairs({ "Mining", "Herbalism" }) do
		local skill = Skill(prof)
		for _, r in ipairs(skill and G.Runs(prof, skill) or {}) do Add(r.spot) end
	end
	table.sort(all, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.key < b.key end)
	local out, zone, loops = {}, {}, {}
	for _, e in ipairs(all) do
		local prof = e.spot.prof
		local where = e.spot[1] .. (prof or "") -- two camps a zone, and one loop for each gathering skill
		zone[where] = (zone[where] or 0) + 1
		if zone[where] <= (prof and 1 or 2) then
			if #out < (most or 8) then
				out[#out + 1] = e
				if prof then loops[prof] = true end
			elseif prof and not loops[prof] then
				for i = #out, 1, -1 do if not out[i].spot.prof then table.remove(out, i) break end end
				out[#out + 1] = e
				loops[prof] = true
			end
		end
	end
	listed, listedAt = out, GetTime()
	return out
end

function G.Who(s) return (s[8]:match("^[^,]+")) end
-- Two camps of the same beasts in one zone: which is which. ("Elder Snow Leopard" stood in the list twice.)
local twins
local function Twin(s)
	if not twins then
		twins = {}
		local by = {}
		for _, o in ipairs(ns.GoldSpots or {}) do
			local k = o[1] .. ":" .. G.Who(o)
			by[k] = by[k] or { x = 0, y = 0 }
			local g = by[k]
			g[#g + 1], g.x, g.y = o, g.x + o[2], g.y + o[3]
		end
		for _, g in pairs(by) do
			for _, o in ipairs(#g > 1 and g or {}) do
				local dx, dy = o[2] - g.x / #g, o[3] - g.y / #g
				twins[o] = math.abs(dx) > math.abs(dy) and (dx > 0 and "east" or "west") or (dy > 0 and "south" or "north")
			end
		end
	end
	return twins[s]
end
-- What to call it: "Skullsplitter Warrior", "Elder Snow Leopard, north" or "Tin Vein loop".
function G.Title(s) return s.path and (G.Who(s) .. " loop") or G.Who(s) .. (Twin(s) and ", " .. Twin(s) or "") end
-- Minutes once round a loop.
function G.RoundTime(s) return math.max(1, math.floor((s.length * 1.25 / ns.Loop.Speed() + #s.path * 0.45 * 12) / 60 + 0.5)) end

-- A loop to go round for the skill's sake: the nearest good one. { spot, key, perHour, minutes, seconds, leg }.
function G.BestLoop(prof, skill)
	local pMap, px, py = ns.GetPlayerMapPos()
	local best
	for _, r in ipairs(G.Runs(prof, skill, true)) do
		local s = r.spot
		local seconds, leg
		if px then seconds, leg = ns.Loop.TravelBetween(pMap, px, py, s[1], s[2] / 100, s[3] / 100) end
		local score = r.gain * #s.path / (s.length / 7 + (seconds or 1200) * 0.5)
		if not best or score > best.score then
			local perHour, minutes = G.PerHour(s)
			best = { spot = s, key = Key(s), perHour = perHour, minutes = minutes, seconds = seconds, leg = leg, score = score }
		end
	end
	return best
end

-- "Silk Cloth, Felcloth" and so on, the ones worth the most first.
function G.Drops(s)
	local list = {}
	for i = 1, #s[9], 2 do list[#list + 1] = { s[9][i], s[9][i + 1], G.Price(s[9][i]) * s[9][i + 1] } end
	table.sort(list, function(a, b) return a[3] > b[3] end)
	return list
end

------------------------------------------------------------------------
-- A run
------------------------------------------------------------------------
-- ns.char.gold = { on, key, spot, t = seconds at it, coins, loot = { [item] = count }, began }
local bags, money, lastFind, questAt = nil, nil, nil, -10
local shops = {} -- windows that are open: a vendor, the mailbox, the auction house, a trade, the bank, a trainer

function G.On() return ns.char and ns.char.gold and ns.char.gold.on and true or false end

local function Changed()
	listed = nil
	ns:Fire("MarchingOrders_Gold")
	ns:Fire("MarchingOrders_Loop")
	ns.Waypoint.UpdateMapPin()
	ns:Fire("MarchingOrders_TargetChanged")
end

local function Snapshot()
	bags, money = ns.Helpers.BagCounts(), Num(GetMoney and GetMoney())
end

-- What the run has made: { seconds, coins, loot = copper, made, perHour or nil in the first two minutes, items = { { id, count, copper } }, there }.
function G.Run()
	local r = ns.char.gold
	if not r then return nil end
	local items, worth = {}, 0
	for id, n in pairs(r.loot or {}) do
		if n > 0 then
			local each = G.Price(id)
			items[#items + 1] = { id = id, count = n, copper = each * n }
			worth = worth + each * n
		end
	end
	table.sort(items, function(a, b) if a.copper ~= b.copper then return a.copper > b.copper end return a.id < b.id end)
	local made = (r.coins or 0) + worth
	return { seconds = r.t or 0, coins = r.coins or 0, loot = worth, made = made, items = items, perHour = (r.t or 0) >= 120 and made / r.t * 3600 or nil, spot = r.spot }
end

-- Put what this run made into what you know about the spot. Five minutes at least, or it says nothing.
local function Learn()
	local r, run = ns.char.gold, G.Run()
	if not (r and run) or run.seconds < 300 or r.climb then return run end -- (picked for the points, not the money)
	ns.char.goldSpots = ns.char.goldSpots or {}
	local guess = G.Estimate(r.spot)
	local mine = ns.char.goldSpots[r.key] or { t = 0, c = 0, n = 0 }
	mine.t, mine.c, mine.n, mine.at = mine.t + run.seconds, mine.c + run.made, mine.n + 1, time()
	ns.char.goldSpots[r.key] = mine
	if run.seconds >= COUNTS and guess > 0 then
		-- how far off the sums were, for the spots you haven't tried
		local ratio = run.made / run.seconds * 3600 / (guess / (ns.char.goldRatio or 1))
		ns.char.goldRatio = U.Round(math.max(0.3, math.min(3, (ns.char.goldRatio or 1) * 0.5 + ratio * 0.5)), 2)
	end
	return run
end

function G.Start(entry)
	entry = entry or G.List()[1]
	if not entry then return end
	if G.On() then G.Stop(true) end
	ns.Waypoint.ClearManual()
	ns.char.gold = { on = true, key = entry.key, spot = entry.spot, t = 0, coins = 0, loot = {}, began = time() }
	if entry.spot.path then ns.char.gold.at = G.Nearest(entry.spot) end
	if entry.climb then ns.Climb.Begin(entry) end
	lastFind = nil
	Snapshot()
	Changed()
end

function G.Stop(quiet)
	if not G.On() then return end
	local run = Learn()
	ns.char.gold.on = false
	if ns.char.gold.climb then
		if not quiet then ns.Climb.Told(run) end
	elseif run and run.seconds >= 120 and not quiet then
		local best = run.items[1]
		ns.Notify((run.spot.path and "Gathering: " or "Gold run: ") .. ns.Helpers.Money(math.floor(run.made)), string.format("%s, that's %s an hour.%s", U.FormatDuration(run.seconds), ns.Helpers.Money(math.floor(run.perHour or 0)),
			best and string.format(" Worth selling: %d %s.", best.count, G.ItemName(best.id)) or ""), Icon("INV_Misc_Coin_01"), "gold")
	end
	Changed()
end

-- On to the next spot on the list (crowded, camped, or just had enough of this one).
function G.Next()
	if not G.On() then return end
	if ns.char.gold.climb then return ns.Climb.Next() end
	local key = ns.char.gold.key
	listed = nil
	local list, at = G.List(), 0
	for i, e in ipairs(list) do if e.key == key then at = i end end
	G.Start(list[at + 1] or list[1])
end

-- The stop of a loop closest to you: where to get on.
function G.Nearest(s)
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, x, y = ns.MapToWorld(pMap, px, py)
	local best, bestD = 1, nil
	for i, p in ipairs(s.path) do
		local c, wx, wy = ns.MapToWorld(s[1], p[1], p[2])
		local d = pc and pc == c and U.Distance(x, y, wx, wy)
		if d and (not bestD or d < bestD) then best, bestD = i, d end
	end
	return best, bestD
end

-- On a loop: past this stop, or cut across to one of the next few? Then on to the one after.
local REACHED = 50
function G.Follow()
	local r = ns.char.gold
	local s = r and r.spot
	if not (G.On() and s.path) then return end
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, x, y = ns.MapToWorld(pMap, px, py)
	if not pc then return end
	for ahead = 0, 4 do
		local i = (r.at - 1 + ahead) % #s.path + 1
		local c, wx, wy = ns.MapToWorld(s[1], s.path[i][1], s.path[i][2])
		if c == pc and U.Distance(x, y, wx, wy) <= REACHED then
			r.at = i % #s.path + 1
			lastFind = GetTime()
			ns.Waypoint.UpdateMapPin()
			ns:Fire("MarchingOrders_TargetChanged")
			return true
		end
	end
end

-- For the arrow, before the quest planner's stop.
function G.Target()
	if not G.On() then return nil end
	local s = ns.char.gold.spot
	local teach = ns.char.gold.climb and ns.char.gold.climb.train
	if teach then return { mapID = teach.mapID, x = teach.x, y = teach.y, label = teach.npc .. " (" .. ns.char.gold.climb.prof .. " trainer)", loop = true, gold = true } end
	if s.path then
		local p = s.path[ns.char.gold.at or 1] or s.path[1]
		return { mapID = s[1], x = p[1], y = p[2], label = string.format("%s loop, stop %d of %d", s.prof, ns.char.gold.at or 1, #s.path), loop = true, gold = true }
	end
	return { mapID = s[1], x = s[2] / 100, y = s[3] / 100, label = G.Who(s), loop = true, gold = true, area = 80 }
end

-- Yards from the middle of the camp, or nil on another continent.
function G.Yards()
	local t = G.Target()
	if not t then return nil end
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, x, y = ns.MapToWorld(pMap, px, py)
	local tc, tx, ty = ns.MapToWorld(t.mapID, t.x, t.y)
	return pc and pc == tc and U.Distance(x, y, tx, ty) or nil
end

local function Find() lastFind = GetTime() end

-- Counting. Shops, mail, trades and quest rewards aren't farming, and selling what was already counted isn't new money.
function G.OnMoney()
	local now = Num(GetMoney and GetMoney())
	if not now then return end
	if G.On() and money and now > money and not next(shops) and GetTime() - questAt > 2 then
		ns.char.gold.coins = (ns.char.gold.coins or 0) + now - money
		Find()
	end
	money = now
end

function G.OnBags()
	if not G.On() then bags = nil return end
	local now = ns.Helpers.BagCounts()
	if G.On() and bags and not next(shops) and GetTime() - questAt > 2 then
		local loot = ns.char.gold.loot
		for id, n in pairs(now) do
			local more = n - (bags[id] or 0)
			if more > 0 then
				loot[id] = (loot[id] or 0) + more
				Find()
			elseif more < 0 and loot[id] then loot[id] = math.max(0, loot[id] + more) end
		end
		for id, n in pairs(bags) do if not now[id] and loot[id] then loot[id] = math.max(0, loot[id] - n) end end
	end
	bags = now
end

local lastTick
function G.Tick()
	local now = GetTime()
	local dt = lastTick and now - lastTick or 0
	lastTick = now
	if not G.On() or dt <= 0 or dt > 30 then return end
	G.Follow()
	ns.Climb.Check()
	if lastFind and now - lastFind < QUIET then ns.char.gold.t = (ns.char.gold.t or 0) + dt end
	ns:Fire("MarchingOrders_GoldTick")
end

for show, hide in pairs({ MERCHANT_SHOW = "MERCHANT_CLOSED", MAIL_SHOW = "MAIL_CLOSED", AUCTION_HOUSE_SHOW = "AUCTION_HOUSE_CLOSED", TRADE_SHOW = "TRADE_CLOSED", BANKFRAME_OPENED = "BANKFRAME_CLOSED",
	TRAINER_SHOW = "TRAINER_CLOSED" }) do
	ns:On(show, function() shops[show] = true end)
	ns:On(hide, function()
		-- (the last sale lands a moment after the window is gone)
		ns.After(0.5, function() shops[show] = nil if not next(shops) then Snapshot() end end)
	end)
end
ns:On("QUEST_TURNED_IN", function() questAt = GetTime() end)
ns:On("PLAYER_MONEY", G.OnMoney)
ns:On("BAG_UPDATE_DELAYED", G.OnBags)
ns:On("PLAYER_REGEN_DISABLED", function()
	if not G.On() then return end
	local yards = G.Yards()
	if yards and yards < 500 then Find() end -- a fight near the camp: the clock runs
end)
ns:On("MarchingOrders_Ready", function()
	Snapshot()
	shops = {}
	C_Timer.NewTicker(2, ns.Protect(G.Tick))
	if G.On() then ns.After(1, Changed) end
end)

G.Changed, G.Key, G.Skill = Changed, Key, Skill
function G.Reset() listed, bags, money, lastFind, questAt, lastTick, shops, runs, twins = nil, nil, nil, nil, -10, nil, {}, {}, nil ns.Climb.Reset() end -- tests

------------------------------------------------------------------------
-- Leveling a gathering skill

-- . Beasts from every camp in the world (ns.SkinCamps), ore and herbs from the loops: what's orange for your exact skill,
-- the trip counted in. A run is a gold run with `climb` set: what you gather still counts as money, the box shows your points, and
-- the arrow moves on by itself when something else is quicker. The next rank's trainer is on the way. (Crafts: Core/Crafts.lua.)
------------------------------------------------------------------------
local Climb = {}
ns.Climb = Climb
Climb.PROFS = { Skinning = "INV_Misc_Pelt_Wolf_01", Mining = "Trade_Mining", Herbalism = "Trade_Herbalism" }
local function Art(prof) return Icon(Climb.PROFS[prof] or "INV_Misc_Gear_01") end

-- The skill a beast takes: nothing up to level 10, (level - 10) x 10 below 20, level x 5 from there on.
local function Need(level) return level <= 10 and 0 or level < 20 and (level - 10) * 10 or level * 5 end
function Climb.Need(level) return math.max(1, Need(level)) end
function Climb.Tint(need, skill)
	local over = skill - need
	return over < 0 and "red" or over < 25 and "orange" or over < 50 and "yellow" or over < 100 and "green" or "gray"
end
function Climb.Color(level, skill) return Climb.Tint(Need(level), skill) end

-- The chance of a point: by the book, and for skins more and more by your own.
local ODDS = { orange = 1, yellow = 0.7, green = 0.25, gray = 0, red = 0 }
function Climb.Odds(color)
	local mine = ns.char and ns.char.skinOdds and ns.char.skinOdds[color]
	return mine and (ODDS[color] * 20 + mine.up) / (20 + mine.n) or ODDS[color]
end

function Climb.Mine(prof)
	for _, p in ipairs(ns.Professions and ns.Professions.List() or {}) do if p.name == prof then return p end end
end

-- What a spot has, by the skill it takes: { need, how many, need, how many, ... }, and all of them together.
local function Mix(s)
	if s.mix then return s.mix end
	local by, out, all = {}, {}, 0
	local function Put(need, n) by[need], all = (by[need] or 0) + n, all + n end
	if s.path then
		for _, n in ipairs(s.nodes) do Put(n[3], n[5] or #s.path * 0.45 * n[4] / 100) end
	else
		for i = 1, #s.who, 4 do
			local lo, hi, n = s.who[i + 1], s.who[i + 2], s.who[i + 3]
			for level = lo, hi do Put(Need(level), n / (hi - lo + 1)) end
		end
	end
	for need in pairs(by) do out[#out + 1] = need end
	table.sort(out)
	for i = #out, 1, -1 do out[i * 2 - 1], out[i * 2] = out[i], by[out[i]] end
	s.mix, s.all = out, all
	return out
end

-- How many of a spot's have this color at a skill, and how many you can take at all.
local BAND = { orange = { 0, 24 }, yellow = { 25, 49 }, green = { 50, 99 }, gray = { 100, 999 }, red = { -999, -1 } }
local function Of(s, skill, color)
	local mix, n, can, lo, hi = Mix(s), 0, 0, BAND[color][1], BAND[color][2]
	for i = 1, #mix, 2 do
		local over = skill - mix[i]
		if over >= lo and over <= hi then n = n + mix[i + 1] end
		if over >= 0 then can = can + mix[i + 1] end
	end
	return n, can
end
Climb.Of = Of

-- What to call a spot's color: the one most of it has.
function Climb.SpotColor(s, skill)
	local best, most = "gray", 0
	for _, c in ipairs({ "orange", "yellow", "green", "gray", "red" }) do
		local n = Of(s, skill, c)
		if n > most then best, most = c, n end
	end
	return best
end

-- The skill from which you can take all of it, and up to which half of what you can take is orange.
function Climb.Range(s)
	local mix = Mix(s)
	local low, high = math.max(1, mix[1]), math.max(1, mix[#mix - 1])
	if not s.top then
		for skill = low, high + 26 do
			local n, can = Of(s, skill, "orange")
			if can > 0 and n >= can / 2 then s.top = skill + 1 end
		end
	end
	return high, s.top or high
end

-- Seconds a point if you stay as long as that's worth it, the trip counted in, and the skill to leave at. nil: no points there.
-- A skin takes the fight (most are far below you), the knife and the walk to the next, and never less than they need to come back;
-- a loop is the way round shared by what stands on it.
local you = {} -- your kill time, speed and level (asking for them is slow)
local function You()
	if not you.at or GetTime() - you.at > 20 or GetTime() < you.at then
		you.at, you.kill, you.speed, you.level = GetTime(), ns.Loop.KillTime(), ns.Loop.Speed(), ns.PlayerLevel()
		you.orange, you.yellow, you.green = Climb.Odds("orange"), Climb.Odds("yellow"), Climb.Odds("green")
	end
	return you
end
function Climb.Pace(s, skill, trip, cap)
	local me, mix = You(), Mix(s)
	local kill = me.kill * math.max(0.25, math.min(1.6, 1 + 0.06 * ((s[4] + s[5]) / 2 - me.level)))
	local walk = 230 / me.speed * (s.wet and 1.7 or 1)
	local round = s.path and s.length * 1.25 / me.speed
	local orange, yellow, green = round and 1 or me.orange, round and 0.7 or me.yellow, round and 0.25 or me.green
	local t, best, leave = trip or 0, nil, skill
	for at = skill, math.min(cap, skill + 70) - 1 do
		local can, gain = 0, 0
		for i = 1, #mix, 2 do
			local over = at - mix[i]
			if over >= 0 then
				can = can + mix[i + 1]
				gain = gain + mix[i + 1] * (over < 25 and orange or over < 50 and yellow or over < 100 and green or 0)
			end
		end
		if can < 1 or gain / can < (best and 0.45 or 0.02) then break end -- (never on into the greens)
		t = t + (round and round / can + 10 or math.max(kill * (1 + 0.4 * (s.others or 0) / can) + 4 + walk / math.sqrt(can), 270 / can)) / (gain / can)
		local per = t / (at - skill + 1)
		if best and per > best * 1.15 then break end
		if not best or per < best then best, leave = per, at + 1 end
	end
	return best, leave
end

-- What the corpses said (Climb.Learn): this one can't be skinned, whatever the list says.
local function Barred(name)
	local k = ns.db and ns.db.skins and ns.db.skins[name]
	return k and (k.no or 0) >= 2 and not k.yes or false
end
Climb.Barred = Barred

local LEATHER = { { 17, 2318 }, { 27, 2319 }, { 37, 4234 }, { 48, 4304 }, { 99, 8170 } }
local camps = {}
local function Camp(i) -- as a gold spot, so that a run can use it; false: nothing there you can skin
	if camps[i] ~= nil then return camps[i] end
	local c = ns.SkinCamps[i]
	local who, names, lo, hi, n, others, item = {}, {}, 99, 0, 0, c.others or 0, nil
	for k = 1, #c[4], 4 do
		if Barred(c[4][k]) then others = others + c[4][k + 3]
		else
			names[#names + 1] = c[4][k]
			for q = k, k + 3 do who[#who + 1] = c[4][q] end
			lo, hi, n = math.min(lo, c[4][k + 1]), math.max(hi, c[4][k + 2]), n + c[4][k + 3]
		end
	end
	for _, l in ipairs(LEATHER) do if not item and (lo + hi) / 2 < l[1] then item = l[2] end end
	camps[i] = n > 0 and { c[1], c[2], c[3], lo, hi, n, "b", table.concat(names, ", "), { item, 90 }, new = c.new, side = c.side, who = who, others = others > 0 and others or nil, wet = c.wet, skin = true } or false
	return camps[i]
end

-- Every spot of a profession that fits your level and side.
local function Spots(prof)
	local out, level, side = {}, ns.PlayerLevel(), UnitFactionGroup and UnitFactionGroup("player")
	if prof == "Skinning" then
		local top = level + (ns.Loop.Group() >= 2 and 2 or 1)
		for i in ipairs(ns.SkinCamps or {}) do
			local s = Camp(i)
			if s and s[5] <= top and (not s.side or s.side == side) then out[#out + 1] = s end
		end
	else
		for i, r in ipairs(ns.GatherRuns or {}) do
			if r[2] == prof and not G.Foreign(r[1]) then
				local s = RunSpot(i)
				if s[4] <= level + 3 then out[#out + 1] = s end
			end
		end
	end
	return out
end

-- "Vicious Gray Bears and Starving Mountain Lions": what you can take there, and the levels, "22-24".
function Climb.Names(s, skill, most)
	local out = {}
	if s.path then
		for _, n in ipairs(s.nodes) do if #out < (most or 2) and (not skill or skill >= n[3]) then out[#out + 1] = n[1] end end
	else
		for i = 1, #s.who, 4 do if #out < (most or 2) and (not skill or skill >= Need(s.who[i + 1])) then out[#out + 1] = U.Many(s.who[i]) end end
	end
	return #out > 0 and table.concat(out, #out == 2 and " and " or ", ") or G.Who(s)
end
function Climb.Levels(s) return s[4] == s[5] and tostring(s[4]) or (s[4] .. "-" .. s[5]) end

-- The spots for a skill, quickest points first: { { spot, key, per = seconds a point, leave = the skill to leave at, seconds, leg } }.
-- From where you stand, or from map, x, y. Orange ones: a yellow spot only gets ahead when it's a lot closer.
local DULL, DULL_LOOP = 1.6, 1.2
local UNSURE = 1.25 -- beasts only seen on Forever: by their family you can skin them, but nobody has written it down
local ranked = {}
function Climb.List(prof, skill, cap, map, x, y)
	local mine = not map
	if mine then
		local r = ranked[prof]
		if r and r.skill == skill and GetTime() - r.at < 15 and GetTime() >= r.at then return r.list end
		map, x, y = ns.GetPlayerMapPos()
	end
	local pc, px, py = ns.MapToWorld(map, x, y)
	local all = {}
	for _, s in ipairs(Spots(prof)) do
		local orange, can = Of(s, skill, "orange")
		local good = orange >= s.all / 2
		if can >= (s.path and 4 or 5) and (good or can >= s.all / 2 and (orange + Of(s, skill, "yellow") >= can / 2 or s.path and Of(s, skill, "gray") < can / 2)) then -- (between tin and iron there's nothing but greens)
			local c, wx, wy = ns.MapToWorld(s[1], s[2] / 100, s[3] / 100)
			local guess = pc and c == pc and U.Distance(px, py, wx, wy) / 14 or 700 -- (you'd fly the far ones)
			local per = Climb.Pace(s, skill, guess, cap or 300)
			if per then all[#all + 1] = { spot = s, key = Key(s), climb = prof, dull = (good and 1 or s.path and DULL_LOOP or DULL) * (s.new and UNSURE or 1) } all[#all].guess = per * all[#all].dull end
		end
	end
	table.sort(all, function(a, b) if a.guess ~= b.guess then return a.guess < b.guess end return a.key < b.key end)
	local out = {}
	for i, e in ipairs(all) do
		if i > 16 then break end
		if map then e.seconds, e.leg = ns.Loop.TravelBetween(map, x, y, e.spot[1], e.spot[2] / 100, e.spot[3] / 100) end
		e.per, e.leave = Climb.Pace(e.spot, skill, e.seconds or 900, cap or 300)
		out[#out + 1] = e
	end
	table.sort(out, function(a, b) if a.per * a.dull ~= b.per * b.dull then return a.per * a.dull < b.per * b.dull end return a.key < b.key end)
	if mine then ranked[prof] = { list = out, at = GetTime(), skill = skill } end
	return out
end

-- The skinning camps in one zone: { { spot, color, from, to } }, the ones closest to your skill first.
function Climb.Here(mapID, skill)
	local out, side = {}, UnitFactionGroup and UnitFactionGroup("player")
	for i, c in ipairs(ns.SkinCamps or {}) do
		local s = c[1] == mapID and (not c.side or c.side == side) and Camp(i)
		if s then
			local from, to = Climb.Range(s)
			out[#out + 1] = { spot = s, color = Climb.SpotColor(s, skill), from = math.min(from, to), to = to, off = skill < from and from - skill or skill >= to and (skill - to) * 2 + 1 or 0 }
		end
	end
	table.sort(out, function(a, b) if a.off ~= b.off then return a.off < b.off end return a.spot[6] > b.spot[6] end)
	return out
end

-- A spot that's orange for ten points more and at most four minutes away: worth it as soon as the one you're at turns yellow.
local NEAR = 240
local function Orange(list, skill, not1, not2)
	local best, least
	for _, e in ipairs(list) do
		if e.key ~= not1 and not (not2 and not2[e.key]) and e.seconds and e.seconds <= NEAR and Climb.SpotColor(e.spot, skill) == "orange" then
			local _, top = Climb.Range(e.spot)
			local each = top - skill >= 10 and (e.seconds + 20) / (top - skill)
			if each and (not least or each < least) then best, least = e, each end
		end
	end
	return best
end

-- The next rank, when you can learn it already: { rank, name, learnAt, level, trainer }.
function Climb.Due(p)
	local r = ns.ProfGuide.NextRank(p)
	return r and p.rank >= r.learnAt and ns.PlayerLevel() >= (r.level or 0) and r or nil
end

-- The way up from here: { { from, to, entry } | { train = rank } | { gate = rank } | { wall = true } }.
local roads = {}
function Climb.Road(p, most)
	local map, x, y = ns.GetPlayerMapPos()
	local key = string.format("%d:%d:%s:%d", p.rank, p.max, tostring(map), ns.PlayerLevel())
	local had = roads[p.name]
	if had and had.key == key and GetTime() - had.at < 60 and GetTime() >= had.at then return had.list end
	local out, skill, max = {}, p.rank, p.max
	local e -- the next spot, when the last one already led to it
	for _ = 1, 30 do
		if skill >= 300 or #out >= (most or 6) then break end
		if skill >= max then
			local r = ns.ProfGuide.NextRank({ name = p.name, rank = skill, max = max })
			if not r or ns.PlayerLevel() < (r.level or 0) then out[#out + 1] = { gate = r or true, from = skill } break end
			out[#out + 1] = { train = r, from = skill }
			max, e = math.min(300, max + 75), nil
			if r.trainer then map, x, y = r.trainer.mapID, r.trainer.x, r.trainer.y end
		end
		e = e or map and Climb.List(p.name, skill, max, map, x, y)[1]
		if not e then
			if out[#out] and out[#out].train and #out > 1 then table.remove(out) end -- (the next rank wouldn't help yet)
			out[#out + 1] = { wall = true, from = skill }
			break
		end
		local s = e.spot
		local to, after = math.min(e.leave, max), nil
		map, x, y = s[1], s[2] / 100, s[3] / 100
		local _, top = Climb.Range(s)
		if top > skill and top < to then
			after = Orange(Climb.List(p.name, top, max, map, x, y), top, e.key)
			if after then to = top end
		end
		local last = out[#out]
		if last and last.entry and last.entry.key == e.key then last.to = to else out[#out + 1] = { from = skill, to = to, entry = e } end
		skill, e = to, after
	end
	roads[p.name] = { list = out, key = key, at = GetTime() }
	return out
end

------------------------------------------------------------------------
-- A run for the points
------------------------------------------------------------------------
local function Zone(s) return ns.MapName(s[1]) end
local function Minutes(seconds) return math.max(1, math.floor(seconds * 1.2 / 60 + 0.5)) end
-- on: seen from the spot before it on the way up, not from where you stand.
local function About(e, on)
	if not e.seconds then return "on the other continent" end
	if e.seconds < 90 then return on and "a short walk from there" or "right here" end
	return "about " .. Minutes(e.seconds) .. (on and " min from there" or " min away")
end
Climb.About = About

-- Worth learning the next rank on the way to this spot? Four minutes extra at most, unless you're at the limit already.
local function Teach(p, e)
	local r = Climb.Due(p)
	local t = r and r.trainer
	if not t then return nil end
	if p.rank >= p.max then return t end
	local map, x, y = ns.GetPlayerMapPos()
	if not map or not e.seconds or e.seconds < 120 then return nil end
	local there = ns.Loop.TravelBetween(map, x, y, t.mapID, t.x, t.y)
	local on = ns.Loop.TravelBetween(t.mapID, t.x, t.y, e.spot[1], e.spot[2] / 100, e.spot[3] / 100)
	return there and on and there + on - e.seconds <= 240 and t or nil
end

-- For the review (testers): "when|skill|points|what|where", the last 60.
local function Note(p, what, s)
	if not (ns.Tour and ns.Tour.Tester and ns.Tour.Tester()) then return end
	local log = ns.char.climbLog or {}
	ns.char.climbLog = log
	log[#log + 1] = string.format("%d|%s|%d|%s|%s", time(), p.name, p.rank, what, s and string.format("%s %d %.1f,%.1f %s", Climb.SpotColor(s, p.rank), s[1], s[2], s[3], s[8]) or "")
	while #log > 60 do table.remove(log, 1) end
end

-- What you're leveling on a run, or nil.
function Climb.On() return G.On() and ns.char.gold.climb and ns.char.gold.climb.prof or nil end

function Climb.Begin(e) -- (from G.Start)
	local p = Climb.Mine(e.climb)
	if not p then return end
	ns.char.gold.climb = { prof = e.climb, from = p.rank, rank = p.rank, max = p.max, no = {}, train = Teach(p, e) }
	Note(p, "start", e.spot)
end

function Climb.Start(prof, e)
	local p = Climb.Mine(prof)
	if not p then return end
	e = e or Climb.List(prof, p.rank, 300)[1]
	if e then G.Start(e) else Climb.Wall(p) end
end

-- As far as your own level goes.
function Climb.Wall(p)
	local text = p.rank >= 300 and "As high as it goes." or p.name == "Skinning" and "That's as far as your level goes: the beasts that would still teach you something are above it. Skin what you kill while questing, and it keeps up from here."
		or "Nothing on file teaches you more at your level right now. Take what you pass while questing."
	ns.Notify(p.name .. " " .. p.rank, text, Art(p.name), "professions")
end

local lookedAt
local function Move(e, p)
	local r = ns.char.gold
	r.key, r.spot, r.climb.train = e.key, e.spot, Teach(p, e)
	r.at = e.spot.path and G.Nearest(e.spot) or nil
	lookedAt = GetTime()
	Note(p, "move", e.spot)
	Changed()
end

-- "Next": this one is crowded, or you've had enough of it.
function Climb.Next()
	local r = ns.char.gold
	local p = r and r.climb and Climb.Mine(r.climb.prof)
	if not p then return end
	r.climb.no[r.key] = true
	for _, e in ipairs(Climb.List(p.name, p.rank, 300)) do if not r.climb.no[e.key] then return Move(e, p) end end
	r.climb.no = {} -- been everywhere: start over
	local e = Climb.List(p.name, p.rank, 300)[1]
	if e then Move(e, p) end
end

-- The camp you're at, as the list has it now: after an update, or when a beast turned out to be one you can't skin. false: gone.
local fresh
local function Renew(r)
	fresh = true
	if not r.spot.skin then return true end
	for i, c in ipairs(ns.SkinCamps or {}) do
		local s = c[1] == r.spot[1] and Camp(i)
		if s and Key(s) == r.key then r.spot = s return s[6] >= 5 end
	end
	return false
end

-- Every two seconds on a run: a point more? Then see whether this is still the place to be.
function Climb.Check()
	local r = ns.char.gold
	local k = r and r.climb
	if not (G.On() and k) or (InCombatLockdown and InCombatLockdown()) or (UnitOnTaxi and UnitOnTaxi("player")) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return end
	local p = Climb.Mine(k.prof)
	if not p then return end
	if not fresh and not Renew(r) then
		local e = Climb.List(p.name, p.rank, 300)[1]
		if e then return Move(e, p) end
		G.Stop(true)
		return Climb.Wall(p)
	end
	local taught = p.max > (k.max or p.max)
	if p.rank ~= k.rank or p.max ~= k.max then k.rank, k.max, lookedAt = p.rank, p.max, nil end
	if lookedAt and GetTime() - lookedAt < 30 and GetTime() >= lookedAt then return end
	lookedAt = GetTime()
	if p.rank >= 300 then G.Stop(true) return Climb.Wall(p) end
	if k.train then
		if not taught and Climb.Due(p) then return end -- still on the way there
		k.train = nil
	end
	if p.rank >= p.max then
		local due, limit = Climb.Due(p), string.format("%s %d is your limit", p.name, p.rank)
		if due and due.trainer then
			k.train = due.trainer
			Note(p, "trainer")
			ns.Notify(limit, string.format("Learn %s %s from %s, %s. Then it goes on.", due.name, p.name, due.trainer.npc, due.trainer.place), Art(p.name), "professions")
			return Changed()
		end
		local next = ns.ProfGuide.NextRank(p)
		ns.Notify(limit, next and (next.level or 0) > ns.PlayerLevel() and string.format("%s %s needs level %d. Until then it can't go up.", next.name, p.name, next.level)
			or string.format("Learn %s %s first: any %s trainer in a city.", next and next.name or "the next rank of", p.name, p.name), Art(p.name), "professions")
		return G.Stop(true)
	end
	local far, trip = G.Yards(), 0
	if not far or far > 250 then
		local map, x, y = ns.GetPlayerMapPos()
		trip = map and ns.Loop.TravelBetween(map, x, y, r.spot[1], r.spot[2] / 100, r.spot[3] / 100) or 900
	end
	local here = Climb.Pace(r.spot, p.rank, trip, 300)
	local color = Climb.SpotColor(r.spot, p.rank)
	local list = Climb.List(p.name, p.rank, 300)
	local best = color ~= "orange" and color ~= "red" and Orange(list, p.rank, r.key, k.no) or nil
	local near = best ~= nil
	for _, e in ipairs(list) do if not best and e.key ~= r.key and not k.no[e.key] then best = e end end
	local dull = color == "green" or color == "gray"
	if best and (near or not here or dull and Climb.SpotColor(best.spot, p.rank) ~= color or best.per * best.dull * 1.2 < here * (color == "orange" and 1 or r.spot.path and DULL_LOOP or DULL)) then
		Move(best, p)
		local _, top = Climb.Range(best.spot)
		ns.Notify(string.format("%s %d: time to move on", p.name, p.rank), string.format("%s Next: %s, %s, %s.%s", color == "orange" and "There's a quicker place close by." or (best.spot.path and "This loop is " or "The beasts here are ") .. color .. " now.",
			Climb.Names(best.spot, p.rank), Zone(best.spot), About(best), top > p.rank and string.format(" Orange until %d.", top) or ""), Art(p.name), "professions")
	elseif not best and (dull or not here) then
		G.Stop(true)
		Climb.Wall(p)
	end
end

-- The end of a run: the points, the time, what's in your bags.
function Climb.Told(run)
	local k = ns.char.gold.climb
	local p = k and Climb.Mine(k.prof)
	local up = p and p.rank - k.from or 0
	if p then Note(p, string.format("end +%d in %d s", up, run and run.seconds or 0), ns.char.gold.spot) end
	if not p or not (run and run.seconds >= 60) and up < 1 then return end
	local best = run and run.items[1]
	ns.Notify(string.format("%s %d%s", p.name, p.rank, up > 0 and string.format(": %d point%s", up, up == 1 and "" or "s") or ""), string.format("%s at it.%s", U.FormatDuration(run and run.seconds or 0),
		best and best.copper > 0 and string.format(" In your bags: %d %s and more, about %s in all.", best.count, G.ItemName(best.id), ns.Helpers.Money(math.floor(run.made))) or ""), Art(p.name), "professions")
end

------------------------------------------------------------------------
-- Your own odds with the knife, and a word when you're skinning greens without a run
------------------------------------------------------------------------
local knife, plain, plainAt
local function IsSkinning(id)
	return U.AreNumbers(id) and ns.Fights.SpellName(id) == "Skinning"
end

function Climb.Count(level, rank, up)
	local color = Climb.Color(level, rank)
	if ODDS[color] and color ~= "red" then
		ns.char.skinOdds = ns.char.skinOdds or {}
		local o = ns.char.skinOdds[color] or { n = 0, up = 0 }
		if o.n >= 80 then o.n, o.up = o.n / 2, o.up / 2 end -- the last skins say more than the first
		o.n, o.up = o.n + 1, o.up + (up and 1 or 0)
		ns.char.skinOdds[color] = o
	end
	plain = (color == "green" or color == "gray") and (plain or 0) + 1 or 0
	if plain < 4 or Climb.On() or not ns.db.options.profTips or (plainAt and GetTime() - plainAt < 1200 and GetTime() >= plainAt) then return end
	local p = Climb.Mine("Skinning")
	local e = p and p.rank < p.max and Climb.List("Skinning", p.rank, 300)[1]
	if not e then return end
	plainAt, plain = GetTime(), 0
	ns.Notify("These are " .. color .. " for your Skinning", string.format("%s Orange for you at %d: %s, %s, %s. Click to go there.", color == "green" and "Only about one in four gives a point." or "They don't give points anymore.",
		p.rank, Climb.Names(e.spot, p.rank), Zone(e.spot), About(e)), Art("Skinning"), "professions", function() Climb.Start("Skinning", e) end)
end

------------------------------------------------------------------------
-- The corpses know best
-- . Once a corpse is empty the game writes "Skinnable" on it, or it doesn't:
-- two empty ones without it and that beast is off every list, for all your characters; one time with it puts it back.
------------------------------------------------------------------------
local function Corpse(unit) -- guid, name, level
	local ok, guid, name, level = pcall(function()
		if UnitExists(unit) and UnitIsDead(unit) and not (UnitIsPlayer and UnitIsPlayer(unit)) then return UnitGUID and UnitGUID(unit) or nil, (UnitName(unit)), UnitLevel(unit) end
	end)
	if ok then return U.SafeString(guid), U.SafeString(name), Num(level) end
end

-- true or false; nil: the game doesn't say.
local function Written(unit)
	local word = U.SafeString(UNIT_SKINNABLE_LEATHER) or "Skinnable"
	local ok, data = pcall(C_TooltipInfo and C_TooltipInfo.GetUnit or error, unit)
	local lines = ok and type(data) == "table" and data.lines
	if type(lines) ~= "table" or not lines[1] then return nil end
	for _, line in ipairs(lines) do
		local text = U.SafeString(line.leftText)
		if text and U.StripColors(text):find(word, 1, true) then return true end
	end
	return false
end

function Climb.Learn(name, yes, level, sure)
	if not (ns.db and name) then return end
	ns.db.skins = ns.db.skins or {}
	local k, was = ns.db.skins[name] or {}, Barred(name)
	if yes then k.yes = (k.yes or 0) + 1 else k.no = (k.no or 0) + (sure and 2 or 1) end
	k.l = level or k.l
	ns.db.skins[name] = k
	if Barred(name) == was then return end
	ranked, roads, camps, lookedAt, fresh = {}, {}, {}, nil, nil
	if yes then return end
	local known
	for _, c in ipairs(ns.SkinCamps or {}) do for i = 1, #c[4], 4 do known = known or c[4][i] == name end end
	if known then ns.Notify(U.Many(name) .. " can't be skinned", "Good to know: they're off your list from now on.", Art("Skinning"), "professions") end
	if Climb.On() == "Skinning" then Climb.Check() Changed() end
end

local emptied, counted, taking = {}, {}, nil -- corpses you took everything from; the ones already looked at; { the one that's open, slots left }
local function Look(late)
	if not Climb.Mine("Skinning") then return end
	for _, unit in ipairs({ "mouseover", "target" }) do
		local guid, name, level = Corpse(unit)
		if guid and name and not counted[guid] then
			local yes = Written(unit)
			if yes or yes == false and late and emptied[guid] then
				counted[guid] = true
				Climb.Learn(name, yes, level)
			end
		end
	end
end
Climb.Look = Look
local function Taking()
	local n, from = Num(GetNumLootItems and GetNumLootItems()) or 0, taking and taking.from or {}
	for i = 1, n do
		local ok, guid = pcall(GetLootSourceInfo or error, i)
		if ok and U.SafeString(guid) then from[guid] = true end
	end
	taking = { from = from, left = math.max(n, taking and taking.left or 0) }
end
ns:On("LOOT_READY", Taking)
ns:On("LOOT_OPENED", Taking)
ns:On("LOOT_SLOT_CLEARED", function() if taking then taking.left = taking.left - 1 end end)
ns:On("LOOT_CLOSED", function()
	local t = taking
	taking = nil
	if not t or t.left > 0 then return end -- (something is still in it, so it can't be skinned yet)
	for guid in pairs(t.from) do emptied[guid] = true end
	ns.After(0.4, Look)
	ns.After(1.4, function() Look(true) end)
end)
ns:On("UPDATE_MOUSEOVER_UNIT", function() ns.After(0.1, function() Look(true) end) end)
ns:On("UI_ERROR_MESSAGE", function(_, text)
	local no = U.SafeString(SPELL_FAILED_TARGET_UNSKINNABLE)
	if not no or U.SafeString(text) ~= no then return end
	local guid, name, level = Corpse("mouseover")
	if not guid then guid, name, level = Corpse("target") end
	if guid and not counted[guid] then counted[guid] = true Climb.Learn(name, false, level, true) end
end)

ns:On("UNIT_SPELLCAST_SENT", function(unit, _, _, id)
	if unit ~= "player" or not IsSkinning(id) then return end
	local p, level = Climb.Mine("Skinning"), nil
	for _, u in ipairs({ "mouseover", "target" }) do
		local guid, _, l = Corpse(u)
		if guid then counted[guid] = true end -- (once it's skinned nothing is written on it anymore)
		if not level and l and l > 0 then level = l end
	end
	local last = ns.char.fights and ns.char.fights[#ns.char.fights]
	if not level and last and last.fl and last.t and time() - last.t < 60 then level = last.fl end
	knife = p and level and { level, p.rank } or nil
end)
ns:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, id)
	if unit ~= "player" or not knife or not IsSkinning(id) then return end
	local level, rank = knife[1], knife[2]
	knife = nil
	ns.After(1.2, function()
		local p = Climb.Mine("Skinning")
		if p then Climb.Count(level, rank, p.rank > rank) end
	end)
end)

function Climb.Reset() -- tests
	ranked, roads, camps, lookedAt, knife, plain, plainAt, you = {}, {}, {}, nil, nil, nil, nil, {}
	emptied, counted, taking, fresh = {}, {}, nil, nil
end
