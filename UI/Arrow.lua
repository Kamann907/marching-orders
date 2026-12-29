-- Marching Orders: directional arrow pointing at the current target, with distance.
local addonName, ns = ...
local T, U = ns.Theme, ns.Util

local Arrow = {}
ns.Arrow = Arrow

local f
local TEXTURE = "Interface\\AddOns\\" .. addonName .. "\\Media\\Arrow"
local CLOSE_YARDS = 30
local elapsedDraw, elapsedReport = 0, 0

local function Build()
	f = CreateFrame("Frame", "MarchingOrdersArrow", UIParent)
	f:SetSize(120, 92)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", ns.Protect(function(self)
		if not ns.db.options.locked then
			self:StartMoving()
		end
	end))
	f:SetScript("OnDragStop", ns.Protect(function(self)
		self:StopMovingOrSizing()
		T.SavePosition(self, ns.db.arrowPos)
	end))

	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetTexture(TEXTURE)
	f.tex:SetSize(52, 52)
	f.tex:SetPoint("TOP", 0, -2)

	f.dist = T.Text(f, "GameFontNormal", T.text)
	f.dist:SetPoint("TOP", f.tex, "BOTTOM", 0, -2)
	f.dist:SetJustifyH("CENTER")

	f.label = T.Text(f, "GameFontHighlightSmall", T.muted)
	f.label:SetPoint("TOP", f.dist, "BOTTOM", 0, -1)
	f.label:SetWidth(200)
	f.label:SetJustifyH("CENTER")
	f.label:SetMaxLines(1)

	T.RestorePosition(f, ns.db.arrowPos, { "TOP", UIParent, "TOP", 0, -120 })
	f:SetScript("OnUpdate", ns.Steady(Arrow.OnUpdate))
	Arrow.ApplyLook()
end

function Arrow.ApplyLook()
	if f then
		ns.Theme.SetFit(f, "scale")
	end
end

-- The game writes "You've reached level 39" right where the arrow hangs: that one goes first.
local quiet = 0
ns:On("PLAYER_LEVEL_UP", function() quiet = GetTime() + 6 end)

-- Invisible frames must not catch clicks, so mouse follows visibility.
local function SetVisible(visible)
	if f.visible ~= visible then
		f.visible = visible
		f:SetAlpha(visible and 1 or 0)
		f:EnableMouse(visible)
	end
end

-- What it points at, asked for ten times a second: x, y in the world, you at the time, and the way it's pointing (not yet turned by
-- where you look). The turning is done every frame.
local aim = {}

-- Where you are this very frame; ten times a second is too coarse for the eye.
local function Here()
	local ok, x, y = pcall(UnitPosition or error, "player")
	if ok and U.AreNumbers(x, y) and math.abs(x - aim.px) + math.abs(y - aim.py) < 25 then return x, y end
	return aim.px, aim.py
end

-- Numbers that change with every step are nervous to look at.
local function Calm(yards)
	local by = yards >= 300 and yards < 1000 and 10 or yards >= 100 and 5 or 1
	return U.FormatDistance(math.floor(yards / by + 0.5) * by)
end

local function Say(big, small, short)
	f.dist:SetText(big)
	if f.long == small then return end
	f.long = small -- (its line is 200 wide: "Get 2 Skullsplitter Fetish from Skulls..." says it better without the mob)
	f.label:SetText(small)
	if short and f.label.IsTruncated and f.label:IsTruncated() then f.label:SetText(short) end
end

local function Read()
	local yards, angle, target, left, x, y, px, py = ns.Waypoint.Compute()
	aim.on = false
	if not yards then
		if (angle == "continent" or angle == "say") and target then
			f.tex:Hide()
			Say(target.say or "Travel", target.say and target.label or ns.MapName(target.mapID))
			SetVisible(true)
		else
			SetVisible(false)
		end
		return
	end
	SetVisible(GetTime() >= quiet)
	local there = ns.Waypoint.There(target, yards)
	local c = (there or yards <= CLOSE_YARDS) and T.green or target.corpse and T.blue or T.gold
	f.tex:SetVertexColor(c[1], c[2], c[3])
	if there then -- you're where it's at: it hangs still, pointing down
		f.tex:Show()
		f.tex:SetRotation(math.pi)
		aim.way = nil
		Say((target.area or target.rest) and "You're there" or "Right here", target.count or target.label or "", target.short)
	else
		f.tex:SetShown(angle ~= nil)
		if angle then aim.on, aim.x, aim.y, aim.px, aim.py = true, x, y, px, py else aim.way = nil end
		Say(Calm(left or yards), target.label or "", target.short)
	end
	return yards
end

function Arrow.OnUpdate(_, elapsed)
	elapsedDraw = elapsedDraw + elapsed
	elapsedReport = elapsedReport + elapsed
	if elapsedDraw >= 0.1 then
		elapsedDraw = 0
		local yards = Read()
		if yards and elapsedReport >= 0.5 then
			elapsedReport = 0
			ns.StepBox.SetDistance(yards)
			ns.Waypoint.OnDistance(yards)
		end
	end
	if not aim.on then return end
	local facing = GetPlayerFacing()
	if not U.AreNumbers(facing) then return end
	local px, py = Here()
	local way = U.Bearing(px, py, aim.x, aim.y)
	-- another place to point at: it swings over in a third of a second instead of jumping. Your own turning it follows at once.
	local off = aim.way and U.WrapAngle(way - aim.way) or 0
	aim.way = aim.way and math.abs(off) > 0.01 and aim.way + off * (1 - math.exp(-9 * elapsed)) or way
	f.tex:SetRotation(U.WrapAngle(aim.way - facing))
end

function Arrow.SetShown(show)
	ns.db.options.arrow = show and true or false
	if show then
		if not f then
			Build()
		end
		f:Show()
	elseif f then
		f:Hide()
	end
end

-- Hide for helper mode without changing the saved setting.
function Arrow.Hide()
	if f then
		f:Hide()
	end
end

function Arrow.ResetPosition()
	ns.db.arrowPos.point = nil
	if f then
		T.RestorePosition(f, ns.db.arrowPos, { "TOP", UIParent, "TOP", 0, -120 })
	end
end

-- Without a list of steps the arrow only comes out for a spot you asked for (Marching Orders menu > Point the
-- arrow to), your loop, or your body, and goes away when you get there or clear it. The saved setting doesn't change.
function Arrow.FollowManual()
	if not ns.NoRoute() then return end
	local wanted = ns.char and (ns.char.manualWaypoint or ns.Loop.On() or ns.Waypoint.Corpse()) and ns.db.options.arrow
	if wanted then
		if not f then Build() end
		f:Show()
	elseif f then
		f:Hide()
	end
end

ns:On("MarchingOrders_Ready", function()
	if ns.NoRoute() then
		Arrow.FollowManual()
	else
		Arrow.SetShown(ns.db.options.arrow)
	end
end)
ns:On("MarchingOrders_TargetChanged", function() Arrow.FollowManual() end)
