-- Marching Orders: the level-up card, a few seconds after you ding: your spec's painting, the new spells as icons,
-- what to train first if money is short, your talent point, dungeons that just opened up. Drag it
-- anywhere. Closes itself after a minute, or with its X.
local _, ns = ...
local T, U = ns.Theme, ns.Util

local LevelUp = {}
ns.LevelUp = LevelUp

local f
local SHOW_SECONDS = 60

-- What there is to train, without what you already passed on.
function LevelUp.Spells(level)
	local all = ns.Helpers.TrainableSpells(level)
	if not all then return nil end
	local out = {}
	local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	for _, id in ipairs(all) do
		if not ns.Helpers.Skipped(id) and not (nameOf and ns.Helpers.CanWait(ns.Util.SafeString((nameOf(id))) or "")) then out[#out + 1] = id end
	end
	return out
end

-- The card's lines for this level, as plain strings (colors added when drawn).
function LevelUp.Lines(level)
	level = level or ns.PlayerLevel()
	local lines = {}
	local spells = LevelUp.Spells(level)
	local cost = ns.Helpers.CostOf(spells)
	local money = tonumber(GetMoney and GetMoney()) or 0
	if spells and #spells > 0 then
		local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
		local names = {}
		for i = 1, math.min(4, #spells) do
			local ok, n = pcall(nameOf, spells[i])
			if ok and type(n) == "string" then names[#names + 1] = n end
		end
		lines[#lines + 1] = string.format("Trainer: %d new spell%s (%s%s), %s.", #spells, #spells == 1 and "" or "s",
			table.concat(names, ", "), #spells > #names and ", ..." or "", ns.Helpers.Money(cost or 0))
		local wait = ns.Helpers.WaitLine(level)
		if wait then lines[#lines] = lines[#lines] .. " " .. wait end
		if money < (cost or 0) then
			local first, spent = ns.Helpers.TrainFirst(money)
			if #first > 0 then
				lines[#lines + 1] = string.format("Short on money: train %s first (%s).", table.concat(first, ", "), ns.Helpers.Money(spent))
			end
			local goods = ns.Helpers.TradeGoodsLine()
			if goods then lines[#lines + 1] = "Your trade goods are worth " .. goods .. "." end
		end
	end
	if level == 40 and ns.Helpers.Saving() then
		local price = ns.Road.Price(ns.Road.Mount())
		if money < price then lines[#lines + 1] = string.format("Your first mount costs %s and you have %s. %s", ns.Helpers.Money(price), ns.Helpers.Money(money - money % 100), ns.Road.When(price - money) or "") end
	end
	local talent = (level >= ns.Talents.FirstLevel() or (ns.Talents.Unspent() or 0) > 0) and ns.Talents.Line()
	if talent then
		local plan = ns.Talents.Plan()
		lines[#lines + 1] = "Talent point: " .. talent
			.. ((plan and not talent:find("to spend$")) and (" (" .. plan.spec .. " plan; change it in the Marching Orders menu)") or "") .. "."
	end
	local class = select(2, UnitClass("player"))
	local levels = ns.StepNotes and ns.StepNotes.levels or {}
	local note = levels[class] and levels[class][level]
	if note then lines[#lines + 1] = note end
	-- Notes for one spec only ("DRUID:Balance"), so nobody gets advice for a spec they don't play.
	local plan = ns.Talents.Plan()
	local specNote = plan and levels[class .. ":" .. (plan.base or plan.spec)] and levels[class .. ":" .. (plan.base or plan.spec)][level]
	if specNote then
		lines[#lines + 1] = specNote
		note = (note or "") .. specNote
	end
	-- Class spells from a quest that open now (skipped when the class note already covers the quest).
	if ns.ClassQuests and not (note and note:find("quest")) then
		for _, e in ipairs(ns.ClassQuests.Waiting(level, level)) do
			lines[#lines + 1] = ns.ClassQuests.Describe(e)
		end
	end
	if ns.Warlock and ns.Warlock.Is() then
		local new, tomeCost = {}, 0
		for _, g in ipairs(ns.Warlock.Grimoires(level, level)) do
			new[#new + 1] = string.format("%s for your %s", ns.Warlock.GrimoireName(g), g.family)
			tomeCost = tomeCost + g.cost
		end
		if #new > 0 then
			lines[#lines + 1] = string.format("Demon trainer: %s (%s).", table.concat(new, "; "), ns.Helpers.Money(tomeCost))
		end
	end
	local legacy = ns.Legacy and ns.Legacy.MilestoneLine(level)
	if legacy then lines[#lines + 1] = legacy end
	local opened = {}
	for _, d in ipairs(ns.Deaths.Dungeons(level)) do
		if d[2] == level or d[2] - 1 == level then opened[#opened + 1] = d[1] end
	end
	if #opened > 0 then
		lines[#lines + 1] = "Dungeons now in range: " .. table.concat(opened, ", ") .. "."
	end
	return lines
end

------------------------------------------------------------------------
-- The card: your spec's painting and the level on top, the new spells as icons, then the rest
------------------------------------------------------------------------
local WIDTH, HEAD = 430, 74

local function Chip(i)
	local K = ns.Kit
	local b = f.chips[i]
	if b then return b end
	b = CreateFrame("Button", nil, f)
	b:SetSize(34, 34)
	b.icon = K.FramedIcon(b, 32)
	b.icon:SetPoint("CENTER")
	b:SetScript("OnEnter", ns.Protect(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if not (GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, self.spell)) then GameTooltip:AddLine("New spell", 1, 1, 1) end
		GameTooltip:Show()
	end))
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.chips[i] = b
	return b
end

local function Build()
	local K = ns.Kit
	f = K.Panel("Frame", UIParent, 0.96)
	_G.MarchingOrdersLevelUp = f
	f:SetFrameStrata("DIALOG")
	f:SetWidth(WIDTH)
	T.SetFit(f)
	f:SetPoint("TOPRIGHT", UIParent, "TOP", -200, -60) -- left of the bar's tooltip, never under it
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", ns.Protect(function(self) self:StartMoving() end))
	f:SetScript("OnDragStop", ns.Protect(function(self) self:StopMovingOrSizing() end))
	local head = CreateFrame("Frame", nil, f)
	head:SetPoint("TOPLEFT", 4, -4)
	head:SetPoint("TOPRIGHT", -4, -4)
	head:SetHeight(HEAD)
	if head.SetClipsChildren then head:SetClipsChildren(true) end
	local inner = CreateFrame("Frame", nil, head)
	inner:SetAllPoints()
	f.art = inner:CreateTexture(nil, "BACKGROUND")
	local shade = inner:CreateTexture(nil, "BORDER")
	shade:SetAllPoints()
	K.Gradient(shade, "HORIZONTAL", { 0.03, 0.02, 0.015, 0.92 }, { 0.03, 0.02, 0.015, 0.2 })
	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
	line:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
	line:SetHeight(1)
	line:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.9)
	local top = CreateFrame("Frame", nil, f)
	top:SetAllPoints(head)
	top:SetFrameLevel((f:GetFrameLevel() or 1) + 6)
	f.title = T.Text(top, "Fancy24Font")
	f.title:SetPoint("TOPLEFT", 16, -13)
	f.title:SetTextColor(K.gold[1], K.gold[2], K.gold[3])
	f.sub = T.Text(top, "GameFontHighlight")
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 1, -5)
	f.sub:SetTextColor(K.body[1], K.body[2], K.body[3])
	f.body = T.Text(f, "GameFontHighlight")
	f.body:SetWidth(WIDTH - 36)
	f.body:SetTextColor(K.body[1], K.body[2], K.body[3])
	if f.body.SetSpacing then f.body:SetSpacing(3) end
	f.chips = {}
	f.close = T.CloseButton(top, function() f:Hide() end)
	f.close:ClearAllPoints()
	f.close:SetPoint("TOPRIGHT", -2, -2)
	f.trainer = T.Button(f, "Arrow to trainer", 130, function() SlashCmdList.MARCHINGORDERS("trainer") end, nil, true)
	f.road = T.Button(f, "What's next", 110, function()
		f:Hide()
		ns.Journal.Open("road")
	end, nil, true)
end

-- force = show it even with nothing to say (the picture tour).
function LevelUp.Show(level, force)
	if level == true then level, force = nil, true end
	level = level or ns.PlayerLevel()
	local K = ns.Kit
	local lines = LevelUp.Lines(level)
	if #lines == 0 and not force then return false end
	if not f then Build() end
	local art = ns.Journal.SpecArt()
	f.art:ClearAllPoints()
	if art and K.Atlas(f.art, art.atlas) then
		local h = WIDTH * art.h / art.w
		f.art:SetSize(WIDTH, h)
		f.art:SetPoint("TOPRIGHT", 0, (h - HEAD) * 0.25)
	else
		f.art:SetColorTexture(0.12, 0.085, 0.055, 1)
		f.art:SetAllPoints()
	end
	f.title:SetText("Level " .. level)
	local spells = LevelUp.Spells(level) or {}
	local free = ns.Talents.Unspent() or 0
	local parts = {}
	if #spells > 0 then parts[#parts + 1] = string.format("%d new spell%s", #spells, #spells == 1 and "" or "s") end
	if free > 0 then parts[#parts + 1] = string.format("%d talent point%s", free, free == 1 and "" or "s") end
	f.sub:SetText(#parts > 0 and table.concat(parts, " and ") or "Nothing to train this time")
	local y = -HEAD - 18
	local n = math.min(10, #spells)
	for i = 1, n do
		local b = Chip(i)
		b.spell = spells[i]
		K.SetIcon(b.icon, K.SpellIcon(spells[i]) or "Interface\\Icons\\INV_Misc_QuestionMark")
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 16 + (i - 1) * 39, y)
		b:Show()
	end
	for i = n + 1, #f.chips do f.chips[i]:Hide() end
	if n > 0 then y = y - 44 end
	f.body:ClearAllPoints()
	f.body:SetPoint("TOPLEFT", 18, y)
	f.body:SetText(#lines > 0 and table.concat(lines, "\n") or "Spells trained, talent spent. Go play.")
	local h = f.body.GetStringHeight and f.body:GetStringHeight()
	h = U.AreNumbers(h) and h > 0 and h or (#lines * 16)
	y = y - h - 14
	f.trainer:SetShown(#spells > 0)
	f.trainer:ClearAllPoints()
	f.trainer:SetPoint("TOPLEFT", 16, y)
	f.road:ClearAllPoints()
	f.road:SetPoint("TOPLEFT", #spells > 0 and 154 or 16, y)
	f:SetHeight(-y + 36)
	f:Show()
	f.shownAt = GetTime()
	ns.After(SHOW_SECONDS, function()
		if f and f.shownAt and GetTime() - f.shownAt >= SHOW_SECONDS - 1 then f:Hide() end
	end)
	return true
end

function LevelUp.Hide()
	if f then f:Hide() end
end

ns:On("PLAYER_LEVEL_UP", function(level)
	if not (ns.db.options.levelCard and U.AreNumbers(level)) then return end
	ns.After(4, function() LevelUp.Show(level) end)
end)
