-- Marching Orders: the round button on the minimap edge, like other addons'. Left-click opens the menu
-- (everything /mo can do), right-click opens the options. Drag it anywhere around the minimap;
-- it stays where you leave it.
local _, ns = ...

local Btn = {}
ns.MinimapButton = Btn

local b
local DEFAULT_ANGLE = 210 -- lower left of the minimap, out of the way of the clock and the zone text

local function Saved()
	ns.db.minimap = ns.db.minimap or {}
	return ns.db.minimap
end

-- Place the button on the minimap's edge at the saved angle (degrees, 0 = right, 90 = top).
function Btn.Position()
	if not (b and Minimap) then return end
	local angle = math.rad(Saved().angle or DEFAULT_ANGLE)
	local radius = ((Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 5
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

-- The angle from the minimap's center to the cursor, while dragging.
function Btn.AngleTo(cx, cy, mx, my)
	local deg = math.deg(math.atan2(cy - my, cx - mx))
	return deg < 0 and deg + 360 or deg
end

local function Drag()
	local mx, my = Minimap:GetCenter()
	local cx, cy = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	if not (mx and cx and scale and scale > 0) then return end
	Saved().angle = Btn.AngleTo(cx / scale, cy / scale, mx, my)
	Btn.Position()
end

local function ShowTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("Marching Orders")
	local line = ns.Session.StatusLine()
	if line and line ~= "" then GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
	GameTooltip:AddLine("Click: open the Marching Orders Journal", 1, 1, 1)
	GameTooltip:AddLine("Right-click: menu (arrow, checks, settings)", 1, 1, 1)
	GameTooltip:AddLine("Drag: move it around the minimap", 0.7, 0.7, 0.7)
	GameTooltip:Show()
end

local function Build()
	b = CreateFrame("Button", "MarchingOrdersMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("AnyUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	-- The same round frame Blizzard's own minimap buttons use.
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 20)
	icon:SetTexture("Interface\\AddOns\\MarchingOrders\\Media\\Button")
	icon:SetPoint("TOPLEFT", 7, -5)
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")

	b:SetScript("OnClick", ns.Protect(function(self, button)
		GameTooltip:Hide()
		--

		if button == "RightButton" then
			ns.Menu.Open(self)
		else
			ns.Journal.Toggle()
		end
	end))
	b:SetScript("OnDragStart", ns.Protect(function(self)
		GameTooltip:Hide()
		self:SetScript("OnUpdate", Drag)
	end))
	b:SetScript("OnDragStop", ns.Protect(function(self)
		self:SetScript("OnUpdate", nil)
	end))
	b:SetScript("OnEnter", ShowTip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Btn.Position()
end

function Btn.SetShown(show)
	Saved().hide = not show
	if show then
		if not b then Build() end
		b:Show()
		Btn.Position()
	elseif b then
		b:Hide()
		ns.Print("Minimap button hidden. Bring it back in the options window (Esc > Options > AddOns > Marching Orders), or type /mo minimap.")
	end
end

function Btn.IsShown()
	return b ~= nil and b:IsShown()
end

ns:On("MarchingOrders_Ready", function()
	if not Minimap then return end
	if Saved().hide then return end
	Build()
end)
