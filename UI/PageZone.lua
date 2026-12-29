-- Marching Orders Journal: the Zone map. The zone you're in (or any other), with everything Marching Orders knows
-- about it as pins: click one and the arrow points there.
local _, ns = ...
local K, J = ns.Kit, ns.Journal

local viewing -- a zone you picked, or nil: the one you're in

local function MakeBar(owner)
	local b = CreateFrame("Frame", nil, owner)
	b:SetHeight(34)
	b.prev = ns.Theme.Button(b, "<", 30, nil, "The zone before it, by level", true)
	b.prev:SetPoint("LEFT", 8, 0)
	b.name = ns.Theme.Text(b, "GameFontNormalLarge")
	b.name:SetPoint("LEFT", b.prev, "RIGHT", 12, 0)
	b.name:SetWordWrap(false)
	b.fit = ns.Theme.Text(b, "GameFontHighlight")
	b.fit:SetPoint("LEFT", b.name, "RIGHT", 14, -1)
	b.fit:SetWordWrap(false)
	b.next = ns.Theme.Button(b, ">", 30, nil, "The next zone, by level", true)
	b.next:SetPoint("RIGHT", -8, 0)
	b.mine = ns.Theme.Button(b, "Where I am", 100, nil, nil, true)
	b.mine:SetPoint("RIGHT", b.next, "LEFT", -6, 0)
	return b
end

local FIT_COLOR = { good = K.green, soon = K.yellow, high = K.red, low = K.dim }

-- Open the map on one zone.
function J.OpenMap(mapID)
	viewing = mapID
	J.Open("zone")
end

J.Pages.zone = function()
	local Z = ns.ZoneGuide
	local here = ns.GetPlayerMapPos()
	local mapID = viewing or here
	if not mapID then
		K.Quiet("The game can't say where you are right now. Pick a zone with the arrows once you're outside.")
		mapID = 1429
	end
	local zones = Z.Zones()
	local at
	for i, z in ipairs(zones) do if z[1] == mapID then at = i end end
	local bar = K.Take("zonebar", MakeBar)
	bar:SetPoint("TOPLEFT", bar:GetParent(), "TOPLEFT", 0, K.Page.y)
	bar:SetWidth(K.Page.width)
	local range = ns.ZoneLevels[mapID]
	bar.name:SetText(ns.MapName(mapID) .. (range and string.format("  |cffffffff%d-%d|r", range[1], range[2]) or ""))
	local fit, kind = Z.Fit(mapID)
	bar.fit:SetText(fit or "")
	local c = FIT_COLOR[kind or "low"]
	bar.fit:SetTextColor(c[1], c[2], c[3])
	local function Go(step)
		return function()
			K.Sound("IG_CHARACTER_INFO_TAB")
			local i = at and at + step or 1
			if i < 1 then i = #zones elseif i > #zones then i = 1 end
			viewing = zones[i] and zones[i][1]
			J.Render()
		end
	end
	bar.prev:SetScript("OnClick", Go(-1))
	bar.next:SetScript("OnClick", Go(1))
	bar.mine:SetShown(viewing ~= nil and viewing ~= here)
	bar.mine:SetScript("OnClick", ns.Protect(function()
		viewing = nil
		J.Render()
	end))
	K.Page.y = K.Page.y - 38

	ns.db.options.mapKinds = ns.db.options.mapKinds or {}
	local shown = ns.db.options.mapKinds
	local pins = Z.Pins(mapID)
	for _, k in ipairs({ "mail", "grave" }) do if shown[k] == nil then shown[k] = false end end
	K.Map(mapID, pins, shown)
	local count = {}
	for _, p in ipairs(pins) do count[p.kind] = (count[p.kind] or 0) + 1 end
	local switches = {}
	for _, k in ipairs(Z.KINDS) do
		if count[k[1]] then
			switches[#switches + 1] = { label = string.format("%s %d", k[2], count[k[1]]), icon = k[3], on = Z.Shown(shown, k[1]),
				tip = "Click to show or hide them.", fn = function()
					shown[k[1]] = not Z.Shown(shown, k[1])
					J.Render()
				end }
		end
	end
	if #switches > 0 then K.Switches(switches) end
	local facts = Z.Facts(mapID)
	if #facts > 0 then
		K.Header("In this zone")
		K.Grid(facts, #facts > 1 and 2 or 1)
	end
	local notes = Z.Notes(mapID)
	if #notes > 0 then
		K.Header("What others learned here")
		for _, n in ipairs(notes) do K.Card({ icon = n.icon, title = n.title, body = n.body, accent = n.kind == "care" and K.red or nil }) end
	end
	local line = ns.Deaths.ZoneLine(mapID)
	if #pins == 0 and #facts == 0 and #notes == 0 then K.Quiet(line or "Marching Orders has nothing on file for this zone yet.") end
end
