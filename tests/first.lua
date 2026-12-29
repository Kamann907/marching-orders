-- A new player's first minute: one guide, one Start (UI/Setup.lua, Core/Compat.lua), and macros that keep their buttons when the short
-- name in front of them changes (Core/Macros.lua). Run by tests/run.lua, on the real map: FIRST = { check, ns, G, fire, runTimers }.
local check, ns, G, fire, runTimers = unpack(FIRST)
local L, J, U = ns.Loop, ns.Journal, ns.Util
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
Swap(C_AddOns, "IsAddOnLoaded", function() return false end)
Swap(G, "quests", {}) Swap(G, "now", G.now + 9000) Swap(G, "mapID", 1436) Swap(G, "px", 0.565) Swap(G, "py", 0.475) Swap(G, "level", 12)
Swap(MarchingOrdersDB, "options", U.CopyDefaults({}, MarchingOrdersDB.options))
Swap(MarchingOrdersDB, "setupDone", nil)
Swap(MarchingOrdersDB, "tourVersion", nil) Swap(MarchingOrdersCharDB, "tour", nil) -- nobody who tests it
Swap(MarchingOrdersDB, "stepBox", { shown = true, width = 320, height = 170 })
for _, k in ipairs({ "loop", "loopList", "loopZone", "loopGoal", "loopSkips", "manualWaypoint", "gold", "errors", "guide" }) do Swap(MarchingOrdersCharDB, k, nil) end
Swap(MarchingOrdersCharDB, "route", { index = 1 }) -- no list of steps: none ships
Swap(ns, "Routes", {})
MarchingOrdersDB.options.arrow, MarchingOrdersDB.options.mapPin, MarchingOrdersDB.options.mapMarkers, MarchingOrdersDB.options.autoQuest = true, true, true, true
MarchingOrdersDB.options.helperMode, MarchingOrdersDB.options.sessionAlert = true, true
ns.StepBox.Hide()
ns.Quests.Reset() L.Reset()

-- before Start: nothing on the screen that says something else
check("first: no list of steps, no RestedXP", ns.NoRoute() and not ns.HelperMode())
local cleared, pinned
Swap(C_Map, "HasUserWaypoint", function() return true end)
Swap(C_Map, "ClearUserWaypoint", function() cleared = true end)
Swap(C_Map, "SetUserWaypoint", function() pinned = true end)
G.chat = {}
ns:Fire("MarchingOrders_Ready") runTimers()
check("first: the old box stays closed", not ns.StepBox.IsShown())
check("first: and the arrow has nothing to say yet", not (_G.MarchingOrdersArrow and _G.MarchingOrdersArrow.shown) and ns.Waypoint.Target() == nil)
ns.StepBox.SetShown(true)
check("first: not even when somebody asks for it", not ns.StepBox.IsShown())
ns.Waypoint.UpdateMapPin() -- (one that was still ours from the checks before goes here)
cleared, pinned = nil, nil
ns.Waypoint.UpdateMapPin()
check("first: your own pin on the map is yours", not cleared and not pinned)
check("first: the chat isn't full of plans", not table.concat(G.chat, "\n"):find("plan", 1, true), table.concat(G.chat, " | "))
local function Has(items, what) for _, it in ipairs(items) do if (it.text or ""):find(what, 1, true) or it.children and Has(it.children, what) then return true end end return false end
local menu = ns.Menu.Items()
check("first: the menu has no settings for a list of steps", not Has(menu, "Step box") and not Has(menu, "Smart mode") and not Has(menu, "Skip group quests") and not Has(menu, "Step back") and Has(menu, "Start the quest planner"))

-- the welcome window: one press, and the loop runs
local made, T = {}, ns.Theme
Swap(T, "Button", (function(real) return function(p, label, w, fn, ...) made[label] = fn return real(p, label, w, fn, ...) end end)(T.Button))
Swap(ns, "Setup", nil)
assert(loadfile("UI/Setup.lua"))("Marching Orders", ns)
ns.Setup.Show()
check("first: the welcome window has one Start", made.Start ~= nil and _G.MarchingOrdersSetup ~= nil)
made.Start()
check("first: Start starts", L.On() and MarchingOrdersDB.setupDone == true and J.IsShown() and J.Current() == "quests")
for _ = 1, 4000 do if not select(3, L.Plan()) then break end runTimers() end
local p = L.Plan()
check("first: with a loop in walking order", p and #p.stops > 5, p and #p.stops .. " stops in " .. tostring(p.zone))
local t = ns.Waypoint.Target()
check("first: the arrow points at its first stop", t and t.mapID == p.stops[1].at.m, t and t.label)
check("first: and still no second guide", not ns.StepBox.IsShown())
menu = ns.Menu.Items()
check("first: the menu can stop it", Has(menu, "Stop the quest planner"))
made.Start = nil
ns.Setup.Show()
-- stopped, walked off, started again: no running after the loop from over there while the new one is made
L.Stop(true) runTimers()
do
	local was = L.Plan()
	G.mapID, G.px, G.py = 1429, 0.42, 0.65
	was.at = time()
	L.Start()
	check("first: a loop made somewhere else isn't used again", L.Plan() ~= was) -- (nil while the new one is made: here it's done at once)
	for _ = 1, 4000 do if not select(3, L.Plan()) then break end runTimers() end
	check("first: a new one from here is", L.Plan() and L.Plan() ~= was and L.Plan().here.x ~= was.here.x)
	-- and one from right here, a minute old, is
	was = L.Plan()
	L.Stop(true) runTimers()
	L.Start()
	check("first: the one you're looking at starts as it is", L.Plan() == was and not select(3, L.Plan()))
	-- but not when you took a quest meanwhile
	L.Stop(true) runTimers()
	G.quests[12] = { title = "The People's Militia", onQuest = true, objectives = { { text = "0/15", finished = false, numFulfilled = 0, numRequired = 15 } } }
	L.Start()
	check("first: your log changed, so the loop is made again", L.Plan() ~= was)
	for _ = 1, 4000 do if not select(3, L.Plan()) then break end runTimers() end
	G.quests = {}
end
L.Stop(true) runTimers()
check("first: stopped, the box and the arrow go", not ns.StepBox.IsShown() and ns.Waypoint.Target() == nil)
J.Close()
if _G.MarchingOrdersSetup then _G.MarchingOrdersSetup:Hide() end

-- somebody who loads a list of steps gets its box, and it goes with the list
ns.Route.Load({ id = "mine", name = "My own", steps = { { type = "goto", text = "Go here", mapID = 1436, x = 0.5, y = 0.5 }, { type = "goto", text = "Then here", mapID = 1436, x = 0.6, y = 0.5 } } })
check("first: a list you load yourself shows", not ns.NoRoute() and ns.StepBox.IsShown() and ns.Waypoint.Target() ~= nil)
check("first: with its settings", Has(ns.Menu.Items(), "Smart mode") and Has(ns.Menu.Items(), "Step box"))
ns.Route.Clear()
check("first: and goes when you clear it", ns.NoRoute() and not ns.StepBox.IsShown() and ns.Waypoint.Target() == nil)

-- macros: the ones from before the new name are renamed in place
do
	local list = ns.Macros.ForPlayer()
	local names2, body = {}, {}
	local real = list[1].name
	local rest = real:match("^%u+ (.+)$")
	local old = "W" .. "F " .. rest
	Swap(_G, "GetNumMacros", function() return 0, #names2 end)
	Swap(_G, "GetMacroIndexByName", function(n) for i, v in ipairs(names2) do if v == n then return i end end return 0 end)
	Swap(_G, "GetMacroInfo", function(i) return names2[i], 134400, body[i] end)
	Swap(_G, "CreateMacro", function(n, _, b) names2[#names2 + 1] = n body[#names2] = b return #names2 end)
	Swap(_G, "EditMacro", function(i, n, _, b) names2[i], body[i] = n, b return i end)
	-- the same macros under another short name, as in a build that goes by one
	for _, m in ipairs(list) do Swap(m, "name", "ZZ " .. m.name:match("^%u+ (.+)$")) end
	names2[1], body[1] = old, "/say mine"
	names2[2], body[2] = "Mine", "/dance"
	Swap(MarchingOrdersCharDB, "macros", nil)
	check("macros: the ones under the old short name count as yours", ns.Macros.HasMacros())
	ns.Macros.Install(true)
	check("macros: renamed in the same place, so the button on your bar works on", names2[1] == "ZZ " .. rest and body[1] ~= "/say mine", tostring(names2[1]))
	local twice = 0
	for _, n in ipairs(names2) do if n:find(rest .. "$") then twice = twice + 1 end end
	check("macros: not made a second time", twice == 1, twice)
	check("macros: your own are left alone", names2[2] == "Mine" and body[2] == "/dance")
end

-- a 1080p screen at its usual scale: smaller windows, and the sliders still count
do
	local T = ns.Theme
	local h = 1200
	Swap(UIParent, "GetHeight", function() return h end)
	check("first: on a tall screen everything as it was drawn", T.Fit() == 1)
	h = 768
	check("first: on a 1080p screen smaller", T.Fit() == 0.8)
	h = 900
	check("first: in between, in between", T.Fit() > 0.9 and T.Fit() < 0.95)
	local set
	h = 768
	MarchingOrdersDB.options.scale = 1.25
	T.SetFit({ SetScale = function(_, s) set = s end }, "scale")
	check("first: your slider goes on top", math.abs(set - 1) < 1e-9, set)
end

check("first: nothing went wrong on the way", #(MarchingOrdersCharDB.errors or {}) == 0, (MarchingOrdersCharDB.errors or {})[1] and MarchingOrdersCharDB.errors[1].msg)
for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
L.Reset() ns.Quests.Reset()
ns:Fire("MarchingOrders_QuestsChanged")
