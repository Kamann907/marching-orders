-- Marching Orders Journal: Dungeons. The one that suits you best
-- under the game's own painting, its quests (in your log, and the ones to pick up on the way, an arrow a click away), your
-- job in the group, every other dungeon there is, and what to pack.
local _, ns = ...
local U, K, J = ns.Util, ns.Kit, ns.Journal
local Icon = K.Path

local function Plural(n, word) return string.format("%d %s%s", n, word, n == 1 and "" or "s") end
local function Upper(s) return (s:gsub("^%l", string.upper)) end

local function Door(name)
	for i, d in ipairs(ns.Doors or {}) do
		if d[1] == name or (d[1] == "Blackrock Spire" and name == "Lower Blackrock Spire") then return i, d end
	end
end

-- A dungeon's quests for you: { d, door, held = { q }, open = { q }, later, xp }. Looked up again after half a minute or
-- when your log changes.
local cache, cachedAt, cachedLog = {}, -60, nil
local function Info(d)
	local log = ns.Loop.LogIDs()
	local key = table.concat(log, ",")
	if GetTime() - cachedAt > 30 or key ~= cachedLog then cache, cachedAt, cachedLog = {}, GetTime(), key end
	if cache[d[1]] then return cache[d[1]] end
	local index, door = Door(d[1])
	local out = { d = d, door = door, held = {}, open = {}, later = 0, xp = 0 }
	cache[d[1]] = out
	if not (index and ns.QuestLines) then return out end
	local held, level = {}, ns.PlayerLevel()
	for _, id in ipairs(log) do held[id] = true end
	for l = math.max(1, d[2] - 8), d[3] + 8 do
		for _, id in ipairs(ns.Quests.AtLevel(l)) do
			local q = ns.Quests.Get(id)
			if q and q.door == index then
				local can, why = ns.Quests.Can(id, nil, level)
				if held[id] then out.held[#out.held + 1] = q
				elseif can then out.open[#out.open + 1] = q
				elseif why == "first" or why == "level" then out.later = out.later + 1 end
				if held[id] or can then out.xp = out.xp + ns.Quests.XP(id, not held[id] and level or nil) end
			end
		end
	end
	return out
end
J.DungeonInfo = Info -- tests

local picked
table.insert(J.Forget, function() picked = nil end)

local JOB = {
	tank = { "Your job: tank", "INV_Shield_04", "They follow your pace and hit what you hit." },
	healer = { "Your job: healer", "Spell_Holy_FlashHeal", "Keep the tank up first, then yourself, then the rest." },
	damage = { "Your job: damage", "Ability_DualWield", "One mob at a time, the tank's, and a few seconds after them." },
}
local function JobCard()
	local role = J.Role()
	local job = JOB[role]
	local lines = (ns.GroupGuide[select(2, UnitClass("player")) or ""] or {})[role]
	if not lines then return end
	local line = lines[1][1] == "Let the tank go first" and lines[2] or lines[1] -- (the card says that already)
	K.Card({ icon = Icon(job[2]), title = job[1], accent = K.blue, body = job[3] .. "\n|cffffffff" .. line[1] .. ":|r " .. line[3], chips = J.PressChips(line[2]),
		buttons = { { label = "What to press", fn = function() J.Press("dungeon") end, tip = "Your spells for a group of five, and the other jobs your class can do." } } })
end

local function QuestEntry(q, held)
	local who = held and q.taker or q.giver
	local ready = held and ns.QuestReady(q.id)
	local where = who and who.m and ((who.name and (who.name .. ", ") or "") .. ns.MapName(who.m)) or nil
	if held and not q.taker and q.giver then -- (nobody out here takes it)
		return { icon = Icon("INV_Misc_Note_01"), title = q.name or "?", sub = "in your log: handed in inside", color = K.dim, fn = function() if QuestMapFrame_OpenToQuestDetails then pcall(QuestMapFrame_OpenToQuestDetails, q.id) end end }
	end
	return { icon = Icon(held and not ready and "INV_Misc_Note_01" or "INV_Misc_Note_02"), title = q.name or "?",
		sub = ready and ("ready: hand it to " .. (where or "its taker")) or held and "in your log" or ("pick up: " .. (where or "?")), color = ready and K.green or held and K.dim or K.blue,
		fn = function()
			if (ready or not held) and who and who.m then J.PointAt(who.m, who.x, who.y, (who.name or q.name) .. (held and "" or " (" .. q.name .. ")"))
			elseif held and QuestMapFrame_OpenToQuestDetails then pcall(QuestMapFrame_OpenToQuestDetails, q.id) end
		end }
end

local function QuestsLine(i)
	local n = #i.held + #i.open
	if n == 0 then return i.later > 0 and "Its quests open later." or "No quests for it right now." end
	local how = #i.held == 0 and " to pick up" or #i.open == 0 and " in your log" or string.format(" (%d in your log, %d to pick up)", #i.held, #i.open)
	return string.format("|cffffffff%s|r%s, about %s XP.", Plural(n, "quest"), how, (U.Commas(i.xp)))
end

-- What people who ran it say (Data/DungeonFacts.lua): cards for the one you're looking at.
local GEAR_ROWS = 8
local function Facts(name)
	local f = ns.DungeonFacts and ns.DungeonFacts[name]
	local cards = {}
	local function Add(title, icon, body, more)
		if not body or body == "" then return end
		local c = more or {}
		c.icon, c.small, c.title, c.body = Icon(icon), true, title, body
		cards[#cards + 1] = c
	end
	if f then
		Add("Mind this", "Ability_Creature_Cursed_02", f.care, { accent = K.red })
		Add("What you need", "INV_Misc_Key_03", f.needs, { accent = K.yellow })
		local way = {}
		for _, s in ipairs({ f.way or false, f.doorsay or false, f.mount or false }) do if s then way[#way + 1] = s end end
		Add("The way in", "Ability_Rogue_Sprint", table.concat(way, " "))
		local worth = {}
		for _, s in ipairs({ f.worth or false, f.long and ("A run takes " .. f.long .. ".") or false, f.respawn or false }) do if s then worth[#worth + 1] = s end end
		Add("Is it worth it", "INV_Misc_PocketWatch_01", table.concat(worth, " "))
		Add("Who's in there", "INV_Misc_Bone_ElfSkull_01", f.bosses)
	end
	-- quests that start from something in there
	local index = Door(name)
	local starts = {}
	for id, e in pairs(ns.QuestStarts or {}) do
		local q = index and e.door == index and ns.Quests.Get(id)
		if q and not ns.OnQuest(id) and ns.Quests.CanStart(id) then
			starts[#starts + 1] = string.format("%s: %s%s.", q.name, e.item or e.how or "starts inside", e.who and e.who[1] and (" from " .. e.who[1]) or "")
		end
	end
	table.sort(starts)
	if #starts > 0 then Add("Also starts in there", "INV_Misc_Note_01", table.concat(starts, "\n")) end
	if #cards > 0 then
		K.Header("What others learned in there")
		K.Grid(cards, #cards > 1 and 2 or 1)
	end
	local class, left, right, n = select(2, UnitClass("player")) or "", {}, {}, 0
	for _, l in ipairs(ns.DungeonLoot and ns.DungeonLoot[name] or {}) do
		if n < GEAR_ROWS and (l[5] == "ALL" or l[5]:find(class, 1, true)) then
			n = n + 1
			table.insert(n % 2 == 1 and left or right, { icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(l[1]) or Icon("INV_Misc_Bag_10"), title = l[2], sub = l[3] .. ": " .. l[4], color = K.body,
				fn = function()
					local link = C_Item and C_Item.GetItemInfo and select(2, C_Item.GetItemInfo(l[1]))
					ns.Print("%s: %s in %s. %s.", link or l[2], l[3], name, Upper(l[4]))
				end })
		end
	end
	if n > 0 then
		K.Header("Worth having for you")
		local top, w = K.Page.y, (K.Page.width - 24) / 2
		local h = math.max(K.List(left, 8, top, w), #right > 0 and K.List(right, 16 + w, top, w) or 0)
		K.Page.y = top - h - 8
	end
end

function J.OpenDungeon(name)
	picked = name
	J.Open("dungeons")
end

J.Pages.dungeons = function()
	local level = ns.PlayerLevel()
	local side = UnitFactionGroup and UnitFactionGroup("player") or ""
	local list = {}
	for _, d in ipairs(ns.Deaths.Dungeons()) do list[#list + 1] = Info(d) end
	-- the one you clicked, else the one that suits you best; quests you hold count for a lot
	local best
	for i, e in ipairs(list) do
		e.score = -i + 1.5 * #e.held + 0.4 * #e.open
		if not best or e.score > best.score then best = e end
	end
	for _, d in ipairs(picked and ns.Dungeons or {}) do if d[1] == picked then best = Info(d) end end
	if not best then
		K.Card({ icon = Icon("INV_Misc_Key_03"), title = "No dungeons yet", body = "The first ones open at level 13. Click one below to see what's waiting there." })
	else
		local d = best.d
		local when = level < d[2] - 1 and string.format(" Yours at about |cffffffff%d|r.", d[2]) or level > d[3] and " You've outgrown it." or ""
		local lines = { Upper(d[4]) .. (d[6] and ", new in Forever" or "") .. ". Bring a group of five." .. when, QuestsLine(best) }
		local buttons = {}
		if best.door then buttons[#buttons + 1] = { label = "Arrow to the door", fn = function() J.PointAt(best.door[2], best.door[3], best.door[4], d[1]) end } end
		local facts = ns.DungeonFacts and ns.DungeonFacts[d[1]] or {}
		for _, w in ipairs(facts.doors or {}) do buttons[#buttons + 1] = { label = w[4], tip = "Another way in.", fn = function() J.PointAt(w[1], w[2], w[3], d[1] .. " (" .. w[4]:lower() .. ")") end } end
		if #best.held + #best.open > 1 and level < 60 and ns.Loop.Style().key ~= "dungeons" then
			buttons[#buttons + 1] = { label = "Work it into my loop", fn = function() ns.Loop.SetStyle("dungeons") J.Open("quests") end,
				tip = "Switches the quest planner to Fast + dungeons: it lines up a dungeon's quests and sends you in when that pays." }
		end
		K.Card({ icon = Icon("INV_Misc_Key_03"), title = d[1], badge = string.format("levels %d-%d", d[2], d[3]), badgeColor = K.gold, accent = K.gold,
			body = table.concat(lines, "\n"), art = ns.Road.DungeonArt(d[1]), buttons = buttons, minHeight = 108 })
		if #best.held + #best.open > 0 then
			K.Header("Its quests", best.later > 0 and (best.later .. " more open" .. (best.later == 1 and "s" or "") .. " later") or nil)
			local left, right, n = {}, {}, 0
			local function Put(e) n = n + 1 table.insert(n % 2 == 1 and left or right, e) end
			for _, q in ipairs(best.held) do Put(QuestEntry(q, true)) end
			for _, q in ipairs(best.open) do if n < 14 then Put(QuestEntry(q, false)) end end
			local top, w = K.Page.y, (K.Page.width - 24) / 2
			local h = math.max(K.List(left, 8, top, w), #right > 0 and K.List(right, 16 + w, top, w) or 0)
			K.Page.y = top - h - 8
		end
		Facts(d[1])
		JobCard()
		local others = {}
		for _, e in ipairs(list) do
			if e.d ~= best.d then
				others[#others + 1] = { icon = Icon("INV_Misc_Key_03"), small = true, title = e.d[1], badge = e.d[2] .. "-" .. e.d[3], badgeColor = K.gold, art = ns.Road.DungeonArt(e.d[1]), minHeight = 74,
					body = Upper(e.d[4]) .. (e.d[6] and ", new" or "") .. ".\n" .. ((#e.held + #e.open) > 0 and (Plural(#e.held + #e.open, "quest") .. (#e.held > 0 and (", " .. #e.held .. " in your log") or "")) or "no quests now"),
					onClick = function() picked = e.d[1] J.Render() J.ScrollTo(0) end, tooltip = "Click: see its quests." }
			end
		end
		if #others > 0 then
			K.Header("Also around your level")
			K.Grid(others, 2)
		end
	end
	if level >= 58 then
		K.Header("Raids")
		local cards = {}
		for _, r in ipairs(ns.Raids or {}) do
			local goal = r[3] and ns.Goals.ByKey(r[3])
			local f = ns.DungeonFacts and ns.DungeonFacts[r[1]] or {}
			cards[#cards + 1] = { icon = Icon(goal and "INV_Misc_Head_Dragon_01" or r[2] == 10 and "INV_Misc_Bone_ElfSkull_01" or "INV_Misc_Branch_01"), small = true, title = r[1], minHeight = 74, body = goal and ("Needs the " .. goal.name .. ". Click: how to get it.") or f.way or string.format("%d players.", r[2]),
				buttons = f.door and { { label = "Arrow to the door", fn = function() J.PointAt(f.door[1], f.door[2], f.door[3], r[1]) end } } or nil,
				onClick = goal and function() J.Open("goals") end or function() J.Press("raid") end, tooltip = goal and "Click: open Goals." or "Click: what to press on a boss." }
		end
		K.Grid(cards, 3)
	end
	local all = {}
	for _, d in ipairs(ns.Dungeons or {}) do
		if not d[5] or d[5] == side then
			local near = level >= d[2] - 1 and level <= d[3]
			all[#all + 1] = { label = string.format("%s%s|r  |cffffd100%d-%d|r", near and "|cffffffff" or "|cff8f836f", d[1], d[2], d[3]), on = best and best.d == d or false, fn = function() picked = d[1] J.Render() J.ScrollTo(0) end,
				tip = Upper(d[4]) .. (d[6] and ", new in Forever" or "") .. ". Click: its quests and the way there." }
		end
	end
	K.Header("Every dungeon", "white: right for your level")
	K.Switches(all)
	K.Quiet("Go once, with every quest of it in your log. The game lets you into five dungeons an hour, and from 50 on what's inside hits harder than it did in the old game.")
	if #list > 0 then
		local short = ns.Helpers.Prep()
		K.Header("Before you go")
		K.Card({ icon = Icon("INV_Misc_Bandage_08"), title = #short == 0 and "You're packed" or "Still to pack", accent = #short == 0 and K.green or K.yellow,
			body = #short == 0 and "Bandages, potions, bag space and gear are all fine for a run." or (Upper(table.concat(short, "; ")) .. ".") })
	end
end
