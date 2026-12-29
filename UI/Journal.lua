-- Marching Orders Journal
-- .
-- One window in Forever's own frame: your portrait in the corner, a painted banner, pages down the
-- left side. This file is the window; the pages live in UI/Pages*.lua and draw with UI/Kit.lua.
-- Movable (drag the title bar), resizable (the corner grip), Esc closes it, it remembers its size and
-- place. Open it from the minimap button (left-click), the bar, a pop-up card, or a key binding.
local _, ns = ...
local T, U, K = ns.Theme, ns.Util, ns.Kit

local J = { Page = K.Page }
ns.Journal = J

local f, rail, banner, content, scroll, child
local current = "today"
local RAIL_W, BANNER_H = 176, 86
local Icon, Num = K.Path, K.Num

-- Bar pieces and Today cards: an icon and the Journal page each kind opens.
J.KINDS = {
	notready = { Icon("INV_Misc_Bandage_08"), "today" },
	danger = { Icon("INV_Misc_Bone_HumanSkull_01"), "combat" },
	pet = { Icon("Ability_Hunter_BeastTaming"), "pets" },
	bags = { Icon("INV_Misc_Bag_08"), "today" },
	ammo = { Icon("INV_Ammo_Arrow_02"), "class" },
	quests = { Icon("INV_Misc_Note_01"), "cleanup" },
	loop = { Icon("INV_Misc_Map_01"), "quests" },
	shards = { Icon("INV_Misc_Gem_Amethyst_02"), "class" },
	classquest = { Icon("INV_Scroll_03"), "class" },
	trainer = { Icon("INV_Misc_Book_09"), "today" },
	profession = { Icon("INV_Misc_Gear_01"), "professions" },
	talent = { Icon("INV_Misc_Book_11"), "talents" },
	legacy = { Icon("Spell_Holy_HolySmite"), "talents" },
	rested = { Icon("Spell_Nature_Sleep"), "today" },
	level = { Icon("Spell_Holy_SurgeOfLight"), "road" },
}

-- Pages register themselves: J.Pages[key] = function() draws it.
J.Pages = {}
-- Old names still open the page they became (saved windows, older menus).
local ALIASES = { deaths = "combat", options = "settings" }

function J.PointAt(mapID, x, y, label, radius)
	if not (mapID and x and y) then return end
	ns.Waypoint.SetManual(mapID, x, y, label, radius)
	ns.Print("Arrow set to %s.", label)
	K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end

------------------------------------------------------------------------
-- Pages and their banners
------------------------------------------------------------------------
-- Forever's loading-screen paintings of the two continents, cropped to a strip.
local LOAD = "Interface\\Glues\\LoadingScreens\\Camelot160\\Main\\LoadScreen_Camelot_"
local function Continent()
	if ns.OnKalimdor() then return { file = LOAD .. "Kalimdor", coords = { 0.10, 1, 0.36, 0.60 } } end
	return { file = LOAD .. "EasternKingdom", coords = { 0.10, 1, 0.34, 0.58 } }
end
J.Continent = Continent

local SPEC_ART = {
	["Beast Mastery"] = "beastmastery", Marksmanship = "marksmanship", Survival = "survival", Affliction = "affliction",
	Demonology = "demonology", Destruction = "destruction", Holy = "holy", Protection = "protection", Retribution = "retribution",
	Balance = "balance", Feral = "feral", Restoration = "restoration", Discipline = "discipline", Shadow = "shadow",
	Arcane = "arcane", Fire = "fire", Frost = "frost", Assassination = "assassination", Combat = "outlaw", Subtlety = "subtlety",
	Elemental = "elemental", Enhancement = "enhancement", Arms = "arms", Fury = "fury",
}
local FIRST_SPEC = { HUNTER = "beastmastery", WARLOCK = "affliction", PALADIN = "retribution", DRUID = "feral", MAGE = "frost",
	PRIEST = "shadow", ROGUE = "assassination", SHAMAN = "enhancement", WARRIOR = "arms" }

-- The game's painting for your class and spec (the one behind the talent window).
function J.SpecArt()
	local class = select(2, UnitClass("player")) or ""
	local plan = ns.Talents.Plan()
	local spec = plan and SPEC_ART[plan.base or plan.spec] or FIRST_SPEC[class]
	local name = spec and ("talents-background-" .. class:lower() .. "-" .. spec)
	return K.HasAtlas(name) and { atlas = name, w = 1612, h = 774, focus = 0.13 } or nil
end

local function Tabs()
	local class, className = select(2, UnitClass("player")), (UnitClass("player"))
	local tabs = {}
	local function Add(t) if J.Pages[t.key] then tabs[#tabs + 1] = t end end
	local top = ns.PlayerLevel() >= 60 -- nothing left to level: no quest loops, and the road is about the fast mount
	Add({ key = "today", label = "Today", icon = Icon("INV_Misc_PocketWatch_01"), sub = top and "What needs you right now" or "What needs you, and how this level is going", art = Continent })
	if not top then Add({ key = "quests", label = "Quests", icon = Icon("INV_Misc_Note_01"), sub = "Where to level now, stop by stop", art = Continent }) end
	Add({ key = "goals", label = "Goals", icon = Icon("INV_Misc_Bag_10"), sub = "What's worth going out of your way for, and what isn't", art = Continent })
	Add({ key = "gold", label = "Gold", icon = Icon("INV_Misc_Coin_01"), sub = "Where farming pays best for you, and what you really make", art = Continent })
	Add({ key = "road", label = top and "Your mount" or "Road to 60", icon = Icon("Ability_Mount_WhiteTiger"), sub = top and "The fast one, and how the gold for it is coming along" or "Your mount, and what every level brings", art = Continent })
	Add({ key = "zone", label = "Zone map", icon = Icon("INV_Misc_Map_01"), sub = "Inns, trainers, pets, skinning and danger spots on one map", art = Continent })
	Add({ key = "dungeons", label = "Dungeons", icon = Icon("INV_Misc_Key_03"), sub = "Every one of them, its quests, your job in there, and what to pack", art = Continent })
	if class == "HUNTER" then
		Add({ key = "pets", label = "Pets", icon = Icon("Ability_Hunter_BeastTaming"), sub = "The best tames, what they look like, and where they roam", art = J.SpecArt })
	elseif class == "WARLOCK" then
		Add({ key = "demons", label = "Demons", icon = Icon("Spell_Shadow_SummonFelHunter"), sub = "Which one to have out, and the grimoires they still need", art = J.SpecArt })
	end
	Add({ key = "talents", label = "Talents", icon = Icon("INV_Misc_Book_11"), sub = top and "Your points next to the raid build, and Legacy" or "Your leveling plan, point by point, and Legacy", art = J.SpecArt })
	Add({ key = "professions", label = "Professions", icon = Icon("INV_Misc_ArmorKit_17"), sub = "Where to level each one, what to make, and who trains it", art = Continent })
	Add({ key = "combat", label = "Combat", icon = Icon("Ability_DualWield"), sub = "What does your damage, what hurts you, and where you fell", art = J.SpecArt })
	Add({ key = "class", label = className or "Class", icon = K.ClassIcon, sub = "What to press alone, in a dungeon and on a boss, and your macros", art = J.SpecArt })
	Add({ key = "settings", label = "Settings", icon = Icon("INV_Misc_Gear_01"), sub = "Everything Marching Orders does, on or off", art = Continent, bottom = true })
	return tabs
end
J.Tabs = Tabs
J.Aside = {} -- pages without a place on the left, opened from another one: [key] = function() returns { key, under, label, sub, art }
J.Forget = {} -- what a page picked just for now (another spec, another dungeon) goes when the window closes

------------------------------------------------------------------------
-- The rail
------------------------------------------------------------------------
local tabButtons = {}

local function MakeTabButton()
	local b = CreateFrame("Button", nil, rail)
	b:SetSize(RAIL_W - 8, 38)
	-- the selected row glows the way the game's recipe list does: a gold wash between two thin lines
	local wash = b:CreateTexture(nil, "BACKGROUND")
	wash:SetAllPoints()
	K.Gradient(wash, "HORIZONTAL", { 1, 0.78, 0.2, 0.34 }, { 1, 0.78, 0.2, 0 })
	local top, bottom = b:CreateTexture(nil, "BORDER"), b:CreateTexture(nil, "BORDER")
	for _, line in ipairs({ top, bottom }) do
		line:SetHeight(1)
		K.Gradient(line, "HORIZONTAL", { 1, 0.85, 0.35, 0.95 }, { 1, 0.85, 0.35, 0 })
	end
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	bottom:SetPoint("BOTTOMLEFT")
	bottom:SetPoint("BOTTOMRIGHT")
	b.on = { wash, top, bottom }
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.14 }, { 1, 0.8, 0.4, 0 })
	b.icon = K.FramedIcon(b, 25)
	b.icon:SetPoint("LEFT", 11, 0)
	b.label = T.Text(b, "GameFontNormal")
	b.label:SetPoint("LEFT", b.icon, "RIGHT", 12, 0)
	b.label:SetPoint("RIGHT", b, "RIGHT", -26, 0)
	b.label:SetWordWrap(false)
	local disc = b:CreateTexture(nil, "ARTWORK")
	disc:SetSize(18, 18)
	disc:SetPoint("RIGHT", -6, 0)
	disc:SetColorTexture(0.72, 0.13, 0.08, 1)
	K.Round(b, disc)
	b.disc = disc
	b.badge = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.badge:SetPoint("CENTER", disc)
	b:SetScript("OnClick", ns.Protect(function(self)
		K.Sound("IG_CHARACTER_INFO_TAB")
		J.Open(self.key)
	end))
	return b
end

local function Needs(seg)
	return seg.text:find("|cffff6666", 1, true) or seg.text:find("|cffffd100", 1, true)
end
J.Needs = Needs

local function UpdateRail()
	local tabs = Tabs()
	local needs = 0
	for _, seg in ipairs(ns.Bar.Segments()) do if Needs(seg) then needs = needs + 1 end end
	local y = -8
	-- eleven rows have to fit the smallest window too
	local room = Num(rail:GetHeight()) or 600
	local step = math.max(33, math.min(42, (room - 62) / math.max(1, #tabs - 1)))
	for i, tab in ipairs(tabs) do
		local b = tabButtons[i] or MakeTabButton()
		tabButtons[i] = b
		b.key = tab.key
		b:Show()
		b:ClearAllPoints()
		if tab.bottom then b:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 4, 8) else b:SetPoint("TOPLEFT", rail, "TOPLEFT", 4, y) end
		y = y - step
		K.SetIcon(b.icon, tab.icon)
		b.label:SetText(tab.label)
		local on = tab.key == current or J.Aside[current] ~= nil and J.Aside[current]().under == tab.key
		for _, t in ipairs(b.on) do t:SetShown(on) end
		local c = on and T.text or K.gold
		b.label:SetTextColor(c[1], c[2], c[3])
		local count = tab.key == "today" and needs or 0
		b.disc:SetShown(count > 0)
		b.badge:SetText(count > 0 and tostring(count) or "")
	end
	for i = #tabs + 1, #tabButtons do tabButtons[i]:Hide() end
	return tabs
end

------------------------------------------------------------------------
-- The banner: painted art, the page's name, and your level on the right
------------------------------------------------------------------------
local function MakeBanner()
	banner = CreateFrame("Frame", nil, f)
	banner:SetPoint("TOPLEFT", 6, -23)
	banner:SetPoint("TOPRIGHT", -7, -23)
	banner:SetHeight(BANNER_H)
	local clip = CreateFrame("Frame", nil, banner)
	clip:SetAllPoints()
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	local inner = CreateFrame("Frame", nil, clip)
	inner:SetAllPoints()
	local back = inner:CreateTexture(nil, "BACKGROUND", nil, -2)
	back:SetAllPoints()
	back:SetColorTexture(0.05, 0.035, 0.025, 1)
	banner.art = inner:CreateTexture(nil, "BACKGROUND")
	local shade = inner:CreateTexture(nil, "BORDER") -- the title side stays dark enough to read
	shade:SetPoint("TOPLEFT")
	shade:SetPoint("BOTTOMRIGHT")
	K.Gradient(shade, "HORIZONTAL", { 0.03, 0.02, 0.015, 0.92 }, { 0.03, 0.02, 0.015, 0.25 })
	local floor = inner:CreateTexture(nil, "BORDER", nil, 1)
	floor:SetPoint("BOTTOMLEFT")
	floor:SetPoint("BOTTOMRIGHT")
	floor:SetHeight(46)
	K.Gradient(floor, "VERTICAL", { 0.03, 0.02, 0.015, 0.75 }, { 0.03, 0.02, 0.015, 0 })
	local top = CreateFrame("Frame", nil, banner)
	top:SetAllPoints()
	top:SetFrameLevel((banner:GetFrameLevel() or 1) + 6)
	local line = top:CreateTexture(nil, "ARTWORK")
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetHeight(2)
	line:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.9)
	banner.title = T.Text(top, "Fancy24Font")
	banner.title:SetPoint("TOPLEFT", 74, -19)
	banner.title:SetTextColor(K.gold[1], K.gold[2], K.gold[3])
	if banner.title.SetShadowOffset then
		banner.title:SetShadowOffset(1, -1)
		banner.title:SetShadowColor(0, 0, 0, 1)
	end
	banner.title:SetWordWrap(false)
	banner.sub = T.Text(top, "GameFontHighlight")
	banner.sub:SetPoint("TOPLEFT", banner.title, "BOTTOMLEFT", 1, -7)
	banner.sub:SetTextColor(K.body[1], K.body[2], K.body[3])
	banner.sub:SetWordWrap(false)
	banner.xp = K.StatusBar(top, 12)
	banner.xp:SetWidth(210)
	banner.xp:SetPoint("BOTTOMRIGHT", -20, 19)
	banner.xp:SetStatusBarColor(K.xp[1], K.xp[2], K.xp[3])
	banner.rested = banner.xp:CreateTexture(nil, "BORDER")
	banner.rested:SetPoint("TOPLEFT")
	banner.rested:SetPoint("BOTTOMLEFT")
	banner.rested:SetColorTexture(0.2, 0.45, 0.9, 0.55)
	banner.level = T.Text(top, "GameFontHighlight")
	banner.level:SetJustifyH("RIGHT")
	banner.level:SetPoint("BOTTOMRIGHT", banner.xp, "TOPRIGHT", 1, 8)
	banner.level:SetWordWrap(false)
end

local function UpdateBanner(title, sub, art)
	banner.title:SetText(title)
	banner.sub:SetText(sub or "")
	local a = art
	if type(art) == "function" then a = art() end -- (not `and/or`: a painting the client lacks is nil)
	local w = Num(banner:GetWidth()) or 980
	banner.art:ClearAllPoints()
	if a and a.atlas and K.Atlas(banner.art, a.atlas) then
		-- a painting taller than the strip: scaled to the width, moved so its focus shows
		local h = w * a.h / a.w
		banner.art:SetSize(w, h)
		banner.art:SetPoint("TOPRIGHT", 0, math.max(0, h - BANNER_H) * (a.focus or 0.5))
	elseif a and a.file then
		banner.art:SetTexture(a.file)
		banner.art:SetTexCoord(unpack(a.coords))
		banner.art:SetPoint("TOPLEFT")
		banner.art:SetPoint("BOTTOMRIGHT")
	else
		banner.art:SetColorTexture(0.12, 0.085, 0.055, 1)
		banner.art:SetPoint("TOPLEFT")
		banner.art:SetPoint("BOTTOMRIGHT")
	end
	local xp, most = Num(UnitXP("player")), Num(UnitXPMax("player"))
	local show = xp and most and most > 0 and ns.PlayerLevel() < 60
	banner.xp:SetShown(show and true or false)
	banner.level:SetShown(show and true or false)
	if show then
		local rested = Num(GetXPExhaustion and GetXPExhaustion()) or 0
		banner.xp:SetMinMaxValues(0, most)
		banner.xp:SetValue(xp)
		banner.xp.text:SetText(string.format("%d%%", math.floor(xp / most * 100)))
		banner.rested:SetWidth(math.max(1, 210 * math.min(1, (xp + rested) / most)))
		banner.rested:SetShown(rested > 0)
		local stats = ns.Session.Stats() or {}
		banner.level:SetText(string.format("Level |cffffd100%d|r%s", ns.PlayerLevel(),
			stats.timeToLevel and ("   next in " .. U.FormatDuration(stats.timeToLevel)) or ""))
	end
end

------------------------------------------------------------------------
-- Reports: what used to print a wall of chat opens here (Core/Commands.lua sends it)
------------------------------------------------------------------------
local report

J.Pages.report = function()
	if not report then return end
	if #report.lines == 0 then
		K.Quiet("Nothing to report right now.")
		return
	end
	local card
	for _, line in ipairs(report.lines) do
		if line[2] or not card then
			if card then K.Card(card) end
			card = { body = line[1] }
		else
			card.body = card.body .. "\n   " .. line[1]
		end
	end
	if card then K.Card(card) end
	if report.buttons then K.Card({ body = "", buttons = report.buttons }) end
end

-- Run fn, collect what it would have printed, show it as a page.
function J.Report(title, icon, fn, buttons)
	report = { title = title, icon = icon, lines = ns.Capture(fn), buttons = buttons }
	J.Open("report")
end

------------------------------------------------------------------------
-- Drawing
------------------------------------------------------------------------
local lastKey

-- Stretch the window and the text grows with it: two thirds of the stretch goes to bigger text, the rest to
-- more room.
local function FitScale()
	local w, h = Num(f:GetWidth()), Num(f:GetHeight())
	if not (w and h) then return 1 end
	return U.Round(math.max(1, math.min(1.35, 1 + (math.min(w / 1000, h / 680) - 1) * 0.65)), 2)
end

function J.Render()
	if not (f and f:IsShown()) then return end
	if banner.SetScale then
		local k = FitScale()
		for _, part in ipairs({ banner, rail, content }) do part:SetScale(k) end
	end
	local tabs = UpdateRail()
	local tab
	for _, t in ipairs(tabs) do if t.key == current then tab = t end end
	if current == "report" and report then tab = { key = "report", label = report.title, sub = "", art = Continent } end
	if J.Aside[current] then tab = J.Aside[current]() end
	if not tab then
		current = "today"
		tab = tabs[1]
		UpdateRail()
	end
	if f.SetPortraitToUnit then pcall(f.SetPortraitToUnit, f, "player") end
	UpdateBanner(tab.label, tab.sub, tab.art)
	local w, h = Num(scroll:GetWidth()), Num(scroll:GetHeight())
	if (not w or w < 100) and not J.retried then
		J.retried = true -- the first frame after opening, the window may not know its size yet
		C_Timer.After(0.05, J.Render)
	end
	w = math.max(400, w or 600)
	child:SetWidth(w)
	K.Page.full = nil
	K.Begin(child, w, h)
	local ok, err = pcall(J.Pages[current])
	if not ok then
		ns.Safe(function() error(err, 0) end) -- logged for the review
		K.Card({ icon = Icon("INV_Misc_Bomb_05"), title = "Something went wrong drawing this page", body = "It's saved for the next review. The other pages still work.", accent = K.red })
	end
	K.Sweep()
	child:SetHeight(K.Page.full and h or math.max(10, -K.Page.y + 8))
	if lastKey ~= current then
		lastKey = current
		if scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
		if child.fade then child.fade:Stop() child.fade:Play() end
	end
end

-- Redraw shortly after something changed. Never while a mouse button is down (that click would be
-- lost) and never while you're in the middle of a map or a model.
local pending = false
local function Soon()
	if pending or not (f and f:IsShown()) then return end
	pending = true
	C_Timer.After(0.5, function()
		pending = false
		if IsMouseButtonDown and IsMouseButtonDown() then Soon() return end
		ns.Safe(J.Render)
	end)
end
J.Soon = Soon

local function BuildWindow()
	local native
	f, native = T.Create("Frame", "MarchingOrdersJournal", UIParent, "PortraitFrameTemplate")
	if native and f.SetTitle then
		f:SetTitle("Marching Orders")
		if type(f.CloseButton) == "table" then f.CloseButton:SetScript("OnClick", ns.Protect(function() J.Close() end)) end
	else
		f = T.Panel("MarchingOrdersJournal", UIParent, "window")
		T.WindowChrome(f, "Marching Orders", function() J.Close() end)
	end
	f:Hide()
end

local function Build()
	BuildWindow()
	ns.db.journal = ns.db.journal or {}
	local store = ns.db.journal
	f:SetSize(store.w or 1000, store.h or 680)
	f:SetFrameStrata("HIGH")
	if f.SetToplevel then f:SetToplevel(true) end
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	T.RestorePosition(f, store, { "CENTER", UIParent, "CENTER", 0, 30 })
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", ns.Protect(function(self) self:StartMoving() end))
	f:SetScript("OnDragStop", ns.Protect(function(self)
		self:StopMovingOrSizing()
		T.SavePosition(self, store)
	end))
	if f.SetResizable then f:SetResizable(true) end
	if f.SetResizeBounds then f:SetResizeBounds(860, 560, 1500, 1050) end
	MakeBanner()

	rail = K.Panel("Frame", f, 0.6)
	rail:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 3, -5)
	rail:SetPoint("BOTTOM", f, "BOTTOM", 0, 9)
	rail:SetWidth(RAIL_W)

	content = CreateFrame("Frame", nil, f)
	content:SetPoint("TOPLEFT", rail, "TOPRIGHT", 3, 0)
	content:SetPoint("BOTTOMRIGHT", -9, 9)
	local shade = content:CreateTexture(nil, "BACKGROUND")
	shade:SetAllPoints()
	shade:SetColorTexture(0, 0, 0, 0.32)
	local modern
	scroll, modern = T.Create("ScrollFrame", "MarchingOrdersJournalScroll", content, "ScrollFrameTemplate")
	if not modern then scroll = T.Create("ScrollFrame", "MarchingOrdersJournalScroll", content, "UIPanelScrollFrameTemplate") end
	scroll:SetPoint("TOPLEFT", 0, -2)
	scroll:SetPoint("BOTTOMRIGHT", modern and -20 or -26, 2)
	child = CreateFrame("Frame", nil, scroll)
	child:SetSize(700, 10)
	scroll:SetScrollChild(child)
	scroll:EnableMouseWheel(true)
	if child.CreateAnimationGroup then -- a page fades in when you switch to it
		local ag = child:CreateAnimationGroup()
		local a = ag and ag:CreateAnimation("Alpha")
		if a then
			a:SetFromAlpha(0)
			a:SetToAlpha(1)
			a:SetDuration(0.18)
			if ag.SetToFinalAlpha then ag:SetToFinalAlpha(true) end
			child.fade = ag
		end
	end

	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -5, 5)
	grip:SetFrameLevel(520)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", ns.Protect(function() f:StartSizing("BOTTOMRIGHT") end))
	grip:SetScript("OnMouseUp", ns.Protect(function()
		f:StopMovingOrSizing()
		store.w, store.h = Num(f:GetWidth()), Num(f:GetHeight())
		T.SavePosition(f, store)
		J.Render()
	end))

	f:SetScript("OnSizeChanged", ns.Protect(function() Soon() end))
	f:SetScript("OnShow", ns.Protect(function()
		K.Sound("IG_CHARACTER_INFO_OPEN")
		lastKey = nil
		J.Render()
	end))
	f:SetScript("OnHide", ns.Protect(function()
		K.Sound("IG_CHARACTER_INFO_CLOSE")
		if J.OnClosed then J.OnClosed() end
		for _, forget in ipairs(J.Forget) do forget() end
	end))
	T.SetFit(f, "journalScale")
	if UISpecialFrames then tinsert(UISpecialFrames, "MarchingOrdersJournal") end -- Esc closes it
end

function J.Open(tab)
	if not f then Build() end
	if tab then current = ALIASES[tab] or tab end
	if f:IsShown() then J.Render() else f:Show() end -- (showing it draws it)
	if current ~= "report" and not J.Aside[current] then ns.db.journal.tab = current end
end

function J.Close()
	if f then f:Hide() end
end

function J.Toggle(tab)
	tab = tab and (ALIASES[tab] or tab)
	if f and f:IsShown() and (not tab or tab == current) then
		J.Close()
	else
		J.Open(tab or (ns.db.journal and ns.db.journal.tab) or current)
	end
end

function J.Frame() return f end
function J.IsShown()
	return f and f:IsShown() or false
end

function J.Current()
	return current
end

-- Scroll to a share of the page (0 top, 1 bottom).
function J.ScrollTo(share)
	if not (scroll and scroll.SetVerticalScroll) then return end
	local room = math.max(0, (Num(child:GetHeight()) or 0) - (Num(scroll:GetHeight()) or 0))
	scroll:SetVerticalScroll(room * share)
end

function J.SetScale(scale)
	ns.db.options.journalScale = scale
	if f then T.SetFit(f, "journalScale") end
end

function J.ResetPosition()
	if ns.db.journal then ns.db.journal.point, ns.db.journal.w, ns.db.journal.h = nil, nil, nil end
	if f then
		f:SetSize(1000, 680)
		T.RestorePosition(f, ns.db.journal, { "CENTER", UIParent, "CENTER", 0, 30 })
	end
end

-- The key binding (Bindings.xml) calls this.
function MarchingOrdersJournal_Toggle()
	ns.Safe(J.Toggle)
end
BINDING_HEADER_MARCHINGORDERS = "Marching Orders"
BINDING_NAME_MARCHINGORDERS_JOURNAL = "Open the Marching Orders Journal"
_G["BINDING_NAME_CLICK MarchingOrdersTarget1:LeftButton"] = "Target who you're looking for, and mark it"

for _, e in ipairs({ "MarchingOrders_Changed", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "UNIT_PET", "TRADE_SKILL_SHOW", "SKILL_LINES_CHANGED",
	"PLAYER_MONEY", "TRAIT_CONFIG_UPDATED", "GET_ITEM_INFO_RECEIVED" }) do
	ns:On(e, Soon)
end
