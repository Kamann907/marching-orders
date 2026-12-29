-- Marching Orders: first-time setup. One short window instead of slash commands to remember.
local _, ns = ...
local T = ns.Theme

local Setup = {}
ns.Setup = Setup

local f

local function Opt(key)
	return function() return ns.db.options[key] end, function(v) ns.db.options[key] = v end
end

local function Build()
	local top = ns.PlayerLevel() >= 60
	f = T.Panel("MarchingOrdersSetup", UIParent, "window")
	f:SetSize(460, top and 418 or 404)
	T.SetFit(f)
	f:SetPoint("CENTER", 0, 60)
	f:SetFrameStrata("DIALOG")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	tinsert(UISpecialFrames, "MarchingOrdersSetup")
	T.WindowChrome(f, "Welcome to Marching Orders", function() Setup.Finish() end)

	local logo = f:CreateTexture(nil, "ARTWORK")
	logo:SetSize(92, 92)
	logo:SetPoint("TOPLEFT", 18, -40)
	logo:SetTexture("Interface\\AddOns\\MarchingOrders\\Media\\Logo")

	local intro = T.Text(f, "GameFontHighlight")
	intro:SetPoint("TOPLEFT", 126, -46)
	intro:SetPoint("RIGHT", -22, 0)
	intro:SetText((top and "You're 60, so this is about what comes next: what to press in a dungeon and on a raid boss, your talents next to the raid build, what to pack, and where the gold is."
		or "It finds you the fastest way to 60 and points the way, stop by stop. Dungeons, gold, gear and professions are in there too.")
		.. "\n\n|cffbbbbbbYou can change any of this later: click|r |TInterface\\AddOns\\MarchingOrders\\Media\\Button:14:14|t |cffbbbbbbon the minimap.|r")

	f.rows = {}
	local y = top and -164 or -150
	local function Add(row, gap)
		row:SetPoint("TOPLEFT", 22, y)
		y = y - (gap or 26)
		f.rows[#f.rows + 1] = row
	end

	local g, s = Opt("autoQuest")
	Add(T.Toggle(f, "Accept and hand in my loop's quests for me", g, s,
		"Hold Shift when talking to an NPC to do it by hand. Reward choices always wait for you."))
	local sellGet = function() return ns.db.options.sellJunk end
	Add(T.Toggle(f, "Sell junk and repair at vendors", sellGet, function(v)
		ns.db.options.sellJunk, ns.db.options.autoRepair = v, v
	end))
	g, s = Opt("useFlights")
	Add(T.Toggle(f, "Use flight paths when they're faster", g, s))
	g, s = Opt("mapMarkers")
	Add(T.Toggle(f, "Show my next stops on the map", g, s))
	g, s = Opt("fadeInCombat")
	Add(T.Toggle(f, "Fade the quest box a little during fights", g, s))

	if ns.Macros.ForPlayer() then
		local macros = T.Button(f, "Make my class macros", 170, function()
			ns.Macros.Command()
		end, "Adds ready-made macros to your character's macro list.", true)
		macros:SetPoint("TOPLEFT", 26, y - 6)
	end

	local start = T.Button(f, top and "Show me" or "Start", 110, function()
		Setup.Finish()
		-- One Start is enough: your loop is planned while you look at the page, and the arrow goes.
		if not top and ns.QuestLines and not ns.Loop.On() then ns.Loop.Start() end
		if ns.Journal and ns.Journal.Open then ns.Journal.Open(top and "class" or "quests") end
	end, nil, true)
	start:SetPoint("BOTTOMRIGHT", -20, 16)
	f:Hide()
end

function Setup.Show()
	if not f then
		Build()
	end
	for _, row in ipairs(f.rows) do
		row.Update()
	end
	f:Show()
end

function Setup.Finish()
	ns.db.setupDone = true
	if f then
		f:Hide()
	end
	ns.Markers.Refresh()
end

ns:On("MarchingOrders_Ready", function()
	if not ns.db.setupDone and not ns.HelperMode() then
		ns.After(4, Setup.Show)
	end
end)
