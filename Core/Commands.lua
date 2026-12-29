-- Marching Orders: /mo slash commands and the addon compartment (minimap addon list) entry.
local _, ns = ...
local U = ns.Util

local HELP = {
	"Easiest: click the Marching Orders button on the minimap. Everything below is in its menu.",
	"/mo  -  open or close the window",
	"/mo menu  -  open the Marching Orders menu;  /mo minimap  -  show the minimap button again",
	"/mo way 45.2 60.1 [label]  -  arrow to a point on your current map (/mo way clear)",
	"/mo mark [text]  -  record this spot as a route point",
	"/mo note <text>  -  add a note to the recording",
	"/mo rec  -  pause or resume the recorder",
	"/mo export [min-max]  -  copy the recording out (optional level range, e.g. 1-10)",
	"/mo route list  -  show available routes;  /mo route <number> to load one",
	"/mo route recorded  -  play back your recording as a route  (/mo route clear)",
	"/mo options  -  open the options window",
	"/mo inn  -  arrow to the nearest inn",
	"/mo macros  -  make ready-made class macros for your class",
	"/mo group  -  skip elite group quests while you play solo (off by default)",
	"/mo bar  -  show or hide the companion bar",
	"/mo status  -  where things stand: level, rested, quests ready, trainer, talent point",
	"/mo worth  -  what the trade goods in your bags are worth;  /mo level  -  how this level is going",
	"/mo journal  -  the Marching Orders Journal (also: minimap button, or bind a key under Key Bindings > AddOns)",
	"/mo pets  -  best pets to tame and where (hunters);  /mo petfind  -  arrow to the best one you can tame now",
	"/mo profs  -  profession guide: where to skin, what to craft next, trainers;  /mo proftrainer  -  arrow to it",
	"/mo dungeons  -  dungeons around your level and where they are",
	"/mo quests  -  quest log count and gray quests to drop;  /mo rest  -  rested XP if you log out here",
	"/mo xp  -  where your XP comes from and what's waiting in your quest log;  /mo bags  -  bag space",
	"/mo prep  -  dungeon check: ammo, pet food, bandages, potions, bag space",
	"/mo talent  -  where your next talent point goes;  /mo spec  -  which talent plan to follow",
	"/mo deaths  -  where you've died;  /mo petskills  -  pet ability ranks to tame nearby",
	"/mo helper  -  helper mode on/off (steps back when RestedXP is running)",
	"/mo trainer  -  arrow to your nearest class trainer",
	"/mo setup  -  open the first-time setup again",
	"/mo flights  -  flight paths Marching Orders knows (/mo flights off|on)",
	"/mo errors  -  show problems Marching Orders caught this character",
	"/mo smart  -  smart mode on/off (picks the best next step from where you are)",
	"/mo arrow  -  show or hide the arrow",
	"/mo lock  -  lock or unlock window positions",
	"/mo reset  -  move windows back to default spots",
	"/mo wipe  -  delete this character's recording (asks first)",
}

local function OnOff(v)
	return v and "|cff66dd66on|r" or "|cffdd6666off|r"
end

local wipeArmed = false

local COMMANDS = {}

COMMANDS.help = function()
	ns.Print("v%s commands:", ns.version)
	for _, line in ipairs(HELP) do
		ns.Line(line)
	end
end

COMMANDS.show = function()
	if ns.NoRoute() then ns.Journal.Toggle() else ns.StepBox.Toggle() end
end

COMMANDS.rec = function()
	ns.Recorder.SetActive(not ns.Recorder.IsActive())
	ns.Print("Recorder %s.", OnOff(ns.Recorder.IsActive()))
end

COMMANDS.note = function(rest)
	if rest == "" then
		ns.Print("Usage: /mo note <text>")
		return
	end
	ns.Recorder.Note(rest)
	ns.Print("Note recorded.")
end

COMMANDS.mark = function(rest)
	ns.Recorder.Point(rest ~= "" and rest or nil)
	ns.Print("Point recorded.")
end

COMMANDS.way = function(rest)
	if rest == "clear" then
		ns.Waypoint.ClearManual()
		ns.Print("Waypoint cleared.")
		return
	end
	local x, y, label = U.ParseCoords(rest)
	local mapID = C_Map.GetBestMapForUnit("player")
	if not (x and U.AreNumbers(mapID)) then
		ns.Print("Usage: /mo way 45.2 60.1 [label]")
		return
	end
	ns.Waypoint.SetManual(mapID, x, y, label or string.format("%.1f, %.1f", x * 100, y * 100))
	ns.Print("Waypoint set in %s.", ns.MapName(mapID))
end

COMMANDS.export = function(rest)
	local lo, hi = rest:match("^(%d+)%s*%-%s*(%d+)$")
	ns.Export.Show(tonumber(lo), tonumber(hi))
end

COMMANDS.route = function(rest)
	if rest == "clear" then
		ns.Route.Clear()
		ns.Print("Route cleared.")
	elseif rest == "list" then
		for i, r in ipairs(ns.Route.List()) do
			ns.Print("%d. %s (levels %d-%d, %d steps)", i, r.name, r.minLevel or 1, r.maxLevel or 60, #r.steps)
		end
	elseif tonumber(rest) then
		local r = ns.Route.List()[tonumber(rest)]
		if r then
			ns.Route.Load(r.id)
			ns.Print("Loaded route: %s", r.name)
		else
			ns.Print("No route with that number. Type /mo route list.")
		end
	elseif rest == "recorded" then
		if ns.Route.LoadFromRecording() then
			local _, total = ns.Route.Progress()
			ns.Print("Loaded your recording as a route: %d steps.", total)
		else
			ns.Print("Nothing recorded yet.")
		end
	else
		local name = ns.Route.Name()
		local idx, total = ns.Route.Progress()
		ns.Print(name and string.format("Route: %s (step %d of %d)", name, idx, total) or "No route loaded.")
	end
end

COMMANDS.options = function()
	ns.Options.Toggle()
end
COMMANDS.config, COMMANDS.settings = COMMANDS.options, COMMANDS.options

COMMANDS.session = function(rest)
	if rest == "off" or rest == "stop" then
		ns.Session.StopTimer()
		ns.Print("Session timer off.")
		return
	end
	local minutes = tonumber(rest) or ns.db.options.sessionMinutes or 45
	ns.Session.StartTimer(minutes)
	ns.Print("Session timer: %d minutes. You'll get a heads-up 10 minutes before. (/mo session off to stop)", minutes)
end

COMMANDS.inn = function()
	local inn = ns.Session.NearestInn()
	if not inn then
		ns.Print("No inn found on this continent.")
		return
	end
	ns.Waypoint.SetManual(inn.mapID, inn.x, inn.y, inn.name .. " (inn)", nil, "inn")
	ns.Print("Arrow set to %s in %s, %s away.", inn.name, ns.MapName(inn.mapID), U.FormatDistance(inn.yards))
end

local function Nearest(row, yards, label, kind)
	if not row then
		ns.Print("No %s found on this continent.", kind)
		return
	end
	ns.Waypoint.SetManual(row[1], row[2], row[3], label)
	ns.Print("Arrow set to %s in %s, %s away.", label, ns.MapName(row[1]), U.FormatDistance(yards))
end
COMMANDS.mailbox = function()
	local row, yards = ns.ZoneGuide.Mailbox()
	Nearest(row, yards, "the nearest mailbox", "mailbox")
end
COMMANDS.stable = function()
	local row, yards = ns.ZoneGuide.Stable()
	Nearest(row, yards, row and (row[4] .. " (stable master)"), "stable master")
end

COMMANDS.profbook = function()
	local t = ns.Professions and ns.Professions.BookTarget()
	if not t then
		ns.Print("None of your professions is waiting on a book.")
		return
	end
	ns.Waypoint.SetManual(t.mapID, t.x, t.y, t.npc .. " (" .. t.name .. ")")
	ns.Print("Arrow set to %s in %s: %s for %s.", t.npc, t.place, t.how, t.name)
end

COMMANDS.journal = function(rest)
	ns.Journal.Toggle(rest ~= "" and rest or nil)
end

COMMANDS.profs = function()
	ns.ProfGuide.Report()
end

COMMANDS.proftrainer = function()
	local t = ns.ProfGuide.ArrowTarget()
	if not t then
		ns.Print("No profession trainer to visit right now.")
		return
	end
	ns.Waypoint.SetManual(t.mapID, t.x, t.y, t.npc .. " (" .. t.label .. ")")
	ns.Print("Arrow set to %s in %s, your %s.", t.npc, t.place, t.label)
end

COMMANDS.pets = function()
	ns.PetFinder.Report()
end

COMMANDS.petfind = function()
	local t = ns.PetFinder.Target()
	if not t then
		ns.Print("No pet you can tame now has a known spot.")
		return
	end
	-- Rares wander around their spot: 40 yards counts as there.
	ns.Waypoint.SetManual(t.mapID, t.x, t.y, t.label, 40)
	ns.Print("Arrow set to %s in %s.", t.name, t.zone)
end

COMMANDS.legacy = function()
	ns.Legacy.Report()
end

COMMANDS.petbeast = function()
	local t = ns.Pet.BeastTarget()
	if not t then
		ns.Print("No pet-skill beast with a known spot on this continent.")
		return
	end
	-- Beasts wander their camp: 40 yards counts as there.
	ns.Waypoint.SetManual(t.mapID, t.x, t.y, string.format("%s (%s %d)", t.beast, t.ability, t.rank), 40)
	ns.Print("Arrow set to %s in %s: it teaches %s %d.", t.beast, t.zone, t.ability, t.rank)
end

COMMANDS.quick = function()
	ns.Session.Quick()
end

COMMANDS.macros = function(rest)
	if rest == "bars" then
		ns.Macros.PlaceCommand()
	elseif rest == "list" then
		ns.Macros.Explain()
	else
		ns.Macros.Command()
	end
end
COMMANDS.macro = COMMANDS.macros

COMMANDS.setup = function()
	ns.Setup.Show()
end

COMMANDS.trainer = function(rest)
	local kind = rest ~= "" and rest:upper() or select(2, UnitClass("player"))
	local t = ns.Helpers.NearestTrainer(kind)
	if not t then
		local places = ns.Helpers.TrainerPlaces(kind)
		if places and #places > 0 then
			ns.Print("No %s trainer on this continent. Yours are in %s.", kind:lower(), table.concat(places, " and "))
		else
			ns.Print("No %s trainer found on this continent.", kind:lower())
		end
		return
	end
	ns.Waypoint.SetManual(t.mapID, t.x, t.y, t.name .. " (trainer)", nil, "trainer:" .. kind)
	ns.Print("Arrow set to %s in %s, %s away.", t.name, ns.MapName(t.mapID), U.FormatDistance(t.yards))
end

COMMANDS.plan = function(rest)
	ns.Planner.Report(tonumber(rest))
end

COMMANDS.flights = function(rest)
	if rest == "off" or rest == "on" then
		ns.db.options.useFlights = rest == "on"
		ns.Print("Flight suggestions %s.", OnOff(ns.db.options.useFlights))
		return
	end
	local names = ns.Flight.Names()
	ns.Print("%d flight paths known%s. Flight suggestions %s.", #names,
		#names > 0 and (": " .. table.concat(names, ", ")) or " (open a flight map to teach Marching Orders)",
		OnOff(ns.db.options.useFlights))
end

COMMANDS.errors = function()
	local list = ns.char.errors or {}
	if #list == 0 then
		ns.Print("No problems logged.")
		return
	end
	ns.Print("%d problem%s logged in this version:", #list, #list == 1 and "" or "s")
	for i = math.max(1, #list - 4), #list do
		ns.Line(string.format("%dx  %s", list[i].count, list[i].msg))
	end
end

COMMANDS.smart = function()
	ns.db.options.smart = not ns.db.options.smart
	ns.Print("Smart mode %s.", OnOff(ns.db.options.smart))
	ns:Fire("MarchingOrders_StepChanged")
end

COMMANDS.group = function()
	ns.db.options.skipGroupQuests = not ns.db.options.skipGroupQuests
	ns.Print("Skip elite group quests while solo: %s.", OnOff(ns.db.options.skipGroupQuests))
	ns.Route.Evaluate()
	ns:Fire("MarchingOrders_StepChanged")
end

COMMANDS.helper = function()
	ns.db.options.helperMode = not ns.db.options.helperMode
	ns.Compat.ApplyHelperMode(true)
end

COMMANDS.bar = function()
	ns.Bar.SetShown(not ns.db.options.bar)
	ns.Print("Companion bar %s.", OnOff(ns.db.options.bar))
end

COMMANDS.worth = function()
	local items, total, anyAH = ns.Helpers.TradeGoods()
	if total <= 0 then
		ns.Print("No trade goods in your bags.")
		return
	end
	ns.Print("Trade goods in your bags: %s in all%s.", ns.Helpers.Money(total), anyAH and "" or " (vendor prices: scan the auction house with Auctionator for better ones)")
	for i = 1, math.min(8, #items) do
		local it = items[i]
		ns.Line(string.format("%s x%d  %s%s", it.name, it.count, ns.Helpers.Money(it.total), it.ah and " (AH)" or ""))
	end
end

COMMANDS.level = function()
	ns.Print(ns.Levels.Line())
	if not ns.LevelUp.Show() then ns.Print("Nothing waiting for this level: spells trained, talent spent.") end
end

COMMANDS.dungeons = function()
	local list = ns.Deaths.Dungeons()
	if #list == 0 then
		ns.Print("No dungeons around level %d.", ns.PlayerLevel())
		return
	end
	ns.Print("Dungeons around level %d (levels are approximate):", ns.PlayerLevel())
	for _, d in ipairs(list) do
		ns.Line(string.format("%s  %d-%d  %s%s", d[1], d[2], d[3], d[4], d[6] and "  (new in Forever)" or ""))
	end
end

COMMANDS.quests = function()
	local log = ns.Upkeep.QuestLog()
	ns.Print("Quest log %d/40%s.", log.count, log.elite > 0 and string.format(", %d elite", log.elite) or "")
	if #log.gray == 0 then
		ns.Line("Nothing in it is far below you.")
		return
	end
	ns.Line("Far below you, so they pay half. The first to drop when you need room, unless a later quest needs them:")
	for _, q in ipairs(log.gray) do
		ns.Line(string.format("[%d] %s", q.level, q.title))
	end
end

COMMANDS.rest = function()
	ns.Print(ns.Upkeep.RestLine() or "No rested data.")
	local tent = ns.Upkeep.TentLine()
	if tent then ns.Print(tent) end
end

COMMANDS.xp = function()
	ns.Print(ns.Insight.SourcesLine() or "No XP gained yet this session.")
	local q = ns.Insight.QuestLogLine()
	if q then ns.Print(q) end
end

COMMANDS.bags = function()
	local line, free = ns.Insight.BagLine()
	if line then ns.Print(line) return end
	ns.Print("%d bag slots free.", free or 0)
end

COMMANDS.prep = function()
	local d = ns.Insight.DungeonLine()
	if d then ns.Print(d) end
	ns.Helpers.TellPrep()
end

COMMANDS.menu = function()
	ns.Menu.Open()
end

COMMANDS.minimap = function()
	local show = not ns.MinimapButton.IsShown()
	ns.MinimapButton.SetShown(show)
	if show then ns.Print("Minimap button shown. Drag it around the minimap to move it.") end
end

COMMANDS.talent = function()
	ns.Talents.Tell()
end

COMMANDS.spec = function(rest)
	ns.Talents.SetSpec(rest)
end

COMMANDS.status = function()
	local line = ns.Session.StatusLine()
	ns.Print(line ~= "" and line or "Nothing to report.")
	ns.Print(ns.Levels.Line())
	local zone = ns.Deaths.ZoneLine()
	if zone then ns.Print(zone) end
	local last = ns.Session.LastLine()
	if last then ns.Print(last) end
end

COMMANDS.deaths = function()
	local list = ns.char.deaths or {}
	if #list == 0 then
		ns.Print("No deaths recorded on this character.")
		return
	end
	ns.Print("%d death%s recorded. Latest:", #list, #list == 1 and "" or "s")
	for i = math.max(1, #list - 4), #list do
		local d = list[i]
		ns.Line(string.format("%s  %s", ns.MapName(d.m) or "?", (ns.Deaths.Describe(d):gsub("^You died here", "Died"))))
	end
end

COMMANDS.petskills = function()
	local lines = ns.Bar.PetSkillLines()
	if #lines == 0 then
		ns.Print("Marching Orders knows no beast on this continent that teaches your pet a rank it doesn't have yet.")
		return
	end
	for _, line in ipairs(lines) do ns.Print(line) end
	ns.Print("Tame the beast, fight until it says you learned the rank, then teach it to your pet: Spellbook > General > Beast Training.")
end

COMMANDS.arrow = function()
	ns.Arrow.SetShown(not ns.db.options.arrow)
	ns.Print("Arrow %s.", OnOff(ns.db.options.arrow))
end

COMMANDS.lock = function()
	ns.db.options.locked = not ns.db.options.locked
	ns.Print("Windows %s.", ns.db.options.locked and "locked" or "unlocked")
end

COMMANDS.reset = function()
	ns.StepBox.ResetPosition()
	ns.Arrow.ResetPosition()
	ns.Bar.ResetPosition()
	ns.Journal.ResetPosition()
	ns.Toast.ResetPosition()
	ns.Tracker.ResetPosition()
	ns.Print("Windows moved back to their default spots.")
end

COMMANDS.wipe = function(rest)
	if rest == "confirm" and wipeArmed then
		ns.Recorder.Clear()
		wipeArmed = false
		ns.Print("Recording deleted.")
	else
		wipeArmed = true
		ns.Print("This deletes %d recorded events for this character. Type |cffffffff/mo wipe confirm|r to proceed.", ns.Recorder.Count())
	end
end

-- Anything that answers with more than a line opens in the Journal
-- : a page of its own where there is one, else the same lines as a report page. Settings >
-- Reports in chat puts them back.
local REPORTS = {
	status = { page = "today" }, talent = { page = "talents" }, legacy = { page = "talents" }, profs = { page = "professions" }, deaths = { page = "combat" },
	pets = { page = "pets", class = "HUNTER" }, petskills = { page = "pets", class = "HUNTER" },
	xp = { "Where your XP comes from", "Spell_Holy_SurgeOfLight" }, quests = { page = "cleanup" }, bags = { "Bag space", "INV_Misc_Bag_08" },
	worth = { "What your trade goods are worth", "INV_Misc_Coin_02" }, rest = { "Rested XP", "Spell_Nature_Sleep" }, dungeons = { page = "dungeons" },
	prep = { "Ready for a dungeon?", "INV_Misc_Bandage_08" }, flights = { "Flight paths you know", "Ability_Mount_Gryphon_01" }, errors = { "Problems Marching Orders caught", "INV_Misc_Bomb_05" },
	help = { "Every command", "INV_Misc_Book_09" }, plan = { "What fits in your session", "INV_Misc_PocketWatch_01" },
}

SLASH_MARCHINGORDERS1 = "/mo"
SLASH_MARCHINGORDERS2 = "/marchingorders"
SlashCmdList.MARCHINGORDERS = function(input)
	local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	if cmd == "" then
		cmd = "show"
	end
	local fn = COMMANDS[cmd]
	if not fn then cmd, rest, fn = "help", "", COMMANDS.help end
	local r = REPORTS[cmd]
	if cmd == "macros" and rest == "list" then r, rest = { page = "class" }, "" end
	if r and rest == "" and not ns.db.options.chatReports and (not r.class or r.class == select(2, UnitClass("player"))) then
		if r.page then
			ns.Journal.Open(r.page)
		else
			ns.Journal.Report(r[1], "Interface\\Icons\\" .. r[2], function() fn(rest) end)
		end
		return
	end
	ns.Safe(fn, rest)
end

-- Addon compartment (the addon list button by the minimap).
function MarchingOrders_OnCompartmentClick(_, button)
	ns.Menu.Open()
end

function MarchingOrders_OnCompartmentEnter(_, button)
	GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
	GameTooltip:SetText("Marching Orders")
	GameTooltip:AddLine("Click for the Marching Orders menu.", 1, 1, 1)
	local line = ns.Session.StatusLine()
	if line ~= "" then GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end

	GameTooltip:Show()
end

function MarchingOrders_OnCompartmentLeave()
	GameTooltip:Hide()
end

ns:On("MarchingOrders_Ready", function()
	-- Only on a character's first login: after that the minimap button speaks for itself.
	if not (ns.char and ns.char.levels and next(ns.char.levels)) then
		ns.Print("v%s is on. Click the Marching Orders button on the minimap for everything.", ns.version)
	end
end)
