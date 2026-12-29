-- Marching Orders: shared look. Built from Blizzard's own frame art and templates so it sits in the
-- default UI like it belongs there. Every template is tried safely, with a plain fallback.
local _, ns = ...

local T = {}
ns.Theme = T

-- Blizzard's standard text colors.
T.gold = { 1, 0.82, 0 }          -- NORMAL_FONT_COLOR
T.text = { 1, 1, 1 }             -- HIGHLIGHT_FONT_COLOR
T.muted = { 0.85, 0.85, 0.85 }
T.dim = { 0.6, 0.6, 0.6 }
T.green = { 0.25, 0.75, 0.25 }
T.blue = { 0.4, 0.8, 1 }
-- Tooltip-style HUD background (tooltips and the classic quest tracker use this look).
T.bg = { 0.058, 0.044, 0.034, 0.92 }
T.border = { 0.60, 0.44, 0.25, 0.8 }

T.ICONS = {
	accept = "Interface\\GossipFrame\\AvailableQuestIcon",
	turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
	complete = "Interface\\RaidFrame\\ReadyCheck-Ready",
	goto = "Interface\\Icons\\INV_Misc_Map_01",
	note = "Interface\\Icons\\INV_Misc_Note_01",
	train = "Interface\\Icons\\INV_Misc_Book_09",
	level = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
	grind = "Interface\\Icons\\Ability_Hunter_SwiftStrike",
	objective = "Interface\\RaidFrame\\ReadyCheck-Waiting",
	travel = "Interface\\Icons\\Ability_Mount_WhiteTiger",
	hearth = "Interface\\Icons\\INV_Misc_Rune_01",
	bind = "Interface\\Icons\\INV_Misc_Rune_01",
	fly = "Interface\\Icons\\Ability_Hunter_EagleEye",
	boat = "Interface\\Icons\\Creatureportrait_Darkshoreboat",
}

local HUD_BACKDROP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local DIALOG_BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

-- CreateFrame with a template if the client has it, else without.
function T.Create(kind, name, parent, template)
	if template then
		local ok, frame = pcall(CreateFrame, kind, name, parent, template)
		if ok and frame then
			return frame, true
		end
	end
	return CreateFrame(kind, name, parent), false
end

-- "hud": tooltip-style box for things on screen while playing (step box, step list).
-- "window": the metal-edged panel Blizzard uses for its own windows (options, setup).
function T.Panel(name, parent, style)
	if style == "window" then
		-- The client's own window: border, background and title bar in the right order
-- .
		local native, ok1 = T.Create("Frame", name, parent or UIParent, "DefaultPanelTemplate")
		if ok1 and native.SetTitle then
			native:SetClampedToScreen(true)
			native.windowStyle = "native"
			return native
		end
		local f = T.Create("Frame", name, parent or UIParent, "BackdropTemplate")
		f:SetClampedToScreen(true)
		local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
		bg:SetPoint("TOPLEFT", 6, -2)
		bg:SetPoint("BOTTOMRIGHT", -2, 2)
		bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
		if bg.SetHorizTile then
			bg:SetHorizTile(true)
			bg:SetVertTile(true)
		end
		f.bg = bg
		local ok = false
		if NineSliceUtil and NineSliceUtil.ApplyLayout and NineSliceLayouts then
			local layout = NineSliceLayouts.ButtonFrameTemplateNoPortrait
			if layout then
				local nine = CreateFrame("Frame", nil, f)
				nine:SetAllPoints()
				nine:SetFrameLevel((f:GetFrameLevel() or 1) + 1)
				ok = pcall(NineSliceUtil.ApplyLayout, nine, layout)
				f.NineSlice = nine
			end
		end
		if not ok and f.SetBackdrop then
			bg:Hide()
			f:SetBackdrop(DIALOG_BACKDROP)
		end
		f.windowStyle = ok and "nineslice" or "dialog"
		return f
	end
	local f = T.Create("Frame", name, parent or UIParent, "BackdropTemplate")
	if f.SetBackdrop then
		f:SetBackdrop(HUD_BACKDROP)
		f:SetBackdropColor(unpack(T.bg))
		f:SetBackdropBorderColor(unpack(T.border))
	end
	f:SetClampedToScreen(true)
	return f
end

-- Title text centered in a window's title bar, and the close button in its corner.
function T.WindowChrome(f, text, onClose)
	local fs
	local close = T.CloseButton(f, onClose or function() f:Hide() end)
	if f.windowStyle == "native" then
		f:SetTitle(text)
		fs = f.GetTitleText and f:GetTitleText()
		close:SetSize(28, 28) -- Forever's size and corner for it
		close:SetPoint("TOPRIGHT", 0, 3)
	else
		-- above the border frame, or the border hides it
		local top = CreateFrame("Frame", nil, f)
		top:SetAllPoints()
		top:SetFrameLevel((f:GetFrameLevel() or 1) + 4)
		fs = top:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		fs:SetPoint("TOP", 0, f.windowStyle == "nineslice" and -5 or -16)
		fs:SetText(text)
		close:SetFrameLevel((f:GetFrameLevel() or 1) + 5)
		if f.windowStyle == "nineslice" then
			close:SetPoint("TOPRIGHT", 3, 3)
		else
			close:SetPoint("TOPRIGHT", -6, -6)
		end
	end
	f.titleText = fs
	f.closeButton = close
	return fs
end

function T.Text(parent, template, color)
	local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
	if color then
		fs:SetTextColor(unpack(color))
	end
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(true)
	return fs
end

local function Tooltip(b, tooltip)
	if not tooltip then
		return
	end
	b:HookScript("OnEnter", ns.Protect(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end))
	b:HookScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

-- boxed = Blizzard's red panel button (UIPanelButtonTemplate); otherwise a plain gold text button.
function T.Button(parent, label, width, onClick, tooltip, boxed)
	local b, templated
	if boxed then
		b, templated = T.Create("Button", nil, parent, "UIPanelButtonTemplate")
	else
		b = CreateFrame("Button", nil, parent)
	end
	b:SetSize(width or 22, boxed and 22 or 18)
	if templated and b.SetText then
		b:SetText(label)
		b.label = b.GetFontString and b:GetFontString() or nil
	end
	if not b.label then
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetAllPoints()
		fs:SetText(label)
		b.label = fs
		b:SetScript("OnEnter", ns.Protect(function() fs:SetTextColor(unpack(T.text)) end))
		b:SetScript("OnLeave", ns.Protect(function() fs:SetTextColor(unpack(T.gold)) end))
	end
	if onClick then
		b:SetScript("OnClick", onClick)
	end
	Tooltip(b, tooltip)
	return b
end

-- Blizzard's round red X.
function T.CloseButton(parent, onClick)
	local b, ok = T.Create("Button", nil, parent, "UIPanelCloseButton")
	if not ok then b = T.Button(parent, "X", 16) end
	b:SetPoint("TOPRIGHT", -2, -2) -- the template has no place of its own: without this it never shows
	b:SetScript("OnClick", onClick)
	return b
end

-- The world map's gold gear.
function T.GearButton(parent, size, onClick, tooltip)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	local tex = b:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	tex:SetTexture("Interface\\WorldMap\\Gear_64")
	tex:SetTexCoord(0, 0.5, 0, 0.5)
	b.tex = tex
	local hi = b:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetTexture("Interface\\WorldMap\\Gear_64")
	hi:SetTexCoord(0, 0.5, 0, 0.5)
	hi:SetBlendMode("ADD")
	hi:SetAlpha(0.4)
	b:SetScript("OnClick", onClick)
	Tooltip(b, tooltip)
	return b
end

-- Any small texture button.
function T.IconButton(parent, texture, size, onClick, tooltip)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	local tex = b:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	tex:SetTexture(texture)
	b.tex = tex
	b:SetScript("OnClick", onClick)
	Tooltip(b, tooltip)
	return b
end

-- Checkbox row using Blizzard's checkbox. get() returns the value, set(v) stores it.
function T.Toggle(parent, label, get, set, tooltip)
	local b, ok = T.Create("CheckButton", nil, parent, "UICheckButtonTemplate")
	b:SetSize(24, 24)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", b, "RIGHT", 2, 1)
	fs:SetText(label)
	b.labelText = fs
	if b.SetHitRectInsets then
		b:SetHitRectInsets(0, -220, 0, 0) -- the label is clickable too
	end
	local check
	if not ok then
		-- No template: draw the same textures by hand.
		local box = b:CreateTexture(nil, "ARTWORK")
		box:SetAllPoints()
		box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
		check = b:CreateTexture(nil, "OVERLAY")
		check:SetAllPoints()
		check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	end
	function b.Update()
		local v = get() and true or false
		if b.SetChecked then
			b:SetChecked(v)
		end
		if check then
			check:SetShown(v)
		end
	end
	b:SetScript("OnClick", ns.Protect(function()
		set(not get())
		b.Update()
		if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
			pcall(PlaySound, get() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		end
	end))
	if tooltip then
		b:HookScript("OnEnter", ns.Protect(function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(label, 1, 1, 1)
			GameTooltip:AddLine(tooltip, nil, nil, nil, true)
			GameTooltip:Show()
		end))
		b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	end
	b.Update()
	return b
end

-- Number row: label  [-] value [+]. format(v) renders the value.
function T.Stepper(parent, label, get, set, minV, maxV, step, format, valueWidth)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(260, 24)
	local fs = T.Text(row, "GameFontHighlight")
	fs:SetPoint("LEFT", 4, 0)
	fs:SetText(label)
	local plus = T.Button(row, "+", 24, nil, nil, true)
	plus:SetPoint("RIGHT", 0, 0)
	local value = T.Text(row, "GameFontNormal")
	value:SetJustifyH("CENTER")
	value:SetWidth(valueWidth or 60)
	value:SetPoint("RIGHT", plus, "LEFT", -2, 0)
	local minus = T.Button(row, "-", 24, nil, nil, true)
	minus:SetPoint("RIGHT", value, "LEFT", -2, 0)
	local function Update()
		value:SetText(format(get()))
	end
	local function Change(d)
		local v = math.floor((get() + d) / step + 0.5) * step
		set(math.max(minV, math.min(maxV, v)))
		Update()
	end
	minus:SetScript("OnClick", ns.Protect(function() Change(-step) end))
	plus:SetScript("OnClick", ns.Protect(function() Change(step) end))
	row.Update = Update
	Update()
	return row
end

-- Section header with a thin gold rule, like Blizzard's options panels.
function T.Header(parent, text)
	local fs = T.Text(parent, "GameFontNormal")
	fs:SetText(text)
	local line = parent:CreateTexture(nil, "ARTWORK")
	line:SetHeight(1)
	line:SetColorTexture(T.gold[1], T.gold[2], T.gold[3], 0.25)
	line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
	line:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	return fs
end

-- Save and restore a frame's position in a table.
-- Everything here was sized on a tall screen (1,200 units from top to bottom at 3440x1440). A 1080p one at its usual scale has 768, and the
-- same windows would fill it: there they're drawn smaller, about as many pixels as on the big one. The sliders in Settings go on top.
local fitted = {} -- [window] = the slider it listens to, or false
function T.Fit()
	local h = UIParent and UIParent.GetHeight and UIParent:GetHeight()
	return ns.Util.AreNumbers(h) and h > 0 and math.max(0.8, math.min(1, h / 960)) or 1
end
function T.SetFit(frame, slider)
	if not frame.SetScale then return end
	fitted[frame] = slider or false
	frame:SetScale((slider and ns.db.options[slider] or 1) * T.Fit())
end
local function Refit()
	for frame, slider in pairs(fitted) do T.SetFit(frame, slider) end
	if ns.Tracker and ns.Tracker.IsShown() then ns.Tracker.Update() end
end
ns:On("UI_SCALE_CHANGED", Refit)
ns:On("DISPLAY_SIZE_CHANGED", Refit)

function T.SavePosition(frame, store)
	local point, _, relPoint, x, y = frame:GetPoint(1)
	store.point, store.relPoint, store.x, store.y = point, relPoint, x, y
end

function T.RestorePosition(frame, store, default)
	frame:ClearAllPoints()
	if store.point then
		frame:SetPoint(store.point, UIParent, store.relPoint, store.x, store.y)
	else
		frame:SetPoint(unpack(default))
	end
end
