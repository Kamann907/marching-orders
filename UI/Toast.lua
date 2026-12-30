-- Marching Orders: pop-up cards
-- . News slides in on Forever's own pop-up frame, the one loot and achievements use: an icon in the
-- golden end, a title, a line or two, and a click that does the obvious thing. Chat keeps one short line of
-- each, so nothing is lost if you miss the card. Drag them anywhere from Settings.
local _, ns = ...
local T, U = ns.Theme, ns.Util

local Toast = {}
ns.Toast = Toast

local WIDTH, HEIGHT, GAP, HOLD = 410, 92, 4, 9
local MAX_SHOWN = 3
local ART = "loottoast-camp" -- Forever's bronze pop-up, 271x85: gold glow on the left, dark box on the right
local SPOT = { "TOP", UIParent, "TOP", 0, -208 } -- under the zone name and clear of what's written under the arrow
local shown, queue, pool = {}, {}, {}
local holder

local function Holder()
	if holder then return holder end
	holder = CreateFrame("Frame", "MarchingOrdersToasts", UIParent)
	holder:SetSize(WIDTH, HEIGHT)
	holder:SetFrameStrata("DIALOG")
	T.SetFit(holder)
	T.RestorePosition(holder, ns.db.toast or {}, SPOT)
	return holder
end

local function Layout()
	for i, card in ipairs(shown) do
		card:ClearAllPoints()
		card:SetPoint("TOP", Holder(), "TOP", 0, -(i - 1) * (HEIGHT + GAP))
	end
end

local function Release(card)
	card:Hide()
	card.token = nil
	for i, c in ipairs(shown) do
		if c == card then table.remove(shown, i) break end
	end
	pool[#pool + 1] = card
	Layout()
	local nextOne = table.remove(queue, 1)
	if nextOne then Toast.Show(nextOne) end
end

local function FadeOut(card)
	if card.fading or not card.token then return end
	card.fading = true
	local token = card.token
	if card.leave then card.leave:Play() end
	C_Timer.After(card.leave and 0.38 or 0, function() if card.token == token then Release(card) end end)
end

-- Marching Orders' own fades: the game's shared fade list is Blizzard's, and touching it from an addon can
-- get in the way of its protected frames.
local function Motion(card)
	if not card.CreateAnimationGroup then return end
	local function Fade(group, target, from, to, seconds, order)
		local a = group:CreateAnimation("Alpha")
		a:SetDuration(seconds)
		a:SetOrder(order or 1)
		a:SetFromAlpha(from)
		a:SetToAlpha(to)
		if target and a.SetTarget then a:SetTarget(target) end
	end
	card.enter = card:CreateAnimationGroup()
	if not card.enter then return end
	Fade(card.enter, nil, 0, 1, 0.22)
	card.leave = card:CreateAnimationGroup()
	Fade(card.leave, nil, 1, 0, 0.36)
	if card.leave.SetToFinalAlpha then card.leave:SetToFinalAlpha(true) end
	card.flash = card.shine:CreateAnimationGroup()
	Fade(card.flash, nil, 0, 0.35, 0.18, 1)
	Fade(card.flash, nil, 0.35, 0, 0.7, 2)
end

local function Build()
	local K = ns.Kit
	local card = CreateFrame("Button", nil, Holder())
	card:SetSize(WIDTH, HEIGHT)
	local art = card:CreateTexture(nil, "BACKGROUND")
	art:SetAllPoints()
	if not K.Atlas(art, ART) then
		art:SetColorTexture(0.06, 0.045, 0.03, 0.96)
		local edge = card:CreateTexture(nil, "BACKGROUND", nil, -1)
		edge:SetPoint("TOPLEFT", -2, 2)
		edge:SetPoint("BOTTOMRIGHT", 2, -2)
		edge:SetColorTexture(K.bronze[1], K.bronze[2], K.bronze[3], 1)
	end
	card.shine = card:CreateTexture(nil, "OVERLAY")
	card.shine:SetPoint("TOPLEFT", 6, -6)
	card.shine:SetPoint("BOTTOMRIGHT", -6, 6)
	card.shine:SetColorTexture(1, 0.8, 0.35, 1) -- (a fade in a texture is lost once its alpha moves: it flashed white)
	if card.shine.SetBlendMode then card.shine:SetBlendMode("ADD") end
	card.shine:SetAlpha(0)
	local hl = card:CreateTexture(nil, "HIGHLIGHT")
	hl:SetPoint("TOPLEFT", 8, -8)
	hl:SetPoint("BOTTOMRIGHT", -8, 8)
	K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.05 }, { 1, 0.8, 0.4, 0.16 })
	card.icon = K.FramedIcon(card, 46)
	card.icon:SetPoint("LEFT", 25, 0)
	local title = T.Text(card, "GameFontNormal")
	title:SetPoint("TOPLEFT", 116, -14)
	title:SetPoint("TOPRIGHT", -30, -14)
	title:SetWordWrap(false)
	card.title = title
	local text = T.Text(card, "GameFontHighlightSmall")
	text:SetPoint("TOPLEFT", 119, -36) -- inside the frame's dark box
	text:SetPoint("TOPRIGHT", -34, -36) -- (hung from the card's middle, a text cut at three lines slid out of the card: Dec 21)
	text:SetJustifyV("TOP")
	if text.SetMaxLines then text:SetMaxLines(3) end
	card.text = text
	local close = T.CloseButton(card, function() FadeOut(card) end)
	close:SetSize(18, 18)
	close:ClearAllPoints()
	close:SetPoint("TOPRIGHT", -9, -9)
	card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	card:SetScript("OnClick", ns.Protect(function(self, button)
		if button == "LeftButton" and self.onClick then ns.Safe(self.onClick) end
		FadeOut(self)
	end))
	card:SetScript("OnEnter", ns.Protect(function(self)
		self.hover = true
		K.Tip(self, self.title:GetText() or "Marching Orders", self.fullText, self.onClick and "Click: go. Right-click: close." or "Click to close.")
	end))
	card:SetScript("OnLeave", ns.Protect(function(self)
		self.hover = false
		GameTooltip:Hide()
	end))
	Motion(card)
	return card
end

-- Three lines' worth: whole sentences where that fits, else up to a comma, else whole words. The rest is in the tooltip.
local ROOM = 125
local function Short(text)
	if #text <= ROOM then return text end
	local cut
	for at in text:gmatch("()[.!?] ") do if at <= ROOM then cut = at end end
	if cut and cut >= 40 then return text:sub(1, cut) end
	cut = nil
	for at in text:gmatch("()[;,:] ") do if at <= ROOM then cut = at end end
	if cut and cut >= 60 then return text:sub(1, cut - 1) .. "." end
	return (text:sub(1, ROOM - 2):gsub("%s+%S*$", "")) .. "..."
end
Toast.Short = Short

-- Show a card: { title, text, icon, onClick, sound, hold }. Queued while three are up.
function Toast.Show(t)
	if #shown >= MAX_SHOWN then
		queue[#queue + 1] = t
		return
	end
	local card = table.remove(pool) or Build()
	card.fading, card.hover = false, false
	card.token = {} -- this showing: an old timer can't close a card that was reused
	card.title:SetText(t.title or "Marching Orders")
	card.text:SetText(Short(t.text or ""))
	card.fullText = t.text
	ns.Kit.SetIcon(card.icon, t.icon or "Interface\\Icons\\INV_Misc_Map_01")
	card.onClick = t.onClick
	if card.RegisterForDrag then card:RegisterForDrag() end -- only the sample card drags
	table.insert(shown, card)
	Layout()
	card:SetAlpha(1)
	card:Show()
	if card.leave then card.leave:Stop() end
	if card.enter then
		card.enter:Stop()
		card.enter:Play()
		card.flash:Stop()
		card.flash:Play()
	end
	if t.sound ~= false and ns.db.options.toastSound ~= false then ns.Kit.Sound("UI_EPICLOOT_TOAST") end
	local token = card.token
	local function Expire()
		if card.token ~= token or card.fading then return end
		if card.hover then C_Timer.After(2, Expire) return end -- stay while the mouse is on it
		FadeOut(card)
	end
	C_Timer.After(t.hold or HOLD, Expire)
	Toast.last = t
	return card
end

-- Take every card down and forget the queue.
function Toast.Clear()
	for i = #shown, 1, -1 do
		local card = shown[i]
		card:Hide()
		card.token = nil
		pool[#pool + 1] = card
		shown[i] = nil
	end
	for i = #queue, 1, -1 do queue[i] = nil end
end

-- A strip under one of the game's own windows, for what belongs to that window: there as long as it's open, on top of nothing.
-- { title, text, icon, onClick, tip }. Returns false without the window.
local strip
function Toast.Strip(window, t)
	if not (window and window.IsShown and window:IsShown()) then return false end
	local K = ns.Kit
	if not strip then
		strip = K.Panel("Button", UIParent, 0.95)
		strip:SetHeight(44)
		strip:SetClampedToScreen(true)
		strip.icon = K.FramedIcon(strip, 26)
		strip.icon:SetPoint("LEFT", 13, 0)
		strip.text = T.Text(strip, "GameFontHighlightSmall")
		strip.text:SetPoint("LEFT", 51, 0)
		strip.text:SetPoint("RIGHT", -14, 0)
		if strip.text.SetMaxLines then strip.text:SetMaxLines(2) end
		local hl = strip:CreateTexture(nil, "HIGHLIGHT")
		hl:SetPoint("TOPLEFT", 4, -4)
		hl:SetPoint("BOTTOMRIGHT", -4, 4)
		K.Gradient(hl, "HORIZONTAL", { 1, 0.8, 0.4, 0.05 }, { 1, 0.8, 0.4, 0.14 })
		strip:RegisterForClicks("LeftButtonUp")
		strip:SetScript("OnClick", ns.Protect(function(self) if self.onClick then ns.Safe(self.onClick) end end))
		strip:SetScript("OnEnter", ns.Protect(function(self) K.Tip(self, self.title, self.full, self.tip) end))
		strip:SetScript("OnLeave", function() GameTooltip:Hide() end)
		strip.button = T.Button(strip, "", 58, function() if strip.onClick then ns.Safe(strip.onClick) end end, nil, true)
		strip.button:SetPoint("RIGHT", -11, 0)
		strip.button:HookScript("OnEnter", ns.Protect(function() K.Tip(strip, strip.title, strip.full, strip.tip) end))
		strip.button:HookScript("OnLeave", function() GameTooltip:Hide() end)
		strip.hooked = {}
	end
	if not strip.hooked[window] and window.HookScript then
		strip.hooked[window] = true
		window:HookScript("OnHide", ns.Protect(function() if strip.window == window then strip:Hide() end end))
	end
	strip.window = window
	strip:SetFrameStrata(window.GetFrameStrata and window:GetFrameStrata() or "HIGH")
	strip:ClearAllPoints()
	strip:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 4, -1)
	strip:SetPoint("TOPRIGHT", window, "BOTTOMRIGHT", -4, -1)
	K.SetIcon(strip.icon, t.icon or "Interface\\Icons\\INV_Misc_Map_01")
	strip.text:SetText("|cffffd100" .. t.title .. ":|r " .. t.text)
	strip.title, strip.full, strip.tip, strip.onClick = t.title, t.full or t.text, t.tip, t.onClick
	strip.button:SetShown(t.button ~= nil)
	if t.button then strip.button:SetText(t.button) end
	strip.text:SetPoint("RIGHT", t.button and -78 or -14, 0)
	strip:Show()
	return true
end
function Toast.StripShown() return strip and strip:IsShown() and strip or nil end

-- How Marching Orders tells you something worth a card: the card, and its headline in chat (the whole text only
-- when cards are off). tab = the Journal page the click opens. Returns true when a card was shown.
function ns.Notify(title, text, icon, tab, onClick, hold) -- (hold: seconds on the screen, for a card that asks something)
	local plain = U.StripColors and U.StripColors(text) or text
	if ns.db and ns.db.options.toasts ~= false then
		if title:find("Marching Orders", 1, true) == 1 then ns.Print("%s", plain) -- (its name is in front already)
		else ns.Print("%s", "|cffffd100" .. title .. "|r") end
		Toast.Show({ title = title, text = plain, icon = icon, onClick = onClick or (tab and function() ns.Journal.Open(tab) end), hold = hold })
		return true
	end
	ns.Print("%s %s", title .. ":", plain)
	return false
end

function Toast.ResetPosition()
	ns.db.toast = nil
	if holder then T.RestorePosition(holder, {}, SPOT) end
end

-- Drag the cards somewhere else: Settings > Move the pop-up cards shows a sample to drag.
function Toast.Sample()
	local card = Toast.Show({ title = "Marching Orders", text = "Drag this card to where you want pop-ups. Right-click to close it.", icon = "Interface\\Icons\\INV_Misc_Map_01", hold = 20, sound = false })
	if not card then return end
	local h = Holder()
	h:SetMovable(true)
	card:RegisterForDrag("LeftButton")
	card:SetScript("OnDragStart", ns.Protect(function() h:StartMoving() end))
	card:SetScript("OnDragStop", ns.Protect(function()
		h:StopMovingOrSizing()
		ns.db.toast = ns.db.toast or {}
		T.SavePosition(h, ns.db.toast)
	end))
	return card
end
