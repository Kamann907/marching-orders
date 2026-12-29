-- Marching Orders: step macros every class gets. They follow the step you're on: MO Target targets the
-- mob or NPC the step needs, MO Item uses the quest item for the step's quest. Marching Orders rewrites
-- them as the step changes, never in combat (the game doesn't allow it), so bind them once.
local _, ns = ...
local Macros = ns.Macros

local U = ns.Util
local function Say(text)
	return string.format('/run print("|cffffd100MarchingOrders:|r %s")', text)
end
local function InFight() return InCombatLockdown and InCombatLockdown() or false end

------------------------------------------------------------------------
-- Targeting and marking
-- . An addon may do neither: only your click may, through the game's own secure buttons. So the
-- text below targets the closest one that's alive and clicks a hidden button of the game's kind that puts the mark on.
------------------------------------------------------------------------
Macros.MOST = 255 -- letters in a macro
function Macros.MarkOn()
	if ns.db.options.mark == false or (IsInRaid and IsInRaid()) then return false end
	return not (IsInInstance and IsInInstance()) -- (in there a skull means "this one first")
end

local marks
function Macros.MakeMarks()
	if marks or InFight() or not ns.Theme then return marks end
	marks = {}
	for i = 1, 8 do
		local b, ok = ns.Theme.Create("Button", "MarchingOrdersMark" .. i, UIParent, "SecureActionButtonTemplate")
		b:Hide()
		if ok then
			if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end
			b:SetAttribute("useOnKeyDown", false)
			b:SetAttribute("type", "raidtarget")
			b:SetAttribute("marker", i)
			b:SetAttribute("action", "set")
		end
		marks[i] = b
	end
	return marks
end

-- Names a macro can take. ("[" starts a condition and ";" another choice.)
local function Name(name)
	name = U.SafeString(name)
	return name and name ~= "" and #name <= 60 and not name:find("[%[%];\r\n]") and name or nil
end

-- The closest of these that's alive, in this order, and its mark (1 to 8, or nil). Nobody there: you keep the target you have.
function Macros.TargetText(names, mark)
	for n = #names, 1, -1 do -- (as many of them as fit)
		local t = { "/cleartarget", "/targetexact " .. names[1] }
		for i = 2, n do t[#t + 1] = "/targetexact [noexists][dead] " .. names[i] end
		t[#t + 1] = "/cleartarget [dead]"
		if mark then t[#t + 1] = ns.db.markBy == "tm" and "/tm [exists] !" .. mark or "/click [exists] MarchingOrdersMark" .. mark end
		t[#t + 1] = "/targetlasttarget [noexists]"
		local text = table.concat(t, "\n")
		if #text <= Macros.MOST then return text end
	end
end

-- "Bloodscalp Mystic", "Bloodscalp Scout" -> "Any Bloodscalp"; "Ironjaw Basilisk", "Cold Eye Basilisk" -> "Any Basilisk".
local function Together(names)
	if #names == 1 then return names[1] end
	local words = {}
	for i, name in ipairs(names) do
		words[i] = {}
		for w in name:gmatch("%S+") do words[i][#words[i] + 1] = w end
	end
	local function Same(at)
		for i = 2, #words do if at(words[i]) ~= at(words[1]) then return false end end
		return at(words[1]) ~= nil
	end
	local same = {}
	while Same(function(w) return w[#same + 1] end) do same[#same + 1] = words[1][#same + 1] end
	if #same == 0 then
		while Same(function(w) return w[#w - #same] end) do table.insert(same, 1, words[1][#words[1] - #same]) end
	end
	local all = table.concat(same, " ")
	return #all > 2 and "Any " .. all or string.format("%s +%d", names[1], #names - 1)
end
Macros.Together = Together

local MOBS, PEOPLE = { 8, 7, 6, 5, 4, 3, 2, 1 }, { 1, 2, 3, 4, 5, 6, 7, 8 } -- skull, cross, square, moon; star, circle, diamond, triangle
local given = {} -- [key] = its mark: who has the skull keeps it while the list changes around it
local NEARBY = 160 -- yards

-- Who to look for: what you're here to kill or who you're here to talk to, then what your other quests want close by. For the
-- buttons next to the quest box (UI/Tracker.lua) and for MO Target. { key, names, id = creature number of the first, label,
-- npc = true for people, mark, icon, note, have, need, count = function that reads those again, jobs = { "quest" }, near = true }
function Macros.Targets(most)
	most = most or 5
	local list, by = {}, {}
	local function Add(e)
		local names = {}
		for _, n in ipairs(e.names) do names[#names + 1] = Name(n) end
		if #names == 0 then return end
		e.names = names
		e.key = (e.npc and "n:" or "m:") .. table.concat(names, "/")
		local old = by[e.key]
		if old then
			old.jobs[#old.jobs + 1] = e.jobs[1]
			if e.npc then old.note = #old.jobs .. (e.town and " things" or " quests") end
			return
		end
		if #list >= most then return end
		e.label = Together(names)
		by[e.key], list[#list + 1] = e, e
	end
	local function Person(who, id, note, job, more)
		if not who then return end
		local e = { npc = true, names = { who }, id = id, note = note, jobs = { job } }
		for k, v in pairs(more or {}) do e[k] = v end
		Add(e)
	end
	-- a quest's kills or drops, with the count the game has for them
	local function Part(q, part, near)
		if not part or (part.kind ~= "k" and part.kind ~= "i") then return end
		local names, id = {}, nil
		for i, m in ipairs(part.mobs or {}) do
			names[i] = m[1]
			id = id or m[2]
		end
		if #names == 0 and part.kind == "k" then names[1] = part.name end
		local function Count(e) -- (also in a fight, when the list itself has to wait)
			local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, q.id)
			local p = ns.OnQuest(q.id) and ns.Loop.Progress(q, part, ok and type(objectives) == "table" and objectives or {}, {})
			e.have, e.need, e.done = p and p.have or nil, p and p.have and p.need or nil, p and p.done or ns.QuestReady(q.id) or nil
			return e
		end
		local e = Count({ names = names, id = id, jobs = { q.name }, near = near, count = Count })
		if not e.done then Add(e) end
	end

	if ns.Gold.On() then
		local gold = ns.char.gold
		local s, k = gold.spot, ns.Climb.On() and gold.climb
		if k and k.train then
			Person(k.train.npc, nil, "Learn the next rank", k.prof, { icon = "Interface\\Icons\\INV_Misc_Book_11" })
		elseif not s.path then
			local p = k and s.who and ns.Climb.Mine(k.prof)
			if p then
				for i = 1, #s.who, 4 do
					local lo, hi = s.who[i + 1], s.who[i + 2]
					Add({ names = { s.who[i] }, note = (lo == hi and lo or lo .. "-" .. hi) .. ", " .. ns.Climb.Color(hi, p.rank), jobs = { k.prof } })
				end
			else
				local names = {}
				for n in s[8]:gmatch("[^,]+") do names[#names + 1] = n:match("^%s*(.-)%s*$") end
				Add({ names = names, note = "Gold run", jobs = {} })
			end
		end
	elseif ns.Loop.On() then
		local map, px, py = ns.GetPlayerMapPos()
		local c, x, y = ns.MapToWorld(map, px, py)
		local function Close(at) return c and x and at.c == c and U.Distance(x, y, at.x, at.y) <= NEARBY end
		for i, h in ipairs(ns.Loop.Hubs(5)) do
			for _, s in ipairs((i == 1 or Close(h.at)) and h.acts or {}) do
				local mine, done, waits = ns.Loop.Standing(s)
				local over = mine and done and not waits -- (your part of it is behind you)
				if s.kind == "do" and not over then
					if i == 1 or ns.OnQuest(s.q.id) then Part(s.q, s.part, i > 1 or nil) end
				elseif s.kind == "town" and not over then
					Person(s.at.who, nil, s.work.errand.title, s.work.errand.title, { icon = s.work.errand.icon, town = true })
				elseif s.kind == "buy" and not over then
					Person(s.at.who, nil, "Quest items", "Quest items", { icon = "Interface\\Icons\\INV_Misc_Coin_02", town = true })
				elseif s.kind == "hand" and not over and (i == 1 or ns.QuestReady(s.q.id)) and s.q.taker and s.q.taker.npc then
					Person(s.q.taker.name, s.q.taker.npc, "Hand in", s.q.name)
				elseif s.kind == "get" and not over and s.q.giver and s.q.giver.npc then
					Person(s.q.giver.name, s.q.giver.npc, "Pick up", s.q.name)
				end
			end
		end
		for _, id in ipairs(#list < most and c and ns.Loop.LogIDs() or {}) do
			local q = not ns.QuestReady(id) and ns.Quests.Get(id)
			for _, part in ipairs(q and q.parts or {}) do
				local near = false
				for _, sp in ipairs((part.kind == "k" or part.kind == "i") and part.spots or {}) do
					if sp.c == nil then
						local sc, sx, sy = ns.MapToWorld(sp.m, sp.x, sp.y)
						sp.c, sp.wx, sp.wy = sc or false, sx, sy
					end
					if sp.c == c and U.Distance(x, y, sp.wx, sp.wy) <= NEARBY then near = true break end
				end
				if near then Part(q, part, true) end
			end
		end
	end

	local used = {}
	for _, e in ipairs(list) do
		local m = given[e.key]
		if m and not used[m] then e.mark, used[m] = m, true end
	end
	given = {}
	for _, e in ipairs(list) do
		for _, m in ipairs(not e.mark and (e.npc and PEOPLE or MOBS) or {}) do
			if not e.mark and not used[m] then e.mark, used[m] = m, true end
		end
		given[e.key] = e.mark
	end
	return list
end

-- The name to target for a step: the NPC or mob it names.
function Macros.StepTargetName(step)
	local name = step and step.npc
	if type(name) ~= "string" or name == "" or #name > 60 or name:find('[\r\n"]') then
		return nil
	end
	if step.questID and name == (step.title or ns.QuestTitle(step.questID)) then
		return nil -- some steps name the quest itself, not a creature
	end
	-- Some steps name the item you use ("Tourmaline Phial"), not a creature.
	local item = Macros.StepQuestItem(step)
	local nameOf = item and ((C_Item and C_Item.GetItemNameByID) or GetItemInfo)
	if nameOf then
		local ok, itemName = pcall(nameOf, item)
		if ok and itemName == name then return nil end
	end
	local text = type(step.text) == "string" and step.text or ""
	if step.type == "objective" and (text:find("^Use ") or (text:find("^Collect ") and text:find(name, 1, true))) then
		return nil -- "Collect 1 Filled Tourmaline Phial" names the item, not a mob that drops it
	end
	return name
end

-- The quest item (the one with a use button) for the step's quest: item ID or nil.
function Macros.StepQuestItem(step)
	local q = step and step.questID
	if not (q and C_QuestLog and C_QuestLog.GetLogIndexForQuestID and GetQuestLogSpecialItemInfo) then
		return nil
	end
	local ok, index = pcall(C_QuestLog.GetLogIndexForQuestID, q)
	if not (ok and type(index) == "number" and index > 0) then
		return nil
	end
	local ok2, link = pcall(GetQuestLogSpecialItemInfo, index)
	local id = ok2 and type(link) == "string" and tonumber(link:match("item:(%d+)"))
	return id or nil
end

-- The step the macros follow: the quest planner's stop while it runs, else the route's.
function Macros.CurrentStep()
	if ns.Gold and ns.Gold.On() then return { type = "objective", npc = ns.Gold.Who(ns.char.gold.spot), loop = true, questID = 0, title = "" } end
	if not ns.Loop.On() then return ns.Route.Current() end
	local hub = ns.Loop.Hubs(1)[1]
	local s = hub and hub.acts[1]
	if not s then return nil end
	if s.kind == "town" then return { type = "talk", questID = 0, npc = s.at.who, loop = true } end
	if s.kind == "buy" then return { type = "talk", questID = 0, loop = true } end
	if s.kind == "do" then
		local part = s.part or {}
		local mob = part.kind == "k" and part.name or part.kind == "i" and part.mob or nil
		return { type = "objective", questID = s.q.id, npc = mob, loop = true }
	end
	local who = s.kind == "hand" and s.q.taker or s.q.giver
	return { type = s.kind == "hand" and "turnin" or "accept", questID = s.q.id, npc = who and who.name, loop = true }
end

Macros.COMMON = {
	{
		name = "MO Target", step = true, route = true, waits = "a step with a target",
		about = "Targets the mob or NPC your current step needs and marks it. Changes by itself as you go.",
		build = function()
			local e = (ns.Gold.On() or ns.Loop.On()) and Macros.Targets()[1]
			if e then return Macros.TargetText(e.names, Macros.MarkOn() and e.mark or nil) end
			local step = Macros.CurrentStep()
			local name = Name(Macros.StepTargetName(step))
			if not name then
				return Say("nothing to target for this step.")
			end
			return Macros.TargetText({ name }, Macros.MarkOn() and (step.type == "objective" and 8 or 1) or nil)
		end,
	},
	{
		name = "MO Item", step = true, route = true, waits = "a quest item",
		about = "Uses the quest item for your current step's quest. Changes by itself as you go.",
		build = function()
			local id = Macros.StepQuestItem(Macros.CurrentStep())
			if not id then
				return Say("no quest item for this step.")
			end
			return "#showtooltip item:" .. id .. "\n/use item:" .. id
		end,
	},
}

-- Best thing in your bags from a best-first list of item IDs (or { id, level needed } pairs).
-- `word` (optional): when nothing on the list is in your bags, the item whose name has it (in case
function Macros.BestInBags(list, word)
	local have = ns.Helpers.BagCounts()
	local level = ns.PlayerLevel()
	for _, e in ipairs(list or {}) do
		local id, need = type(e) == "table" and e[1] or e, type(e) == "table" and e[2] or 0
		if have[id] and need <= level then return id end
	end
	if word and ns.Helpers.BagNamed then
		local found = ns.Helpers.BagNamed(word)
		if #found > 0 then return found[#found].id end
	end
end

-- Food in your bags that your current pet eats: the highest item level, so it fills happiness fastest.
function Macros.PetFood()
	if not (ns.char and (ns.char.hadPet or (UnitExists and UnitExists("pet")))) then return nil end
	local have, best, bestLevel = ns.Helpers.BagCounts(), nil, -1
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local function Level(id)
		local ilvl = info and select(4, info(id))
		return type(ilvl) == "number" and ilvl or 0
	end
	-- Best: ask the game about each thing in the bags (Forever), and remember the answers for
	-- when the pet is away.
	ns.char.petEats = ns.char.petEats or {}
	local asked = false
	for id in pairs(have) do
		local eats = ns.Pet.CanEat(id)
		if eats ~= nil then
			asked = true
			ns.char.petEats[id] = eats or nil
		end
	end
	for id in pairs(have) do
		if ns.char.petEats[id] and Level(id) > bestLevel then best, bestLevel = id, Level(id) end
	end
	if best or asked then return best end
	-- Otherwise go by diet: asked while the pet is out and remembered.
	local diets = {}
	for _, d in ipairs(ns.Pet.Diets()) do
		if ns.PetFood[d] then diets[#diets + 1] = d end
	end
	if #diets > 0 then ns.char.petDiet = diets end
	if #diets == 0 then
		diets = ns.char.petDiet or { "Meat", "Fish" } -- most pets eat meat; the game refuses what yours won't eat
	end
	for _, diet in ipairs(diets) do
		for _, id in ipairs(ns.PetFood and ns.PetFood[diet] or {}) do
			if have[id] and Level(id) > bestLevel then best, bestLevel = id, Level(id) end
		end
	end
	return best
end

local function UseItem(id, target)
	return "#showtooltip item:" .. id .. "\n/use " .. (target or "") .. "item:" .. id
end

for _, m in ipairs({
	{
		name = "MO Feed", step = true, class = "HUNTER", waits = "a pet and food it eats",
		about = "Feeds your pet the best food in your bags that it eats.",
		build = function()
			local id = Macros.PetFood()
			if not id then return Say("no food in your bags for this pet.") end
			return "#showtooltip item:" .. id .. "\n/cast Feed Pet\n/use item:" .. id
		end,
	},
	{
		name = "MO Potion", step = true, waits = "a healing potion",
		about = "Drinks the best healing potion in your bags.",
		build = function()
			local id = Macros.BestInBags(ns.Potions, "Healing Potion")
			return id and UseItem(id) or Say("no healing potion in your bags.")
		end,
	},
	{
		name = "MO Stone", step = true, class = "WARLOCK", waits = "Create Healthstone",
		about = "Eats your Healthstone. When you have none, makes one (it costs a Soul Shard).",
		build = function()
			local id = ns.Warlock and ns.Warlock.Healthstone()
			if id then return UseItem(id) end
			if not (ns.Warlock and ns.Warlock.Knows("Create Healthstone", ns.Warlock.SPELLS.Healthstone)) then return nil end
			return "#showtooltip Create Healthstone\n/cast Create Healthstone"
		end,
	},
	{
		name = "MO Bandage", step = true, waits = "a bandage",
		about = "Uses the best bandage in your bags on yourself.",
		build = function()
			local id = Macros.BestInBags(ns.Bandages, "Bandage")
			return id and UseItem(id, "[@player] ") or Say("no bandage in your bags.")
		end,
	},
}) do
	Macros.COMMON[#Macros.COMMON + 1] = m
end

local ICON = "INV_MISC_QUESTIONMARK"
local waiting

-- Rewrite the step macros that exist (only when they'd change, never in combat).
function Macros.RefreshStep()
	if not (GetMacroIndexByName and EditMacro and Macros.HasMacros()) then
		return 0
	end
	if InCombatLockdown and InCombatLockdown() then
		waiting = true
		return 0
	end
	waiting = false
	local changed = 0
	local class = select(2, UnitClass("player"))
	local helper = ns.HelperMode and ns.HelperMode() and not ns.Loop.On()
	for _, m in ipairs(Macros.COMMON) do
		local index = (not m.class or m.class == class) and GetMacroIndexByName(m.name)
		if index and index > 0 then
			-- Next to RestedXP, Marching Orders' own route isn't the one you follow: a route macro would
			-- target the wrong mob. Say so instead (RestedXP has its own target and item buttons).
			local ok, body
			if helper and m.route then
				ok, body = true, Say("off while RestedXP guides you. RestedXP has its own target and item buttons.")
			else
				ok, body = pcall(m.build)
			end
			if ok and body and #body <= 255 and Macros.CurrentBody(index) ~= body
				and pcall(EditMacro, index, m.name, ICON, body) then
				changed = changed + 1
			end
		end
	end
	return changed
end

-- Check every couple of seconds whether the step moved on (smart mode re-picks as you walk).
local lastKey
local function Tick()
	local step = ns.Route and Macros.CurrentStep()
	local key = step and ((step.loop and ("loop" .. step.questID .. step.type .. (step.npc or "")) or tostring(ns.Route.CurrentIndex())) .. ":" .. tostring(Macros.StepQuestItem(step)) .. tostring(Macros.MarkOn())) or "none"
	if key ~= lastKey or waiting then
		lastKey = key
		Macros.RefreshStep()
	end
	ns.After(2, Tick)
end

ns:On("MarchingOrders_Ready", function()
	Macros.MakeMarks()
	ns.After(6, Tick)
end)
-- Bags or pet changed: the supply macros may need a new item.
ns:On("BAG_UPDATE_DELAYED", function() waiting = true end)
ns:On("UNIT_PET", function(unit) if unit == "player" then waiting = true end end)
ns:On("PLAYER_REGEN_ENABLED", function()
	Macros.MakeMarks()
	if waiting then
		Macros.RefreshStep()
	end
end)
