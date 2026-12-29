-- Marching Orders: the menu behind the minimap button (and the addon list entry). Everything the /mo
-- commands do, in plain words, so nobody has to remember them. Only what fits your class shows.
-- Drawn with the game's own menu (MenuUtil) when the client has it, else with a small panel.
local _, ns = ...
local T = ns.Theme

local Menu = {}
ns.Menu = Menu

local function Run(cmd)
	return function() SlashCmdList.MARCHINGORDERS(cmd) end
end

local function Opt(key, after)
	return {
		get = function() return ns.db.options[key] and true or false end,
		run = function()
			ns.db.options[key] = not ns.db.options[key]
			if after then after(ns.db.options[key]) end
		end,
	}
end

local function Check(text, opt)
	return { kind = "check", text = text, get = opt.get, run = opt.run }
end

local function Button(text, run)
	return { kind = "button", text = text, run = run }
end

-- The menu as data: { kind = "title"|"button"|"check"|"radio"|"divider"|"sub", text, run, get, children }.
function Menu.Items()
	local class = select(2, UnitClass("player"))
	local helper = ns.NoRoute()
	local items = { { kind = "title", text = "Marching Orders" } }
	local function Add(item) items[#items + 1] = item end
	Add(Button("Open the Journal", function() ns.Journal.Open() end))
	if ns.QuestLines and ns.PlayerLevel() < 60 then
		if ns.Loop.On() then
			Add(Button("Stop the quest planner", function() ns.Loop.Stop() end))
		else
			Add(Button("Start the quest planner", function() ns.Loop.Start() ns.Journal.Open("quests") end))
		end
	end
	if ns.GoldSpots then
		if ns.Gold.On() then
			Add(Button(ns.Climb.On() and ("End the " .. ns.Climb.On():lower() .. " run") or "End the gold run", function() ns.Gold.Stop() end))
		else
			Add(Button("Gold run...", function() ns.Journal.Open("gold") end))
		end
	end

	if ns.QuestLines and ns.Cleanup.Count() > 0 then Add(Button("Clean up my quest log", function() ns.Journal.Open("cleanup") end)) end

	Add(Check("Companion bar", {
		get = function() return ns.db.options.bar and true or false end,
		run = function() ns.Bar.SetShown(not ns.db.options.bar) end,
	}))
	if not helper then
		Add(Check("Step box", {
			get = function() return ns.StepBox.IsShown and ns.StepBox.IsShown() or false end,
			run = function() ns.StepBox.Toggle() end,
		}))
	end
	Add({ kind = "divider" })

	local pages = {}
	for _, tab in ipairs(ns.Journal.Tabs()) do
		if tab.key ~= "settings" then pages[#pages + 1] = Button(tab.label, function() ns.Journal.Open(tab.key) end) end
	end
	Add({ kind = "sub", text = "Pages", children = pages })
	Add({ kind = "sub", text = "Check", children = {
		Button("Where my XP comes from", Run("xp")),
		Button("How this level is going", Run("level")),
		Button("Bag space", Run("bags")),
		Button("What my trade goods are worth", Run("worth")),
		Button("Rested XP if I log out here", Run("rest")),
		Button("Dungeons around my level", Run("dungeons")),
		Button("Am I ready for a dungeon?", Run("prep")),
		Button("Flight paths I know", Run("flights")),
	} })

	local arrow = {
		Button("My class trainer", Run("trainer")),
		Button("The nearest inn", Run("inn")),
		Button("The nearest mailbox", Run("mailbox")),
	}
	if class == "HUNTER" then arrow[#arrow + 1] = Button("The nearest stable master", Run("stable")) end
	local book = ns.Professions and ns.Professions.BookTarget()
	if book then arrow[#arrow + 1] = Button("Where to learn " .. book.name, Run("profbook")) end
	local profTrainer = ns.ProfGuide and ns.ProfGuide.ArrowTarget()
	if profTrainer then arrow[#arrow + 1] = Button("My " .. profTrainer.label, Run("proftrainer")) end
	local pet = class == "HUNTER" and ns.PetFinder and ns.PetFinder.Target()
	if pet then arrow[#arrow + 1] = Button(pet.label, Run("petfind")) end
	local beast = class == "HUNTER" and ns.Pet.BeastTarget()
	if beast then arrow[#arrow + 1] = Button(string.format("%s (%s %d for your pet)", beast.beast, beast.ability, beast.rank), Run("petbeast")) end
	arrow[#arrow + 1] = Button("Clear the arrow", Run("way clear"))
	Add({ kind = "sub", text = "Point the arrow to", children = arrow })

	local plans = ns.Talents.Plans()
	if #plans > 1 then
		local current = ns.Talents.Plan()
		local list = {
			{ kind = "radio", text = "Auto: read from my talents" .. (current and not ns.char.spec and (" (" .. current.spec .. ")") or ""),
				get = function() return ns.char.spec == nil end, run = Run("spec auto") },
		}
		for _, p in ipairs(plans) do
			list[#list + 1] = { kind = "radio", text = p.spec, get = function() return ns.char.spec == p.spec end,
				run = Run("spec " .. p.spec:lower()) }
		end
		Add({ kind = "sub", text = "Talent plan", children = list })
	end

	if ns.Macros and ns.Macros[class] then
		Add({ kind = "sub", text = "My macros", children = {
			Button("Put my macros on my bars", Run("macros bars")),
			Button("What my macros do", Run("macros list")),
			Button("Make or update my class macros", Run("macros")),
		} })
	end
	Add({ kind = "divider" })

	local settings = {}
	-- Settings for a list of steps mean nothing without one.
	if not helper then
		settings[#settings + 1] = Check("Smart mode (best next step)", Opt("smart", function() ns:Fire("MarchingOrders_StepChanged") end))
	end
	if ns.Compat.RestedXP() and ns.Route.Steps() then
		settings[#settings + 1] = Check("Step back for RestedXP", Opt("helperMode", function() ns.Compat.ApplyHelperMode(true) end))
	end
	if not helper then
		settings[#settings + 1] = Check("Skip group quests when solo", Opt("skipGroupQuests", function() ns.Route.Evaluate(); ns:Fire("MarchingOrders_StepChanged") end))
	end
	for _, it in ipairs({
		Check("Waypoint arrow", {
			get = function() return ns.db.options.arrow and true or false end,
			run = function() ns.Arrow.SetShown(not ns.db.options.arrow) end,
		}),
		Check("Death sense", Opt("deathSense")),
		Check("Talent point hints", Opt("talentHints")),
		Check("Upkeep checks", Opt("upkeep")),
		Check("Level-up card", Opt("levelCard")),
		Check("Lock windows", Opt("locked")),
		Check("Minimap button", {
			get = function() return not (ns.db.minimap and ns.db.minimap.hide) end,
			run = function() ns.MinimapButton.SetShown(ns.db.minimap and ns.db.minimap.hide) end,
		}),
		{ kind = "divider" },
		Button("All settings...", function() ns.Journal.Open("settings") end),
		Button("Setup guide", Run("setup")),
		Button("Report a problem", function() ns.Export.Report() end),
		{ kind = "divider" },
		Button("Move windows back to default", Run("reset")),
	}) do if it then settings[#settings + 1] = it end end
	Add({ kind = "sub", text = "Settings", children = settings })
	if ns.Tour.Tester() then Add(Button("Take pictures for Claude", function() ns.Tour.Start() end)) end -- (not next to something that undoes your windows)
	-- On the top level only when there is something to see.
	local problems = #(ns.char and ns.char.errors or {})
	if problems > 0 then
		Add(Button(string.format("Report a problem (%d caught)", problems), function() ns.Export.Report() end))
	end
	return items
end

------------------------------------------------------------------------
-- Drawing: the game's menu when there is one
------------------------------------------------------------------------
local function Fill(root, items)
	for _, it in ipairs(items) do
		if it.kind == "title" then
			root:CreateTitle(it.text)
		elseif it.kind == "divider" then
			root:CreateDivider()
		elseif it.kind == "check" then
			root:CreateCheckbox(it.text, it.get, it.run)
		elseif it.kind == "radio" then
			root:CreateRadio(it.text, it.get, it.run)
		elseif it.kind == "sub" then
			Fill(root:CreateButton(it.text), it.children)
		else
			root:CreateButton(it.text, it.run)
		end
	end
end

------------------------------------------------------------------------
-- Fallback: a small Blizzard-style panel, submenus shown as sections
------------------------------------------------------------------------
local panel
local function Flatten(items, out, depth)
	for _, it in ipairs(items) do
		if it.kind == "sub" then
			out[#out + 1] = { kind = "header", text = it.text }
			Flatten(it.children, out, depth + 1)
		elseif it.kind ~= "title" then
			out[#out + 1] = it
		end
	end
	return out
end

local pool = { buttons = {}, headers = {} }
local function Take(list, make)
	list.used = (list.used or 0) + 1
	local w = list[list.used]
	if not w then
		w = make()
		list[list.used] = w
	end
	w:Show()
	return w
end

local function ShowPanel(anchor)
	if not panel then
		panel = T.Panel("MarchingOrdersMenuPanel", UIParent, "window")
		panel:SetFrameStrata("DIALOG")
		panel:SetWidth(240)
		local title = T.Text(panel, "GameFontNormal", T.gold)
		title:SetPoint("TOPLEFT", 12, -10)
		title:SetText("Marching Orders")
		T.CloseButton(panel, function() panel:Hide() end)
		if UISpecialFrames then tinsert(UISpecialFrames, "MarchingOrdersMenuPanel") end -- Escape closes it
	end
	for _, list in pairs(pool) do
		for i = 1, #list do list[i]:Hide() end
		list.used = 0
	end
	local y = -30
	for _, it in ipairs(Flatten(Menu.Items(), {}, 0)) do
		if it.kind == "header" then
			local h = Take(pool.headers, function() return T.Text(panel, "GameFontNormalSmall", T.gold) end)
			h:ClearAllPoints()
			h:SetPoint("TOPLEFT", 12, y - 4)
			h:SetText(it.text)
			y = y - 18
		elseif it.kind == "divider" then
			y = y - 6
		else
			local b = Take(pool.buttons, function() return T.Button(panel, "", 216, nil, nil, true) end)
			local mark = (it.kind == "check" or it.kind == "radio") and (it.get() and "|cff66dd66[x]|r " or "[  ] ") or ""
			if b.label then b.label:SetText(mark .. it.text) elseif b.SetText then b:SetText(mark .. it.text) end
			b:SetScript("OnClick", ns.Protect(function()
				panel:Hide()
				it.run()
			end))
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", 12, y)
			y = y - 22
		end
	end
	panel:SetHeight(-y + 12)
	panel:ClearAllPoints()
	if anchor and anchor ~= UIParent then
		panel:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 0, 0)
	else
		panel:SetPoint("CENTER")
	end
	panel:Show()
	return panel
end
Menu.ShowPanel = ShowPanel

-- Open the menu next to `owner` (the minimap button, or the addon list entry).
-- Which kind opened is saved for the review (does Forever have the game's menu?).
local function Note(kind)
	if ns.db then
		ns.db.menuKind = kind
		ns.db.menuOpens = (ns.db.menuOpens or 0) + 1
	end
	return kind
end

function Menu.Open(owner)
	if MenuUtil and MenuUtil.CreateContextMenu then
		local ok = pcall(MenuUtil.CreateContextMenu, owner or UIParent, function(_, root)
			Fill(root, Menu.Items())
		end)
		if ok then return Note("menu") end
	end
	ShowPanel(owner)
	return Note("panel")
end
