-- Marching Orders: the pieces every Journal page is built from: cards, stat tiles, timelines, bars, charts,
-- framed icons, banners. Drawn with Forever's own art (bronze slot frames, painted loading screens,
-- spec scenes), each piece with a plain fallback, so a missing texture never breaks a page.
-- Widgets are pooled and stay on screen between redraws: a redraw under the mouse can't swallow a
-- click or make a tooltip flicker.
local _, ns = ...
local T, U = ns.Theme, ns.Util

local K = {}
ns.Kit = K

-- Forever's window colors: dark leather, bronze trim, warm white text.
K.gold = T.gold
K.bronze = { 0.62, 0.45, 0.26 }
K.body = { 0.93, 0.89, 0.82 }
K.dim = { 0.66, 0.60, 0.52 }
K.red = { 1, 0.42, 0.38 }
K.yellow = { 1, 0.82, 0 }
K.green = { 0.45, 0.85, 0.42 }
K.blue = { 0.36, 0.66, 1 }
K.xp = { 0.58, 0.18, 0.72 }

local function Num(v) return U.AreNumbers(v) and v or nil end
K.Num = Num
K.DOT = "Interface\\COMMON\\Indicator-Gray" -- still to come: a plain dot, not a question mark
function K.Path(name) return "Interface\\Icons\\" .. name end
local QUESTION = K.Path("INV_Misc_QuestionMark")

function K.Sound(key)
	if PlaySound and SOUNDKIT and SOUNDKIT[key] then pcall(PlaySound, SOUNDKIT[key]) end
end

------------------------------------------------------------------------
-- Art
------------------------------------------------------------------------

-- The game's art by name, when this client has it. Returns true when it was set.
function K.HasAtlas(name)
	if not (name and C_Texture and C_Texture.GetAtlasInfo) then return false end
	local ok, info = pcall(C_Texture.GetAtlasInfo, name)
	return ok and info ~= nil
end

function K.Atlas(tex, name, useSize)
	if not (tex.SetAtlas and K.HasAtlas(name)) then return false end
	if tex.SetTexCoord then tex:SetTexCoord(0, 1, 0, 1) end -- a crop left by the picture before would cut this one too
	return (pcall(tex.SetAtlas, tex, name, useSize and true or false))
end

function K.Gradient(tex, orientation, c1, c2)
	tex:SetColorTexture(1, 1, 1, 1) -- white, or the gradient would only darken
	if tex.SetGradient and CreateColor then
		tex:SetGradient(orientation, CreateColor(unpack(c1)), CreateColor(unpack(c2)))
	else
		tex:SetVertexColor((c1[1] + c2[1]) / 2, (c1[2] + c2[2]) / 2, (c1[3] + c2[3]) / 2, (c1[4] + c2[4]) / 2)
	end
end

-- icon: a texture path or file ID, { atlas = name }, or a function(tex).
function K.SetIcon(tex, icon)
	if type(icon) == "function" then return icon(tex) end
	if type(icon) == "table" then
		if K.Atlas(tex, icon.atlas) then return end
		icon = icon.file
	end
	tex:SetTexture(icon or QUESTION)
	tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

-- The class crest.
function K.ClassIcon(tex)
	local class = select(2, UnitClass("player"))
	if class and K.Atlas(tex, "classicon-" .. class:lower()) then return end
	local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
	if coords then
		tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
		tex:SetTexCoord(unpack(coords))
	else
		K.SetIcon(tex, K.Path("INV_Misc_Book_11"))
	end
end

-- An icon in the bronze frame Forever puts around recipe materials.
function K.FramedIcon(parent, size)
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	local frame = parent:CreateTexture(nil, "OVERLAY")
	if K.Atlas(frame, "Professions-Slot-Frame") then
		frame:SetPoint("CENTER", icon, "CENTER")
		icon.ratio = 1.19
		frame:SetSize(size * icon.ratio, size * icon.ratio)
	else
		if frame.SetDrawLayer then frame:SetDrawLayer("BACKGROUND", 2) end
		frame:SetColorTexture(0, 0, 0, 0.85)
		frame:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
		frame:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
	end
	icon.frame = frame
	return icon
end

function K.IconSize(icon, size)
	icon:SetSize(size, size)
	if icon.ratio then icon.frame:SetSize(size * icon.ratio, size * icon.ratio) end
end

function K.IconShown(icon, shown)
	icon:SetShown(shown)
	icon.frame:SetShown(shown)
end

-- A round picture (rail and banner). The mask is its own texture, so a cropped icon stays undistorted.
function K.Round(parent, tex)
	if not (parent.CreateMaskTexture and tex.AddMaskTexture) then return end
	local mask = parent:CreateMaskTexture()
	if not mask then return end
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(tex)
	tex:AddMaskTexture(mask)
end

-- Item icons by ID come from the game's own data, whether or not you've ever held the item.
function K.ItemIcon(id, name)
	if id and C_Item and C_Item.GetItemIconByID then
		local ok, tex = pcall(C_Item.GetItemIconByID, id)
		if ok and tex then return tex end
	end
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if name and info then
		local ok, _, _, _, _, _, _, _, _, _, tex = pcall(info, name)
		if ok and tex then return tex end
	end
	return QUESTION
end

function K.SpellIcon(id)
	local ok, tex = false, nil
	if C_Spell and C_Spell.GetSpellTexture then ok, tex = pcall(C_Spell.GetSpellTexture, id)
	elseif GetSpellTexture then ok, tex = pcall(GetSpellTexture, id) end
	return ok and tex or QUESTION
end

------------------------------------------------------------------------
-- The page: where the next widget goes. Pools are marked while drawing and swept after.
------------------------------------------------------------------------
local Page = { y = 0, width = 600, height = 400, pools = {}, cards = {} }
K.Page = Page
local parent -- the scroll child every widget sits on

function K.Begin(frame, width, height)
	parent = frame
	Page.width, Page.height = width, height or 400
	Page.y = -6
	Page.cards = {}
	for _, p in pairs(Page.pools) do p.n = 0 end
end

-- Hide whatever this drawing didn't use.
function K.Sweep()
	for _, p in pairs(Page.pools) do
		for i = p.n + 1, #p do p[i]:Hide() end
	end
end

local function Take(kind, make)
	local p = Page.pools[kind]
	if not p then
		p = { n = 0 }
		Page.pools[kind] = p
	end
	p.n = p.n + 1
	local w = p[p.n]
	if not w then
		w = make(parent)
		p[p.n] = w
	end
	w:ClearAllPoints()
	w:Show()
	return w
end
K.Take = Take

local function Note(entry) Page.cards[#Page.cards + 1] = entry end
K.Note = Note

function K.Space(px) Page.y = Page.y - px end

local function Width(fs, text)
	return Num(fs.GetStringWidth and fs:GetStringWidth()) or (#U.StripColors(text or "") * 6.5)
end
local function Height(fs, text, width)
	local h = Num(fs.GetStringHeight and fs:GetStringHeight())
	if h and h > 0 then return h end
	local perLine = math.max(20, math.floor((width or 400) / 6.6)) -- (no measurement: guess from the length)
	return math.max(1, math.ceil(#(text or "") / perLine)) * 14
end
K.TextWidth, K.TextHeight = Width, Height

K.Height = Height

local function Tip(owner, title, lines, hint)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(title, K.gold[1], K.gold[2], K.gold[3])
	for _, line in ipairs(type(lines) == "table" and lines or { lines }) do GameTooltip:AddLine(line, 1, 1, 1, true) end
	if hint then GameTooltip:AddLine(hint, 0.6, 0.6, 0.6) end
	GameTooltip:Show()
end
K.Tip = Tip

-- A dark leather panel with a bronze edge.
local EDGE = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 12,
	insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
function K.Panel(kind, owner, alpha)
	local f = T.Create(kind or "Frame", nil, owner, "BackdropTemplate")
	if f.SetBackdrop then
		f:SetBackdrop(EDGE)
		f:SetBackdropColor(0.058, 0.044, 0.034, alpha or 0.92)
		f:SetBackdropBorderColor(K.bronze[1], K.bronze[2], K.bronze[3], 0.55)
	end
	local sheen = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	sheen:SetPoint("TOPLEFT", 3, -3)
	sheen:SetPoint("TOPRIGHT", -3, -3)
	sheen:SetHeight(26)
	K.Gradient(sheen, "VERTICAL", { 1, 0.8, 0.5, 0 }, { 1, 0.8, 0.5, 0.055 })
	f.sheen = sheen
	return f
end

local function StatusBar(owner, height)
	local bar = CreateFrame("StatusBar", nil, owner)
	bar:SetHeight(height or 14)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.65)
	local edge = CreateFrame("Frame", nil, bar, "BackdropTemplate")
	edge:SetPoint("TOPLEFT", -3, 3)
	edge:SetPoint("BOTTOMRIGHT", 3, -3)
	if edge.SetBackdrop then
		edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 9 })
		edge:SetBackdropBorderColor(K.bronze[1], K.bronze[2], K.bronze[3], 0.9)
	end
	bar.over = edge
	bar.text = edge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
	return bar
end
K.StatusBar = StatusBar

-- A red panel button sized to its label, with an optional tooltip.
local function PlaceButton(owner, list, i, spec, x, y)
	local b = list[i]
	if not b then
		b = T.Button(owner, spec.label, 110, nil, nil, true)
		b:HookScript("OnEnter", ns.Protect(function(self) if self.tipText then Tip(self, self.tipTitle, self.tipText) end end))
		b:HookScript("OnLeave", function() GameTooltip:Hide() end)
		list[i] = b
	end
	if b.SetText then b:SetText(spec.label) end
	if b.label and b.label.SetText then b.label:SetText(spec.label) end
	local w = math.max(84, (b.label and Width(b.label, spec.label) or #spec.label * 6.5) + 26)
	b:SetSize(w, 22)
	b:Show()
	b:ClearAllPoints()
	b:SetPoint("TOPRIGHT", owner, "TOPRIGHT", x, y)
	b:SetScript("OnClick", ns.Protect(function()
		K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.Safe(spec.fn)
	end))
	b.tipTitle, b.tipText = spec.label, spec.tip
	return w
end

-- A small framed icon with a count: materials, stones, spells.
local function MakeChip(owner)
	local c = CreateFrame("Button", nil, owner)
	c:SetSize(32, 32)
	c.icon = K.FramedIcon(c, 28)
	c.icon:SetPoint("CENTER")
	local lift = CreateFrame("Frame", nil, c) -- the count sits above the frame art
	lift:SetAllPoints()
	c.count = lift:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	c.count:SetPoint("BOTTOMRIGHT", -1, 1)
	c:SetScript("OnEnter", ns.Protect(function(self)
		if self.spell and GameTooltip.SetSpellByID then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if pcall(GameTooltip.SetSpellByID, GameTooltip, self.spell) then
				if self.tip and self.tip[2] then GameTooltip:AddLine(self.tip[2], 0.8, 0.8, 0.8, true) end
				GameTooltip:Show()
				return
			end
		end
		if self.tip then Tip(self, self.tip[1], self.tip[2]) end
	end))
	c:SetScript("OnLeave", function() GameTooltip:Hide() end)
	c:SetScript("OnClick", ns.Protect(function(self) if self.onClick then ns.Safe(self.onClick) end end))
	return c
end

local function SetChip(chip, ch)
	K.SetIcon(chip.icon, ch.icon)
	chip.count:SetText(ch.count or "")
	local col = ch.short and K.red or K.body
	chip.count:SetTextColor(col[1], col[2], col[3])
	if chip.icon.SetDesaturated then chip.icon:SetDesaturated((ch.short or ch.gray) and true or false) end
	chip.icon:SetAlpha(ch.gray and 0.6 or 1)
	chip.tip, chip.spell, chip.onClick = ch.tip, ch.spell, ch.onClick
end

------------------------------------------------------------------------
-- Cards
------------------------------------------------------------------------
local function MakeCard(owner)
	local c = K.Panel("Button", owner)
	local clip = CreateFrame("Frame", nil, c) -- art never spills over the card's edge
	clip:SetPoint("TOPLEFT", 3, -3)
	clip:SetPoint("BOTTOMRIGHT", -3, 3)
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	local inner = CreateFrame("Frame", nil, clip)
	inner:SetAllPoints()
	c.art = inner:CreateTexture(nil, "BACKGROUND")
	c.shade = inner:CreateTexture(nil, "BORDER")
	c.shade:SetAllPoints()
	c.clip = clip
	local top = CreateFrame("Frame", nil, c) -- everything you read sits above the art
	top:SetAllPoints()
	top:SetFrameLevel((c:GetFrameLevel() or 1) + 5)
	c.top = top
	c.sheen:Hide() -- redrawn above the art, or the art would cut a seam into it
	local sheen = top:CreateTexture(nil, "BACKGROUND", nil, -1)
	sheen:SetPoint("TOPLEFT", 3, -3)
	sheen:SetPoint("TOPRIGHT", -3, -3)
	sheen:SetHeight(26)
	K.Gradient(sheen, "VERTICAL", { 1, 0.8, 0.5, 0 }, { 1, 0.8, 0.5, 0.055 })
	c.accent = top:CreateTexture(nil, "ARTWORK")
	c.accent:SetPoint("TOPLEFT", 3, -4)
	c.accent:SetPoint("BOTTOMLEFT", 3, 4)
	c.accent:SetWidth(3)
	c.hover = top:CreateTexture(nil, "BACKGROUND")
	c.hover:SetPoint("TOPLEFT", 3, -3)
	c.hover:SetPoint("BOTTOMRIGHT", -3, 3)
	K.Gradient(c.hover, "HORIZONTAL", { 1, 0.75, 0.25, 0.10 }, { 1, 0.75, 0.25, 0.02 })
	c.hover:Hide()
	c.icon = K.FramedIcon(top, 40)
	c.title = T.Text(top, "GameFontNormalMed3")
	c.title:SetWordWrap(false)
	c.badge = T.Text(top, "GameFontHighlightSmall")
	c.badge:SetJustifyH("RIGHT")
	c.badge:SetWordWrap(false)
	c.text = T.Text(top, "GameFontHighlight")
	c.text:SetSpacing(3)
	c.text:SetTextColor(K.body[1], K.body[2], K.body[3])
	c.bar = StatusBar(top, 13)
	c.chips, c.buttons = {}, {}
	c:RegisterForClicks("LeftButtonUp")
	c:SetScript("OnClick", ns.Protect(function(self)
		if not self.onClick then return end
		K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.Safe(self.onClick)
	end))
	c:SetScript("OnEnter", ns.Protect(function(self)
		if self.onClick or self.onDrag then self.hover:Show() end -- only cards that do something light up
		if self.item and GameTooltip.SetHyperlink then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(GameTooltip.SetHyperlink, GameTooltip, self.item)
			GameTooltip:Show()
		elseif self.tooltip then Tip(self, self.title:GetText() or "", self.tooltip) end
	end))
	c:SetScript("OnLeave", ns.Protect(function(self)
		self.hover:Hide()
		GameTooltip:Hide()
	end))
	c:SetScript("OnDragStart", ns.Protect(function(self) if self.onDrag then ns.Safe(self.onDrag) end end))
	return c
end

-- Art on the right side of a card, faded into the leather: { atlas or file, coords, alpha, width, height, x, y }.
local function CardArt(c, art, w)
	local ok = false
	if art then
		if art.atlas then ok = K.Atlas(c.art, art.atlas) end
		if not ok and art.file then
			c.art:SetTexture(art.file)
			c.art:SetTexCoord(unpack(art.coords or { 0, 1, 0, 1 }))
			ok = true
		end
	end
	c.clip:SetShown(ok)
	if not ok then return end
	local aw = art.width or 320
	c.art:ClearAllPoints()
	c.art:SetPoint(art.point or "RIGHT", art.x or 0, art.y or 0)
	c.art:SetSize(aw, art.height or aw * 0.8)
	c.art:SetAlpha(art.alpha or 0.5)
	local s = art.shade or 1 -- fully covers the art's own edge
	K.Gradient(c.shade, "HORIZONTAL", { 0.063, 0.049, 0.039, s }, { 0.063, 0.049, 0.039, art.shadeRight or 0 })
	c.shade:ClearAllPoints()
	c.shade:SetPoint("TOPRIGHT")
	c.shade:SetPoint("BOTTOMRIGHT")
	c.shade:SetWidth(math.min(w, aw + (art.x and math.abs(art.x) or 0)))
end

-- Draw one card at x, y, w wide. o = { icon, title, badge, badgeColor, body, progress = { value, max,
-- color, text }, chips = { { icon, count, short, gray, spell, tip = { title, line } } }, buttons =
-- { { label, fn, tip } }, accent, onClick, tooltip, onDrag, small, art, minHeight }. Returns it and its height.
local function DrawCard(o, x, y, w)
	local c = Take("card", MakeCard)
	c:SetWidth(w)
	c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	c.onClick, c.tooltip, c.onDrag, c.item = o.onClick, o.tooltip, o.onDrag, o.item
	if c.RegisterForDrag then
		if o.onDrag then c:RegisterForDrag("LeftButton") else c:RegisterForDrag() end
	end
	local a = o.accent
	c.accent:SetShown(a ~= nil)
	if a then c.accent:SetColorTexture(a[1], a[2], a[3], 0.95) end
	CardArt(c, o.art, w)
	local size = o.small and 28 or 40
	local x0 = 14
	K.IconShown(c.icon, o.icon ~= nil)
	if o.icon then
		K.IconSize(c.icon, size)
		c.icon:ClearAllPoints()
		c.icon:SetPoint("TOPLEFT", 15, -12)
		K.SetIcon(c.icon, o.icon)
		if c.icon.SetDesaturated then c.icon:SetDesaturated(o.gray and true or false) end
		x0 = 15 + size + 13
	end
	local innerW = w - x0 - 14
	local hasTitle = o.title and o.title ~= ""
	c.badge:ClearAllPoints()
	c.badge:SetPoint("TOPRIGHT", c.top, "TOPRIGHT", -14, -13)
	c.badge:SetText(o.badge or "")
	local bc = o.badgeColor or K.dim
	c.badge:SetTextColor(bc[1], bc[2], bc[3])
	local badgeW = o.badge and Width(c.badge, o.badge) or 0
	c.title:SetShown(hasTitle and true or false)
	c.title:ClearAllPoints()
	c.title:SetPoint("TOPLEFT", c.top, "TOPLEFT", x0, -12)
	c.title:SetWidth(math.max(60, innerW - badgeW - (badgeW > 0 and 10 or 0)))
	c.title:SetText(o.title or "")
	local yy = hasTitle and -12 - 15 or -8
	c.text:SetShown(o.body ~= nil and o.body ~= "")
	if o.body and o.body ~= "" then
		c.text:ClearAllPoints()
		c.text:SetPoint("TOPLEFT", c.top, "TOPLEFT", x0, yy - 4)
		c.text:SetWidth(innerW)
		c.text:SetText(o.body)
		yy = yy - 4 - Height(c.text, o.body, innerW)
	end
	c.bar:SetShown(o.progress ~= nil)
	if o.progress then
		local p = o.progress
		c.bar:ClearAllPoints()
		c.bar:SetPoint("TOPLEFT", c.top, "TOPLEFT", x0 + 2, yy - 10)
		c.bar:SetWidth(innerW - 4)
		c.bar:SetMinMaxValues(0, math.max(1, p.max or 1))
		c.bar:SetValue(math.max(0, math.min(p.value or 0, p.max or 1)))
		local col = p.color or K.gold
		c.bar:SetStatusBarColor(col[1], col[2], col[3])
		c.bar.text:SetText(p.text or "")
		yy = yy - 10 - 13
	end
	-- chips from the left and buttons from the right share a row when they fit
	local nChips, nButtons = o.chips and #o.chips or 0, o.buttons and #o.buttons or 0
	local buttonsW = 0
	for i = 1, nButtons do
		buttonsW = buttonsW + PlaceButton(c.top, c.buttons, i, o.buttons[i], -14, yy) + 6
	end
	local perRow = math.max(1, math.floor(innerW / 38))
	local share = nChips > 0 and nButtons > 0 and nChips * 38 + buttonsW <= innerW
	local chipRows = nChips > 0 and math.ceil(nChips / perRow) or 0
	for i = 1, nChips do
		local chip = c.chips[i] or MakeChip(c.top)
		c.chips[i] = chip
		chip:Show()
		chip:ClearAllPoints()
		chip:SetPoint("TOPLEFT", c.top, "TOPLEFT", x0 - 1 + ((i - 1) % perRow) * 38, yy - 9 - math.floor((i - 1) / perRow) * 38)
		SetChip(chip, o.chips[i])
	end
	for i = nChips + 1, #c.chips do c.chips[i]:Hide() end
	local by = yy - 10
	if nChips > 0 then
		yy = yy - 9 - chipRows * 38 + 6
		by = share and yy + 27 or yy - 8
	end
	local right = -14
	for i = nButtons, 1, -1 do right = right - PlaceButton(c.top, c.buttons, i, o.buttons[i], right, by) - 6 end
	for i = nButtons + 1, #c.buttons do c.buttons[i]:Hide() end
	if nButtons > 0 and not share then yy = by - 22 end
	local h = math.max(o.icon and (size + 24) or 34, -yy + 12, o.minHeight or 0)
	c:SetHeight(h)
	Note(o)
	return c, h
end

-- A full-width card.
function K.Card(o)
	local c, h = DrawCard(o, 8, Page.y, Page.width - 16)
	Page.y = Page.y - h - 7
	return c
end

-- Cards side by side, each row as tall as its tallest card.
function K.Grid(list, columns)
	columns = columns or 2
	local gap = 7
	local w = (Page.width - 16 - gap * (columns - 1)) / columns
	for i = 1, #list, columns do
		local row, tallest = {}, 0
		for k = 0, columns - 1 do
			if list[i + k] then
				local c, h = DrawCard(list[i + k], 8 + k * (w + gap), Page.y, w)
				row[#row + 1] = c
				tallest = math.max(tallest, h)
			end
		end
		for _, c in ipairs(row) do c:SetHeight(tallest) end
		Page.y = Page.y - tallest - gap
	end
end

------------------------------------------------------------------------
-- Headers, quiet text, checklists
------------------------------------------------------------------------
local function MakeHeader(owner)
	local h = CreateFrame("Frame", nil, owner)
	h:SetHeight(26)
	h.text = T.Text(h, "GameFontNormalLarge")
	h.text:SetPoint("LEFT", 12, 0)
	h.text:SetWordWrap(false)
	h.right = T.Text(h, "GameFontHighlightSmall")
	h.right:SetPoint("RIGHT", -12, 0)
	h.right:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	h.right:SetWordWrap(false)
	local line = h:CreateTexture(nil, "ARTWORK")
	line:SetHeight(1)
	K.Gradient(line, "HORIZONTAL", { 1, 0.78, 0.35, 0.65 }, { 1, 0.78, 0.35, 0 })
	line:SetPoint("LEFT", h.text, "RIGHT", 12, 0)
	line:SetPoint("RIGHT", h.right, "LEFT", -10, 0) -- stops short of the note on the right
	return h
end

function K.Header(text, right)
	local h = Take("header", MakeHeader)
	h:SetWidth(Page.width)
	h:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, Page.y - 5)
	h.text:SetText(text)
	h.right:SetText(right or "")
	Page.y = Page.y - 35
	Note({ header = text })
end

local function MakeQuiet(owner)
	local q = CreateFrame("Frame", nil, owner)
	q.text = T.Text(q, "GameFontHighlight")
	q.text:SetPoint("TOPLEFT", 14, 0)
	q.text:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	q.text:SetSpacing(3)
	return q
end

-- A line of quiet text under or between cards.
function K.Quiet(text)
	local q = Take("quiet", MakeQuiet)
	q:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, Page.y - 3)
	q:SetWidth(Page.width)
	q.text:SetWidth(Page.width - 28)
	q.text:SetText(text)
	local h = Height(q.text, text, Page.width - 28)
	q:SetHeight(h)
	Page.y = Page.y - h - 12
	Note({ quiet = text })
end

local function MakeRow(owner)
	local r = CreateFrame("Frame", nil, owner)
	r:SetHeight(20)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", 4, 0)
	r.text = T.Text(r, "GameFontHighlight")
	r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.text:SetWordWrap(false)
	r.right = T.Text(r, "GameFontHighlight")
	r.right:SetPoint("RIGHT", -14, 0)
	r.right:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	r.right:SetWordWrap(false)
	r:EnableMouse(true)
	r:SetScript("OnEnter", ns.Protect(function(self) -- a line that's too long for its column: all of it
		if self.tip then return Tip(self, self.tip[1], self.tip[2]) end
		if not (self.text.IsTruncated and self.text:IsTruncated()) then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:AddLine(self.text:GetText(), 1, 1, 1, true)
		GameTooltip:Show()
	end))
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return r
end

-- A checklist: { { text, icon, color, right = numbers at the end of the line, tip = { title, lines } } }, in columns.
function K.Rows(rows, columns)
	columns = columns or 2
	local colW = (Page.width - 24) / columns
	for i, row in ipairs(rows) do
		local r = Take("row", MakeRow)
		local col, line = (i - 1) % columns, math.floor((i - 1) / columns)
		r:SetWidth(colW)
		r:SetPoint("TOPLEFT", parent, "TOPLEFT", 14 + col * colW, Page.y - line * 22)
		r.icon:SetTexture(row[2] or K.DOT)
		r.text:SetText(row[1])
		r.right:SetText(row.right or "")
		r.tip = row.tip
		r.text:SetPoint("RIGHT", row.right and r.right or r, row.right and "LEFT" or "RIGHT", row.right and -8 or -4, 0)
		local c = row[3] or K.body
		r.text:SetTextColor(c[1], c[2], c[3])
	end
	Page.y = Page.y - math.ceil(#rows / columns) * 22 - 6
	Note({ rows = #rows })
end

-- Lines to tick, in two columns: { { title, right, sub, on, fn, tip = { title, lines } } }. Without fn there's nothing to tick.
local function MakeTick(owner)
	local b = CreateFrame("Button", nil, owner)
	b:SetHeight(42)
	b.back = b:CreateTexture(nil, "BACKGROUND")
	b.back:SetAllPoints()
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.13 }, { 1, 0.8, 0.4, 0 })
	b.box = b:CreateTexture(nil, "ARTWORK")
	b.box:SetSize(26, 26)
	b.box:SetPoint("LEFT", 4, 0)
	b.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
	b.check = b:CreateTexture(nil, "OVERLAY")
	b.check:SetAllPoints(b.box)
	b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	b.right = T.Text(b, "GameFontHighlightSmall")
	b.right:SetPoint("TOPRIGHT", -10, -7)
	b.right:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	b.title = T.Text(b, "GameFontNormal")
	b.title:SetPoint("TOPLEFT", 36, -6)
	b.title:SetPoint("RIGHT", b.right, "LEFT", -8, 0)
	b.title:SetWordWrap(false)
	b.sub = T.Text(b, "GameFontHighlightSmall")
	b.sub:SetPoint("TOPLEFT", 36, -23)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -8, 0)
	b.sub:SetWordWrap(false)
	b:SetScript("OnClick", ns.Protect(function(self)
		if not self.fn then return end
		K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.Safe(self.fn)
	end))
	b:SetScript("OnEnter", ns.Protect(function(self) if self.tip then Tip(self, self.tip[1], self.tip[2], self.tip[3]) end end))
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

function K.Ticks(list)
	local colW, g = (Page.width - 16 - 7) / 2, K.gold
	for i, e in ipairs(list) do
		local b = Take("tick", MakeTick)
		b:SetWidth(colW)
		b:SetPoint("TOPLEFT", parent, "TOPLEFT", 8 + ((i - 1) % 2) * (colW + 7), Page.y - math.floor((i - 1) / 2) * 45)
		b.fn, b.tip = e.fn, e.tip
		b.box:SetShown(e.fn ~= nil)
		b.check:SetShown(e.fn ~= nil and e.on == true)
		b.right:SetText(e.right or "")
		b.title:SetText(e.title)
		b.sub:SetText(e.sub or "")
		local c, s = e.on and K.body or g, e.subColor or K.dim
		b.title:SetTextColor(c[1], c[2], c[3])
		b.sub:SetTextColor(s[1], s[2], s[3])
		K.Gradient(b.back, "HORIZONTAL", { g[1], g[2], g[3], e.on and 0.2 or 0.05 }, { g[1], g[2], g[3], e.on and 0.04 or 0 })
	end
	Page.y = Page.y - math.ceil(#list / 2) * 45 - 4
	Note({ ticks = list })
end

------------------------------------------------------------------------
-- Stat tiles: a big number over a small label
------------------------------------------------------------------------
local function MakeTile(owner)
	local t = K.Panel("Button", owner)
	t.value = t:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	t.value:SetPoint("TOP", 0, -13)
	t.label = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	t.label:SetPoint("BOTTOM", 0, 11)
	t.label:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	t:SetScript("OnEnter", ns.Protect(function(self) if self.tip then Tip(self, self.tip[1], self.tip[2]) end end))
	t:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return t
end

-- { { value, label, color, tip = { title, text } } }
function K.Tiles(list)
	local gap = 7
	local w = (Page.width - 16 - gap * (#list - 1)) / #list
	for i, s in ipairs(list) do
		local t = Take("tile", MakeTile)
		t:SetSize(w, 58)
		t:SetPoint("TOPLEFT", parent, "TOPLEFT", 8 + (i - 1) * (w + gap), Page.y)
		t.value:SetText(s.value or s[1])
		t.label:SetText(s.label or s[2])
		local c = s.color or s[3] or K.body
		t.value:SetTextColor(c[1], c[2], c[3])
		t.tip = s.tip
	end
	Page.y = Page.y - 58 - 8
	Note({ tiles = list })
end

------------------------------------------------------------------------
-- Timeline: a level badge on a bronze line, what happens there beside it
------------------------------------------------------------------------
local function MakeStop(owner)
	local s = CreateFrame("Frame", nil, owner)
	s.line = s:CreateTexture(nil, "BACKGROUND")
	s.line:SetWidth(2)
	s.line:SetPoint("TOP", s, "TOPLEFT", 32, 0)
	s.line:SetPoint("BOTTOM", s, "BOTTOMLEFT", 32, 0)
	s.line:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 0.55)
	local ring = s:CreateTexture(nil, "ARTWORK")
	ring:SetSize(40, 40)
	ring:SetPoint("TOPLEFT", 12, -7)
	ring:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 1)
	K.Round(s, ring)
	s.ring = ring
	local disc = s:CreateTexture(nil, "ARTWORK", nil, 1)
	disc:SetSize(35, 35)
	disc:SetPoint("CENTER", ring)
	disc:SetColorTexture(0.09, 0.065, 0.045, 1)
	K.Round(s, disc)
	s.level = s:CreateFontString(nil, "OVERLAY", "GameFontNormalMed3")
	s.level:SetPoint("CENTER", ring, "CENTER", 0, 0)
	return s
end

-- One stop: K.Stop(level, card, now). The card sits right of the badge.
function K.Stop(level, card, now)
	local s = Take("stop", MakeStop)
	s:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, Page.y)
	s:SetWidth(64)
	s.level:SetText(level)
	local c = now and K.green or K.bronze
	s.ring:SetColorTexture(c[1], c[2], c[3], 1)
	local _, h = DrawCard(card, 64, Page.y, Page.width - 72)
	s:SetHeight(h + 7)
	Page.y = Page.y - h - 7
end

------------------------------------------------------------------------
-- Horizontal bars with icons: where damage comes from, and the like
------------------------------------------------------------------------
local function MakeMeter(owner)
	local m = CreateFrame("Button", nil, owner)
	m:SetHeight(30)
	m.icon = K.FramedIcon(m, 22)
	m.icon:SetPoint("LEFT", 14, 0)
	m.bar = StatusBar(m, 18)
	m.bar:SetPoint("LEFT", m.icon, "RIGHT", 14, 0)
	m.bar:SetPoint("RIGHT", m, "RIGHT", -14, 0)
	m.name = m.bar.text
	m.name:ClearAllPoints()
	m.name:SetPoint("LEFT", m.bar, "LEFT", 8, 0)
	m.value = m.bar.over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	m.value:SetPoint("RIGHT", m.bar, "RIGHT", -8, 0)
	m:SetScript("OnEnter", ns.Protect(function(self) if self.tip then Tip(self, self.tip[1], self.tip[2]) end end))
	m:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return m
end

-- { { icon, name, value (0-1 of the longest), text, color, tip } }
function K.Meters(list)
	for _, e in ipairs(list) do
		local m = Take("meter", MakeMeter)
		m:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, Page.y)
		m:SetWidth(Page.width)
		K.SetIcon(m.icon, e.icon)
		m.bar:SetMinMaxValues(0, 1)
		m.bar:SetValue(math.max(0.01, math.min(1, e.value or 0)))
		local c = e.color or K.blue
		m.bar:SetStatusBarColor(c[1], c[2], c[3])
		m.name:SetText(e.name)
		m.value:SetText(e.text or "")
		m.tip = e.tip
		Page.y = Page.y - 31
	end
	Page.y = Page.y - 6
	Note({ meters = list })
end

------------------------------------------------------------------------
-- Column chart: one bar per level
------------------------------------------------------------------------
local function MakeChart(owner)
	local c = K.Panel("Frame", owner)
	c.columns = {}
	c.caption = T.Text(c, "GameFontHighlightSmall")
	c.caption:SetPoint("TOPLEFT", 14, -10)
	c.caption:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	return c
end

local function MakeColumn(owner)
	local b = CreateFrame("Button", nil, owner)
	b.fill = b:CreateTexture(nil, "ARTWORK")
	b.fill:SetPoint("BOTTOMLEFT")
	b.fill:SetPoint("BOTTOMRIGHT")
	b.top = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.top:SetPoint("BOTTOM", b.fill, "TOP", 0, 3)
	b.foot = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.foot:SetPoint("TOP", b, "BOTTOM", 0, -4)
	b.foot:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	b.mark = b:CreateTexture(nil, "OVERLAY")
	b.mark:SetSize(13, 13)
	b.mark:SetPoint("BOTTOM", b, "BOTTOM", 0, 4)
	b:SetScript("OnEnter", ns.Protect(function(self)
		self.fill:SetAlpha(1)
		if self.tip then Tip(self, self.tip[1], self.tip[2]) end
	end))
	b:SetScript("OnLeave", ns.Protect(function(self)
		self.fill:SetAlpha(0.85)
		GameTooltip:Hide()
	end))
	return b
end

-- K.Chart(caption, { { value, foot, top, color, mark = icon, tip } }, height)
function K.Chart(caption, list, height)
	height = height or 150
	local c = Take("chart", MakeChart)
	local w = Page.width - 16
	c:SetSize(w, height)
	c:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, Page.y)
	c.caption:SetText(caption)
	local most = 0
	for _, e in ipairs(list) do most = math.max(most, e.value or 0) end
	local slot = math.min(64, (w - 28) / math.max(1, #list))
	local x0 = (w - slot * #list) / 2
	local room = height - 74
	for i, e in ipairs(list) do
		local b = c.columns[i] or MakeColumn(c)
		c.columns[i] = b
		b:Show()
		b:ClearAllPoints()
		b:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", x0 + (i - 1) * slot + slot * 0.14, 26)
		b:SetSize(slot * 0.72, room + 14)
		local h = math.max(3, most > 0 and (e.value or 0) / most * room or 3)
		b.fill:SetHeight(h)
		local col = e.color or K.blue
		K.Gradient(b.fill, "VERTICAL", { col[1] * 0.45, col[2] * 0.45, col[3] * 0.45, 1 }, { col[1], col[2], col[3], 1 })
		b.fill:SetAlpha(0.85)
		b.top:SetText(e.top or "")
		b.foot:SetText(e.foot or "")
		b.mark:SetShown(e.mark ~= nil)
		if e.mark then b.mark:SetTexture(e.mark) end
		b.tip = e.tip
	end
	for i = #list + 1, #c.columns do c.columns[i]:Hide() end
	Page.y = Page.y - height - 8
	Note({ chart = list })
end

------------------------------------------------------------------------
-- A real zone map: the game's own tiles, what you've explored drawn in, and pins you can click
------------------------------------------------------------------------
local MAP_W, MAP_H = 1002, 668 -- the game's zone maps

local function PinButton(owner)
	local b = CreateFrame("Button", nil, owner)
	b:SetSize(22, 22)
	local back = b:CreateTexture(nil, "BACKGROUND")
	back:SetPoint("TOPLEFT", -3, 3)
	back:SetPoint("BOTTOMRIGHT", 3, -3)
	back:SetColorTexture(0, 0, 0, 0.55)
	K.Round(b, back)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	b.count:SetPoint("BOTTOMRIGHT", 5, -4)
	-- a numbered stop of a loop: a dark disc in a ring, gold for the one you're on
	b.ring = b:CreateTexture(nil, "BORDER")
	b.ring:SetAllPoints()
	b.ring:SetColorTexture(1, 1, 1, 1)
	K.Round(b, b.ring)
	b.disc = b:CreateTexture(nil, "ARTWORK", nil, 1)
	b.disc:SetPoint("TOPLEFT", 2, -2)
	b.disc:SetPoint("BOTTOMRIGHT", -2, 2)
	b.disc:SetColorTexture(0.09, 0.065, 0.045, 1)
	K.Round(b, b.disc)
	b.num = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.num:SetPoint("CENTER", 0, 0)
	b:SetScript("OnEnter", ns.Protect(function(self)
		self:SetSize(28, 28)
		Tip(self, self.pin.label, self.pin.detail, self.pin.fn and self.pin.hint or "Click: point the arrow here")
	end))
	b:SetScript("OnLeave", ns.Protect(function(self)
		self:SetSize(22, 22)
		GameTooltip:Hide()
	end))
	b:SetScript("OnClick", ns.Protect(function(self)
		if self.pin.fn then ns.Safe(self.pin.fn) return end
		ns.Journal.PointAt(self.mapID, self.pin.x, self.pin.y, self.pin.label, self.pin.radius)
	end))
	return b
end

-- The way from pin to pin, in order.
local function Path(m, points)
	m.path = m.path or {}
	local n = 0
	if points and m.top.CreateLine then
		for i = 2, #points do
			local a, b = points[i - 1], points[i]
			if not b.gap and (a.x ~= b.x or a.y ~= b.y) then -- (gap: you fly there, or it's off this map)
				n = n + 1
				local l = m.path[n]
				if not l then
					l = m.top:CreateLine(nil, "BACKGROUND", nil, 1)
					if not l then return end
					l:SetThickness(2.5)
					l.edge = m.top:CreateLine(nil, "BACKGROUND", nil, 0) -- a dark edge, so it shows on a yellow map
					l.edge:SetThickness(5)
					m.path[n] = l
				end
				local fade = b.fade or math.max(0.4, 0.9 - (i - 2) * 0.05)
				l:SetColorTexture(1, 0.8, 0.25, fade)
				l.edge:SetColorTexture(0.1, 0.05, 0, fade * 0.6)
				for _, part in ipairs({ l.edge, l }) do
					part:SetStartPoint("TOPLEFT", m.top, a.x * m.w, -a.y * m.h)
					part:SetEndPoint("TOPLEFT", m.top, b.x * m.w, -b.y * m.h)
					part:Show()
				end
			end
		end
	end
	for i = n + 1, #m.path do m.path[i]:Hide() m.path[i].edge:Hide() end
end

local function MakeMap(owner)
	local m = K.Panel("Frame", owner)
	local clip = CreateFrame("Frame", nil, m)
	clip:SetPoint("TOPLEFT", 4, -4)
	clip:SetPoint("BOTTOMRIGHT", -4, 4)
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	m.clip = clip
	m.canvas = CreateFrame("Frame", nil, clip)
	m.canvas:SetPoint("TOPLEFT")
	m.canvas:SetSize(MAP_W, MAP_H)
	m.tiles, m.overlays, m.pins = {}, {}, {}
	m.top = CreateFrame("Frame", nil, clip)
	m.top:SetAllPoints()
	m.top:SetFrameLevel((m.canvas:GetFrameLevel() or 1) + 5)
	m.missing = m.top:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	m.missing:SetPoint("BOTTOM", 0, 10)
	m.you = m.top:CreateTexture(nil, "OVERLAY", nil, 7)
	m.you:SetSize(30, 30)
	m.you:SetTexture("Interface\\Minimap\\MinimapArrow")
	m.since = 0
	m:SetScript("OnUpdate", ns.Steady(function(self, elapsed)
		self.since = self.since + elapsed
		if self.since < 0.1 then return end
		self.since = 0
		ns.Safe(self.Track, self)
	end))
	function m:Track()
		local map, x, y = ns.GetPlayerMapPos()
		local here = map == self.mapID and x
		self.you:SetShown(here and true or false)
		if not here then return end
		self.you:ClearAllPoints()
		self.you:SetPoint("CENTER", self.top, "TOPLEFT", x * self.w, -y * self.h)
		local facing = Num(GetPlayerFacing and GetPlayerFacing())
		if facing and self.you.SetRotation then self.you:SetRotation(facing) end
	end
	return m
end

local function Tile(m, list, i)
	local t = list[i]
	if not t then
		t = m.canvas:CreateTexture(nil, list == m.tiles and "BACKGROUND" or "BORDER")
		list[i] = t
	end
	t:ClearAllPoints()
	t:Show()
	return t
end

-- Pins that would lie on top of each other (a town: inn, trainer, flight master, quests) push each other aside until each
-- one shows. A loop's numbers stay where they are.
local APART = 23
local function Spread(pins, w, h)
	local loose = {}
	for _, p in ipairs(pins) do
		p.sx, p.sy = p.x * w, p.y * h
		if not p.num then loose[#loose + 1] = p end
	end
	for _ = 1, 40 do
		local moved = false
		for i = 1, #loose do
			local a = loose[i]
			for j = i + 1, #loose do
				local o = loose[j]
				local dx, dy = o.sx - a.sx, o.sy - a.sy
				local d = math.sqrt(dx * dx + dy * dy)
				if d < APART - 0.2 then
					if d < 0.5 then dx, dy, d = math.cos(i * 2.4 + j), math.sin(i * 2.4 + j), 1 end -- the very same spot: any way will do
					local push = (APART - math.min(d, APART)) / 2 + 0.1
					a.sx, a.sy, o.sx, o.sy = a.sx - dx / d * push, a.sy - dy / d * push, o.sx + dx / d * push, o.sy + dy / d * push
					moved = true
				end
			end
		end
		if not moved then break end
	end
	for _, p in ipairs(loose) do p.sx, p.sy = math.max(13, math.min(w - 13, p.sx)), math.max(13, math.min(h - 13, p.sy)) end
end
K.Spread = Spread

-- Draw mapID at x, y, w wide. shown = { kind = true } (nil: all), path = points to join. Returns the frame and its height.
function K.MapAt(mapID, pins, shown, path, x, y, w)
	local h = math.floor((w - 8) * MAP_H / MAP_W + 8.5)
	local m = Take("map", MakeMap)
	m:SetSize(w, h)
	m:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	m.mapID, m.w, m.h = mapID, w - 8, h - 8
	-- the tiles, from the game's own map data
	local layers, files
	if C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures then
		local ok1, a = pcall(C_Map.GetMapArtLayers, mapID)
		local ok2, b = pcall(C_Map.GetMapArtLayerTextures, mapID, 1)
		layers, files = ok1 and a, ok2 and b
	end
	local layer = layers and layers[1]
	local n = 0
	if layer and files and files[1] and U.AreNumbers(layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight) then
		local scale = (w - 8) / layer.layerWidth
		m.canvas:SetSize(layer.layerWidth, layer.layerHeight)
		m.canvas:SetScale(scale)
		local cols = math.ceil(layer.layerWidth / layer.tileWidth)
		for i, file in ipairs(files) do
			local t = Tile(m, m.tiles, i)
			t:SetSize(layer.tileWidth, layer.tileHeight)
			t:SetPoint("TOPLEFT", ((i - 1) % cols) * layer.tileWidth, -math.floor((i - 1) / cols) * layer.tileHeight)
			t:SetTexture(file)
			n = i
		end
		-- the parts you've explored, drawn over the parchment
		local o = 0
		local okE, areas = false, nil
		if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then okE, areas = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapID) end
		for _, a in ipairs(okE and type(areas) == "table" and areas or {}) do
			local tw, th = layer.tileWidth, layer.tileHeight
			local wide = math.ceil(a.textureWidth / tw)
			for i, file in ipairs(a.fileDataIDs or {}) do
				local cx, cy = (i - 1) % wide, math.floor((i - 1) / wide)
				-- the last tile of a row or column only holds the remainder, padded to a power of two
				local pw = math.min(tw, a.textureWidth - cx * tw)
				local ph = math.min(th, a.textureHeight - cy * th)
				local fw, fh = 16, 16
				while fw < pw do fw = fw * 2 end
				while fh < ph do fh = fh * 2 end
				o = o + 1
				local t = Tile(m, m.overlays, o)
				t:SetSize(pw, ph)
				t:SetTexCoord(0, pw / fw, 0, ph / fh)
				t:SetPoint("TOPLEFT", a.offsetX + cx * tw, -(a.offsetY + cy * th))
				t:SetTexture(file)
			end
		end
		for i = o + 1, #m.overlays do m.overlays[i]:Hide() end
	end
	for i = n + 1, #m.tiles do m.tiles[i]:Hide() end
	if n == 0 then for _, t in ipairs(m.overlays) do t:Hide() end end
	m.missing:SetText(n == 0 and "The game has no map art for this zone" or "")
	local used = 0
	local seen = {}
	for _, p in ipairs(pins or {}) do if not shown or shown[p.kind] ~= false then seen[#seen + 1] = p end end
	Spread(seen, m.w, m.h)
	for _, p in ipairs(seen) do
		do
			used = used + 1
			local b = m.pins[used]
			if not b then
				b = PinButton(m.top)
				m.pins[used] = b
			end
			b.pin, b.mapID = p, mapID
			b.icon:SetTexture(p.icon)
			b.icon:SetShown(p.num == nil)
			b.ring:SetShown(p.num ~= nil)
			b.disc:SetShown(p.num ~= nil)
			b.num:SetText(p.num and tostring(p.num) or "")
			if p.num then
				local c = p.on and K.green or p.num == 1 and K.gold or K.bronze
				b.ring:SetColorTexture(c[1], c[2], c[3], 1)
				b.num:SetTextColor(p.on and 1 or c[1], p.on and 1 or c[2], p.on and 1 or c[3])
			end
			if b.SetFrameLevel then b:SetFrameLevel((m.top:GetFrameLevel() or 1) + (p.on and 60 or p.num and math.max(1, 50 - p.num) or 10)) end
			local isIcon = p.icon and p.icon:find("Icons\\", 1, true)
			b.icon:SetTexCoord(isIcon and 0.07 or 0, isIcon and 0.93 or 1, isIcon and 0.07 or 0, isIcon and 0.93 or 1)
			if b.icon.SetDesaturated then b.icon:SetDesaturated(p.gray and true or false) end
			b.icon:SetAlpha(p.gray and 0.75 or 1)
			b.count:SetText(p.count and tostring(p.count) or "")
			b:ClearAllPoints()
			b:SetPoint("CENTER", m.top, "TOPLEFT", p.sx, -p.sy)
			b:Show()
		end
	end
	for i = used + 1, #m.pins do m.pins[i]:Hide() end
	Path(m, path)
	m:Track()
	Note({ map = mapID, pins = used, tiles = n })
	return m, h
end

-- Draw mapID across the page.
function K.Map(mapID, pins, shown)
	local m, h = K.MapAt(mapID, pins, shown, nil, 8, Page.y, Page.width - 16)
	Page.y = Page.y - h - 7
	return m
end

------------------------------------------------------------------------
-- A row of small switches (map legend, filters)
------------------------------------------------------------------------
local function MakeSwitch(owner)
	local b = K.Panel("Button", owner)
	b:SetHeight(26)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(16, 16)
	b.icon:SetPoint("LEFT", 8, 0)
	b.label = T.Text(b, "GameFontHighlightSmall")
	b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
	b.label:SetWordWrap(false)
	b:SetScript("OnClick", ns.Protect(function(self)
		K.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.Safe(self.fn)
	end))
	b:SetScript("OnEnter", ns.Protect(function(self) if self.tip then Tip(self, self.label:GetText() or "", self.tip) end end))
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

-- { { label, icon, on, fn, tip } }
function K.Switches(list)
	local x = 8
	for _, s in ipairs(list) do
		local b = Take("switch", MakeSwitch)
		b.fn, b.tip = s.fn, s.tip
		b.label:SetText(s.label)
		b.icon:SetShown(s.icon ~= nil)
		b.label:ClearAllPoints()
		if s.icon then
			b.icon:SetTexture(s.icon)
			b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
		else
			b.label:SetPoint("LEFT", 10, 0)
		end
		if b.icon.SetDesaturated then b.icon:SetDesaturated(not s.on) end
		local c = s.on and K.body or K.dim
		b.label:SetTextColor(c[1], c[2], c[3])
		if b.SetBackdropBorderColor then
			local e = s.on and K.gold or K.bronze
			b:SetBackdropBorderColor(e[1], e[2], e[3], s.on and 0.85 or 0.4)
		end
		local w = Width(b.label, s.label) + (s.icon and 40 or 20)
		if x + w > Page.width - 8 and x > 8 then
			x = 8
			Page.y = Page.y - 31
		end
		b:SetWidth(w)
		b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, Page.y)
		x = x + w + 6
	end
	Page.y = Page.y - 33
	Note({ switches = #list })
end

------------------------------------------------------------------------
-- The stage: a 3D model turning on the game's stable floor. Drag to turn it, wheel to zoom.
------------------------------------------------------------------------
local function MakeStage(owner)
	local s = K.Panel("Frame", owner)
	local clip = CreateFrame("Frame", nil, s)
	clip:SetPoint("TOPLEFT", 4, -4)
	clip:SetPoint("BOTTOMRIGHT", -4, 4)
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	s.floor = clip:CreateTexture(nil, "BACKGROUND")
	s.floor:SetPoint("TOPLEFT")
	s.floor:SetPoint("BOTTOMRIGHT")
	local dark = clip:CreateTexture(nil, "BORDER")
	dark:SetPoint("BOTTOMLEFT")
	dark:SetPoint("BOTTOMRIGHT")
	dark:SetHeight(110)
	K.Gradient(dark, "VERTICAL", { 0.03, 0.02, 0.015, 0.9 }, { 0.03, 0.02, 0.015, 0 })
	local m = CreateFrame("PlayerModel", nil, clip)
	m:SetPoint("TOPLEFT", 0, -6)
	m:SetPoint("BOTTOMRIGHT", 0, 46)
	s.model = m
	s.facing, s.zoom = 0.5, 1
	local top = CreateFrame("Frame", nil, s)
	top:SetAllPoints()
	top:SetFrameLevel((m:GetFrameLevel() or 1) + 4)
	s.name = T.Text(top, "Fancy24Font")
	s.name:SetPoint("BOTTOMLEFT", 16, 30)
	s.name:SetTextColor(K.gold[1], K.gold[2], K.gold[3])
	if s.name.SetShadowOffset then
		s.name:SetShadowOffset(1, -1)
		s.name:SetShadowColor(0, 0, 0, 1)
	end
	s.sub = T.Text(top, "GameFontHighlight")
	s.sub:SetPoint("BOTTOMLEFT", 17, 13)
	s.sub:SetTextColor(K.body[1], K.body[2], K.body[3])
	s.hint = T.Text(top, "GameFontHighlightSmall")
	s.hint:SetPoint("TOPRIGHT", -12, -10)
	s.hint:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	s.hint:SetText("Drag to turn, wheel to zoom")
	local function Pose()
		pcall(function()
			if m.SetPortraitZoom then m:SetPortraitZoom(0) end
			if m.SetCamDistanceScale then m:SetCamDistanceScale(s.zoom) end
			if m.SetFacing then m:SetFacing(s.facing) end
		end)
	end
	s.Pose = Pose
	if m.HasScript and m:HasScript("OnModelLoaded") then m:SetScript("OnModelLoaded", Pose) end
	s:EnableMouse(true)
	s:EnableMouseWheel(true)
	s:SetScript("OnMouseWheel", ns.Protect(function(self, delta)
		self.zoom = math.max(0.5, math.min(2.2, self.zoom - delta * 0.12))
		Pose()
	end))
	s:SetScript("OnMouseDown", ns.Protect(function(self) self.dragX = (GetCursorPosition()) end))
	s:SetScript("OnMouseUp", ns.Protect(function(self) self.dragX = nil end))
	s:SetScript("OnUpdate", ns.Steady(function(self, elapsed)
		if self.dragX then
			local x = GetCursorPosition()
			self.facing = self.facing + (x - self.dragX) * 0.01
			self.dragX = x
		else
			self.facing = self.facing + elapsed * 0.35
		end
		if m.SetFacing then m:SetFacing(self.facing) end
	end))
	return s
end

-- o = { npc = creature ID or unit = "pet", name, sub, floor = atlas }. Drawn at x, y, w, h on the page.
function K.Stage(o, x, y, w, h)
	local s = Take("stage", MakeStage)
	s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	s:SetSize(w, h)
	if not K.Atlas(s.floor, o.floor or "hunter-stable-bg-art_ferocity") then s.floor:SetColorTexture(0.10, 0.07, 0.05, 1) end
	s.name:SetText(o.name or "")
	s.sub:SetText(o.sub or "")
	local key = o.unit and ("unit" .. tostring(UnitGUID and UnitGUID(o.unit))) or o.npc
	if s.key ~= key then
		s.key = key
		s.zoom, s.facing = 1, 0.5
		pcall(function()
			if s.model.ClearModel then s.model:ClearModel() end
			if o.unit then s.model:SetUnit(o.unit) elseif o.npc then s.model:SetCreature(o.npc) end
		end)
		s.Pose()
	end
	Note({ stage = o })
	return s
end

------------------------------------------------------------------------
-- A list down the left of a page: { { icon, title, sub, color, on, fn } }. Returns its height.
------------------------------------------------------------------------
local function MakeEntry(owner)
	local b = CreateFrame("Button", nil, owner)
	b:SetHeight(44)
	b.back = b:CreateTexture(nil, "BACKGROUND")
	b.back:SetAllPoints()
	b.line = b:CreateTexture(nil, "ARTWORK")
	b.line:SetPoint("TOPLEFT")
	b.line:SetPoint("BOTTOMLEFT")
	b.line:SetWidth(3)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.13 }, { 1, 0.8, 0.4, 0 })
	b.icon = K.FramedIcon(b, 28)
	b.icon:SetPoint("LEFT", 13, 0)
	b.title = T.Text(b, "GameFontNormal")
	b.title:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 11, 1)
	b.title:SetPoint("RIGHT", b, "RIGHT", -6, 0)
	b.title:SetWordWrap(false)
	b.sub = T.Text(b, "GameFontHighlightSmall")
	b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -4)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -6, 0)
	b.sub:SetWordWrap(false)
	b:SetScript("OnClick", ns.Protect(function(self)
		K.Sound("IG_CHARACTER_INFO_TAB")
		ns.Safe(self.fn)
	end))
	return b
end

local function MakeLabel(owner)
	local l = CreateFrame("Frame", nil, owner)
	l:SetHeight(18)
	l.text = T.Text(l, "GameFontNormalSmall")
	l.text:SetPoint("LEFT", 12, 0)
	l.text:SetTextColor(K.dim[1], K.dim[2], K.dim[3])
	return l
end

function K.List(list, x, y, w)
	local y0 = y
	for _, e in ipairs(list) do
		if e.label then
			local l = Take("listlabel", MakeLabel)
			l:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 6)
			l:SetWidth(w)
			l.text:SetText(e.label)
			y = y - 26
		else
			local b = Take("entry", MakeEntry)
			b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
			b:SetWidth(w)
			b.fn = e.fn
			K.SetIcon(b.icon, e.icon)
			if b.icon.SetDesaturated then b.icon:SetDesaturated(e.gray and true or false) end
			b.title:SetText(e.title)
			b.sub:SetText(e.sub or "")
			local c = e.color or K.dim
			b.sub:SetTextColor(c[1], c[2], c[3])
			local g = K.gold
			K.Gradient(b.back, "HORIZONTAL", { g[1], g[2], g[3], e.on and 0.26 or 0.035 }, { g[1], g[2], g[3], e.on and 0.03 or 0 })
			b.line:SetColorTexture(g[1], g[2], g[3], e.on and 0.95 or 0)
			b.title:SetTextColor(e.on and 1 or g[1], e.on and 1 or g[2], e.on and 1 or g[3])
			y = y - 47
		end
	end
	Note({ list = list })
	return y0 - y
end

-- A button or two with no card around them. Returns their height.
local function MakeBare(owner)
	local b = CreateFrame("Frame", nil, owner)
	b:SetHeight(24)
	b.buttons = {}
	return b
end
function K.ButtonsAt(list, x, y, w)
	local b, right = Take("bare", MakeBare), 0
	b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	b:SetWidth(w)
	for i = #list, 1, -1 do right = right - PlaceButton(b, b.buttons, i, list[i], right, 0) - 6 end
	for i = #list + 1, #b.buttons do b.buttons[i]:Hide() end
	Note({ buttons = list })
	return 24
end

-- A card at a spot of your choosing (two-column pages). Returns its height.
function K.CardAt(o, x, y, w)
	local _, h = DrawCard(o, x, y, w)
	return h
end
