-- Marching Orders: where the next talent point goes, from the class's leveling order.
local _, ns = ...
local U = ns.Util

local Talents = {}
ns.Talents = Talents

-- Current rank of each talent by name, or nil when the client doesn't expose the classic talent API.
-- On Forever those calls only appear once the game's talent window has been opened, so the ranks
-- are remembered with the character from the last time they could be read.
-- Forever keeps talents in the trait system. Returns ranks by talent name and unspent points, or nil.
local traitCache, traitAt = nil, -10
local function Traits()
	if GetTime() - traitAt < 3 then return traitCache and traitCache.ranks, traitCache and traitCache.unspent end
	traitAt, traitCache = GetTime(), nil
	local CT, TR = C_ClassTalents, C_Traits
	if not (CT and CT.GetActiveConfigID and TR and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo
		and TR.GetEntryInfo and TR.GetDefinitionInfo) then
		return nil
	end
	-- Each tree reads in its own pcall: one tree that errors (a Legacy tree, say) can't hide the
	-- (UI/Bar.lua), and what was read and why is kept for the review.
	local okCfg, configID = pcall(CT.GetActiveConfigID)
	local okInfo, cfg = false, nil
	if okCfg and configID then okInfo, cfg = pcall(TR.GetConfigInfo, configID) end
	if not (okInfo and cfg and type(cfg.treeIDs) == "table" and cfg.treeIDs[1]) then
		Talents.lastRead = okCfg and (configID and "no trees" or "no config") or "config error"
		return nil
	end
	-- The class tree: the one with the most talents that aren't Legacy perks (Forever also has
	local spellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local legacy = ns.Legacy and ns.Legacy.PERKS or {}
	local out, seen, treeID = {}, 0, nil
	local notes = {}
	for i, tid in ipairs(cfg.treeIDs) do
		if i > 8 then break end
		local okTree, ranksHere, count, legacyHits = pcall(function()
			local r, c, l = {}, 0, 0
			for _, nodeID in ipairs(TR.GetTreeNodes(tid) or {}) do
				local node = TR.GetNodeInfo(configID, nodeID)
				local entryID = node and ((node.activeEntry and node.activeEntry.entryID) or (node.entryIDs and node.entryIDs[1]))
				local entry = entryID and TR.GetEntryInfo(configID, entryID)
				local def = entry and entry.definitionID and TR.GetDefinitionInfo(entry.definitionID)
				local name = def and (U.SafeString(def.overrideName) or (def.spellID and U.SafeString((spellName(def.spellID)))))
				local rank = node and (node.currentRank or node.activeRank or node.ranksPurchased)
				if name and U.AreNumbers(rank) then
					r[name] = math.max(r[name] or 0, rank)
					c = c + 1
					if legacy[name] then l = l + 1 end
				end
			end
			return r, c, l
		end)
		if okTree then
			notes[#notes + 1] = string.format("%s:%d%s", tostring(tid), count, legacyHits >= 3 and "L" or "")
			-- three or more Legacy perk names: that's a Legacy tree, not the class one
			if legacyHits < 3 and count > seen then out, seen, treeID = ranksHere, count, tid end
		else
			notes[#notes + 1] = tostring(tid) .. ":err"
		end
	end
	Talents.lastRead = table.concat(notes, " ")
	treeID = treeID or cfg.treeIDs[1] -- no readable talents: the points to spend may still show
	local free
	if TR.GetTreeCurrencyInfo then
		local okCur, cur = pcall(TR.GetTreeCurrencyInfo, configID, treeID, false)
		local q = okCur and type(cur) == "table" and cur[1] and cur[1].quantity
		free = U.AreNumbers(q) and q or nil
	end
	local ranks = seen > 0 and out or nil
	if ranks or free then
		traitCache = { ranks = ranks, unspent = free }
		if ranks and ns.char then ns.char.talentRanks, ns.char.talentRanksAt = ranks, ns.PlayerLevel() end
		return ranks, free
	end
	return nil
end
Talents.Traits = Traits

local function Ranks()
	local fromTraits = Traits()
	if fromTraits then return fromTraits end
	if not (GetNumTalentTabs and GetNumTalents and GetTalentInfo) then
		return ns.char and ns.char.talentRanks or nil
	end
	local ranks, seen = {}, 0
	local okTabs, tabs = pcall(GetNumTalentTabs)
	if not (okTabs and U.AreNumbers(tabs)) then return nil end
	for tab = 1, tabs do
		local okN, n = pcall(GetNumTalents, tab)
		for i = 1, (okN and U.AreNumbers(n)) and n or 0 do
			local ok, name, _, _, _, rank = pcall(GetTalentInfo, tab, i)
			name = ok and U.SafeString(name)
			if name and U.AreNumbers(rank) then
				ranks[name] = rank
				seen = seen + 1
			end
		end
	end
	if seen > 0 and ns.char then
		ns.char.talentRanks, ns.char.talentRanksAt = ranks, ns.PlayerLevel()
	end
	return seen > 0 and ranks or (ns.char and ns.char.talentRanks) or nil
end
Talents.Ranks = Ranks

-- Points the build has placed in total by its Nth entry, to tell remembered ranks from current ones.
local function Spent(ranks)
	local n = 0
	for _, r in pairs(ranks) do n = n + r end
	return n
end

local HINT_SECONDS = 20 * 60

------------------------------------------------------------------------
-- Plans by spec. Each class can have several (Affliction, Demonology, Destruction...). Marching Orders
-- follows the one you chose (/mo spec), else the one your spent points match best, else the first.
------------------------------------------------------------------------
-- You just turned 60 and the leveling plan still has your last points: finish it first.
local function Unfinished(plans, raid)
	local ranks = Ranks()
	if not ranks or (Talents.Unspent() or 51 - Spent(ranks)) <= 0 then return false end
	local function Best(list) -- points where a plan would have them, its fillers too
		local top = 0
		for _, p in ipairs(list) do
			local want, sum = {}, 0
			for _, e in ipairs(p.order) do want[e[1]] = math.max(want[e[1]] or 0, e[2]) end
			for _, f in ipairs(p.fill or {}) do want[type(f) == "table" and f[1] or f] = 5 end
			for name, have in pairs(ranks) do sum = sum + math.min(have, want[name] or 0) end
			top = math.max(top, sum)
		end
		return top
	end
	return Best(plans or {}) > Best(raid)
end

function Talents.Plans()
	local class = select(2, UnitClass("player"))
	local raid = ns.RaidBuilds and ns.RaidBuilds[class]
	if raid and ns.PlayerLevel() >= 60 and not Unfinished(ns.TalentPlans and ns.TalentPlans[class], raid) then return raid end -- nothing left to level: the raid builds
	if ns.TalentPlans and ns.TalentPlans[class] then return ns.TalentPlans[class] end
	local order = ns.TalentOrders and ns.TalentOrders[class]
	return order and { { spec = "Leveling", order = order } } or {}
end

-- Points you have where this plan puts them. `budget` limits it to the plan's first N points
-- (the spec's own tree), so the plans that share a few off-tree talents still tell apart.
local function Score(plan, ranks, budget)
	local score, taken = 0, {}
	for _, e in ipairs(plan.order) do
		if budget and budget <= 0 then break end
		local before = taken[e[1]] or 0
		local add = e[2] - before
		if budget then add = math.min(add, budget); budget = budget - add end
		local have = ranks[e[1]] or 0
		score = score + math.max(0, math.min(have, before + add) - before)
		taken[e[1]] = before + add
	end
	return score
end

-- The tree most of your points are in, by the game's name ("Frost", "Feral Combat"), and how many. nil until the
-- game has handed over the trees or while nothing is spent.
function Talents.MainTree()
	local best
	for _, t in ipairs(Talents.Trees() or {}) do
		if t.name ~= "" and t.spent > 0 and (not best or t.spent > best.spent) then best = t end
	end
	if best then return best.name, best.spent end
end
-- ("Feral" is the Feral Combat tree; a bear's raid build names its tree)
local function InTree(plan, tree)
	local spec = plan.tree or plan.spec
	return tree:sub(1, #spec):lower() == spec:lower()
end
-- The plan of that tree your points match best (a druid's cat and bear share one).
local function ForTree(plans, tree, ranks)
	local best, bestScore
	for _, p in ipairs(plans) do
		if InTree(p, tree) then
			local s = Score(p, ranks or {})
			if not best or s > bestScore then best, bestScore = p, s end
		end
	end
	return best
end

-- The plan Marching Orders follows and why: "chosen" (/mo spec), "talents" (your points match it), "default".
function Talents.Plan()
	local plans = Talents.Plans()
	if #plans == 0 then return nil end
	local chosen = ns.char and ns.char.spec
	if chosen then
		for _, p in ipairs(plans) do
			if p.spec == chosen then return p, "chosen" end
		end
	end
	local ranks = #plans > 1 and Ranks()
	if ranks then
		local tree, points = Talents.MainTree()
		local own = tree and points >= 5 and ForTree(plans, tree, ranks)
		if own then
			-- same tree, other points than the leveling plan's: if they're the raid build's, that's the one you follow
			local raid = Score(own, ranks) < Spent(ranks) / 2 and ns.RaidBuilds and ForTree(ns.RaidBuilds[select(2, UnitClass("player")) or ""] or {}, tree, ranks)
			if raid and Score(raid, ranks) >= Spent(ranks) / 2 then own = raid end
			return own, "talents"
		end
		local best, bestScore = nil, 0
		for _, p in ipairs(plans) do
			local s = Score(p, ranks, 20)
			if s > bestScore then best, bestScore = p, s end
		end
		if best then return best, "talents" end
	end
	return plans[1], "default"
end

-- You've spent points, and most of them are where the plan wouldn't put them: don't guess.
function Talents.OffPlan()
	local plan, how = Talents.Plan()
	if not plan or how == "chosen" then return false end
	local ranks = Ranks()
	if not ranks then return false end
	local spent = Spent(ranks)
	-- ten points or more in another tree: that's another spec, whatever the plan has in common with it
	local tree, points = Talents.MainTree()
	if tree and points >= 10 and not InTree(plan, tree) then return true end
	if plan.key then return tree ~= nil and points >= 3 and spent >= 8 and not InTree(plan, tree) and Score(plan, ranks) < spent / 2 end
	return spent >= 3 and Score(plan, ranks) < spent / 2
end

-- One line saying which plan the hints follow, for the bar's tooltip and the level card.
function Talents.PlanLine()
	local plan, how = Talents.Plan()
	if not plan then return nil end
	if Talents.OffPlan() then
		return "Your talent points don't follow a Marching Orders plan, so it won't suggest any. Pick one on the Talents page."
	end
	local others = #Talents.Plans() - 1
	local why = (how == "chosen" and "your pick") or (how == "talents" and "it matches your points")
		or "the recommended leveling spec"
	-- Name the guide it comes from; Marching Orders' own research notes stay in the data file.
	local source = plan.source and not plan.source:find("Marching Orders") and (" (" .. plan.source .. ")") or ""
	return string.format("Talent plan: %s%s, %s.%s", plan.spec, source, why,
		others > 0 and " Change it on the Talents page." or "")
end

-- The raid build for the tree your points are in, whatever your level, or nil when there's none for it.
function Talents.RaidBuild()
	local builds = ns.RaidBuilds and ns.RaidBuilds[select(2, UnitClass("player")) or ""]
	if not builds then return nil end
	local tree, points = Talents.MainTree()
	if tree and points >= 5 then return ForTree(builds, tree, Ranks()) end
	local plan = Talents.Plan()
	for _, b in ipairs(builds) do if plan and b.spec == (plan.base or plan.spec) then return b end end
end

-- How your points differ from a build: { { name, have, want } }, what's missing first, and how many points to move.
function Talents.Diff(build, ranks)
	ranks = ranks or Ranks() or {}
	local want, list, move = {}, {}, 0
	for _, e in ipairs(build.order) do want[e[1]] = math.max(want[e[1]] or 0, e[2]) end
	local seen = {}
	for _, e in ipairs(build.order) do
		local have = ranks[e[1]] or 0
		if not seen[e[1]] and have < want[e[1]] then list[#list + 1] = { e[1], have, want[e[1]] } move = move + want[e[1]] - have end
		seen[e[1]] = true
	end
	local over = {}
	for name, have in pairs(ranks) do if have > (want[name] or 0) then over[#over + 1] = { name, have, want[name] or 0 } end end
	table.sort(over, function(a, b) return a[1] < b[1] end)
	for _, e in ipairs(over) do list[#list + 1] = e end
	return list, move, want
end

-- Points per tree, the way players write a build: "16/32/3". nil without the game's trees.
function Talents.Split(ranks)
	local trees = Talents.Trees()
	if not trees then return nil end
	local out = {}
	for i, t in ipairs(trees) do
		out[i] = 0
		for _, n in ipairs(t.nodes) do out[i] = out[i] + (ranks[n.name] or 0) end
	end
	return table.concat(out, "/")
end

-- The level talent points start at: 10, or up to 5 levels earlier with the Legacy perk Talented.
function Talents.FirstLevel()
	local t = ns.Legacy and ns.Legacy.TalentedRank() or 0
	return 10 - math.max(0, math.min(5, t))
end

function Talents.Unspent()
	local _, free = Traits()
	if free then return free end
	local fn = UnitCharacterPoints or GetUnspentTalentPoints
	if not fn then return nil end
	local ok, n = pcall(fn, "player")
	return ok and U.AreNumbers(n) and n or nil
end

-- The game's own tree, by talent name: { max, gate = points needed in its tree, home = which tree, req = { names } }.
local function Map()
	local trees = Talents.Trees()
	if not trees then return nil end
	local map, byID = {}, {}
	for _, t in ipairs(trees) do for _, n in ipairs(t.nodes) do byID[n.id] = n end end
	for home, t in ipairs(trees) do
		for _, n in ipairs(t.nodes) do
			map[n.name] = map[n.name] or { name = n.name, max = n.max, gate = n.gate or 0, home = home, x = n.x, req = {} }
		end
	end
	for _, n in pairs(byID) do
		for _, id in ipairs(n.edges) do
			-- (the game lists some lines from both ends, Intimidation and Bestial Wrath each hanging on the other: only a line
			-- going down is a "first take this", or neither would ever open)
			local to = byID[id]
			if to and map[to.name] and to.y > n.y then table.insert(map[to.name].req, n.name) end
		end
	end
	return map
end

-- The next point, checked against that tree. Some plans only name the talents that matter
-- (plan.key): those come first, the moment they open. A talent whose row is still shut needs points in its tree: the plan's
-- own fillers go there, else whatever else that tree has open. Never a talent that's full, shut, or not in the game.
-- Returns name, rank to buy, the most ranks it's worth, and the talent it opens when it's only a step on the way.
local function Walk(plan, ranks, map)
	local spent = {}
	for name, r in pairs(ranks) do if map[name] then spent[map[name].home] = (spent[map[name].home] or 0) + r end end
	local function Have(name) return ranks[name] or 0 end
	local function Open(i)
		if Have(i.name) >= i.max or (spent[i.home] or 0) < i.gate then return false end
		for _, r in ipairs(i.req) do if Have(r) < map[r].max then return false end end
		return true
	end
	local order = plan.order
	for _, e in ipairs(order) do
		local i = e.first and map[e[1]]
		if i and Have(e[1]) < math.min(e[2], i.max) and Open(i) then return e[1], Have(e[1]) + 1, math.min(e[2], i.max) end
	end
	local first = {}
	for n, e in ipairs(order) do first[e[1]] = first[e[1]] or n end
	local function PassedBy(n) -- five or more points in what comes later: you left this one out on purpose
		if order[n].must then return false end
		local later = 0
		for name, at in pairs(first) do if at > n then later = later + Have(name) end end
		return later >= 5
	end
	-- something to put points in so `goal` opens
	local function Toward(goal, n)
		for _, r in ipairs(goal.req) do
			local i = map[r]
			if Have(r) < i.max and Open(i) then return r, Have(r) + 1, i.max, goal.name end
		end
		local need = goal.gate - (spent[goal.home] or 0)
		if need <= 0 then return nil end
		local function Fill(name, rank)
			local i = map[name]
			if i and i.home == goal.home and Have(name) < math.min(rank or 99, i.max) and Open(i) then
				return name, Have(name) + 1, math.min(rank or 99, i.max), goal.name
			end
		end
		for k = n + 1, #order do
			if not order[k].late then
				local a, b, c, d = Fill(order[k][1], order[k][2])
				if a then return a, b, c, d end
			end
		end
		for _, f in ipairs(plan.fill or {}) do
			local a, b, c, d = Fill(f[1] or f, f[2])
			if a then return a, b, c, d end
		end
		local best
		for _, i in pairs(map) do
			if i.home == goal.home and Open(i) and (not best or i.gate < best.gate or (i.gate == best.gate and (i.max > best.max or (i.max == best.max and i.x < best.x)))) then best = i end
		end
		if best then return best.name, Have(best.name) + 1, best.max, goal.name end
	end
	for n, e in ipairs(order) do
		local i = map[e[1]]
		if i and Have(e[1]) < math.min(e[2], i.max) and not PassedBy(n) then
			if Open(i) then return e[1], Have(e[1]) + 1, math.min(e[2], i.max) end
			local a, b, c, d = Toward(i, n)
			if a then return a, b, c, d end
		end
	end
	-- the plan is through and points are left: its fillers, wherever they are
	for _, f in ipairs(plan.fill or {}) do
		local i = map[f[1] or f]
		if i and Have(i.name) < math.min(f[2] or 99, i.max) and Open(i) then return i.name, Have(i.name) + 1, math.min(f[2] or 99, i.max) end
	end
end

Talents.Walk = Walk -- tools/testrun.lua walks every plan through the real trees

-- The plan's next point for these ranks: name, rank to buy, rank the plan wants.
local function Pick(order, ranks, plan, map)
	if map then return Walk(plan, ranks, map) end
	if plan and plan.key then return nil end -- (without the game's tree there's no telling which rows are open)
	-- Rows open with points spent (e.at): never suggest a talent you can't take yet, and take a
	-- capstone (e.first) the moment its row opens.
	local spent = Spent(ranks)
	local function Open(e) return not e.at or spent >= e.at end
	for _, e in ipairs(order) do
		local have = ranks[e[1]]
		if e.first and have and have < e[2] and Open(e) then
			return e[1], have + 1, e[2]
		end
	end
	-- A talent you walked past (5 or more points already in talents the plan takes later) is your
	-- choice, not a mistake: don't keep suggesting it.
	local first = {}
	for i, e in ipairs(order) do first[e[1]] = first[e[1]] or i end
	local function PassedBy(i)
		local later = 0
		for name, at in pairs(first) do
			if at > i then later = later + (ranks[name] or 0) end
		end
		return later >= 5
	end
	for i, e in ipairs(order) do
		local have = ranks[e[1]]
		if have and have < e[2] and Open(e) and not PassedBy(i) then
			return e[1], have + 1, e[2]
		end
	end
end

-- name, rank to buy, rank the plan wants: the next point in the plan. nil when there's no plan or it's done.
function Talents.Next()
	local plan = Talents.Plan()
	local order = plan and plan.order
	local early = (Talents.Unspent() or 0) > 0 -- a point the game says is there counts, whatever the level
	if not order or ns.PlayerLevel() < 5 or (ns.PlayerLevel() < Talents.FirstLevel() and not early) or Talents.OffPlan() then
		return nil
	end
	if ns.PlayerLevel() >= 60 and Talents.Unspent() == 0 then return nil end -- no more points are coming
	local ranks = Ranks()
	-- Remembered ranks older than your level can't say whether newer points are spent: when every
	-- point up to this level is accounted for, there's nothing to suggest.
	if ranks and Talents.Unspent() == nil and Spent(ranks) >= ns.PlayerLevel() - Talents.FirstLevel() + 1 then
		return nil
	end
	if ranks then return Pick(order, ranks, plan, Map()) end
	if plan.key then return nil end
	-- No talent API: go by level (one point per level from 10, or earlier with Talented), assuming the
	-- plan was followed.
	local spent, sim = ns.PlayerLevel() - Talents.FirstLevel(), {}
	for _, e in ipairs(order) do
		local have = sim[e[1]] or 0
		local need = e[2] - have
		if spent < need then
			return e[1], have + spent + 1, e[2]
		end
		spent = spent - need
		sim[e[1]] = e[2]
	end
end

-- The next `n` points the plan would spend from where you are: { { name, rank, goal } }.
function Talents.Upcoming(n)
	local plan = Talents.Plan()
	local ranks = Ranks()
	if not (plan and plan.order and ranks) or Talents.OffPlan() then return {} end
	if ns.PlayerLevel() >= 60 then n = math.min(n, Talents.Unspent() or n) end
	local sim, out, map = {}, {}, Map()
	for k, v in pairs(ranks) do sim[k] = v end
	for _ = 1, n do
		local name, rank, goal, opens = Pick(plan.order, sim, plan, map)
		if not name then break end
		sim[name] = rank
		out[#out + 1] = { name, rank, goal, opens }
	end
	return out
end

-- The point you get at a level ahead of you: name, rank, goal. Counts from the points you have now.
function Talents.At(level)
	local plan = Talents.Plan()
	local ahead = level - ns.PlayerLevel()
	if not plan or ahead < 1 then return nil end
	local free = Talents.Unspent() or 0
	local list = Talents.Upcoming(free + ahead)
	local e = list[free + ahead]
	if e then return e[1], e[2], e[3] end
end

-- What one rank of a talent does, in the game's own words, or nil. (The talent's plain spell text has the numbers of some
--
local LABELS = { "^Passive$", "^Rank %d", "^Next Rank", "^Requires ", "^Spend %d", "^Click ", "^Right%-?[Cc]lick", "^Talent$" }
local function Clean(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))end
local function Says(text)
	text = U.SafeString(text)
	text = text and Clean(text)
	if not text or #text < 12 then return nil end
	for _, label in ipairs(LABELS) do if text:find(label) then return nil end end
	return text
end
function Talents.Words(entryID, rank)
	if not (entryID and rank) then return nil end
	local ok, text = pcall(function() return C_Traits.GetTraitDescription(entryID, rank) end)
	text = ok and Says(text) or nil
	if not text then
		local good, info = pcall(function() return C_TooltipInfo.GetTraitEntry(entryID, rank) end)
		for i, line in ipairs(good and type(info) == "table" and type(info.lines) == "table" and info.lines or {}) do
			local t = i > 1 and Says(line.leftText) -- (the first line is its name)
			if t and #t > #(text or "") then text = t end
		end
	end
	return text
end

-- The same by name: what the next rank of a talent does.
function Talents.WordsFor(name, rank)
	for _, t in ipairs(Talents.Trees() or {}) do
		for _, n in ipairs(t.nodes) do if n.name == name then return Talents.Words(n.entry, rank) end end
	end
end

-- How many more points in its tree a talent needs before its row opens, when the game says so. More: Blizzard's own tooltip
-- reads "Spend 1 more point" from this number.
function Talents.Gate(TR, configID, node)
	local gate
	for _, id in ipairs(TR.GetConditionInfo and node.conditionIDs or {}) do
		local ok, c = pcall(TR.GetConditionInfo, configID, id)
		local n = ok and type(c) == "table" and c.spentAmountRequired
		if U.AreNumbers(n) and n > (gate or 0) then gate = n end
	end
	return gate
end
function Talents.Rows(nodes)
	local ys, seen = {}, {}
	for _, n in ipairs(nodes) do if not seen[n.y] then seen[n.y] = true ys[#ys + 1] = n.y end end
	table.sort(ys)
	local row = {}
	for i, y in ipairs(ys) do row[y] = i end
	for _, n in ipairs(nodes) do n.gate = (row[n.y] - 1) * 5 end
end
-- What the game says about a tree wins: spent plus missing. A row it calls open is open.
local function Gates(trees)
	local told = false
	for _, t in ipairs(trees) do for _, n in ipairs(t.nodes) do told = told or (n.need or 0) > 0 end end
	if not told then return end
	for _, t in ipairs(trees) do
		for _, n in ipairs(t.nodes) do n.gate = (n.need or 0) > 0 and t.spent + n.need or math.min(n.gate, t.spent) end
	end
end

-- The class trees the way the game lays them out: { { name, spent, nodes = { { id, name, spell, icon, x, y,
-- rank, max, gate, open, edges = { nodeID } } } } }, or nil when they can't be read. Cached for 3 seconds.
local treeCache, treeAt = nil, -10
function Talents.Trees()
	if GetTime() - treeAt < 3 then return treeCache end
	treeAt, treeCache = GetTime(), nil
	local TR, CT = C_Traits, C_ClassTalents
	if not (TR and CT and CT.GetActiveConfigID and TR.GetTreeNodes and TR.GetNodeInfo) then return nil end
	local spellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	local legacy = ns.Legacy and ns.Legacy.PERKS or {}
	local ok, result = pcall(function()
		local configID = CT.GetActiveConfigID()
		local cfg = configID and TR.GetConfigInfo(configID)
		local best
		for i, treeID in ipairs(cfg and cfg.treeIDs or {}) do
			if i > 8 then break end
			local nodes, perks = {}, 0
			for _, nodeID in ipairs(TR.GetTreeNodes(treeID) or {}) do
				local node = TR.GetNodeInfo(configID, nodeID)
				local entryID = node and ((node.activeEntry and node.activeEntry.entryID) or (node.entryIDs and node.entryIDs[1]))
				local entry = entryID and TR.GetEntryInfo(configID, entryID)
				local def = entry and entry.definitionID and TR.GetDefinitionInfo(entry.definitionID)
				local name = def and (U.SafeString(def.overrideName) or (def.spellID and U.SafeString((spellName(def.spellID)))))
				if name and node.isVisible ~= false and U.AreNumbers(node.posX, node.posY) then
					if legacy[name] then perks = perks + 1 end
					local edges = {}
					for _, e in ipairs(node.visibleEdges or {}) do edges[#edges + 1] = e.targetNode end
					nodes[#nodes + 1] = { id = nodeID, entry = entryID, name = name, spell = def.spellID, icon = def.overrideIcon, x = node.posX, y = node.posY,
						rank = node.currentRank or node.activeRank or 0, max = node.maxRanks or 1, open = node.isAvailable ~= false, groups = node.groupIDs or {}, edges = edges,
						need = Talents.Gate(TR, configID, node) }
				end
			end
			if perks < 3 and #nodes > (best and #best.nodes or 0) then best = { treeID = treeID, nodes = nodes } end
		end
		if not best then return nil end
		Talents.Rows(best.nodes)
		-- The game names each of the three trees by a node group; without that, split on the wide gaps.
		local trees, homes = {}, {}
		local infos = TR.GetGroupDisplayInfoByTreeID and TR.GetGroupDisplayInfoByTreeID(best.treeID) or {}
		for _, info in ipairs(infos) do
			local t = { name = U.SafeString(info.displayName) or "", spent = 0, nodes = {} }
			trees[#trees + 1] = t
			homes[info.groupID] = t
		end
		local lost = 0
		for _, n in ipairs(best.nodes) do
			local home
			for _, g in ipairs(n.groups) do home = home or homes[g] end
			if home then home.nodes[#home.nodes + 1] = n else lost = lost + 1 end
		end
		if #trees < 2 or lost > 0 then
			trees = {}
			local xs = {}
			for _, n in ipairs(best.nodes) do xs[#xs + 1] = n.x end
			table.sort(xs)
			local gaps = {}
			for i = 2, #xs do gaps[#gaps + 1] = { xs[i] - xs[i - 1], (xs[i] + xs[i - 1]) / 2 } end
			table.sort(gaps, function(a, b) return a[1] > b[1] end)
			local cuts = { gaps[1] and gaps[1][2] or 0, gaps[2] and gaps[2][2] or 0 }
			table.sort(cuts)
			for i = 1, 3 do trees[i] = { name = "", spent = 0, nodes = {} } end
			for _, n in ipairs(best.nodes) do
				local t = trees[n.x < cuts[1] and 1 or n.x < cuts[2] and 2 or 3]
				t.nodes[#t.nodes + 1] = n
			end
		end
		for _, t in ipairs(trees) do
			for _, n in ipairs(t.nodes) do t.spent = t.spent + (U.AreNumbers(n.rank) and n.rank or 0) end
		end
		Gates(trees)
		return trees
	end)
	treeCache = ok and result or nil
	return treeCache
end

-- Short text for the bar and chat, or nil when no point is waiting.
function Talents.Line()
	local unspent = Talents.Unspent()
	if unspent == 0 then return nil end
	if unspent == nil then
		-- Forever doesn't tell addons about unspent points: show the hint for a while after a level up.
		local due = ns.char and ns.char.talentDue
		if due == true then due = time(); ns.char.talentDue = due end -- saved by an older version
		if not due or time() - due > HINT_SECONDS then
			if ns.char then ns.char.talentDue = nil end
			return nil
		end
	end
	local name, rank, goal = Talents.Next()
	if not name then
		-- No plan for this class (or it's done), but points are waiting: still say so.
		if unspent and unspent > 0 then
			return string.format("%d point%s to spend", unspent, unspent == 1 and "" or "s")
		end
		return nil
	end
	return string.format("%s %d/%d", name, rank, goal)
end

-- What players call the specs.
local NICKNAMES = {
	aff = "Affliction", affli = "Affliction", demo = "Demonology", destro = "Destruction",
	ret = "Retribution", prot = "Protection", bm = "Beast Mastery", beast = "Beast Mastery", mm = "Marksmanship", surv = "Survival",
	disc = "Discipline", resto = "Restoration", ele = "Elemental", enh = "Enhancement", sub = "Subtlety", tank = "Feral tank",
	boomkin = "Balance", boomy = "Balance", moonkin = "Balance", owl = "Balance", cat = "Feral", bear = "Feral",
}

-- /mo spec [name|auto]: list the plans, pick one, or let Marching Orders pick from your talents.
function Talents.SetSpec(rest)
	local plans = Talents.Plans()
	if #plans == 0 then
		ns.Print("No talent plans for your class yet. Talent hints just say how many points you have to spend.")
		return
	end
	rest = (rest or ""):lower()
	if rest == "auto" then
		ns.char.spec = nil
		local plan = Talents.Plan()
		ns.Print("Marching Orders picks the plan from your talents again: %s for now.", plan.spec)
		return
	end
	if rest ~= "" then
		local wanted = NICKNAMES[rest] and NICKNAMES[rest]:lower()
		local exact
		for _, p in ipairs(plans) do exact = exact or p.spec:lower() == (wanted or rest) end
		for _, p in ipairs(plans) do
			local name = p.spec:lower()
			if name == (wanted or rest) or not exact and name:sub(1, #rest) == rest then
				ns.char.spec = p.spec
				ns.Print("Talent hints now follow the |cffffffff%s|r plan. Marching Orders menu > Talent plan > Auto lets Marching Orders pick again.", p.spec)
				if ns.Bar and ns.Bar.Refresh then ns.Bar.Refresh() end
				return
			end
		end
	end
	if rest ~= "" then ns.Print("No \"%s\" plan for your class.", rest) end
	local current, how = Talents.Plan()
	local names = {}
	for _, p in ipairs(plans) do
		names[#names + 1] = p.spec == current.spec and ("|cffffffff" .. p.spec .. "|r") or p.spec
	end
	ns.Print("Talent plans for your class: %s. Following %s (%s).", table.concat(names, ", "), current.spec,
		how == "chosen" and "you picked it" or how == "talents" and "it matches your points" or "the default")
	ns.Print("Pick one in the Marching Orders menu (minimap button) > Talent plan, or choose Auto to let Marching Orders pick from your talents.")
end

function Talents.Tell()
	local line = Talents.Line()
	if not line and Talents.Unspent() == nil then
		local name, rank, goal = Talents.Next()
		line = name and string.format("%s %d/%d", name, rank, goal)
		if line then
			ns.Print("At level %d the build's point goes in |cffffffff%s|r.", ns.PlayerLevel(), line)
			return
		end
	end
	if line then
		local plan, how = Talents.Plan()
		ns.Print("Talent point: put it in |cffffffff%s|r%s.", line, plan and not line:find("to spend$") and (" (" .. plan.spec .. " plan)") or "")
		-- The first time, say which plan this is and how to change it.
		if plan and how == "default" and #Talents.Plans() > 1 and ns.char and not ns.char.specNoted then
			ns.char.specNoted = true
			local names = {}
			for i, p in ipairs(Talents.Plans()) do
				if i > 1 then names[#names + 1] = p.spec end
			end
			ns.Print("Talent hints follow the %s plan. Playing %s? Pick it on the Talents page. Marching Orders also switches by itself once your points show another spec.",
				plan.spec, table.concat(names, " or "))
		end
	elseif not (ns.TalentOrders and ns.TalentOrders[select(2, UnitClass("player"))]) then
		ns.Print("No talent plan for this class yet.")
	else
		ns.Print("No talent point waiting.")
	end
end

ns:On("PLAYER_LEVEL_UP", function(level)
	if U.AreNumbers(level) and level >= 10 then
		ns.char.talentDue = time()
		ns.After(3, function()
			if ns.db.options.talentHints and Talents.Line() then Talents.Tell() end
		end)
	end
end)
-- The talent window (or anything else that brings the talent calls) just loaded: read the real ranks.
ns:On("ADDON_LOADED", function(name)
	if type(name) == "string" and name:find("Talent") then
		ns.char.diag = ns.char.diag or {}
		ns.char.diag.talentAddon = name
		ns.After(1, function() Ranks(); ns:Fire("MarchingOrders_Changed") end)
	end
end)
ns:On("TRAIT_CONFIG_UPDATED", function()
	traitAt, treeAt = -10, -10
	ns:Fire("MarchingOrders_Changed")
end)
ns:On("CHARACTER_POINTS_CHANGED", function()
	Ranks()
	if Talents.Unspent() == 0 or Talents.Unspent() == nil then
		ns.char.talentDue = nil
	end
	ns:Fire("MarchingOrders_Changed")
end)
