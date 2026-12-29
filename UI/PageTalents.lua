-- Marching Orders Journal: Talents. Your class's real trees, drawn from the game's own data over its painting for
-- your spec, with the plan's next points numbered on them. Then the plan as a checklist, and Legacy.
local _, ns = ...
local T, K, J = ns.Theme, ns.Kit, ns.Journal
local Icon = K.Path

local NODE, HEAD = 32, 40
local READY, WAIT = "Interface\\RaidFrame\\ReadyCheck-Ready", K.DOT

-- "Two-Handed Weapon Specialization" doesn't fit a third of the page.
local function Brief(name) return #name > 25 and (name:gsub("Specialization", "Spec."):gsub("^Improved ", "Imp. ")) or name end

-- What a point adds, where it has been worked out: "+1.8%".
local function Adds(plan, name)
	local w = plan and plan.worth and plan.worth[name]
	return w and string.format(w >= 1 and w % 1 == 0 and "+%d%%" or "+%.1f%%", w) or nil
end

local function MakeNode(owner)
	local b = CreateFrame("Button", nil, owner)
	b:SetSize(NODE, NODE)
	b.glow = b:CreateTexture(nil, "BACKGROUND")
	b.glow:SetPoint("CENTER")
	b.glow:SetSize(NODE * 2.1, NODE * 2.1)
	b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	b.glow:SetBlendMode("ADD")
	b.glow:SetVertexColor(1, 0.82, 0.2)
	local ag = b.glow.CreateAnimationGroup and b.glow:CreateAnimationGroup()
	if ag then
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(0.35)
		a:SetToAlpha(1)
		a:SetDuration(0.8)
		ag:SetLooping("BOUNCE")
		b.pulse = ag
	end
	b.icon = K.FramedIcon(b, NODE)
	b.icon:SetPoint("CENTER")
	local top = CreateFrame("Frame", nil, b)
	top:SetAllPoints()
	local plate = top:CreateTexture(nil, "ARTWORK")
	plate:SetSize(26, 13)
	plate:SetPoint("BOTTOM", 0, -9)
	plate:SetColorTexture(0, 0, 0, 0.8)
	b.rank = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.rank:SetPoint("CENTER", plate)
	b.disc = top:CreateTexture(nil, "ARTWORK")
	b.disc:SetSize(18, 18)
	b.disc:SetPoint("CENTER", b, "TOPRIGHT", -1, -1)
	b.disc:SetColorTexture(1, 0.78, 0.1, 1)
	K.Round(top, b.disc)
	b.order = top:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.order:SetPoint("CENTER", b.disc)
	b.order:SetTextColor(0.12, 0.07, 0)
	b:SetScript("OnEnter", ns.Protect(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local n = self.node
		local now, coming = n.rank > 0 and ns.Talents.Words(n.entry, n.rank), n.rank < n.max and ns.Talents.Words(n.entry, n.rank + 1)
		if now or coming then
			GameTooltip:AddLine(n.name, 1, 1, 1)
			GameTooltip:AddLine(string.format("Rank %d of %d", n.rank, n.max), K.gold[1], K.gold[2], K.gold[3])
			if now then GameTooltip:AddLine(now, K.body[1], K.body[2], K.body[3], true) end
			if coming then
				if now then GameTooltip:AddLine("Next rank:", 1, 1, 1) end
				GameTooltip:AddLine(coming, K.body[1], K.body[2], K.body[3], true)
			end
		else
			if not (n.spell and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, n.spell)) then GameTooltip:AddLine(n.name, 1, 1, 1) end
			GameTooltip:AddLine(string.format("Rank %d of %d", n.rank, n.max), K.gold[1], K.gold[2], K.gold[3])
		end
		if self.worth and n.rank < n.max then GameTooltip:AddLine(self.worth, 0.45, 0.85, 0.42, true) end
		if self.planLine then GameTooltip:AddLine(self.planLine, 0.45, 0.85, 0.42, true) end
		GameTooltip:Show()
	end))
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function MakeBoard(owner)
	local f = K.Panel("Frame", owner)
	local clip = CreateFrame("Frame", nil, f)
	clip:SetPoint("TOPLEFT", 4, -4)
	clip:SetPoint("BOTTOMRIGHT", -4, 4)
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	local inner = CreateFrame("Frame", nil, clip)
	inner:SetAllPoints()
	f.art = inner:CreateTexture(nil, "BACKGROUND")
	local dim = inner:CreateTexture(nil, "BORDER")
	dim:SetAllPoints()
	dim:SetColorTexture(0.02, 0.015, 0.01, 0.42)
	f.lines = CreateFrame("Frame", nil, f)
	f.lines:SetAllPoints()
	f.lines:SetFrameLevel((f:GetFrameLevel() or 1) + 6)
	f.top = CreateFrame("Frame", nil, f)
	f.top:SetAllPoints()
	f.top:SetFrameLevel((f:GetFrameLevel() or 1) + 8)
	f.nodes, f.edges, f.heads, f.rules = {}, {}, {}, {}
	return f
end

-- want = the raid build's ranks by name: the board then shows where yours differ instead of the next points.
local function DrawBoard(trees, upcoming, want)
	local plan = ns.Talents.Plan()
	-- when each talent's next point comes: name -> { place in line, rank }
	local soon = {}
	for i, u in ipairs(upcoming) do soon[u[1]] = soon[u[1]] or { i, u[2], u[3], u[4] } end
	local w = K.Page.width - 16
	local colW = (w - 8) / #trees
	-- rows as the game spaces them, squeezed to fit
	local rows = 1
	for _, t in ipairs(trees) do
		local ys = {}
		for _, n in ipairs(t.nodes) do ys[n.y] = true end
		local c = 0
		for _ in pairs(ys) do c = c + 1 end
		rows = math.max(rows, c)
	end
	local rowH = 53
	local h = HEAD + rows * rowH + 14
	local f = K.Take("board", MakeBoard)
	f:SetSize(w, h)
	f:SetPoint("TOPLEFT", f:GetParent(), "TOPLEFT", 8, K.Page.y)
	local art = J.SpecArt()
	f.art:ClearAllPoints()
	if art and K.Atlas(f.art, art.atlas) then
		local aw = math.max(w, h * art.w / art.h)
		f.art:SetSize(aw, aw * art.h / art.w)
		f.art:SetPoint("TOPRIGHT")
	else
		f.art:SetColorTexture(0.08, 0.055, 0.04, 1)
		f.art:SetAllPoints()
	end
	local used, lines = 0, 0
	for ti, t in ipairs(trees) do
		local x0 = 4 + (ti - 1) * colW
		local head = f.heads[ti]
		if not head then
			head = T.Text(f.top, "GameFontNormalMed3")
			f.heads[ti] = head
		end
		head:ClearAllPoints()
		head:SetPoint("TOP", f, "TOPLEFT", x0 + colW / 2, -14)
		head:SetText(string.format("%s  |cffffffff%d|r", t.name ~= "" and t.name or ("Tree " .. ti), t.spent))
		if ti > 1 then
			local rule = f.rules[ti] or f.lines:CreateTexture(nil, "BACKGROUND")
			f.rules[ti] = rule
			rule:SetWidth(1)
			rule:ClearAllPoints()
			rule:SetPoint("TOPLEFT", f, "TOPLEFT", x0, -12)
			rule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x0, 12)
			rule:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.45)
		end
		local minX, maxX = math.huge, -math.huge
		local ys, seen = {}, {}
		for _, n in ipairs(t.nodes) do
			minX, maxX = math.min(minX, n.x), math.max(maxX, n.x)
			if not seen[n.y] then
				seen[n.y] = true
				ys[#ys + 1] = n.y
			end
		end
		table.sort(ys)
		local rowOf = {}
		for i, y in ipairs(ys) do rowOf[y] = i end
		local span = math.max(1, maxX - minX)
		local room = math.min(colW - NODE - 34, 3 * 62)
		local at = {}
		for _, n in ipairs(t.nodes) do
			local cx = x0 + colW / 2 + ((n.x - minX) / span - 0.5) * room
			local cy = -HEAD - (rowOf[n.y] - 0.5) * rowH
			at[n.id] = { cx, cy, n }
			used = used + 1
			local b = f.nodes[used] or MakeNode(f.top)
			f.nodes[used] = b
			b:ClearAllPoints()
			b:SetPoint("CENTER", f, "TOPLEFT", cx, cy)
			b:Show()
			b.node = n
			K.SetIcon(b.icon, n.icon or (n.spell and K.SpellIcon(n.spell)) or nil)
			local s = soon[n.name]
			local full, some = n.rank >= n.max, n.rank > 0
			local goal = want and (want[n.name] or 0)
			local off = goal and goal ~= n.rank -- the raid build has another number there
			if off then s = { 0 } end
			if b.icon.SetDesaturated then b.icon:SetDesaturated(not (some or s) and true or false) end
			b.icon:SetAlpha((some or s) and 1 or 0.7)
			if b.icon.ratio then
				local c = off and (goal > n.rank and K.yellow or K.red) or full and K.gold or some and K.green or s and { 1, 1, 1 } or { 0.55, 0.55, 0.55 }
				b.icon.frame:SetVertexColor(c[1], c[2], c[3])
			end
			b.rank:SetText(n.rank .. "/" .. n.max)
			local rc = off and (goal > n.rank and K.yellow or K.red) or full and K.gold or some and K.green or K.dim
			b.rank:SetTextColor(rc[1], rc[2], rc[3])
			b.disc:SetShown(s ~= nil)
			b.order:SetText(off and tostring(goal) or s and tostring(s[1]) or "")
			b.glow:SetShown(s and s[1] == 1 or false)
			if b.pulse then if s and s[1] == 1 then b.pulse:Play() else b.pulse:Stop() end end
			b.planLine = off and (goal == 0 and "The raid build leaves this one out." or string.format("The raid build has %d of %d here.", goal, n.max))
				or s and (s[1] == 1 and string.format("Your next point: rank %d.", s[2]) or string.format("In your plan, %d points from now: rank %d.", s[1], s[2])) .. (s[4] and (" It opens " .. s[4] .. ".") or "") or nil
			local adds = Adds(plan, n.name)
			b.worth = adds and not want and ("Each point adds about " .. adds:sub(2) .. " to your damage.") or nil
		end
		for _, n in ipairs(t.nodes) do
			for _, target in ipairs(n.edges) do
				local a, b = at[n.id], at[target]
				if a and b and f.lines.CreateLine then
					lines = lines + 1
					local line = f.edges[lines] or f.lines:CreateLine(nil, "ARTWORK")
					f.edges[lines] = line
					if line then
						line:SetThickness(3)
						line:SetStartPoint("TOPLEFT", f, a[1], a[2])
						line:SetEndPoint("TOPLEFT", f, b[1], b[2])
						local on = n.rank >= n.max
						line:SetColorTexture(on and 1 or 0.45, on and 0.8 or 0.38, on and 0.2 or 0.3, on and 0.9 or 0.6)
						line:Show()
					end
				end
			end
		end
	end
	for i = used + 1, #f.nodes do f.nodes[i]:Hide() end
	for i = lines + 1, #f.edges do f.edges[i]:Hide() end
	for i = #trees + 1, #f.heads do f.heads[i]:SetText("") end
	K.Page.y = K.Page.y - h - 8
	K.Note({ board = trees, upcoming = upcoming })
end

local function PlanRows(plan)
	local ranks = ns.Talents.Ranks() or {}
	local nextName, nextRank = ns.Talents.Next()
	local rows = {}
	local max = {} -- what the game allows
	for _, t in ipairs(ns.Talents.Trees() or {}) do for _, n in ipairs(t.nodes) do max[n.name] = n.max end end
	local last = {} -- (a talent that comes up twice: once its first part is done, only the rest shows)
	for i, o in ipairs(plan.order) do last[o[1]] = i end
	for i, o in ipairs(plan.order) do
		local e = { o[1], math.min(o[2], max[o[1]] or o[2]) }
		local have = ranks[e[1]] or 0
		local text = string.format("%s %d/%d", Brief(e[1]), math.min(have, e[2]), e[2])
		local adds = have < e[2] and Adds(plan, e[1])
		if adds then text = text .. "  |cff73d96b" .. adds .. "|r" end
		if have >= e[2] and last[e[1]] > i then -- said further down
		elseif have >= e[2] then rows[#rows + 1] = { text, READY, K.dim }
		elseif e[1] == nextName and nextRank and nextRank <= e[2] and nextRank > have then rows[#rows + 1] = { text .. "   next", "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up", K.gold }
		else rows[#rows + 1] = { text, WAIT, K.body } end
	end
	return rows
end

local ROLE = { healer = "healer", tank = "tank" }

-- Follow another plan, or let your points decide: one chip each (it used to hide in Settings).
local function Choices(plan, how)
	local plans = ns.Talents.Plans()
	if #plans < 2 then return end
	local list = { { label = "Auto", on = how ~= "chosen", tip = "Your points decide which plan you follow.", fn = function() ns.char.spec = nil ns:Fire("MarchingOrders_Changed") J.Render() end } }
	for _, p in ipairs(plans) do
		list[#list + 1] = { label = p.spec .. (ROLE[p.role] and p.role ~= "damage" and (" (" .. p.role .. ")") or ""), on = how == "chosen" and p == plan,
			tip = p.raid and "The raid build, from its first point on: made for groups." or "The leveling plan" .. (p.source and not p.source:find("Marching Orders") and (" from " .. p.source) or "") .. ".",
			fn = function() ns.char.spec = p.spec ns:Fire("MarchingOrders_Changed") J.Render() end }
	end
	K.Switches(list)
end

-- "17% hit against a boss: Precision gives you 6, your gear brings the other 11."
local function HitLine(b)
	if not b.hit then return nil end
	local need, own, from = b.hit[1], b.hit[2], b.hit[3]
	return string.format("Against a boss you want |cffffffff%d%%|r hit%s", need, own and string.format(": %s gives you %d, your gear brings the other %d.", from, own, need - own) or ", all of it from gear.")
end
J.HitLine = HitLine

------------------------------------------------------------------------
-- Level 60: your points next to the raid build
------------------------------------------------------------------------
local shown -- the build picked with the chips; nil = yours
table.insert(J.Forget, function() shown = nil end)

local function RaidPage()
	local builds = ns.Talents.Plans()
	local mine = ns.Talents.RaidBuild()
	local tree = ns.Talents.MainTree()
	local trees, free = ns.Talents.Trees(), ns.Talents.Unspent()
	local b
	for _, x in ipairs(builds) do if x.spec == shown then b = x end end
	b = b or mine
	local ranks = ns.Talents.Ranks()
	local function Name(x) return x.name or x.spec end
	local list, move, want = {}, 0, nil
	if not b then
		K.Card({ icon = K.ClassIcon, title = tree and ("No raid build for " .. tree .. " yet") or "Raid builds", badge = free and free > 0 and (free .. " to spend") or nil, badgeColor = K.yellow,
			body = tree and "The raid guides don't have one worth trusting. Pick another below to see how far yours is from it." or "Pick one below." })
	else
		if ranks then list, move, want = ns.Talents.Diff(b, ranks) end
		local goal = {}
		for _, e in ipairs(b.order) do goal[e[1]] = math.max(goal[e[1]] or 0, e[2]) end
		local split, yours = ns.Talents.Split(goal), ranks and ns.Talents.Split(ranks)
		local lines = {}
		if not ranks then lines[1] = "Open the talent window once (N), so Marching Orders can put yours next to it."
		elseif #list == 0 then lines[1] = "|cff66dd66You have it, point for point.|r"
		else lines[1] = string.format("Yours is |cffffffff%s|r: %d point%s to move. The gold numbers on the tree are what this build has there.", yours or "?", move, move == 1 and "" or "s") end
		lines[#lines + 1] = HitLine(b)
		lines[#lines + 1] = b.note
		lines[#lines + 1] = "|cffa89a86" .. b.source .. "; " .. (b.agree and "most guides agree on it." or "the guides differ on the last few points, so those are your call.") .. "|r"
		K.Card({ icon = K.ClassIcon, title = Name(b) .. " raid build", badge = (split or "") .. (free and free > 0 and string.format("  |cffffd100%d to spend|r", free) or ""), badgeColor = K.gold, accent = ranks and #list == 0 and K.green or K.gold,
			body = table.concat(lines, "\n"), buttons = { { label = "What to press on a boss", fn = function() J.Press("raid", b.spec) end } } })
	end
	if #builds > 1 then
		local chips = {}
		for _, x in ipairs(builds) do
			chips[#chips + 1] = { label = Name(x) .. (x == mine and "  |cffffd100yours|r" or ROLE[x.role] and (" (" .. x.role .. ")") or ""), on = x == b, fn = function() shown = x.spec J.Render() end, tip = "Shows it on your trees." }
		end
		K.Switches(chips)
	end
	if trees then
		DrawBoard(trees, {}, want)
	elseif b then
		K.Quiet("The game hasn't handed over your talent trees yet: open the talent window once (N) and they show here.")
	end
	if #list > 0 then
		K.Header("What to change", "white: yours, then the raid build's")
		local rows = {}
		for _, e in ipairs(list) do rows[#rows + 1] = { string.format("%s   |cffffffff%d|r to |cffffffff%d|r", Brief(e[1]), e[2], e[3]), WAIT, e[3] > e[2] and K.yellow or K.red } end
		K.Rows(rows, 3)
	end
end

local asked = {}
J.Pages.talents = function()
	if ns.PlayerLevel() >= 60 and ns.Talents.Plans() == (ns.RaidBuilds or {})[select(2, UnitClass("player")) or ""] then
		RaidPage()
		return J.LegacyCard()
	end
	local plan, how = ns.Talents.Plan()
	local free = ns.Talents.Unspent()
	local upcoming = ns.Talents.Upcoming(6)
	local off = ns.Talents.OffPlan()
	local trees = ns.Talents.Trees()
	if not plan then
		K.Card({ icon = K.ClassIcon, title = "No talent plan for your class yet", badge = free and free > 0 and (free .. " to spend") or nil, badgeColor = K.yellow,
			body = "Your trees are below." })
	else
		local nxt = upcoming[1]
		local does = nxt and ns.Talents.WordsFor(nxt[1], nxt[2])
		if nxt and trees and not does and not asked[nxt[1]] then -- (the game reads a talent's words in when they're asked for)
			asked[nxt[1]] = true
			ns.After(1, function() if J.IsShown() and J.Current() == "talents" then J.Soon() end end)
		end
		local why = how == "chosen" and "your pick" or how == "talents" and "it matches your points" or "the usual leveling spec"
		K.Card({ icon = K.ClassIcon, title = plan.spec .. " plan", badge = free and free > 0 and string.format("%d point%s to spend", free, free == 1 and "" or "s") or nil,
			badgeColor = K.yellow, accent = free and free > 0 and K.yellow or nil,
			body = off and "Your points don't follow a Marching Orders plan, so it won't suggest any. Pick one below."
				or (nxt and string.format("Next: |cffffffff%s|r, rank %d of %d%s.%s The gold numbers on the tree are your next points in order.%s", nxt[1], nxt[2], nxt[3], nxt[4] and (", it opens " .. nxt[4]) or "",
						Adds(plan, nxt[1]) and (" About " .. Adds(plan, nxt[1]):sub(2) .. " more damage.") or "", does and ("\n|cffc8bca4" .. does .. "|r") or "")
					or trees and "The plan is done: spend the rest as you like." or "Open the talent window once (N): Marching Orders checks every step against the game's own tree.")
				.. "\n|cffa89a86" .. (plan.source and not plan.source:find("Marching Orders") and (plan.source .. "; ") or "") .. why .. "."
				.. (plan.raid and " This is the raid build from its first point on: made for groups, slower on your own." or "") .. "|r" })
		Choices(plan, how)
	end
	if trees then
		DrawBoard(trees, upcoming)
	elseif plan and plan.order then
		K.Quiet("The game hasn't handed over your talent trees yet: open the talent window once (N) and they show here.")
	end
	if plan and plan.order then
		K.Header(plan.key and "The talents that matter, in order" or "The plan, in order",
			plan.key and "points in between go where the next one needs them" or plan.worth and "in green: what one point adds to your damage" or nil)
		K.Rows(PlanRows(plan), 3)
	end
	J.LegacyCard()
end

function J.LegacyCard()
	local L = ns.Legacy
	if L then
		local r = L.Read()
		local pts = L.AccountPoints()
		K.Header("Legacy", pts and (pts .. (pts == 1 and " Legacy Point" or " Legacy Points") .. " earned on your account") or nil)
		local ranks = r and r.ranks or (ns.char.legacy and ns.char.legacy.ranks) or {}
		local name, rank, goal, why = L.Next(ranks)
		K.Card({ icon = function(tex) if not K.Atlas(tex, "UI-Legacy-Tree-Adventure") then K.SetIcon(tex, Icon("Spell_Holy_HolySmite")) end end,
			title = ns.PlayerLevel() >= 60 and "Your Legacy points" or "Leveling build", badge = r and string.format("%d of %d spent%s", r.spent, L.CAP, r.unspent and r.unspent > 0 and (", " .. r.unspent .. " to spend") or "") or nil,
			badgeColor = r and r.unspent and r.unspent > 0 and K.yellow or K.body, accent = r and r.unspent and r.unspent > 0 and K.yellow or nil,
			body = ns.PlayerLevel() >= 60 and "These picks are for leveling. No raid guide has a Legacy build worth trusting yet."
				or (name and string.format("Next: |cffffffff%s|r, rank %d of %d: %s.", name, rank, goal, why) or "The leveling build is done.")
				.. "\n|cffa89a86" .. L.PLAN.source .. ". Spend them in the Legacy window, under Trees.|r" })
		local rows = {}
		for _, e in ipairs(L.PLAN.order) do
			local have = ranks[e[1]] or 0
			rows[#rows + 1] = { string.format("%s %d/%d", e[1], math.min(have, e[2]), e[2]), have >= e[2] and READY or WAIT, have >= e[2] and K.dim or K.body }
		end
		K.Rows(rows, 2)
	end
end
