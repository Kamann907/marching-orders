-- Marching Orders: the planner's box on your screen. The stop you're on, everything to do there with its count, and the whole loop
-- under it, back to what you did and ahead to the end. Drag it anywhere, pull its corner, fold it; click the card for the loop on the
-- map. The quest item for the stop gets its own button next to it, and so does everybody you're looking for: a click targets them
-- and puts a mark over their head.
local _, ns = ...
local T, U, K = ns.Theme, ns.Util, ns.Kit

local Tracker = {}
ns.Tracker = Tracker

local W = 340 -- (yours: ns.db.trackerW)
local f, item
local rows, cards = {}, {}
local GET, HAND = "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\GossipFrame\\ActiveQuestIcon"

local function InFight() return InCombatLockdown and InCombatLockdown() or false end
local FADED = 0.72 -- in a fight: still there, a little out of the way

-- The buttons next to the box: the quest item, and under it who you're looking for. Secure buttons can't move in a fight and
-- would tie up anything they hang on, so they stand on their own. Names only fit where they don't reach the middle of the screen.
local CARD, TALL, ITEM = 176, 40, 40
local HEAD = 44 -- (the box's title: the buttons stand next to the stop under it)
local function PlaceSide()
	if InFight() or not f then return end
	local left, top = f:GetLeft(), f:GetTop()
	if not U.AreNumbers(left, top) then return end
	local s, wide = f:GetScale() or 1, UIParent:GetWidth()
	local onLeft = left * s > 60
	local x1 = onLeft and left - 6 - CARD or left + W + 6
	local roomy = x1 * s >= 4 and (x1 * s >= wide * 0.5 + 100 or (x1 + CARD) * s <= wide * 0.5 - 100)
	local y = top - HEAD - 9
	local function Put(b, height)
		b:ClearAllPoints()
		b:SetScale(s)
		if onLeft then b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left - 6, y) else b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left + W + 6, y) end
		y = y - height - 4
	end
	if item and item:IsShown() then Put(item, ITEM) end
	for _, c in ipairs(cards) do
		if c.entry then
			c.Shape(roomy)
			Put(c, TALL)
		end
	end
end

local function UpdateItem(hub)
	if InFight() then return end
	local id
	for _, s in ipairs(hub and hub.acts or {}) do
		if not id and s.kind == "do" then id = ns.Macros.StepQuestItem({ questID = s.q.id }) end
	end
	if not id or not (f and f:IsShown()) then
		if item then item:Hide() end
		return
	end
	if not item then
		local ok
		item, ok = T.Create("Button", "MarchingOrdersQuestItem", UIParent, "SecureActionButtonTemplate")
		if not ok then item:Hide() item = nil return end
		item:SetSize(ITEM, ITEM)
		item:SetFrameStrata("MEDIUM")
		if item.RegisterForClicks then item:RegisterForClicks("AnyUp", "AnyDown") end
		item.icon = K.FramedIcon(item, 36)
		item.icon:SetPoint("CENTER")
		item:SetScript("OnEnter", ns.Protect(function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			if not (GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, self.id)) then GameTooltip:SetText("Quest item") end
			GameTooltip:AddLine("Click to use it for this stop.", 0.4, 0.85, 0.4)
			GameTooltip:Show()
		end))
		item:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	item.id = id
	item:SetAttribute("type", "item")
	item:SetAttribute("item", "item:" .. id)
	K.SetIcon(item.icon, K.ItemIcon(id))
	item:Show()
end

------------------------------------------------------------------------
-- Who you're looking for, one button each (the list and the macro behind it: Core/StepMacros.lua)
------------------------------------------------------------------------
local RAID = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local plates = {} -- [unit] = name: who's in sight, by the bars over their heads

local function ReadName(unit)
	local ok, name = pcall(UnitName or error, unit)
	return ok and U.SafeString(name) or nil
end
local function Has(e, name)
	for _, n in ipairs(name and e.names or {}) do if n == name then return true end end
	return false
end

-- The face: a small live portrait. With the creature's number the game knows it at once; without, from the first time you see it.
local function Face(c, id, unit)
	local key = id or unit and "seen" or nil
	if c.faceOf == c.entry.key and (c.faceKey == key or not key or c.loaded) then return end
	c.faceOf, c.faceKey, c.loaded = c.entry.key, key, false
	K.SetIcon(c.face, c.entry.icon or K.Path(c.entry.npc and "INV_Misc_GroupLooking" or "Ability_Hunter_SniperShot"))
	c.face:Show()
	local m, mine = c.model, {}
	c.try = mine
	local function Load()
		if c.try ~= mine or c.loaded then return end
		pcall(function()
			if m.ClearModel then m:ClearModel() end
			if id then m:SetCreature(id) elseif unit then m:SetUnit(unit) end
		end)
	end
	Load()
	if id then for _, s in ipairs({ 1.5, 5 }) do ns.After(s, function() ns.Safe(Load) end) end end -- (one the game has to ask the server for first)
end

-- What's written on it, and how it's lit: gold while it's your target, green while one is in sight. Fine in a fight, too.
local function Write(c)
	local e = c.entry
	if not e then return end
	local mine, seen = Has(e, ReadName("target")), false
	for _, name in pairs(plates) do if Has(e, name) then seen = true break end end
	local line = e.done and "Done" or e.need and e.have .. "/" .. e.need or e.note or ""
	c.name:SetText(e.label)
	if c.missed then c.sub:SetText("|cffff8a73None in sight|r")
	else c.sub:SetText(line .. (e.near and e.jobs[1] and (line ~= "" and "  " or "") .. "|cffa89a86" .. e.jobs[1] .. "|r" or "")) end
	c.count:SetText(c.missed and "|cffff8a73none|r" or e.done and "done" or e.need and e.have .. "/" .. e.need or "")
	local r = mine and K.gold or seen and K.green or K.bronze
	if c.panel.SetBackdropBorderColor then c.panel:SetBackdropBorderColor(r[1], r[2], r[3], (mine or seen) and 0.95 or 0.55) end
	c.line:SetColorTexture(r[1], r[2], r[3], (mine or seen) and 0.9 or 0.35)
	c.mark:SetShown(e.mark ~= nil and ns.Macros.MarkOn())
	if e.mark then c.mark:SetTexture(RAID .. e.mark) end
	c.mark:SetAlpha(mine and 1 or 0.55)
	c.mine, c.seen = mine, seen
end

-- After the click: did it find one, and did the mark take? (The game keeps marks to itself on some screens: then there's nothing to read.)
local function Looked(c)
	local e = c.entry
	if not e then return end
	local ok, dead = pcall(UnitIsDead or error, "target")
	local hit = Has(e, ReadName("target")) and not (ok and not U.IsSecret(dead) and dead)
	c.missed = not hit or nil
	Write(c)
	if c.missed then
		local mine = {}
		c.miss = mine
		ns.After(2.5, function() if c.miss == mine then c.missed = nil ns.Safe(Write, c) end end)
	end
	local okM, mark = pcall(GetRaidTargetIndex or error, "target")
	local state = not hit and "-" or not okM and "error" or U.IsSecret(mark) and "hidden" or tostring(mark)
	if hit and e.mark and ns.Macros.MarkOn() then
		if state == "nil" then -- not on: twice in a row, and the other way of putting it there gets its turn
			Tracker.unmarked = (Tracker.unmarked or 0) + 1
			if Tracker.unmarked >= 2 then ns.db.markBy, Tracker.unmarked = ns.db.markBy ~= "tm" and "tm" or nil, 0 end
		elseif state ~= "error" then Tracker.unmarked = 0 end
	end
	if ns.Recorder.IsActive() then
		local log = ns.char.targetLog or {}
		ns.char.targetLog = log
		log[#log + 1] = table.concat({ time(), e.label, hit and "hit" or "none", e.mark or 0, state, ns.db.markBy or "click" }, "|")
		while #log > 60 do table.remove(log, 1) end
	end
end

local function MakeCard(i)
	local c, ok = T.Create("Button", "MarchingOrdersTarget" .. i, UIParent, "SecureActionButtonTemplate")
	if not ok then c:Hide() return nil end
	c:SetSize(CARD, TALL)
	c:SetFrameStrata("MEDIUM")
	if c.RegisterForClicks then c:RegisterForClicks("AnyUp") end
	c:SetAttribute("useOnKeyDown", false)
	c:SetAttribute("type", "macro")
	local p = K.Panel("Frame", c, ns.db.options.opacity or 0.9)
	p:SetAllPoints()
	p:EnableMouse(false)
	c.panel = p
	c.line = p:CreateTexture(nil, "ARTWORK")
	c.line:SetPoint("TOPLEFT", 3, -4)
	c.line:SetPoint("BOTTOMLEFT", 3, 4)
	c.line:SetWidth(2)
	c.glow = p:CreateTexture(nil, "BORDER")
	c.glow:SetPoint("TOPLEFT", 3, -3)
	c.glow:SetPoint("BOTTOMRIGHT", -3, 3)
	K.Gradient(c.glow, "HORIZONTAL", { 1, 0.8, 0.4, 0.22 }, { 1, 0.8, 0.4, 0.04 })
	c.glow:Hide()
	local dark = p:CreateTexture(nil, "ARTWORK")
	dark:SetSize(30, 30)
	dark:SetPoint("LEFT", 8, 0)
	dark:SetColorTexture(0, 0, 0, 0.6)
	c.face = p:CreateTexture(nil, "ARTWORK", nil, 1)
	c.face:SetAllPoints(dark)
	local m = CreateFrame("PlayerModel", nil, p)
	m:SetAllPoints(dark)
	c.model = m
	local function Pose() pcall(function() if m.SetPortraitZoom then m:SetPortraitZoom(1) end end) end
	if m.HasScript and m:HasScript("OnModelLoaded") then
		m:SetScript("OnModelLoaded", ns.Protect(function()
			c.loaded = true
			c.face:Hide()
			Pose()
		end))
	end
	local over = CreateFrame("Frame", nil, p) -- over the portrait
	over:SetAllPoints()
	over:SetFrameLevel((m:GetFrameLevel() or 1) + 3)
	local ring = over:CreateTexture(nil, "ARTWORK")
	if K.Atlas(ring, "Professions-Slot-Frame") then
		ring:SetPoint("CENTER", dark, "CENTER")
		ring:SetSize(36, 36)
	end
	c.name = T.Text(over, "GameFontNormalSmall")
	c.name:SetPoint("TOPLEFT", 45, -8)
	c.name:SetPoint("RIGHT", over, "RIGHT", -7, 0)
	c.name:SetJustifyH("LEFT")
	c.name:SetWordWrap(false)
	c.sub = T.Text(over, "GameFontHighlightSmall")
	c.sub:SetPoint("TOPLEFT", 45, -22)
	c.sub:SetPoint("RIGHT", over, "RIGHT", -24, 0)
	c.sub:SetJustifyH("LEFT")
	c.sub:SetWordWrap(false)
	c.count = T.Text(over, "NumberFontNormalSmall")
	c.count:SetPoint("BOTTOM", 0, 5)
	c.mark = over:CreateTexture(nil, "OVERLAY")
	c.mark:SetSize(14, 14)
	-- with names, or just the faces where there's no room for them
	c.Shape = function(roomy)
		if c.roomy == roomy then return end
		c.roomy = roomy
		c:SetSize(roomy and CARD or TALL, TALL)
		c.name:SetShown(roomy)
		c.sub:SetShown(roomy)
		c.count:SetShown(not roomy)
		c.line:SetShown(roomy)
		dark:ClearAllPoints()
		if roomy then dark:SetPoint("LEFT", 8, 0) else dark:SetPoint("CENTER") end
		c.mark:ClearAllPoints()
		if roomy then c.mark:SetPoint("BOTTOMRIGHT", -7, 6) else c.mark:SetPoint("TOPRIGHT", -2, -2) end
	end
	c.Shape(true)
	c:SetScript("OnEnter", ns.Protect(function(self)
		local e = self.entry
		if not e then return end
		self.glow:Show()
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(e.label, K.gold[1], K.gold[2], K.gold[3])
		if #e.names > 1 then GameTooltip:AddLine(table.concat(e.names, ", "), 0.8, 0.8, 0.8, true) end
		for _, job in ipairs(e.jobs) do if job ~= e.note then GameTooltip:AddDoubleLine(job, e.need and e.have .. "/" .. e.need or "", 1, 1, 1, 1, 1, 1) end end
		GameTooltip:AddLine(e.mark and ns.Macros.MarkOn() and string.format("Click: target the closest one and put |T%s%d:14|t over it.", RAID, e.mark) or "Click: target the closest one.", 0.4, 0.85, 0.4, true)
		if self.seen then GameTooltip:AddLine("One is in sight.", 0.4, 0.85, 0.4) end
		if i == 1 then GameTooltip:AddLine("A key for this one: Options, Keybindings, Marching Orders.", 0.6, 0.6, 0.6, true) end
		GameTooltip:Show()
	end))
	c:SetScript("OnLeave", ns.Protect(function(self)
		self.glow:Hide()
		GameTooltip:Hide()
	end))
	c:SetScript("PostClick", function(self) ns.After(0.15, function() ns.Safe(Looked, self) end) end)
	return c
end

local function UpdateTargets()
	if InFight() then -- only what's written on them can change now
		for _, c in ipairs(cards) do
			if c.entry then
				if c.entry.count then c.entry.count(c.entry) end
				Write(c)
			end
		end
		return
	end
	local on = f and f:IsShown() and ns.db.options.targets ~= false
	local list = on and ns.Macros.Targets(5) or {}
	for i = 1, math.max(#list, #cards) do
		local e, c = list[i], cards[i]
		if e and not c then
			c = MakeCard(i)
			if not c then return end -- (no such buttons in this game)
			cards[i] = c
		end
		if c.entry and (not e or c.entry.key ~= e.key) then c.missed, c.miss = nil, nil end
		c.entry = e
		if e then
			local text = ns.Macros.TargetText(e.names, ns.Macros.MarkOn() and e.mark or nil)
			if c.text ~= text then
				c.text = text
				c:SetAttribute("macrotext", text)
			end
			Face(c, e.id or ns.db.faces and ns.db.faces[e.names[1]])
			Write(c)
		end
		c:SetShown(e ~= nil)
	end
end
Tracker.UpdateTargets = UpdateTargets
function Tracker.Cards() return cards end -- tests

-- Is one of these in sight? names = { [name] = true }
function Tracker.InSight(names)
	for _, name in pairs(plates) do if names[name] then return true end end
	return false
end

-- Somebody comes into sight or leaves, or you target somebody.
local function Seen(unit)
	local name = ReadName(unit)
	if unit ~= "target" then plates[unit] = name end
	if not name then return end
	for _, c in ipairs(cards) do
		if c.entry and Has(c.entry, name) then
			if not c.entry.id and c.entry.names[1] == name and not (ns.db.faces and ns.db.faces[name]) then -- its number, for next time
				local ok, guid = pcall(UnitGUID or error, unit)
				local id = ok and tonumber((U.SafeString(guid) or ""):match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
				if id then
					ns.db.faces = ns.db.faces or {}
					ns.db.faces[name] = id
				end
				Face(c, id or nil, unit)
			end
			Write(c)
		end
	end
end
local function Gone(unit)
	local name = plates[unit]
	plates[unit] = nil
	for _, c in ipairs(name and cards or {}) do if c.entry and Has(c.entry, name) then Write(c) end end
end
ns:On("NAME_PLATE_UNIT_ADDED", function(unit) if type(unit) == "string" then Seen(unit) end end)
ns:On("NAME_PLATE_UNIT_REMOVED", function(unit) if type(unit) == "string" then Gone(unit) end end)
ns:On("PLAYER_ENTERING_WORLD", function() plates = {} end)
ns:On("PLAYER_TARGET_CHANGED", function()
	for _, c in ipairs(cards) do if c.mine then Write(c) end end
	Seen("target")
end)

-- Everything next to the box, for the stop you're on.
local function UpdateSide(hub)
	UpdateItem(hub)
	UpdateTargets()
	PlaceSide()
end

------------------------------------------------------------------------
-- The box itself: a window of
-- its own in the leather and bronze of the game's quest log. On top where you are and how the level is going, then the stop you're on,
-- then the whole loop with what there is to do at every stop. It scrolls, stretches both ways and folds up.
------------------------------------------------------------------------
local MIN_W, MAX_W, MAX_LIST = 290, 520, 640
local STRIP, FOOT = 25, 16
local CATCH = "|cffe8c35a" -- (what to look out for: Core/Tips.lua)
local FRIEND, FOE, WAY, DIM = "|cff8fd47f", "|cffff9a86", "|cff8fc7ff", "|cffa89a86" -- (friendly names green and hostile ones red, as over their heads)
-- What you do there, in the game's own cursors: they're drawn big and stay sharp. The second name is the old picture, for a client
-- without them.
local function Cursor(name, spare) return { atlas = "crosshair_" .. name .. "_64", file = spare } end
local PIC = {
	talk = Cursor("speak", "Interface\\GossipFrame\\GossipGossipIcon"), hand = Cursor("questturnin", HAND), get = Cursor("quest", GET),
	kill = Cursor("attack", K.Path("Ability_DualWield")), loot = Cursor("pickup", K.Path("INV_Misc_Bag_10")), gather = Cursor("questinteract", K.Path("INV_Misc_Bag_CenarionHerbBag")),
	go = Cursor("directions", K.Path("INV_Misc_Map_01")), buy = Cursor("buy", K.Path("INV_Misc_Coin_02")), run = Cursor("missions", K.Path("INV_Misc_Key_03")),
	fly = Cursor("taxi", "Interface\\GossipFrame\\TaxiGossipIcon"), hearth = Cursor("innkeeper", K.Path("INV_Misc_Rune_01")), boat = Cursor("driver", K.Path("Creatureportrait_Darkshoreboat")),
	train = Cursor("trainer", K.Path("INV_Misc_Book_11")), sell = Cursor("repairnpc", K.Path("INV_Misc_Bag_08")), bank = Cursor("lock", K.Path("INV_Box_02")),
	auction = Cursor("lootall", K.Path("INV_Misc_Coin_02")), mount = Cursor("stablemaster", K.Path("Ability_Mount_WhiteTiger")),
	tick = { atlas = "ui-questtracker-tracker-check", file = "Interface\\RaidFrame\\ReadyCheck-Ready" },
}
PIC.rank, PIC.learn, PIC.path, PIC.home = PIC.train, PIC.train, PIC.fly, PIC.hearth
local PART = { k = "kill", i = "loot", o = "gather", e = "go", v = "buy" }

-- The picture for one thing to do.
local function Picture(s)
	if s.kind == "town" then return PIC[s.work.errand.key:match("^%a+")] or s.work.errand.icon end -- (arrows, a bag: the thing itself)
	return PIC[s.kind] or PIC[s.part and PART[s.part.kind] or "go"]
end

local function ListHeight() return ns.db.trackerFold and 0 or math.max(0, math.min(MAX_LIST, ns.db.trackerH or 176)) end

-- Where the box goes until you drag it: left of the game's own quest list, level with its top.
local function Home()
	local o = ObjectiveTrackerFrame
	local left, top = o and o.GetLeft and o:GetLeft(), o and o.GetTop and o:GetTop()
	if U.AreNumbers(left, top) and o:IsShown() and left > 0 then
		local s = (o:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
		local mine = f:GetScale() or 1
		if left * s > UIParent:GetWidth() * 0.5 then return { "TOPRIGHT", UIParent, "BOTTOMLEFT", (left * s - 34) / mine, top * s / mine } end
	end
	return { "RIGHT", UIParent, "RIGHT", -270, 60 }
end
local placed
local function Place()
	if f and not InFight() and not (ns.db.tracker and ns.db.tracker.point) then -- (in a fight the buttons next to it couldn't come along)
		local home = Home()
		local key = string.format("%s %d %d", home[1], home[4], home[5])
		if key == placed then return end
		placed = key
		T.RestorePosition(f, {}, home)
		PlaceSide()
	end
end

local function StartDrag() if not ns.db.options.locked then f:StartMoving() end end
local function StopDrag()
	f:StopMovingOrSizing()
	ns.db.tracker = ns.db.tracker or {}
	T.SavePosition(f, ns.db.tracker)
	PlaceSide()
end
local function Draggable(b)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", StartDrag)
	b:SetScript("OnDragStop", StopDrag)
end

------------------------------------------------------------------------
-- The list. It rolls, a few points at a time; only the rows you can see exist.
------------------------------------------------------------------------
local roll = { cur = 0, to = 0, home = 0, max = 0 } -- how far down it is and where it's rolling to, what comes next, the end
local items, bound, spare = {}, {}, {} -- the list, its rows on the screen by place, and rows nobody needs

local function Touch() roll.touched = GetTime() end
local function RollTo(y, now)
	roll.to = math.max(0, math.min(roll.max, y))
	if now then roll.cur = roll.to end
end

local function MakeLine(r, i)
	local l = { icon = r:CreateTexture(nil, "ARTWORK") }
	l.icon:SetSize(12, 12)
	l.right = T.Text(r, "GameFontHighlightSmall")
	l.right:SetJustifyH("RIGHT")
	l.right:SetTextColor(0.72, 0.62, 0.90)
	l.right:SetPoint("TOPRIGHT", -10, -7 - 15 * i)
	l.text = T.Text(r, "GameFontHighlightSmall")
	l.text:SetWordWrap(false)
	r.lines[i] = l
	return l
end

local function MakeRow()
	local r = CreateFrame("Button", nil, f.child)
	if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	r.shade = r:CreateTexture(nil, "BACKGROUND")
	r.shade:SetAllPoints()
	r.line = r:CreateTexture(nil, "BORDER")
	r.line:SetHeight(1)
	r.line:SetPoint("BOTTOMLEFT", 6, 0)
	r.line:SetPoint("BOTTOMRIGHT", -6, 0)
	r.line:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.22)
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.17 }, { 1, 0.8, 0.4, 0.02 })
	r.mark = r:CreateTexture(nil, "ARTWORK") -- the strip along its left edge
	r.mark:SetWidth(2)
	r.mark:SetPoint("TOPLEFT", 0, 0)
	r.mark:SetPoint("BOTTOMLEFT", 0, 0)
	r.num = T.Text(r, "GameFontNormalSmall")
	r.num:SetPoint("TOPLEFT", 2, -7)
	r.num:SetWidth(20)
	r.num:SetJustifyH("RIGHT")
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.right = T.Text(r, "GameFontHighlightSmall")
	r.right:SetJustifyH("RIGHT")
	r.text = T.Text(r, "GameFontHighlight")
	r.text:SetWordWrap(false)
	r.lines = {}
	r:SetScript("OnClick", ns.Protect(function(self, button)
		GameTooltip:Hide()
		if self.fn then
			K.Sound("IG_QUEST_LOG_OPEN")
			ns.Safe(self.fn, button)
		end
	end))
	r:SetScript("OnEnter", ns.Protect(function(self)
		Touch()
		if not self.tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(self.tip[1], K.gold[1], K.gold[2], K.gold[3], 1, true)
		for k = 2, #self.tip do GameTooltip:AddLine(self.tip[k][1], self.tip[k][2], self.tip[k][3], self.tip[k][4], true) end
		GameTooltip:Show()
	end))
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Draggable(r)
	return r
end

-- Who a stop is only for, when it isn't one of yours (questing with friends).
local function OnlyFor(h)
	if not ns.Party.Shared() then return nil end
	local names = {}
	for _, s in ipairs(h.acts) do if ns.Loop.Standing(s) then return nil end end
	for _, m in ipairs(ns.Party.Partners()) do if h.acts[1].who and h.acts[1].who[m.key] then names[#names + 1] = m end end
	return #names > 0 and ns.Party.Names(names) or nil
end

-- Who takes this one, or gives it.
local function Who(s) return s.kind == "hand" and s.q.taker or s.q.giver or {} end
-- How many different people there are to talk to at a stop. (Kebok, Fleet Master Seahorn and Baron Revilgaz stand on one floor.)
local function People(h)
	local seen, n = {}, 0
	for _, s in ipairs(h.acts) do
		local name = Who(s).name
		if name and not seen[name] then seen[name], n = true, n + 1 end
	end
	return n
end

-- Some of the game's "people" are long past talking.
local SILENT = { "carcass", "corpse", "skeleton", "remains", "cadaver", "grave", "tombstone", "wreckage", "statue", " egg", "crate", "barrel", "chest", "poster" }
local function Silent(name)
	name = name:lower()
	for _, w in ipairs(SILENT) do if name:find(w, 1, true) then return true end end
	return false
end

-- "Talk to Brother Nimetz", "Kill 7 Jungle Stalker": what to do there in one line.
local function Headline(h, short)
	local s = h.acts[1]
	if h.talk then
		local who, n = Who(s), People(h)
		if not who.name then return ns.Loop.HubTitle(h, short) end
		local talks = who.npc and not Silent(who.name)
		return (talks and "Talk to " or "Go to ") .. FRIEND .. who.name .. "|r" .. (n > 1 and string.format(" and %d more", n - 1) or "")
	end
	local text = ns.Loop.HubTitle(h, short)
	local mob = s.kind == "do" and s.part and (s.part.kind == "k" and s.part.name or s.part.kind == "i" and s.part.mob)
	local a, b
	if mob and s.part.kind == "i" then -- ("Get Paw of Sin'Dall from Sin'Dall")
		a, b = text:find(" from " .. mob, 1, true)
		a = a and a + 6
	elseif mob then a, b = text:find(mob, 1, true) end
	return a and text:sub(1, a - 1) .. FOE .. mob .. "|r" .. text:sub(b + 1) or text
end
-- (one hand-in is a question mark, one quest to pick up an exclamation mark, several of both somebody to talk to)
local function Sign(h) return h.talk and #h.acts > 1 and PIC.talk or Picture(h.acts[1]) end

-- What's under it: a line for every quest there, or what the thing is for. { icon, words, right }
local MOST = 5
local function Todo(h)
	local out = {}
	local function Add(icon, text, right) out[#out + 1] = { icon, text, right } end
	local only, crowd = OnlyFor(h), h.talk and People(h) > 1
	if only then Add(nil, WAY .. "for " .. only .. "|r") end
	for i, s in ipairs(h.acts) do
		if h.talk then
			local xp = s.kind == "hand" and ns.Quests.XP(s.q.id) or 0
			Add(PIC[s.kind], s.q.name .. (crowd and Who(s).name and "  |cff7da871" .. Who(s).name .. "|r" or ""), xp > 0 and "+" .. U.Commas(xp) or nil)
		elseif h.town then Add(nil, #h.acts == 1 and ns.Errands.Who(s.work.errand, { name = s.at.who }) or s.work.errand.title)
		elseif h.buy then
			local n, q = #(s.goods or {}), #(s.work.runs or { 1 })
			Add(nil, string.format("%d thing%s for %d quest%s", n, n == 1 and "" or "s", q, q == 1 and "" or "s"))
		elseif h.run then Add(nil, string.format("%d quests inside", #(s.work.runs or {})))
		elseif i == 1 then Add(nil, s.q.name)
		else Add(nil, ns.Loop.Describe(s, true) .. DIM .. "  " .. s.q.name .. "|r") end
	end
	local tip = ns.Tips and ns.Tips.For(h, true)
	if #out > MOST then
		local rest = #out - MOST + 1
		for i = #out, MOST, -1 do out[i] = nil end
		Add(nil, "and " .. rest .. " more")
	end
	if tip then Add(nil, CATCH .. tip .. "|r") end
	return out
end

-- The whole list, top to bottom: what you did, where you are, and every stop to come, with a line of its own for flights and new zones.
local function Entries(hubs, did)
	local out, y = {}, 0
	local function Add(e)
		e.y = y
		y = y + e.h
		out[#out + 1] = e
	end
	for i = #did, 1, -1 do Add({ kind = "did", h = 20, did = did[i] }) end
	if #did > 0 then Add({ kind = "now", h = 24, hub = hubs[1] }) end
	local home, zone = y, hubs[1].at.m
	for i = 2, #hubs do
		local h = hubs[i]
		for _, s in ipairs(h.acts) do if s.kind == "do" then ns.Loop.Recount(s) end end
		local leg = ns.Loop.LegLine(h.leg)
		if leg or h.at.m ~= zone then
			Add({ kind = "leg", h = 24, text = leg, leg = h.leg, zone = h.at.m ~= zone and ns.MapName(h.at.m) or nil })
			zone = h.at.m
		end
		local todo = Todo(h)
		Add({ kind = "stop", h = 12 + 15 * (1 + #todo), hub = h, n = i, todo = todo })
	end
	return out, home, y
end

local function Shade(t, c, a) t:SetColorTexture(c[1], c[2], c[3], a) end
local PAPER, SKY = { 1, 0.92, 0.78 }, { 0.40, 0.62, 0.95 }

local function Paint(r, e, slack)
	local kind = e.kind
	r.fn, r.tip, r.stop, r.entry = nil, nil, kind == "stop" and e.hub or nil, e
	local big = kind == "stop"
	r.num:SetText(big and tostring(e.n) or "")
	r.num:SetTextColor(K.bronze[1] * 1.35, K.bronze[2] * 1.35, K.bronze[3] * 1.35)
	r.icon:ClearAllPoints()
	r.right:ClearAllPoints()
	r.text:ClearAllPoints()
	r.text:SetFontObject(big and "GameFontHighlight" or "GameFontHighlightSmall")
	if big then
		r.icon:SetSize(15, 15)
		r.icon:SetPoint("TOPLEFT", 27, -5)
		r.right:SetPoint("TOPRIGHT", -10, -7)
		r.text:SetPoint("TOPLEFT", 47, -6)
	else
		r.icon:SetSize(13, 13)
		r.icon:SetPoint("LEFT", 9, 0)
		r.right:SetPoint("RIGHT", -10, 0)
		r.text:SetPoint("LEFT", 28, 0)
	end
	r.text:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
	r.icon:SetAlpha(1)
	r.icon:SetVertexColor(1, 1, 1)
	r.right:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	r.line:SetShown(big or kind == "did")
	r.mark:SetShown(kind == "leg" or kind == "now")
	local todo = e.todo or {}
	for i = 1, math.max(#todo, #r.lines) do
		local l, t = r.lines[i] or MakeLine(r, i), todo[i]
		l.icon:SetShown(t and t[1] and true or false)
		l.text:SetShown(t ~= nil)
		l.right:SetShown(t ~= nil)
		if t then
			if t[1] then K.SetIcon(l.icon, t[1]) end
			l.icon:ClearAllPoints()
			l.icon:SetPoint("TOPLEFT", 47, -6 - 15 * i)
			l.right:SetText(t[3] or "")
			l.text:ClearAllPoints()
			l.text:SetPoint("TOPLEFT", t[1] and 63 or 47, -7 - 15 * i)
			l.text:SetPoint("RIGHT", l.right, "LEFT", -6, 0)
			l.text:SetTextColor(0.74, 0.69, 0.61)
			l.text:SetText(t[2])
		end
	end
	if kind == "did" then
		local d = e.did
		Shade(r.shade, PAPER, 0)
		K.SetIcon(r.icon, d.skipped and K.Path("Ability_Rogue_Sprint") or PIC.tick)
		r.icon:SetAlpha(d.kind == "skipped" and 0.55 or 0.8)
		r.text:SetTextColor(0.56, 0.53, 0.47)
		r.text:SetText(d.text)
		r.right:SetText(d.skipped and WAY .. "bring back|r" or d.kind == "hand" and d.id > 0 and "+" .. U.Commas(ns.Quests.XP(d.id)) or "")
		r.tip = { d.text, { "At " .. date("%H:%M", d.when) .. (d.xp > 0 and string.format(", %s XP since the stop before it", U.Commas(d.xp)) or ""), 0.8, 0.8, 0.8 } }
		if d.skipped then
			r.tip[3] = { "Click: put it back on the loop.", 0.4, 0.85, 0.4 }
			r.fn = function() ns.Loop.Unskip(d.id) end
		end
		return
	elseif kind == "now" then
		Shade(r.shade, K.gold, 0.10)
		Shade(r.mark, K.gold, 0.9)
		K.SetIcon(r.icon, Sign(e.hub))
		r.text:SetTextColor(K.gold[1], K.gold[2], K.gold[3])
		r.text:SetText("You're here: " .. U.StripColors(Headline(e.hub, true)))
		r.right:SetText("|cffffd100now|r")
		return
	elseif kind == "leg" then
		Shade(r.shade, SKY, 0.13)
		Shade(r.mark, SKY, 0.8)
		K.SetIcon(r.icon, PIC[not e.leg and "go" or (e.leg.kind == "fly" or e.leg.kind == "boat") and e.leg.kind or "hearth"])
		r.text:SetTextColor(0.62, 0.80, 1)
		r.text:SetText(e.text or e.zone)
		r.right:SetText(e.text and e.zone or "")
		r.right:SetTextColor(0.55, 0.64, 0.76)
		return
	end
	local h = e.hub
	Shade(r.shade, PAPER, e.n % 2 == 0 and 0.035 or 0)
	K.SetIcon(r.icon, h.talk and PIC.talk or Picture(h.acts[1]))
	r.text:SetTextColor(K.body[1], K.body[2], K.body[3])
	r.text:SetText(Headline(h, true))
	r.right:SetText(math.max(1, math.floor(((h.travel or 0) + (h.sec or 0)) * slack / 60 + 0.5)) .. " min")
	r.tip = { ns.Loop.HubTitle(h), { ns.MapName(h.at.m) .. (h.leg and (". " .. ns.Loop.LegLine(h.leg)) or ""), 0.8, 0.8, 0.8 } }
	for k, s in ipairs(h.acts) do
		if k <= 6 and (#h.acts > 1 or s.kind == "do" or s.kind == "run") then r.tip[#r.tip + 1] = { (s.kind == "do" or s.kind == "run") and s.q.name or ns.Loop.Describe(s), 1, 1, 1 } end
	end
	r.tip[#r.tip + 1] = { "Click: do this one next.", 0.4, 0.85, 0.4 }
	r.tip[#r.tip + 1] = { "Right click: leave it out.", 0.4, 0.85, 0.4 }
	r.fn = function(button)
		if button == "RightButton" then for _, s in ipairs(h.acts) do ns.Loop.Skip(s) end else ns.Loop.Jump(h) end
	end
end

-- The rows you can see, each in its place. fresh: the list changed, so everything's written again (rows stay where they are, or a
-- tooltip under the mouse would flicker).
local function Fill(fresh)
	local a = roll.cur
	local b = a + ListHeight()
	for i, r in pairs(bound) do
		local e = items[i]
		if not e or e.y + e.h <= a or e.y >= b then
			r:Hide()
			bound[i], spare[#spare + 1] = nil, r
		end
	end
	for i, e in ipairs(items) do
		if e.y < b and e.y + e.h > a then
			local r = bound[i]
			local new = not r
			if new then
				r = table.remove(spare) or MakeRow()
				bound[i] = r
			end
			if new or fresh then
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -e.y)
				r:SetPoint("TOPRIGHT", f.child, "TOPRIGHT", 0, -e.y)
				r:SetHeight(e.h)
				Paint(r, e, roll.slack or 1)
				r:Show()
			end
		end
	end
	f.view:SetVerticalScroll(roll.cur)
	-- the bar next to it, and the shadows where there's more
	local view, all = ListHeight(), roll.all or 0
	local more = all > view + 1
	f.track:SetShown(more)
	if more then
		local size = math.max(22, view * view / all)
		f.thumb:SetHeight(size)
		f.thumb:ClearAllPoints()
		f.thumb:SetPoint("TOP", f.track, "TOP", 0, -(view - size) * roll.cur / math.max(1, all - view))
	end
	f.fadeTop:SetShown(roll.cur > 1)
	f.fadeLow:SetShown(roll.cur < roll.max - 1)
	f.now:SetShown(math.abs(roll.to - roll.home) > 30)
end

local function Roll(elapsed)
	if roll.drag then return end
	-- back to what's next a while after you last touched it
	if roll.touched and GetTime() - roll.touched > 20 and not (f.IsMouseOver and f:IsMouseOver()) then
		roll.touched = nil
		RollTo(roll.home)
	end
	local gap = roll.to - roll.cur
	if gap == 0 then return end
	roll.cur = math.abs(gap) < 0.5 and roll.to or roll.cur + gap * math.min(1, elapsed * 14)
	Fill()
end

------------------------------------------------------------------------
-- Building it
------------------------------------------------------------------------
local function HeadButton(atlas, fallback, size, tip, fn)
	local b = CreateFrame("Button", nil, f.head)
	b:SetSize(size, size)
	local t = b:CreateTexture(nil, "ARTWORK")
	t:SetAllPoints()
	if not K.Atlas(t, atlas) then t:SetTexture(fallback) end
	b.t = t
	b:SetAlpha(0.85)
	b:SetScript("OnEnter", ns.Protect(function(self)
		self:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(type(tip) == "function" and tip() or tip, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end))
	b:SetScript("OnLeave", ns.Protect(function(self)
		self:SetAlpha(0.85)
		GameTooltip:Hide()
	end))
	b:SetScript("OnClick", ns.Protect(function()
		K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		GameTooltip:Hide()
		ns.Safe(fn)
	end))
	return b
end

local function BuildHead()
	local h = CreateFrame("Button", nil, f)
	f.head = h
	h:SetPoint("TOPLEFT", 3, -3)
	h:SetPoint("TOPRIGHT", -3, -3)
	h:SetHeight(HEAD)
	local clip = CreateFrame("Frame", nil, h)
	clip:SetAllPoints()
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	local art = clip:CreateTexture(nil, "BACKGROUND")
	art:SetAllPoints()
	f.art = art
	local dark = clip:CreateTexture(nil, "BORDER")
	dark:SetAllPoints()
	K.Gradient(dark, "HORIZONTAL", { 0.03, 0.02, 0.015, 0.80 }, { 0.03, 0.02, 0.015, 0.30 })
	local low = clip:CreateTexture(nil, "BORDER", nil, 1)
	low:SetPoint("BOTTOMLEFT")
	low:SetPoint("BOTTOMRIGHT")
	low:SetHeight(18)
	K.Gradient(low, "VERTICAL", { 0.03, 0.02, 0.015, 0.75 }, { 0.03, 0.02, 0.015, 0 })
	local top = CreateFrame("Frame", nil, h) -- the words, over the painting
	top:SetAllPoints()
	f.zone = T.Text(top, "Fancy16Font")
	f.zone:SetTextColor(K.gold[1], K.gold[2], K.gold[3])
	if f.zone.SetShadowOffset then
		f.zone:SetShadowOffset(1, -1)
		f.zone:SetShadowColor(0, 0, 0, 1)
	end
	f.zone:SetPoint("TOPLEFT", 13, -7)
	f.zone:SetWordWrap(false)
	f.rate = T.Text(top, "GameFontHighlightSmall")
	f.rate:SetPoint("TOPLEFT", 14, -26)
	f.rate:SetPoint("RIGHT", top, "RIGHT", -10, 0)
	f.rate:SetTextColor(K.body[1], K.body[2], K.body[3])
	f.rate:SetWordWrap(false)
	local edge = h:CreateTexture(nil, "OVERLAY")
	edge:SetHeight(1)
	edge:SetPoint("BOTTOMLEFT")
	edge:SetPoint("BOTTOMRIGHT")
	edge:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.75)
	h:SetScript("OnClick", ns.Protect(function() ns.Safe(ns.Journal.Open, ns.Climb.On() and "professions" or ns.Gold.On() and "gold" or "quests") end))
	Draggable(h)
	f.stop = HeadButton("RedButton-Exit", "Interface\\Buttons\\UI-StopButton", 17, function() return ns.Climb.On() and "End the " .. ns.Climb.On():lower() .. " run" or ns.Gold.On() and "End the gold run" or "Stop the quest planner" end,
		function() if ns.Gold.On() then ns.Gold.Stop() else ns.Loop.Stop() end end)
	f.stop:SetPoint("TOPRIGHT", -7, -7)
	f.fold = HeadButton("RedButton-MiniCondense", "Interface\\Buttons\\UI-MinusButton-Up", 17, function() return ns.db.trackerFold and "Show the list" or "Fold the list away" end, function()
		ns.db.trackerFold = not ns.db.trackerFold or nil
		Tracker.Refresh()
	end)
	f.fold:SetPoint("RIGHT", f.stop, "LEFT", -3, 0)
	f.gear = HeadButton("questlog-icon-setting", "Interface\\Buttons\\UI-OptionsButton", 15, "Settings", function() ns.Journal.Open("settings") end)
	f.gear:SetPoint("RIGHT", f.fold, "LEFT", -5, 0)
	f.zone:SetPoint("RIGHT", f.gear, "LEFT", -6, 0)
	local over = (h:GetFrameLevel() or 1) + 4
	top:SetFrameLevel(over)
	for _, b in ipairs({ f.stop, f.fold, f.gear }) do b:SetFrameLevel(over + 1) end
end

-- The stop you're on: a card of its own, with a gold edge.
local function BuildCard()
	local c = CreateFrame("Button", nil, f)
	f.card = c
	c:SetPoint("TOPLEFT", 9, -HEAD - 9)
	c:SetPoint("TOPRIGHT", -9, -HEAD - 9)
	local bg = c:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.42)
	local glow = c:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetAllPoints()
	K.Gradient(glow, "HORIZONTAL", { 1, 0.76, 0.30, 0.17 }, { 1, 0.76, 0.30, 0.02 })
	local mark = c:CreateTexture(nil, "ARTWORK")
	mark:SetWidth(3)
	mark:SetPoint("TOPLEFT")
	mark:SetPoint("BOTTOMLEFT")
	mark:SetColorTexture(K.gold[1], K.gold[2], K.gold[3], 0.95)
	f.mark = mark
	for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
		local t = c:CreateTexture(nil, "BORDER")
		t:SetHeight(1)
		t:SetPoint(side[1])
		t:SetPoint(side[2])
		t:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.6)
	end
	local hl = c:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.10 }, { 1, 0.8, 0.4, 0 })
	f.icon = K.FramedIcon(c, 32)
	f.icon:SetPoint("TOPLEFT", 13, -10)
	local dark = c:CreateTexture(nil, "BORDER", nil, 1)
	dark:SetAllPoints(f.icon)
	dark:SetColorTexture(0.05, 0.035, 0.025, 0.85)
	f.skip = HeadButton("common-icon-forwardarrow", "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up", 16, function() return ns.Gold.On() and "Try the next spot" or f.hub and f.hub.town and "Not now" or f.wait and "Don't wait" or #ns.Party.Partners() > 0 and "Skip this quest, for all of you" or "Skip this quest (it comes back in two levels)" end,
		function() if ns.Gold.On() then ns.Gold.Next() else ns.Loop.Skip() end end)
	f.skip:SetParent(c)
	f.skip:SetPoint("TOPRIGHT", c, "TOPRIGHT", -7, -8)
	f.title = T.Text(c, "GameFontNormalMed2")
	f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 12, 1)
	if f.title.SetMaxLines then f.title:SetMaxLines(2) end
	f.sub = T.Text(c, "GameFontHighlight")
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
	f.sub:SetWordWrap(false)
	c:SetScript("OnClick", ns.Protect(function() ns.Safe(ns.Journal.Open, ns.Climb.On() and "professions" or ns.Gold.On() and "gold" or "quests") end))
	c:SetScript("OnEnter", ns.Protect(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(ns.Climb.On() and "Click for the way up" or ns.Gold.On() and "Click for the count and other spots" or "Click for the whole loop on the map", 1, 1, 1)
		GameTooltip:Show()
	end))
	c:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Draggable(c)

	-- one click: a quest one of the others could get from you, or going on without them
	f.share = CreateFrame("Button", nil, c)
	f.share:SetHeight(20)
	f.share.icon = f.share:CreateTexture(nil, "ARTWORK")
	f.share.icon:SetSize(14, 14)
	f.share.icon:SetPoint("LEFT", 0, 0)
	K.SetIcon(f.share.icon, K.Path("INV_Misc_GroupLooking"))
	f.share.text = T.Text(f.share, "GameFontNormalSmall")
	f.share.text:SetPoint("LEFT", 19, 0)
	f.share.text:SetPoint("RIGHT", 0, 0)
	f.share.text:SetWordWrap(false)
	local lit = f.share:CreateTexture(nil, "HIGHLIGHT")
	lit:SetAllPoints()
	K.Gradient(lit, "HORIZONTAL", { 1, 0.8, 0.4, 0.18 }, { 1, 0.8, 0.4, 0 })
	f.share:SetScript("OnClick", ns.Protect(function(self)
		K.Sound("IG_QUEST_LOG_OPEN")
		GameTooltip:Hide()
		if self.quest then ns.Safe(ns.Party.Share, self.quest, true) else ns.Safe(ns.Loop.Skip) end
	end))
	f.share:SetScript("OnEnter", ns.Protect(function(self)
		if not self.quest then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Share from your quest log", 1, 1, 1)
		GameTooltip:AddLine("Click, and they get the game's own window to say yes. Stand close together.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end))
	f.share:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.share:Hide()
end

local function BuildList()
	local s = CreateFrame("Frame", nil, f) -- the strip above it: how much there is to come, and back to it
	f.strip = s
	s:SetHeight(STRIP)
	s.text = T.Text(s, "GameFontHighlightSmall")
	s.text:SetPoint("LEFT", 4, 0)
	s.text:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	local now = CreateFrame("Button", nil, s)
	now:SetSize(84, 16)
	now:SetPoint("RIGHT", -2, 0)
	now.text = T.Text(now, "GameFontNormalSmall")
	now.text:SetPoint("RIGHT", 0, 0)
	now.text:SetText("Back to now")
	now:SetScript("OnClick", ns.Protect(function()
		roll.touched = nil
		RollTo(roll.home)
	end))
	now:Hide()
	f.now = now

	local v = CreateFrame("ScrollFrame", nil, f)
	f.view = v
	f.child = CreateFrame("Frame", nil, v)
	f.child:SetSize(100, 1)
	v:SetScrollChild(f.child)
	local back = f:CreateTexture(nil, "BORDER")
	back:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	back:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 9, 0)
	back:SetColorTexture(0, 0, 0, 0.30)
	f.listBack = back
	local over = CreateFrame("Frame", nil, f) -- soft shadows at the ends, so it reads as a list that goes on
	over:SetPoint("TOPLEFT", v, "TOPLEFT")
	over:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT")
	over:SetFrameLevel((v:GetFrameLevel() or 1) + 6)
	f.fadeTop = over:CreateTexture(nil, "OVERLAY")
	f.fadeTop:SetHeight(12)
	f.fadeTop:SetPoint("TOPLEFT")
	f.fadeTop:SetPoint("TOPRIGHT")
	K.Gradient(f.fadeTop, "VERTICAL", { 0.02, 0.015, 0.01, 0 }, { 0.02, 0.015, 0.01, 0.75 })
	f.fadeLow = over:CreateTexture(nil, "OVERLAY")
	f.fadeLow:SetHeight(16)
	f.fadeLow:SetPoint("BOTTOMLEFT")
	f.fadeLow:SetPoint("BOTTOMRIGHT")
	K.Gradient(f.fadeLow, "VERTICAL", { 0.02, 0.015, 0.01, 0.85 }, { 0.02, 0.015, 0.01, 0 })
	f.over = over

	-- the bar on the right: grab it, or use the wheel anywhere on the box
	local track = CreateFrame("Frame", nil, f)
	f.track = track
	track:SetWidth(5)
	track:SetPoint("TOPLEFT", v, "TOPRIGHT", 3, -1)
	track:SetPoint("BOTTOMLEFT", v, "BOTTOMRIGHT", 3, 1)
	local groove = track:CreateTexture(nil, "BACKGROUND")
	groove:SetAllPoints()
	groove:SetColorTexture(0, 0, 0, 0.55)
	local thumb = CreateFrame("Button", nil, track)
	f.thumb = thumb
	thumb:SetWidth(5)
	thumb:SetHeight(24)
	thumb:SetPoint("TOP")
	if thumb.SetHitRectInsets then thumb:SetHitRectInsets(-4, -5, 0, 0) end
	local face = thumb:CreateTexture(nil, "ARTWORK")
	face:SetAllPoints()
	face:SetColorTexture(K.bronze[1] * 1.15, K.bronze[2] * 1.15, K.bronze[3] * 1.15, 0.9)
	local lit = thumb:CreateTexture(nil, "HIGHLIGHT")
	lit:SetAllPoints()
	lit:SetColorTexture(1, 0.85, 0.5, 0.5)
	thumb:SetScript("OnMouseDown", ns.Protect(function()
		local _, y = GetCursorPosition()
		roll.drag = { y = y, from = roll.cur }
	end))
	thumb:SetScript("OnMouseUp", ns.Protect(function() roll.drag = nil Touch() end))
	thumb:SetScript("OnUpdate", ns.Steady(function()
		if not roll.drag then return end
		local _, y = GetCursorPosition()
		local view = ListHeight()
		local all = roll.all or view
		local size = math.max(22, view * view / all)
		RollTo(roll.drag.from + (roll.drag.y - y) / (f:GetEffectiveScale() or 1) * (all - view) / math.max(1, view - size), true)
		Fill()
	end))
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", ns.Protect(function(_, delta)
		if not f.hub or ListHeight() == 0 or ns.Gold.On() then return end
		Touch()
		GameTooltip:Hide()
		RollTo(roll.to - delta * 48)
	end))
end

-- Your level along the bottom, and the corner that makes it bigger both ways.
local function BuildFoot()
	local bar = CreateFrame("StatusBar", nil, f)
	f.xp = bar
	bar:SetHeight(4)
	bar:SetPoint("BOTTOMLEFT", 10, 8)
	bar:SetPoint("BOTTOMRIGHT", -20, 8)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(K.xp[1] * 1.15, K.xp[2] * 1.3, K.xp[3] * 1.15)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 0.75)
	bar.rested = bar:CreateTexture(nil, "BORDER")
	bar.rested:SetPoint("TOPLEFT")
	bar.rested:SetPoint("BOTTOMLEFT")
	bar.rested:SetColorTexture(0.2, 0.45, 0.9, 0.55)
	bar:EnableMouse(true)
	bar:SetScript("OnEnter", ns.Protect(function(self)
		if not self.tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(self.tip, 1, 1, 1)
		GameTooltip:Show()
	end))
	bar:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local g = CreateFrame("Button", nil, f)
	f.grip = g
	g:SetSize(14, 14)
	g:SetPoint("BOTTOMRIGHT", -3, 3)
	g:SetFrameLevel((f:GetFrameLevel() or 1) + 14)
	g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	g:SetAlpha(0.8)
	g:SetScript("OnMouseDown", ns.Protect(function(self)
		local left, top = f:GetLeft(), f:GetTop()
		if not U.AreNumbers(left, top) then return end
		f:ClearAllPoints() -- (from the corner that stays where it is)
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		ns.db.tracker = ns.db.tracker or {}
		T.SavePosition(f, ns.db.tracker)
		local x, y = GetCursorPosition()
		self.from = { x = x, y = y, w = W, h = ListHeight() }
	end))
	g:SetScript("OnMouseUp", ns.Protect(function(self)
		self.from = nil
		PlaceSide()
	end))
	g:SetScript("OnUpdate", ns.Steady(function(self)
		local s = self.from
		if not s then return end
		local x, y = GetCursorPosition()
		local k = f:GetEffectiveScale() or 1
		local w, h = math.floor(s.w + (x - s.x) / k + 0.5), math.floor(s.h + (s.y - y) / k + 0.5)
		w, h = math.max(MIN_W, math.min(MAX_W, w)), math.max(0, math.min(MAX_LIST, h))
		if w ~= W or h ~= ListHeight() then
			ns.db.trackerW, ns.db.trackerH, ns.db.trackerFold = w, math.max(60, h), h < 40 or nil
			Tracker.Refresh()
		end
	end))
	g:SetScript("OnEnter", ns.Protect(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Pull to make it bigger", 1, 1, 1)
		GameTooltip:Show()
	end))
	g:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Build()
	f = CreateFrame("Frame", "MarchingOrdersGuide", UIParent)
	f:SetSize(W, 160)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", StartDrag)
	f:SetScript("OnDragStop", StopDrag)
	-- the quest log's leather and its bronze frame; a plain dark panel where the game has neither
	local base = f:CreateTexture(nil, "BACKGROUND", nil, -2)
	base:SetAllPoints()
	f.base = base
	local clip = CreateFrame("Frame", nil, f)
	clip:SetAllPoints()
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	clip:SetFrameLevel(f:GetFrameLevel() or 1)
	local inner = CreateFrame("Frame", nil, clip) -- (what's on the clipping frame itself isn't cut)
	inner:SetAllPoints()
	inner:SetFrameLevel(f:GetFrameLevel() or 1)
	f.leather = inner:CreateTexture(nil, "BACKGROUND")
	f.leather:SetPoint("TOPLEFT")
	f.leather:SetPoint("TOPRIGHT")
	if not K.Atlas(f.leather, "QuestLog-main-background") then f.leather:Hide() end
	local edge = CreateFrame("Frame", nil, f, "BackdropTemplate")
	edge:SetFrameLevel((f:GetFrameLevel() or 1) + 12)
	local bronze = edge:CreateTexture(nil, "BORDER")
	if K.Atlas(bronze, "questlog-frame") then
		edge:SetPoint("TOPLEFT", -5, 5)
		edge:SetPoint("BOTTOMRIGHT", 5, -5)
		bronze:SetAllPoints()
		if bronze.SetTextureSliceMargins then bronze:SetTextureSliceMargins(28, 28, 28, 28) end
	else
		edge:SetPoint("TOPLEFT", -2, 2)
		edge:SetPoint("BOTTOMRIGHT", 2, -2)
		if edge.SetBackdrop then
			edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
			edge:SetBackdropBorderColor(K.bronze[1], K.bronze[2], K.bronze[3], 0.9)
		end
	end
	BuildHead()
	BuildCard()
	BuildList()
	BuildFoot()

	local since = 0
	f:SetScript("OnUpdate", ns.Steady(function(_, elapsed)
		Roll(elapsed)
		since = since + elapsed
		if since < 0.4 then return end
		since = 0
		ns.Safe(Tracker.Distance)
	end))
	T.SetFit(f, "scale") -- (first: where it hangs goes by its size)
	T.RestorePosition(f, ns.db.tracker or {}, Home())
	f:HookScript("OnShow", ns.Protect(function() ns.Safe(Place) end))
	Tracker.ApplyLook()
end

function Tracker.ApplyLook()
	if not f then return end
	local a = ns.db.options.opacity or 0.9
	T.SetFit(f, "scale")
	f.base:SetColorTexture(0.035, 0.026, 0.019, a)
	f.leather:SetAlpha(a * 0.8)
	for _, c in ipairs(cards) do if c.panel.SetBackdropColor then c.panel:SetBackdropColor(0.058, 0.044, 0.034, a) end end
	PlaceSide()
end

-- One thing to do here: icon, words, count, and a thin bar once it's counting.
local function Row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, f.card)
	r:SetHeight(17)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(14, 14)
	r.icon:SetPoint("TOPLEFT", 0, -1)
	r.count = T.Text(r, "GameFontHighlight")
	r.count:SetPoint("TOPRIGHT", 0, -1)
	r.count:SetJustifyH("RIGHT")
	r.text = T.Text(r, "GameFontHighlight")
	r.text:SetPoint("TOPLEFT", 21, -1)
	r.text:SetPoint("RIGHT", r.count, "LEFT", -8, 0)
	r.text:SetWordWrap(false)
	r.back = r:CreateTexture(nil, "BACKGROUND")
	r.back:SetHeight(4)
	r.back:SetPoint("BOTTOMLEFT", 21, 0)
	r.back:SetPoint("BOTTOMRIGHT", 0, 0)
	r.back:SetColorTexture(0, 0, 0, 0.7)
	r.bar = r:CreateTexture(nil, "ARTWORK")
	r.bar:SetHeight(2)
	r.bar:SetPoint("BOTTOMLEFT", 22, 1)
	r.bar:SetColorTexture(K.green[1], K.green[2], K.green[3], 0.95)
	rows[i] = r
	return r
end

-- Puts a line in the card at y; have and need give it a bar. Returns where the next one goes.
local LEFT = 13
local function Put(i, y, icon, text, right, have, need)
	local r = Row(i)
	r:ClearAllPoints()
	r:SetPoint("TOPLEFT", LEFT, y)
	r:SetPoint("TOPRIGHT", -10, y)
	K.SetIcon(r.icon, icon)
	r.count:SetText(right or "")
	r.text:SetText(text)
	local counting = have and need and need > 1 and true or false
	r.back:SetShown(counting)
	r.bar:SetShown(counting and have > 0)
	if counting and have > 0 then r.bar:SetWidth(math.max(1, (W - 18 - LEFT - 10 - 23) * math.min(1, have / need))) end
	r:SetHeight(counting and 22 or 17)
	r:Show()
	return y - (counting and 25 or 19)
end

-- What somebody who's done it would tell you, under what there is to do.
local function Advice(hub, y)
	local say = ns.Tips and not f.wait and ns.Tips.For(hub) or nil
	if not f.say then
		if not say then return y end
		f.say = T.Text(f.card, "GameFontHighlightSmall")
		f.say:SetJustifyH("LEFT")
		f.say:SetWordWrap(true)
		f.say:SetTextColor(0.94, 0.78, 0.38)
	end
	f.say:SetShown(say ~= nil)
	if not say then return y end
	local wide = W - 18 - LEFT - 21 - 12
	f.say:ClearAllPoints()
	f.say:SetPoint("TOPLEFT", LEFT + 21, y - 1)
	f.say:SetWidth(wide)
	f.say:SetText(say)
	return y - 6 - K.Height(f.say, say, wide)
end

-- "Rog'mar Poacher slain: 3/12" -> words, 3, 12
local function Count(s)
	local text = s.text
	if type(text) ~= "string" then return ns.Loop.Describe(s) end
	local what, have, need = text:match("^(.-):%s*(%d+)%s*/%s*(%d+)%s*$")
	if not what then have, need, what = text:match("^(%d+)%s*/%s*(%d+)%s+(.+)$") end
	if not what then return text end
	return what, tonumber(have), tonumber(need)
end

-- "3 of 5 quests done" for a dungeon run
local function Quests(s)
	local runs, done = s.work and s.work.runs or {}, 0
	for _, q in ipairs(runs) do if ns.QuestDone(q.id) or ns.QuestReady(q.id) then done = done + 1 end end
	return string.format("%d of %d quests done inside", done, #runs)
end

-- The shopping list: what's still missing, with what one goes for, and what's left after the first five.
local function Shopping(s, n, y)
	local count, missing = (C_Item and C_Item.GetItemCount) or GetItemCount, {}
	for _, g in ipairs(s.goods or {}) do
		local ok, have = pcall(count or error, g.id)
		have = ok and U.AreNumbers(have) and have or 0
		if have < g.count then missing[#missing + 1] = { g, have } end
	end
	for i = 1, math.min(5, #missing) do
		local g, have = missing[i][1], missing[i][2]
		n = n + 1
		y = Put(n, y, K.ItemIcon(g.id), (g.count > 1 and (g.count - have) .. " " or "") .. (ns.Shop.Name(g.id) or "Item " .. g.id), ns.Helpers.Money(math.floor(g.each)))
	end
	if #missing > 5 then
		n = n + 1
		y = Put(n, y, K.Path("INV_Misc_Coin_02"), string.format("and %d more", #missing - 5))
	end
	return n, y
end

-- "Fly to Chillwind Camp (Guthrum Thunderfist)"; without the gryphon master where that's too long for the box.
local function Going(target)
	f.sub:SetText(WAY .. target.label .. "|r")
	if target.short and f.sub.IsTruncated and f.sub:IsTruncated() then f.sub:SetText(WAY .. target.short .. "|r") end
end

-- The yards left on the way there, as the arrow has them; nil: nothing but the straight line.
local function Left()
	local st, _, _, left = ns.Waypoint.Compute()
	return st and left and left > st and left or nil
end

function Tracker.Distance()
	local body = f and ns.Waypoint.Corpse()
	if body then return f.sub:SetText("|cffff8a73" .. (body.say or "First back to your body") .. "|r") end
	if f and ns.Gold.On() then
		local target, manual = ns.Waypoint.Target()
		if target and target.air then return f.sub:SetText(WAY .. target.say .. "|r") end
		if target and not manual and (target.flight or target.boat) then return Going(target) end
		local yards, spot = ns.Gold.Yards(), ns.char.gold.spot
		if yards and yards > 110 and not manual then yards = Left() or yards end
		local teach = ns.Climb.On() and ns.char.gold.climb.train
		if teach then return f.sub:SetText(yards and U.FormatDistance(yards) .. " to " .. teach.npc or ns.MapName(teach.mapID)) end
		if not yards then return f.sub:SetText(ns.MapName(spot[1])) end
		if spot.path then return f.sub:SetText(string.format("Stop %d of %d, %s", ns.char.gold.at or 1, #spot.path, U.FormatDistance(yards))) end
		return f.sub:SetText(yards <= 110 and "|cff66dd66You're in the camp|r" or U.FormatDistance(yards) .. " to the camp")
	end
	local hub = f and f.hub
	if not hub then return end
	local target, manual = ns.Waypoint.Target()
	if target and target.air then return f.sub:SetText(WAY .. "In the air" .. (not target.where and "" or target.left and string.format(", %d:%02d to %s", math.floor(target.left / 60), math.floor(target.left % 60), target.where) or " to " .. target.where) .. "|r") end
	if f.wait then -- you're done here, one of the others isn't
		local _, yards = ns.Party.Near(f.wait)
		return f.sub:SetText("You're done here  " .. DIM .. (yards and U.FormatDistance(yards) .. " away" or "") .. "|r")
	end
	if target and not manual and (target.flight or target.boat) then return Going(target) end
	local c, wx, wy = ns.MapToWorld(ns.GetPlayerMapPos())
	local tx, ty = hub.at.x, hub.at.y
	if target and not manual and target.rest ~= nil then _, tx, ty = ns.MapToWorld(target.mapID, target.x, target.y) end -- (the place in the camp the arrow is on)
	local yards = c == hub.at.c and wx and tx and U.Distance(wx, wy, tx, ty) or nil
	if hub.leg and hub.leg.kind == "hearth" and (not yards or yards > 900) then
		f.sub:SetText(WAY .. ns.Loop.LegLine(hub.leg) .. "|r")
	elseif yards and (yards <= 45 and not (target and target.rest == false) or target and not manual and (target.area or target.rest) and ns.Waypoint.There(target, yards)) then
		f.sub:SetText("|cff66dd66" .. ((hub.talk or hub.town or hub.buy) and "Right here" or "This is the spot") .. "|r")
	elseif yards then
		local way = not manual and Left()
		local s = (way or yards * 1.25) / ns.Loop.Speed()
		f.sub:SetText(U.FormatDistance(way or yards) .. "  " .. DIM .. (s >= 60 and ("about " .. math.floor(s / 60 + 0.5) .. " min") or ("about " .. math.max(5, math.floor(s / 5) * 5) .. " sec")) .. "|r")
	else
		f.sub:SetText(ns.MapName(hub.at.m))
	end
end

------------------------------------------------------------------------
-- Writing it
------------------------------------------------------------------------
-- Your level, along the bottom and in words on top.
local function Level(right)
	local xp, most = K.Num(UnitXP("player")), K.Num(UnitXPMax("player"))
	local show = xp and most and most > 0 and ns.PlayerLevel() < 60
	f.xp:SetShown(show and true or false)
	local words = {}
	if show then
		local rested, due = K.Num(GetXPExhaustion and GetXPExhaustion()) or 0, (ns.Session.Stats() or {}).timeToLevel
		f.xp:SetMinMaxValues(0, most)
		f.xp:SetValue(xp)
		f.xp.rested:SetWidth(math.max(1, (W - 30) * math.min(1, (xp + rested) / most)))
		f.xp.rested:SetShown(rested > 0)
		f.xp.tip = string.format("Level %d, %d%%. %s XP to go%s.", ns.PlayerLevel(), math.floor(xp / most * 100), U.Commas(most - xp), rested > 0 and ", rested" or "")
		words[1] = due and string.format("Level %d in %s", ns.PlayerLevel() + 1, U.FormatDuration(due)) or string.format("Level %d, %d%%", ns.PlayerLevel(), math.floor(xp / most * 100))
	end
	if right and right ~= "" then words[#words + 1] = DIM .. right .. "|r" end
	f.rate:SetText(table.concat(words, "   "))
end

-- Its size and what sits where: the card is as tall as what's in it, the list as tall as you like it.
local function Shape(cardH, list)
	f:SetWidth(W)
	f.leather:SetHeight(W * 510 / 307)
	f.card:SetHeight(cardH)
	local y, tall = HEAD + 9 + cardH, list and ListHeight() or 0
	f.strip:SetShown(tall > 0)
	f.view:SetShown(tall > 0)
	f.over:SetShown(tall > 0)
	f.listBack:SetShown(tall > 0)
	f.grip:SetShown(list and true or false)
	f.fold:SetShown(list and true or false)
	if tall > 0 then
		f.strip:ClearAllPoints()
		f.strip:SetPoint("TOPLEFT", 9, -y)
		f.strip:SetPoint("TOPRIGHT", -9, -y)
		y = y + STRIP
		f.view:ClearAllPoints()
		f.view:SetPoint("TOPLEFT", 9, -y)
		f.view:SetSize(W - 27, tall)
		f.child:SetSize(W - 27, 1)
		y = y + tall
	else
		f.track:Hide()
		y = y + 4
	end
	f:SetHeight(y + FOOT)
	if f.fold.t then K.Atlas(f.fold.t, ns.db.trackerFold and "RedButton-Expand" or "RedButton-MiniCondense") end
end

local painted
local function Painting()
	local a = ns.Journal.Continent()
	if painted == a.file then return end
	painted = a.file
	f.art:SetTexture(a.file)
	f.art:SetTexCoord(unpack(a.slim or a.coords))
end

-- The words of the card: a title of one or two lines, and what's under it starts below both.
local function Title(text)
	local wide = W - 18 - 13 - 32 - 12 - 32
	f.title:SetWidth(wide)
	f.sub:SetWidth(wide + 18)
	f.title:SetText(text)
	return math.max(52, K.Height(f.title, U.StripColors(text), wide) + 34)
end

-- A gold run: what you've made, what it comes from, and room for more. A skinning run: your points and the colors first.
local SKIN = { orange = "|cffff8040", yellow = "|cffffff40", green = "|cff40c040", gray = "|cff909090", red = "|cffff4040" }
local function GoldView()
	local run = ns.Gold.Run()
	local s = run.spot
	f.hub, f.wait = nil, nil
	if f.say then f.say:Hide() end
	f.share:Hide()
	f.skip:Show()
	f.sub:SetWordWrap(false)
	f.zone:SetText(ns.MapName(s[1]))
	local k = ns.Climb.On() and ns.char.gold.climb
	local p = k and ns.Climb.Mine(k.prof)
	if k and p then Level(p.rank > k.from and run.seconds >= 60 and string.format("+%d in %s", p.rank - k.from, U.FormatDuration(run.seconds)) or "")
	else Level(run.perHour and (ns.Helpers.Money(math.floor(run.perHour / 100 + 0.5) * 100) .. " an hour") or s.path and "nothing gathered yet" or "no kills yet") end
	K.SetIcon(f.icon, K.Path(k and ns.Climb.PROFS[k.prof] or "INV_Misc_Coin_01"))
	local y, n = -Title(k and p and (k.train and "Learn the next rank of " .. k.prof or string.format("%s %d / %d", k.prof, p.rank, p.max)) or s.path and ns.Gold.Title(s) or "Gold run: " .. ns.Gold.Who(s)), 0
	Tracker.Distance()
	local function Line(icon, text, count, color)
		n = n + 1
		y = Put(n, y, icon, color and (color .. text .. "|r") or text, count)
	end
	if k and p then -- what's worth taking here, in the colors the game gives it
		if s.path and not k.train then
			for i, node in ipairs(s.nodes) do
				local c = ns.Climb.Tint(node[3], p.rank)
				if i <= 4 then Line(ns.Gold.ItemIcon(node[2]), node[1], c == "red" and SKIN.red .. "needs " .. node[3] .. "|r" or SKIN[c] .. c .. "|r") end
			end
		elseif not k.train then
			for i = 1, #s.who, 4 do
				local lo, hi = s.who[i + 1], s.who[i + 2]
				local c1, c2 = ns.Climb.Color(lo, p.rank), ns.Climb.Color(hi, p.rank)
				local c = c1 == "red" and "red" or c2 == "red" and c1 or c2 -- (the higher one gives more)
				Line(K.Path("INV_Misc_Pelt_Wolf_01"), string.format("%s, %s", U.Many(s.who[i]), lo == hi and lo or lo .. "-" .. hi), SKIN[c] .. (c == "red" and "too high" or c) .. "|r")
			end
		end
		local due = ns.Climb.Due(p)
		if due and not k.train then Line(K.Path("INV_Misc_Book_11"), "Learn " .. due.name .. " before " .. p.max, "") end
	end
	Line(K.Path("INV_Misc_Coin_02"), run.seconds >= 60 and ("Made in " .. U.FormatDuration(run.seconds)) or "Made so far", ns.Helpers.Money(math.floor(run.made)))
	for i, it in ipairs(run.items) do
		if i <= 3 and it.copper > 0 then Line(ns.Gold.ItemIcon(it.id), ns.Gold.ItemName(it.id) .. " x" .. it.count, ns.Helpers.Money(math.floor(it.copper))) end
	end
	local free = ns.Insight.FreeSlots()
	if free and free <= 5 then Line(K.Path("INV_Misc_Bag_08"), free == 0 and "Bags are full: sell and come back" or "Bag slots left", tostring(free), "|cffff8a73") end
	local hub = ns.Loop.On() and ns.Loop.Hubs(1)[1] -- the quest you left
	if hub then Line(Sign(hub), DIM .. "Then: |r" .. Headline(hub, true), "") end
	for i = n + 1, #rows do rows[i]:Hide() end
	Shape(-y + 5, false)
	UpdateSide(nil)
end

-- What there is to do at the stop you're on, a line each; what the others still have to do under it. Returns how many lines, and y.
local function Card(hub, y)
	local n, crowd = 0, hub.talk and People(hub) > 1
	for _, s in ipairs(hub.acts) do
		if s.kind == "buy" then
			n, y = Shopping(s, n, y)
		elseif n < 7 then -- (who to look for comes with it: the buttons next to the box)
			local text, have, need, right
			if s.kind == "do" then text, have, need = Count(s)
			elseif s.kind == "town" then text = #hub.acts > 1 and s.work.errand.title or (s.at.who and (FRIEND .. s.at.who .. "|r: ") or "") .. (s.work.errand.short or s.work.errand.role or "")
			elseif s.kind == "run" then text = Quests(s) else
				local who = Who(s).name
				text = crowd and who and FRIEND .. who .. "|r: " .. s.q.name or ns.Loop.Describe(s, true)
				local xp = s.kind == "hand" and ns.Quests.XP(s.q.id) or 0
				right = xp > 0 and "|cffb8a0e6+" .. U.Commas(xp) .. (crowd and "" or " XP") .. "|r" or nil
			end
			-- a single thing the title already says only needs its quest and count
			if #hub.acts == 1 and s.kind == "do" then text = s.q.name end
			if not (ns.Loop.Standing(s)) then have, need = nil, nil -- (somebody else's: their count is in the line below)
			elseif s.who and s.kind == "do" and not ns.OnQuest(s.q.id) then
				local from = ns.Party.Offered(s.q.id)
				if from then text, have, need = from.name .. " can share this one: " .. s.q.name, nil, nil end
			end
			n = n + 1
			y = Put(n, y, Picture(s), text, have and need and (have .. "/" .. need) or right, have, need)
		end
	end
	local behind = ns.Party.Behind(hub.acts)
	for i = 1, math.min(4, #behind) do
		local b = behind[i]
		local what = b.stop.kind == "get" and "still has to pick up " or b.stop.kind == "hand" and "still has to hand in "
		n = n + 1
		y = Put(n, y, ns.Party.Icon(b.mate), ns.Party.Color(b.mate) .. (what and (" " .. DIM .. what .. b.stop.q.name .. "|r")
			or #hub.acts > 1 and (" " .. DIM .. ns.Loop.Describe({ kind = "do", q = b.stop.q, part = b.stop.part }, true):gsub("^%a+ %d+ ", "") .. "|r") or ""),
			b.need and (b.have .. "/" .. b.need) or "", b.have, b.need)
	end
	for i = n + 1, #rows do rows[i]:Hide() end
	return y
end

-- Under them: hand a quest to a friend, or go on without one. Returns where the card goes on.
local function Offer(hub, y)
	local offers = ns.Party.ToShare()
	local leave, first = f.wait, offers[1]
	for _, o in ipairs(offers) do -- (waiting because they don't have the quest: hand it over)
		for _, s in ipairs(hub.acts) do if leave and o.mate == leave and o.id == s.q.id then leave, first = nil, o end end
	end
	f.share:SetShown(leave ~= nil or first ~= nil)
	if not (leave or first) then return y end
	local e, same = first, 0
	for _, o in ipairs(offers) do if o.mate == first.mate then same = same + 1 end end
	f.share.quest = not leave and e.id or nil
	K.SetIcon(f.share.icon, leave and K.Path("Ability_Rogue_Sprint") or K.Path("INV_Misc_GroupLooking"))
	f.share.text:SetText(leave and "Go on without " .. leave.name or same > 1 and string.format("Share %d quests with %s", same, e.mate.name) or string.format("Share with %s: %s", e.mate.name, e.q.name))
	f.share:ClearAllPoints()
	f.share:SetPoint("TOPLEFT", LEFT, y - 1)
	f.share:SetPoint("TOPRIGHT", -10, y - 1)
	return y - 22
end

local function List(hubs, plan)
	local did = ns.Loop.Did(40)
	local was = roll.home
	roll.slack = plan.slack or 1
	local all
	items, roll.home, all = Entries(hubs, did)
	local view, left = ListHeight(), 0
	roll.all = math.max(all, roll.home + view) -- (what's next can always be at the top, also with one stop to go)
	roll.max = roll.all - view
	if not roll.touched then RollTo(roll.home, true) -- (you aren't looking elsewhere: what's next stays on top)
	else
		roll.cur = math.max(0, math.min(roll.max, roll.cur + roll.home - was))
		RollTo(roll.to + roll.home - was)
	end
	for i = 2, #hubs do left = left + (hubs[i].travel or 0) + (hubs[i].sec or 0) end
	f.strip.text:SetText(#hubs > 1 and string.format("|cffffd100Next|r   %d stop%s, about %s", #hubs - 1, #hubs == 2 and "" or "s", U.FormatDuration(math.max(60, left * roll.slack))) or "|cffffd100Next|r   nothing after this one: a new loop")
	Fill(true)
end

function Tracker.Frame() return f end
function Tracker.Refresh()
	if not (f and f:IsShown()) then return end
	W = math.max(MIN_W, math.min(MAX_W, ns.db.trackerW or 340))
	Painting()
	if ns.Gold.On() then return GoldView() end
	local p, why, building = ns.Loop.Plan()
	local hubs = p and ns.Loop.Hubs() or {}
	local hub = hubs[1]
	f.hub, f.wait = hub, nil
	if f.say and not hub then f.say:Hide() end
	f.skip:SetShown(hub ~= nil)
	if not hub then
		f.share:Hide()
		f.zone:SetText("Quest planner")
		Level()
		K.SetIcon(f.icon, K.Path("INV_Misc_Map_01"))
		local say = building and "Comparing the zones that suit you." or why or "Click to plan one."
		local y = Title(building and "Planning your next loop..." or "No loop right now")
		f.sub:SetWordWrap(true)
		f.sub:SetText(say)
		for _, r in ipairs(rows) do r:Hide() end
		Shape(math.max(y, y - 14 + K.Height(f.sub, say, W - 90)) + 4, false)
		UpdateSide(nil)
		return
	end
	f.sub:SetWordWrap(false)
	for _, s in ipairs(hub.acts) do if s.kind == "do" then ns.Loop.Recount(s) end end
	f.zone:SetText(ns.MapName(hub.at.m))
	local now = ns.Loop.Score(2700) -- (what it really makes, once there's enough of it: the first half hour is shopping and flying)
	local company = ns.Party.Partners()
	Level(p.trip and "town trip" or #company > 0 and ("with " .. ns.Party.Names(company)) or now and (U.FormatNumber(math.floor(now)) .. " XP an hour") or ("about " .. U.FormatNumber(math.floor(p.rate)) .. " XP an hour"))
	K.SetIcon(f.icon, Sign(hub))
	-- in company: are you done here, or is this one only for somebody else?
	local wait, help = nil, #company > 0
	local open = false
	for _, s in ipairs(hub.acts) do
		local mine, done, who = ns.Loop.Standing(s)
		wait = wait or who
		if mine and not done then open = true end
		if mine then help = false end
	end
	f.wait = wait and not open and not help and wait or nil
	local title = Headline(hub)
	if f.wait then title = "Waiting for " .. f.wait.name
	elseif help then
		local names = {}
		for _, m in ipairs(company) do if hub.acts[1].who and hub.acts[1].who[m.key] then names[#names + 1] = m end end
		title = "For " .. ns.Party.Names(names) .. ": " .. title
	end
	local y = -Title(title)
	Tracker.Distance()
	y = Offer(hub, Advice(hub, Card(hub, y)))
	Shape(-y + 5, true)
	if ListHeight() > 0 then List(hubs, p) end
	UpdateSide(hub)
end

-- For the tests: how far the list is from what's next (0), and the rows you can see, top to bottom.
function Tracker.Roll(y) if y then Touch() RollTo(roll.home + y, true) Fill() end return roll.cur - roll.home, roll end
function Tracker.Rows()
	local out = {}
	for i = 1, #items do if bound[i] then out[#out + 1] = bound[i] end end
	return out
end

-- Out while the planner runs, away when it stops.
function Tracker.Update()
	local on = ns.Loop.On() or ns.Gold.On()
	local want = on -- (it stays in a fight: Dec 28, "it drives me nuts when it goes away ... if anything make it more translucent")
	if want then
		if not f then Build() end
		if not f:IsShown() then f:Show() end
		f:SetAlpha(InFight() and ns.db.options.fadeInCombat and FADED or 1)
		Tracker.Refresh()
	elseif f then
		f:Hide()
		f.hub = nil
		UpdateSide(nil)
	end
	-- two boxes telling you two different things is worse than one
	if on then
		if ns.StepBox.IsShown() then
			Tracker.hidBox = true
			ns.StepBox.Hide()
		end
	elseif Tracker.hidBox then
		Tracker.hidBox = nil
		if ns.db.stepBox.shown and not ns.NoRoute() then ns.StepBox.SetShown(true) end
	end
end

function Tracker.IsShown() return f and f:IsShown() or false end

function Tracker.ResetPosition()
	ns.db.tracker = nil
	if f then
		ns.db.trackerW, ns.db.trackerH, ns.db.trackerFold = nil, nil, nil
		T.RestorePosition(f, {}, Home())
		Tracker.Refresh()
		PlaceSide()
	end
end

ns:On("MarchingOrders_Loop", Tracker.Update)
ns:On("MarchingOrders_QuestsChanged", Tracker.Refresh)
local partySoon
ns:On("MarchingOrders_Party", function()
	if partySoon or not (f and f:IsShown()) then return end
	partySoon = true
	ns.After(0.2, function() partySoon = false Tracker.Refresh() end)
end)
ns:On("PLAYER_REGEN_DISABLED", function() if f and ns.db.options.fadeInCombat then f:SetAlpha(FADED) end end)
ns:On("PLAYER_REGEN_ENABLED", function()
	if f then f:SetAlpha(1) end
	if f or ns.Loop.On() or ns.Gold.On() then ns.After(0.2, Tracker.Update) end
end)
ns:On("MarchingOrders_Ready", function()
	if ns.Loop.On() or ns.Gold.On() then Tracker.Update() end
	-- the game moves its own quest list into place a while after a reload: go with it
	C_Timer.NewTicker(4, ns.Protect(function()
		if not (f and f:IsShown()) then return end
		Place()
		UpdateTargets() -- (you've moved: other quests' mobs may be close by now)
		PlaceSide()
	end))
end)
ns:On("MarchingOrders_GoldTick", function() if ns.Gold.On() then Tracker.Refresh() end end)
