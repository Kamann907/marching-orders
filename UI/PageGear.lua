-- Marching Orders Journal: gear before you have it. Your next weapon (class page), quests and shops with something better for you (Goals page), what to do
-- with every green in your bags (Gold page), what your bags can make before you leave town (Today), what else wants your gold (Road page).
local _, ns = ...
local K, J = ns.Kit, ns.Journal
local Icon = K.Path

local tries = 0
local function Loading(waiting, page)
	if waiting == 0 then tries = 0 return end
	K.Quiet(string.format("The game is still loading %d thing%s to compare...", waiting, waiting == 1 and "" or "s"))
	if tries < 8 then tries = tries + 1 ns.After(1.5, function() if J.IsShown() and J.Current() == page then J.Soon() end end) end
end

local HOW = { quest = "a quest", shop = "a shop", craft = "crafted", rep = "reputation", dungeon = "a dungeon" }
local function Card(e, main)
	local b = ns.GearAhead.Button(e)
	return { icon = e.icon or Icon("INV_Sword_04"), small = not main, title = e.name, badge = e.need > ns.PlayerLevel() and "level " .. e.need or HOW[e.src.how], badgeColor = e.need > ns.PlayerLevel() and K.gold or K.dim, accent = main and K.green or nil,
		body = ns.GearAhead.Line(e), item = e.link, buttons = b and { b } or nil }
end

function J.NextWeapon()
	if ns.PlayerLevel() < 4 then return end
	local now, later, waiting = ns.GearAhead.Weapons()
	K.Header("Your next weapon", "against what you hold now")
	if not now[1] and not later[1] then
		if waiting == 0 then K.Quiet("Nothing on file for the next levels beats what you hold. A drop still might: point at it and you'll see.") end
		return Loading(waiting, "class")
	end
	if now[1] then K.Card(Card(now[1], true)) end
	local more = {}
	for i = 1, math.min(now[1] and 2 or 3, #later) do more[#more + 1] = Card(later[i]) end
	if now[2] and #more < 4 then more[#more + 1] = Card(now[2]) end
	if now[3] and #more < 4 and #more % 2 == 1 then more[#more + 1] = Card(now[3]) end
	if #more > 0 then K.Grid(more, 2) end
	Loading(waiting, "class")
end

function J.GearGoals()
	if ns.PlayerLevel() < 8 then return end
	local list, waiting = ns.GearAhead.List(3, false)
	if #list == 0 and waiting == 0 then return end
	K.Header("Gear worth going for", "better than what you wear, up to level " .. math.min(60, ns.PlayerLevel() + 3))
	local cards, slots = {}, {}
	for _, e in ipairs(list) do -- one a slot
		if #cards < 6 and not slots[e.slot] then slots[e.slot] = true cards[#cards + 1] = Card(e) end
	end
	if #cards > 0 then K.Grid(cards, 2) end
	Loading(waiting, "goals")
end

local WHAT = { wear = K.green, keep = K.blue, auction = K.gold, disenchant = { 0.8, 0.62, 0.95 }, vendor = K.dim }
local SAYS = { wear = "wear it", keep = "keep it", auction = "auction", disenchant = "disenchant", vendor = "vendor" }
function J.GreensCard()
	local list = ns.Greens.List()
	if #list == 0 then return end
	K.Header("The gear in your bags", "wear, keep, auction, disenchant or vendor")
	local rows = {}
	for i, g in ipairs(list) do
		if i <= 14 then
			rows[i] = { g.name, g.icon or K.DOT, right = SAYS[g.v.what] .. ((g.v.what == "auction" or g.v.what == "vendor") and (g.v.copper or 0) > 0 and " " .. ns.Shop.About(g.v.copper) or ""), tip = { g.name, { g.v.text .. ".", g.v.up and ns.Gear.Line(g.v.up) or nil } } }
			rows[i][3] = WHAT[g.v.what]
		end
	end
	K.Rows(rows, 2)
end

function J.PackCard()
	if not (IsResting and IsResting()) or ns.db.options.packTips == false then return end
	local list = ns.LevelThis.Pack()
	if #list == 0 then return end
	local chips = {}
	for i, e in ipairs(list) do chips[i] = { icon = ns.Gold.ItemIcon(e.id), count = tostring(e.n), tip = { e.name, string.format("You have %d. Your bags make %d more%s.", e.have, e.n, e.fire and ", at a fire" or "") } } end
	K.Card({ icon = Icon("INV_Misc_Bag_08"), title = "Before you leave town", body = ns.LevelThis.PackText(list), chips = chips, accent = K.gold, buttons = { { label = "Professions", fn = function() J.Open("professions") end } } })
end

-- What else wants your gold: spells, and a second mount.
function J.MoneyCards()
	local level, class = ns.PlayerLevel(), select(2, UnitClass("player")) or ""
	local cost, side = ns.SpellCosts and ns.SpellCosts[class], (UnitFactionGroup("player") or ""):sub(1, 1) == "H" and "H" or "A"
	local cards = {}
	if cost and level < 60 then
		local upto = math.max(1, math.floor(level / 10)) -- up to 20, 30, 40, 50, 60
		local before = upto > 1 and cost[upto - 1] or 0
		local coin = ns.QuestCoins and ns.QuestCoins[side][math.min(6, math.floor(level / 10) + 1)]
		cards[1] = { small = true, icon = Icon("INV_Misc_Book_09"), title = "Your spells", badge = "about " .. cost[upto] - before .. "g", badgeColor = K.gold,
			body = string.format("All of them up to level %d cost about %dg together, %dg of it from %s on.%s", (upto + 1) * 10, cost[upto], cost[upto] - before, upto > 1 and "level " .. upto * 10 or "level 1",
				coin and string.format(" A quest at your level pays about %s.", ns.Shop.About(coin)) or "") }
	end
	if level >= 38 and not ns.Road.Mount().free then
		local race, best = ns.Road.Race(), nil
		for _, s in ipairs(ns.MountSellers or {}) do if s[1] == race then best = best or {} best[#best + 1] = { mapID = s[3], x = s[4], y = s[5], name = s[2], note = s[6] } end end
		local at = best and ns.GearAhead.Nearest(best)
		if at then
			local note
			for _, s in ipairs(best) do if s.note ~= "" then note = string.format(" %s in %s is %s.", s.name, ns.MapName(s.mapID), s.note) end end
			cards[#cards + 1] = { small = true, icon = Icon("Ability_Mount_RidingHorse"), title = "Another colour", badge = "20g", badgeColor = K.gold,
				body = string.format("Your first mount comes with the skill. A second one costs 20 gold more, from %s in %s.%s Another people's mount wants Exalted with them.", at.name, ns.MapName(at.mapID), note or ""),
				buttons = { { label = "Arrow", tip = at.name, fn = function() J.PointAt(at.mapID, at.x, at.y, at.name .. " (mounts)") end } } }
		end
	end
	if #cards > 0 then K.Header("What else wants your gold") K.Grid(cards, 2) end
end
