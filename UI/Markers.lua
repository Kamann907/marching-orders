-- Marching Orders: route markers. Pins for the next stops on the world map and minimap, our own badges (Media/Pin*.tga).
-- The gold one is where the arrow points; the numbered ones come after.
local _, ns = ...
local U = ns.Util

local Markers = {}
ns.Markers = Markers

local COUNT = 5
local MOST, CLEAR = 24, 22 -- on the minimap: how many places of what you're after, and yards around you that stay free
local points = {} -- { mapID, x, y, step, n }

-- is a gold badge with what's done there on it (! pick up, ? hand in, a reticle for an objective) and a halo that breathes; the stops after it
-- are smaller, darker, numbered. It used to be the game's stock quest icons and a number in a gray disc.
local MEDIA = "Interface\\AddOns\\MarchingOrders\\Media\\"
local MARK = { accept = MEDIA .. "PinGet", turnin = MEDIA .. "PinHand" }
Markers.DOT = MEDIA .. "Dot"

local function Enabled()
	return ns.db and ns.db.options.mapMarkers and not ns.NoRoute()
end

-- Collect where the next steps are.
local function Collect()
	wipe(points)
	-- Where you died on the map you're on: shown even when the route markers are off.
	if ns.db and ns.db.options.deathSense and ns.Deaths then
		local list = ns.Deaths.OnMap((ns.GetPlayerMapPos()))
		for i = math.max(1, #list - 5), #list do
			local d = list[i]
			points[#points + 1] = { mapID = d.m, x = d.x, y = d.y, step = { type = "death" },
				label = ns.Deaths.Describe(d), n = "X" }
		end
	end
	-- the quest planner's next stops, next to RestedXP too: you started it
	if ns.db and ns.db.options.mapMarkers and ns.Loop.On() then
		for i, h in ipairs(ns.Loop.Hubs(COUNT)) do
			local kind = h.acts[1].kind
			points[#points + 1] = { mapID = h.at.m, x = h.at.mx, y = h.at.my, step = { type = kind == "get" and "accept" or kind == "hand" and "turnin" or "objective" },
				label = ns.Loop.HubTitle(h), n = i }
		end
		return
	end
	if not Enabled() then
		return
	end
	local target, manual = ns.Waypoint.Target()
	local cur = ns.Route.Current()
	if target and target.mapID and not manual then
		points[#points + 1] = { mapID = target.mapID, x = target.x, y = target.y, step = cur, label = target.label, n = 1 }
	end
	for _, step in ipairs(ns.Route.Upcoming(COUNT - 1)) do
		if step.mapID and step.x then
			points[#points + 1] = { mapID = step.mapID, x = step.x, y = step.y, step = step,
				label = ns.Route.Describe(step), n = #points + 1 }
		end
	end
	-- Side quests ready to hand in (quests the route doesn't know), from Questie's data.
	for i, s in ipairs(ns.Side and ns.Side.Ready() or {}) do
		if i > 3 then break end
		points[#points + 1] = { mapID = s.mapID, x = s.x, y = s.y, step = { type = "turnin" },
			label = "Turn in " .. (s.title or "quest") .. (s.npc and (" to " .. s.npc) or ""), n = "+" }
	end
end

-- now = the stop the arrow is on. big, small = the two sizes of this kind of pin (world map, minimap).
local function Style(pin, p)
	local kind = p.step and p.step.type
	local now = p.n == 1
	pin.base:SetTexture(MEDIA .. (now and "PinNow" or "Pin"))
	if kind == "death" then pin.base:SetVertexColor(1, 0.45, 0.4) else pin.base:SetVertexColor(1, 1, 1) end
	pin.mark:SetTexture(now and (MARK[kind] or MEDIA .. "PinDo") or nil)
	pin.mark:SetShown(now)
	pin.glow:SetShown(now)
	if pin.pulse then
		if now and not pin.pulse:IsPlaying() then pin.pulse:Play() elseif not now and pin.pulse:IsPlaying() then pin.pulse:Stop() end
	end
	pin.num:SetText(now and "" or p.n)
	if kind == "death" then pin.num:SetTextColor(1, 0.75, 0.7) else pin.num:SetTextColor(1, 0.95, 0.7) end -- (bright: on v0.70.0 the 2 and 3 were gray on gray)
	local size = kind == "death" and pin.small * 0.7 or now and pin.big or pin.small
	pin:SetSize(size, size)
	pin.point = p
	-- The current target stands out; later steps are a little faded.
	pin:SetAlpha(kind == "death" and 0.6 or 1)
end

local function NewPin(parent, big, small)
	local pin = CreateFrame("Button", nil, parent)
	pin.big, pin.small = big, small
	pin:SetSize(small, small)
	pin.glow = pin:CreateTexture(nil, "BACKGROUND")
	pin.glow:SetTexture(MEDIA .. "PinGlow")
	pin.glow:SetPoint("TOPLEFT", -big * 0.28, big * 0.28)
	pin.glow:SetPoint("BOTTOMRIGHT", big * 0.28, -big * 0.28)
	pin.glow:SetBlendMode("ADD")
	if pin.glow.CreateAnimationGroup then
		local ok, group = pcall(pin.glow.CreateAnimationGroup, pin.glow)
		local fade = ok and group and group.CreateAnimation and group:CreateAnimation("Alpha")
		if fade and fade.SetFromAlpha then
			fade:SetFromAlpha(1) fade:SetToAlpha(0.35) fade:SetDuration(1.1) fade:SetSmoothing("IN_OUT")
			group:SetLooping("BOUNCE")
			pin.pulse = group
		end
	end
	pin.base = pin:CreateTexture(nil, "ARTWORK")
	pin.base:SetAllPoints()
	pin.mark = pin:CreateTexture(nil, "OVERLAY")
	pin.mark:SetAllPoints()
	pin.num = pin:CreateFontString(nil, "OVERLAY", small >= 18 and "GameFontNormal" or "GameFontNormalSmall")
	pin.num:SetPoint("CENTER", 0, 0)
	pin:SetScript("OnEnter", ns.Protect(function(self)
		local p = self.point
		if not p then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(p.n == 1 and "Marching Orders: next" or (p.n == "+" and "Marching Orders: side quest") or (p.n == "X" and "Marching Orders: you died here") or ("Marching Orders: stop " .. p.n), 1, 0.82, 0)
		GameTooltip:AddLine(p.label or "", 1, 1, 1, true)
		GameTooltip:Show()
	end))
	pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
	pin:Hide()
	return pin
end

------------------------------------------------------------------------
-- World map
------------------------------------------------------------------------
local worldPins = {}

-- Under the game's own pins (quest givers, flight masters, your friends, you), not on top of them.

local function Under(child, add)
	local level
	local m = WorldMapFrame.GetPinFrameLevelsManager and WorldMapFrame:GetPinFrameLevelsManager()
	if m and m.GetValidFrameLevel then
		local ok, l = pcall(m.GetValidFrameLevel, m, "PIN_FRAME_LEVEL_MAP_HIGHLIGHT")
		if ok and type(l) == "number" then level = l end
	end
	return (level or (child:GetFrameLevel() or 1) + 1980) + (add or 0)
end

-- Position of a map point on another map (zone shown on its continent, etc.).
local function OnMap(mapID, x, y, shown)
	if mapID == shown then
		return x, y
	end
	if not (C_Map.GetMapPosFromWorldPos and CreateVector2D) then
		return nil
	end
	local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
	if not ok or not world then
		return nil
	end
	local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, world, shown)
	if not ok2 or not pos then
		return nil
	end
	local mx, my = pos:GetXY()
	if U.AreNumbers(mx, my) and mx >= 0 and mx <= 1 and my >= 0 and my <= 1 then
		return mx, my
	end
end

function Markers.RefreshWorld()
	if not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.ScrollContainer) then
		return
	end
	local child = WorldMapFrame.ScrollContainer.Child
	if not child then
		return
	end
	local shown = WorldMapFrame:GetMapID()
	local scale = WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale() or 1
	local w, h = child:GetSize()
	for i = 1, COUNT do
		local pin = worldPins[i] or NewPin(child, 28, 22)
		worldPins[i] = pin
		local p = points[i]
		local mx, my
		if p and shown then
			mx, my = OnMap(p.mapID, p.x, p.y, shown)
		end
		if mx then
			Style(pin, p)
			pin:SetScale(1 / math.max(scale, 0.1))
			pin:ClearAllPoints()
			-- Offsets are in the pin's own (unscaled) units.
			local ps = pin:GetScale() or 1
			pin:SetPoint("CENTER", child, "TOPLEFT", mx * w / ps, -my * h / ps)
			pin:SetFrameLevel(Under(child, 3))
			pin:Show()
		else
			pin:Hide()
		end
	end
end

------------------------------------------------------------------------
-- Minimap
------------------------------------------------------------------------
local miniPins = {}
-- Yards across the minimap at each zoom level (outdoors, indoors), for clients without GetViewRadius.
local OUTDOOR = { [0] = 466.67, 400, 333.33, 266.67, 200, 133.33 }
local INDOOR = { [0] = 300, 240, 180, 120, 80, 50 }

local function ViewRadius()
	if Minimap.GetViewRadius then
		local r = Minimap:GetViewRadius()
		if U.AreNumbers(r) and r > 0 then
			return r
		end
	end
	local zoom = Minimap:GetZoom() or 0
	local t = (IsIndoors and IsIndoors()) and INDOOR or OUTDOOR
	return (t[zoom] or 466.67) / 2
end

-- Minimap offset (yards right, yards up) from the player to a world point.
-- World x points north and y points west. A rotating minimap turns with your facing.
function Markers.Offset(pwx, pwy, wx, wy, facing)
	local east, north = -(wy - pwy), wx - pwx
	if facing then
		east, north = east * math.cos(facing) + north * math.sin(facing),
			-east * math.sin(facing) + north * math.cos(facing)
	end
	return east, north
end

function Markers.RefreshMinimap()
	if not Minimap then
		return
	end
	local pMap, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy = ns.MapToWorld(pMap, px, py)
	local radius = ViewRadius()
	local pixels = Minimap:GetWidth() / 2
	local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
	local facing = rotate and GetPlayerFacing() or 0
	if not U.AreNumbers(facing) then
		facing = 0
	end
	for i = 1, COUNT do
		local pin = miniPins[i] or NewPin(Minimap, 19, 14)
		miniPins[i] = pin
		local p = points[i]
		local shown = false
		if p and pc then
			local c, wx, wy = ns.MapToWorld(p.mapID, p.x, p.y)
			if c == pc then
				local east, north = Markers.Offset(pwx, pwy, wx, wy, rotate and facing)
				local dist = math.sqrt(east * east + north * north)
				local edge = dist > radius
				-- Only the current target is kept on the rim when it's off the minimap; on it, the next two stops and where you died, and
				-- nothing on top of you.
				if (not edge or i == 1) and dist > CLEAR and (i <= 2 or p.n == "X") then
					if edge then
						east, north = east / dist * radius * 0.92, north / dist * radius * 0.92
					end
					Style(pin, p)
					pin:SetAlpha(edge and 0.55 or (i == 1 and 0.95 or 0.7))
					pin:ClearAllPoints()
					pin:SetPoint("CENTER", Minimap, "CENTER", east / radius * pixels, north / radius * pixels)
					pin:Show()
					shown = true
				end
			end
		end
		if not shown then
			pin:Hide()
		end
	end
end

------------------------------------------------------------------------
-- The way there (Core/Ways.lua): dots ahead of you on the minimap, a line on the world map
------------------------------------------------------------------------
local miniDots, mapWay = {}, nil

local function Wanted()
	return ns.Ways and ns.db and ns.db.options.mapMarkers and ns.db.options.ways ~= false
end

function Markers.RefreshDots()
	if not Minimap then return end
	local n = 0
	local pc, px, py = ns.MapToWorld(ns.GetPlayerMapPos())
	local line = pc and Wanted() and ns.Ways.Line(pc)
	if line then
		local radius, pixels = ViewRadius(), Minimap:GetWidth() / 2
		local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
		local facing = rotate and GetPlayerFacing() or 0
		if not U.AreNumbers(facing) then facing = 0 end
		local step = math.max(12, radius / 9)
		local x, y, left = px, py, step
		for i = 1, #line, 2 do
			local dx, dy = line[i] - x, line[i + 1] - y
			local d = math.sqrt(dx * dx + dy * dy)
			local at = left
			while at <= d and n < 14 do
				local east, north = Markers.Offset(px, py, x + dx * at / d, y + dy * at / d, rotate and facing)
				if east * east + north * north > (radius * 0.94) ^ 2 then n = n + 100 break end
				n = n + 1
				local dot = miniDots[n]
				if not dot then
					dot = Minimap:CreateTexture(nil, "OVERLAY")
					dot:SetTexture(Markers.DOT)
					dot:SetVertexColor(1, 0.84, 0.3)
					miniDots[n] = dot
				end
				dot:SetSize(7, 7)
				dot:SetAlpha(0.95 - n * 0.045)
				dot:ClearAllPoints()
				dot:SetPoint("CENTER", Minimap, "CENTER", east / radius * pixels, north / radius * pixels)
				dot:Show()
				at = at + step
			end
			if n >= 14 then break end
			left = at - d
			x, y = line[i], line[i + 1]
		end
	end
	if n >= 100 then n = n - 100 end
	for i = n + 1, #miniDots do miniDots[i]:Hide() end
end

function Markers.RefreshWay()
	local scroll = WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.ScrollContainer
	local child = scroll and scroll.Child
	if not child then return end
	local n = 0
	local pc, px, py = ns.MapToWorld(ns.GetPlayerMapPos())
	local line = pc and Wanted() and ns.Ways.Line(pc)
	local shown = line and WorldMapFrame:GetMapID()
	if shown then
		if not mapWay then
			mapWay = CreateFrame("Frame", nil, child)
			mapWay:SetAllPoints()
			mapWay.lines = {}
		end
		if not mapWay.CreateLine then return end
		mapWay:SetFrameLevel(Under(child, 2))
		local w, h = child:GetSize()
		local thick = 2.2 / math.max(scroll.GetCanvasScale and scroll:GetCanvasScale() or 1, 0.1)
		local x, y = ns.WorldToMap(shown, pc, px, py)
		for i = 1, #line, 2 do
			local x2, y2 = ns.WorldToMap(shown, pc, line[i], line[i + 1])
			if x and x2 and x >= 0 and x <= 1 and y >= 0 and y <= 1 and x2 >= 0 and x2 <= 1 and y2 >= 0 and y2 <= 1 then
				n = n + 1
				local l = mapWay.lines[n]
				if not l then -- (gold on a dark line a little wider: it reads on sand and on snow)
					l = mapWay:CreateLine(nil, "ARTWORK")
					l:SetColorTexture(1, 0.84, 0.3, 0.9)
					l.under = mapWay:CreateLine(nil, "BORDER")
					l.under:SetColorTexture(0.07, 0.04, 0.01, 0.55)
					mapWay.lines[n] = l
				end
				for _, one in ipairs({ l.under, l }) do
					one:SetThickness(one == l and thick or thick * 2.1)
					one:SetStartPoint("TOPLEFT", mapWay, x * w, -y * h)
					one:SetEndPoint("TOPLEFT", mapWay, x2 * w, -y2 * h)
					one:Show()
				end
			end
			x, y = x2, y2
		end
	end
	for i = n + 1, mapWay and #mapWay.lines or 0 do mapWay.lines[i]:Hide() mapWay.lines[i].under:Hide() end
end

------------------------------------------------------------------------
-- Every known place of what you're after (Core/Loop.lua, Hunt): red for mobs, green for things on the ground. Where you've just been
-- is faded.
------------------------------------------------------------------------
local miniSpots, mapSpots = {}, nil
local function Spots() return ns.db and ns.db.options.mapMarkers and ns.db.options.spots ~= false and ns.Loop.Field() or nil end
local function Spot(owner, list, n)
	local t = list[n]
	if not t then
		t = owner:CreateTexture(nil, "OVERLAY")
		list[n] = t
	end
	return t
end
local function Tint(t, g, p)
	t:SetTexture(Markers.DOT)
	if g.things then t:SetVertexColor(0.42, 0.95, 0.6) else t:SetVertexColor(1, 0.45, 0.32) end
	t:SetAlpha(p.at and GetTime() - p.at < 240 and 0.25 or 0.8) -- (where you've just been is faded)
end

function Markers.RefreshSpots()
	if not Minimap then return end
	local g, n = Spots(), 0
	local pc, px, py = ns.MapToWorld(ns.GetPlayerMapPos())
	if g and pc and pc == g.c then
		local radius, pixels = ViewRadius(), Minimap:GetWidth() / 2
		local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
		local facing = rotate and GetPlayerFacing() or 0
		if not U.AreNumbers(facing) then facing = 0 end
		--
		local near = {}
		for _, p in ipairs(g.pts) do
			local d = (p.x - px) ^ 2 + (p.y - py) ^ 2
			if d < radius * radius and d > CLEAR * CLEAR then near[#near + 1] = { d, p } end
		end
		if #near > MOST then table.sort(near, function(a, b) return a[1] < b[1] end) end
		for i = 1, math.min(#near, MOST) do
			local p = near[i][2]
			do
				local east, north = Markers.Offset(px, py, p.x, p.y, rotate and facing)
				if east * east + north * north < (radius * 0.93) ^ 2 then
					n = n + 1
					local t = Spot(Minimap, miniSpots, n)
					t:SetSize(7, 7)
					Tint(t, g, p)
					t:ClearAllPoints()
					t:SetPoint("CENTER", Minimap, "CENTER", east / radius * pixels, north / radius * pixels)
					t:Show()
				end
			end
		end
	end
	for i = n + 1, #miniSpots do miniSpots[i]:Hide() end
end

function Markers.RefreshMapSpots()
	local scroll = WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.ScrollContainer
	local child = scroll and scroll.Child
	if not child then return end
	local g, n = Spots(), 0
	local shown = g and WorldMapFrame:GetMapID()
	if shown then
		if not mapSpots then
			mapSpots = CreateFrame("Frame", nil, child)
			mapSpots:SetAllPoints()
			mapSpots.list = {}
		end
		mapSpots:SetFrameLevel(Under(child, 1))
		local w, h = child:GetSize()
		local size = 9 / math.max(scroll.GetCanvasScale and scroll:GetCanvasScale() or 1, 0.1)
		for _, p in ipairs(g.pts) do
			if p.m == shown and n < 250 then
				n = n + 1
				local t = Spot(mapSpots, mapSpots.list, n)
				t:SetSize(size, size)
				Tint(t, g, p)
				t:ClearAllPoints()
				t:SetPoint("CENTER", mapSpots, "TOPLEFT", p.mx * w, -p.my * h)
				t:Show()
			end
		end
	end
	for i = n + 1, mapSpots and #mapSpots.list or 0 do mapSpots.list[i]:Hide() end
end

function Markers.Refresh()
	Collect()
	if #points == 0 then
		for _, pin in ipairs(worldPins) do pin:Hide() end
		for _, pin in ipairs(miniPins) do pin:Hide() end
		return
	end
	Markers.RefreshWorld()
	Markers.RefreshMinimap()
end

Markers.Points = function() return points end

ns:On("MarchingOrders_StepChanged", Markers.Refresh)
ns:On("MarchingOrders_TargetChanged", Markers.Refresh)
ns:On("MarchingOrders_QuestsChanged", Markers.Refresh)

ns:On("MarchingOrders_Ready", function()
	-- Minimap moves with you: refresh a few times a second. The world map refreshes when shown or changed.
	local ticker = CreateFrame("Frame")
	local elapsed, collectAge = 0, 0
	ticker:SetScript("OnUpdate", ns.Steady(function(_, dt)
		elapsed, collectAge = elapsed + dt, collectAge + dt
		if elapsed < 0.1 or not (Enabled() or (ns.db and ns.db.options.deathSense)) then
			return
		end
		elapsed = 0
		if collectAge > 1 then
			collectAge = 0
			Collect()
		end
		Markers.RefreshMinimap()
		Markers.RefreshDots()
		Markers.RefreshSpots()
		if WorldMapFrame and WorldMapFrame:IsShown() then
			Markers.RefreshWorld()
			Markers.RefreshWay()
			Markers.RefreshMapSpots()
		end
	end))
	if WorldMapFrame and WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnShow", ns.Protect(function()
			Collect()
			Markers.RefreshWorld()
		end))
	end
	Markers.Refresh()
end)
