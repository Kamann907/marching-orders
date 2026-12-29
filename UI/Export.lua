-- Marching Orders: a window with text to copy (Ctrl+A, Ctrl+C): the route recording, and a report for when something's off.
local _, ns = ...
local T = ns.Theme

local Export = {}
ns.Export = Export

local f

local function Build()
	f = T.Panel("MarchingOrdersExport", UIParent, "window")
	f:SetSize(560, 380)
	T.SetFit(f)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	tinsert(UISpecialFrames, "MarchingOrdersExport") -- Escape closes it

	T.WindowChrome(f, "Marching Orders: copy this")

	f.hint = T.Text(f, "GameFontHighlightSmall")
	f.hint:SetPoint("TOPLEFT", 16, -32)
	f.hint:SetPoint("RIGHT", -16, 0)

	local scroll = CreateFrame("ScrollFrame", "MarchingOrdersExportScroll", f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 16, -52)
	scroll:SetPoint("BOTTOMRIGHT", -34, 14)

	local edit = CreateFrame("EditBox", nil, scroll)
	edit:SetMultiLine(true)
	edit:SetAutoFocus(false)
	edit:SetFontObject(ChatFontNormal)
	edit:SetWidth(500)
	edit:SetScript("OnEscapePressed", ns.Protect(function() f:Hide() end))
	-- Read-only: any typing restores the export text.
	edit:SetScript("OnTextChanged", ns.Protect(function(self, userInput)
		if userInput then
			self:SetText(f.text or "")
			self:HighlightText()
		end
	end))
	scroll:SetScrollChild(edit)
	f.edit = edit
end

local function ShowText(text, hint)
	if not f then
		Build()
	end
	f.text = text
	f.hint:SetText(hint)
	f.edit:SetText(text)
	f:Show()
	f.edit:SetFocus()
	f.edit:HighlightText()
end

function Export.Show(minLevel, maxLevel)
	local text, count = ns.Recorder.Export(minLevel, maxLevel)
	ShowText(text, string.format("%d events. Press Ctrl+A then Ctrl+C to copy, then paste it where it's needed.", count))
end

------------------------------------------------------------------------
-- Something's off: what whoever fixes it needs to know. No character, realm or
-- account name in it, and it goes nowhere unless you paste it somewhere.
------------------------------------------------------------------------
function Export.ReportText()
	local out = {}
	local function Add(text) out[#out + 1] = text end
	local ok, version, build, _, toc = pcall(GetBuildInfo)
	Add(string.format("Marching Orders %s, game %s.%s (%s), %s", ns.version, ok and tostring(version) or "?", ok and tostring(build) or "?", ok and tostring(toc) or "?", GetLocale and GetLocale() or "?"))
	local map = ns.GetPlayerMapPos()
	Add(string.format("%s %d, %s, map %s, page %s", select(2, UnitClass("player")) or "?", ns.PlayerLevel(), UnitFactionGroup and UnitFactionGroup("player") or "?", tostring(map), ns.Journal and ns.Journal.Current and tostring(ns.Journal.Current()) or "?"))
	local plan, how = ns.Talents.Plan()
	local ranks = ns.Talents.Ranks()
	Add(string.format("Plan %s (%s%s), points %s, unspent %s", plan and plan.spec or "none", tostring(how), ns.Talents.OffPlan() and ", off it" or "", ranks and ns.Talents.Split(ranks) or "?", tostring(ns.Talents.Unspent())))
	local names = {}
	for name, r in pairs(ranks or {}) do if r > 0 then names[#names + 1] = name .. " " .. r end end
	table.sort(names)
	if #names > 0 then Add("Talents: " .. table.concat(names, ", ")) end
	local A, addons = C_AddOns or {}, {}
	if A.GetNumAddOns and A.GetAddOnInfo and A.IsAddOnLoaded then
		for i = 1, A.GetNumAddOns() or 0 do
			local fine, name = pcall(A.GetAddOnInfo, i)
			if fine and type(name) == "string" and name ~= "MarchingOrders" and not name:find("^Blizzard_") and A.IsAddOnLoaded(name) then addons[#addons + 1] = name end
		end
	end
	Add("Other addons: " .. (#addons > 0 and table.concat(addons, ", ") or "none"))
	local errors = ns.char and ns.char.errors or {}
	Add(#errors == 0 and "No problems logged." or (#errors .. " logged:"))
	for i = math.max(1, #errors - 9), #errors do
		local e = errors[i]
		Add(string.format("- %s (%d times, %s)", tostring(e.msg), e.count or 1, tostring(e.version)))
		if e.trace and e.trace ~= "" then Add("  " .. tostring(e.trace):gsub("\n+$", ""):gsub("\n", "\n  "):sub(1, 700)) end
	end
	return table.concat(out, "\n")
end

function Export.Report()
	ShowText(Export.ReportText(), "Press Ctrl+C to copy, then paste it to whoever gave you Marching Orders. No names in it.")
end
