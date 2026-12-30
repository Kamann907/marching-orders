-- Cleaning out the quest log (Core/Cleanup.lua, UI/PageCleanup.lua), quests you drop yourself, and a loop from before an update.
-- Run by tests/run.lua, on the real map and quests: CLEAN = { check, ns, G, fire, runTimers }.
local check, ns, G, fire, runTimers = unpack(CLEAN)
local C, L, J, Q = ns.Cleanup, ns.Loop, ns.Journal, ns.Quests
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
Swap(G, "quests", {}) Swap(G, "now", G.now + 9000) Swap(G, "mapID", 1434) Swap(G, "px", 0.27) Swap(G, "py", 0.77) Swap(G, "level", 40)
Swap(MarchingOrdersDB, "options", ns.Util.CopyDefaults({}, MarchingOrdersDB.options))
for _, k in ipairs({ "loop", "loopList", "loopZone", "loopGoal", "loopSkips", "manualWaypoint", "gold", "errors", "guide", "cleaned", "thrown", "deaths", "loopSlack" }) do Swap(MarchingOrdersCharDB, k, nil) end
Swap(MarchingOrdersCharDB, "road60", { level = 40, version = ns.version, legs = { { zone = 1418, from = 40, to = 41, seconds = 9000, quests = 9, xp = 90000 }, { zone = 1434, from = 42, to = 43, seconds = 9000, quests = 9, xp = 90000 },
	{ zone = 1443, from = 47, to = 48, seconds = 9000, quests = 9, xp = 90000 } } })
Swap(_G, "InCombatLockdown", function() return false end)
Q.Reset() L.Reset() C.Forget()

local order = {}
local function Log(id, text, have, need)
	order[#order + 1] = id
	G.quests[id] = { title = Q.Get(id) and Q.Get(id).name or "A stranger's errand", onQuest = true, objectives = { { text = text or "Go there", finished = (have or 0) >= (need or 1), numFulfilled = have or 0, numRequired = need or 1 } } }
end
Log(1035, "Fallen Moonstone") Log(1179) Log(2945) Log(621, "Zanzil's Mixture", 0, 12) Log(605, "Singing Crystal Shard", 4, 10) Log(197, "Talon of Tethis") Log(2398) Log(206, "Mind's Eye") Log(1286, "Private Hendel slain", 1, 1) Log(999999)
local function On() local out = {} for _, id in ipairs(order) do if G.quests[id].onQuest then out[#out + 1] = id end end return out end
Swap(C_QuestLog, "GetNumQuestLogEntries", function() return #On() end)
Swap(C_QuestLog, "GetInfo", function(i) local id = On()[i] return id and { questID = id, title = G.quests[id].title, level = Q.Get(id) and Q.Get(id).level or 0, isHeader = false } or nil end)
local selected, target, dropped = 605, nil, {}
Swap(C_QuestLog, "SetSelectedQuest", function(id) selected = id end)
Swap(C_QuestLog, "GetSelectedQuest", function() return selected end)
Swap(C_QuestLog, "SetAbandonQuest", function() target = selected end)
Swap(C_QuestLog, "GetAbandonQuest", function() return target end)
Swap(C_QuestLog, "GetAbandonQuestItems", function() return target == 621 and { 3917 } or nil end)
Swap(C_QuestLog, "CanAbandonQuest", function(id) return id ~= 1179 or not G.stubborn end)
Swap(C_QuestLog, "AbandonQuest", function() dropped[#dropped + 1] = target G.quests[target].onQuest = false fire("QUEST_REMOVED", target) end)
Swap(ns.Shop, "Name", function(id) return id == 3917 and "Singing Crystal Shard" or "Item " .. id end)
fire("QUEST_LOG_UPDATE") for _ = 1, 4 do runTimers() end

------------------------------------------------------------------------
-- What goes and what stays
------------------------------------------------------------------------
MarchingOrdersCharDB.loopSkips = { [621] = 40, [197] = 40 }
check("clean-up: nothing is known before the first look", C.CanGo() == nil)
C.List()
for _ = 1, 600 do if C.CanGo() then break end runTimers() end
local list = C.List()
local by = {}
for _, e in ipairs(list and list.drop or {}) do by[e.id] = { "drop", e } end
for _, e in ipairs(list and list.keep or {}) do by[e.id] = { "keep", e } end
local function Is(id, what, words) local e = by[id] return e and e[1] == what and (not words or e[2].why:find(words, 1, true) ~= nil), e and (e[1] .. ": " .. e[2].why) end
check("clean-up: every quest in the log is on the page", list and #list.drop + #list.keep == 10 and list.count == 10, list and #list.drop + #list.keep)
check("clean-up: what you skipped goes", Is(621, "drop", "you skipped it"))
check("clean-up: little for a long way goes, with the numbers", Is(1179, "drop", "1,225 XP for about"))
check("clean-up: and Ashenvale from Stranglethorn", Is(1035, "drop", "in Ashenvale") or Is(1035, "drop", "XP for about"))
check("clean-up: a dungeon you've outgrown goes", Is(2945, "drop", "Gnomeregan: you've outgrown it"))
check("clean-up: a dungeon still ahead stays", Is(2398, "keep", "Uldaman, level 41 to 51"))
check("clean-up: a zone on your road stays, with the level you get there", Is(605, "keep", "at 42"))
check("clean-up: a goal stays although it was skipped, and says so", Is(197, "keep", "you skipped it, but Big Game Hunter needs it"))
check("clean-up: too hard for one isn't too hard for ever", Is(206, "keep", "too hard alone"))
check("clean-up: what's done is never on offer", Is(1286, "keep", "hand it in") and by[1286][2].ready and not by[1286][2].on)
check("clean-up: a quest the data doesn't know is up to you", Is(999999, "keep", "up to you"))
check("clean-up: how far you are is on the line", by[605] and by[605][2].progress == "4 of 10" and not by[1035][2].progress)
check("clean-up: what goes with a quest, from the game", by[621] and by[621][2].with[1] == "Singing Crystal Shard" and #by[1035][2].with == 0)
check("clean-up: your own quest stays chosen in the log", selected == 605, selected)
check("clean-up: ready for the Quests page", C.CanGo() == 4, C.CanGo())

-- by hand
C.Tick(1035, false) C.Tick(605, true) C.Tick(1286, true)
local on = {}
for _, e in ipairs(C.Ticked()) do on[e.id] = true end
check("clean-up: your own ticks count, but not on what's done", on[605] and not on[1035] and not on[1286] and on[621])
C.Forget()
check("clean-up: closing the window forgets them", #C.Ticked() == 4)

------------------------------------------------------------------------
-- The page, and dropping them
------------------------------------------------------------------------
local function Button(what)
	for _, c in ipairs(J.Page.cards) do for _, b in ipairs(c.buttons or {}) do if b.label:find(what, 1, true) then return b.fn end end end
end
local function Says(what) for _, c in ipairs(J.Page.cards) do if (c.title or c.header or ""):find(what, 1, true) or (c.body or ""):find(what, 1, true) then return true end end return false end
J.Open("cleanup") J.Render()
check("clean-up: a page of its own", J.Current() == "cleanup" and Says("10 of 40 quests in your log") and Button("Drop 4 quests") ~= nil)
check("clean-up: the window opens on Quests next time, not here", (MarchingOrdersDB.journal or {}).tab ~= "cleanup")
Button("Drop 4 quests")()
check("clean-up: it asks once, with the names", Says("Drop these 4 quests?") and Says("Grime-Encrusted Ring") and #dropped == 0)
Button("No")()
check("clean-up: no means no", #dropped == 0 and Button("Drop 4 quests") ~= nil)
Button("Drop 4 quests")()
G.stubborn = true
Button("Yes, drop them")()
table.sort(dropped)
check("clean-up: yes drops exactly those", table.concat(dropped, ",") == "621,1035,2945", table.concat(dropped, ","))
check("clean-up: except one the game won't let go", G.quests[1179].onQuest)
check("clean-up: and never a neighbour", G.quests[605].onQuest and G.quests[197].onQuest and G.quests[1286].onQuest)
for _ = 1, 6 do runTimers() end
check("clean-up: it says how many", C.result and C.result.n == 3 and not C.result.still)
check("clean-up: they stay out of your loops", L.IsSkipped(1035) and L.IsSkipped(621) and MarchingOrdersCharDB.loopSkips[1035] == C.GONE)
G.level = 45
check("clean-up: five levels later too", L.IsSkipped(1035) and not L.IsSkipped(197))
G.level = 40
MarchingOrdersCharDB.loopSkips[197] = 40
local names = {}
for _, e in ipairs(L.Skipped()) do names[e.name] = e.gone and "gone" or "skipped" end
check("clean-up: the Quests page can tell them apart", names["Fallen Sky Lake"] == "gone" and names["Raptor Mastery"] == "skipped", names["Fallen Sky Lake"])
check("clean-up: a note for the review", #MarchingOrdersCharDB.cleaned == 3 and MarchingOrdersCharDB.cleaned[1]:find("|1035|Fallen Sky Lake|", 1, true))
G.stubborn = nil
C.Forget()

-- the planner doesn't send you to pick it up again
L.Start(true)
for _ = 1, 4000 do if not select(3, L.Plan()) then break end runTimers() end
local again = false
for _, s in ipairs(L.Plan() and L.Plan().stops or {}) do if s.q.id == 1035 or s.q.id == 621 or s.q.id == 2945 then again = true end end
check("clean-up: a new loop leaves them out", L.Plan() and #L.Plan().stops > 0 and not again)
L.Unskip(nil, true)
check("clean-up: brought back when you ask", not L.IsSkipped(1035))

-- one you drop in the game's own log: not for you now. Picked up again: back in.
G.quests[1035] = { title = "Fallen Sky Lake", onQuest = true, objectives = {} }
fire("QUEST_ACCEPTED", 1035) for _ = 1, 3 do runTimers() end
G.quests[1035].onQuest = false
fire("QUEST_REMOVED", 1035) for _ = 1, 3 do runTimers() end
check("dropped by hand: skipped for two levels", L.IsSkipped(1035) and MarchingOrdersCharDB.loopSkips[1035] == 40, MarchingOrdersCharDB.loopSkips and MarchingOrdersCharDB.loopSkips[1035])
G.quests[1035].onQuest = true
fire("QUEST_ACCEPTED", 1035)
check("picked up again: back in", not L.IsSkipped(1035))
G.quests[1035].onQuest = false
-- and one that's handed in isn't dropped
G.quests[1286].onQuest = false G.quests[1286].done = true
fire("QUEST_REMOVED", 1286) fire("QUEST_TURNED_IN", 1286, 2850) for _ = 1, 3 do runTimers() end
check("handed in: not a dropped quest", not (MarchingOrdersCharDB.loopSkips or {})[1286])

------------------------------------------------------------------------
-- What they leave in your bags
------------------------------------------------------------------------
Swap(ns, "QuestItems", "|100:1286/|101:605/|102:1035/|103:/1286|104:605,1286/|105:721/|106:39/|")
G.quests[1035] = { title = "Fallen Sky Lake", onQuest = false, objectives = {} }
MarchingOrdersCharDB.loopSkips = { [1035] = C.GONE }
local bag = {}
local function Put(i, id, name, count, extra) bag[i] = { itemID = id, stackCount = count or 1, iconFileID = 1, hyperlink = "|Hitem:" .. id .. "|h[" .. name .. "]|h", quest = extra or { isQuestItem = true } } end
local hand, gone = nil, {}
Swap(_G, "C_Container", { GetContainerNumSlots = function(b) return b == 0 and 12 or 0 end, GetContainerItemInfo = function(b, i) return b == 0 and bag[i] or nil end, GetContainerItemLink = function(b, i) return b == 0 and bag[i] and bag[i].hyperlink or nil end,
	GetContainerNumFreeSlots = function() return 3 end, GetContainerItemQuestInfo = function(b, i) return bag[i] and bag[i].quest or {} end, PickupContainerItem = function(_, i) hand = i end })
Swap(_G, "GetCursorInfo", function() if hand and bag[hand] then return "item", bag[hand].itemID end end)
Swap(_G, "ClearCursor", function() hand = nil end)
Swap(_G, "DeleteCursorItem", function() if G.stubborn then return end gone[#gone + 1] = bag[hand].itemID bag[hand] = nil hand = nil end)
Put(1, 100, "Hendel's Orders") Put(2, 101, "Singing Crystal Shard", 4) Put(3, 102, "Fallen Moonstone") Put(4, 103, "A Sealed Letter") Put(5, 104, "Shared Sample") Put(6, 105, "Something For Later")
Put(7, 106, "Old Bones") Put(8, 555, "Nobody Knows") Put(9, 100, "Hendel's Orders", 1, { isQuestItem = false }) Put(10, 700, "A Worn Page", 1, { isQuestItem = true, questID = 1286 }) Put(11, 701, "A Fresh Page", 1, { isQuestItem = true, questID = 721 })
Put(12, 100, "Mind's Eye")
local left = {}
for _, e in ipairs(C.Leftovers()) do left[e.name] = e end
check("left over: what a finished quest wanted", left["Hendel's Orders"] and left["Hendel's Orders"].why:find("is done", 1, true) and left["Hendel's Orders"].slot == 1)
check("left over: what a dropped quest wanted", left["Fallen Moonstone"] and left["Fallen Moonstone"].why:find("out of your log", 1, true))
check("left over: a letter for a quest that's done", left["A Sealed Letter"] ~= nil)
check("left over: for a quest far below you", left["Old Bones"] ~= nil)
check("left over: a page that starts a quest you've done", left["A Worn Page"] ~= nil)
check("left over: never what a quest in your log wants", not left["Singing Crystal Shard"] and not left["Shared Sample"])
check("left over: never what a quest you could still pick up wants", not left["Something For Later"] and not left["A Fresh Page"])
check("left over: never what the data doesn't know, or the game doesn't call a quest item", not left["Nobody Knows"] and left["Hendel's Orders"].slot ~= 9)
check("left over: never what your quest log names itself, whatever the data says", not left["Mind's Eye"])

local e = left["Fallen Moonstone"]
check("left over: one press, one item", C.Throw(e) and #gone == 1 and gone[1] == 102 and bag[3] == nil and bag[1] ~= nil)
check("left over: not a second time", not C.Throw(e) and #gone == 1)
bag[1], bag[2] = bag[2], bag[1] -- the bags were sorted meanwhile
check("left over: not what lies there now", not C.Throw(left["Hendel's Orders"]) and #gone == 1 and hand == nil)
bag[1], bag[2] = bag[2], bag[1]
_G.InCombatLockdown = function() return true end
check("left over: not in a fight", not C.Throw(left["Hendel's Orders"]) and #gone == 1)
_G.InCombatLockdown = function() return false end
G.stubborn = true
C.stuck = nil
C.Throw(left["Hendel's Orders"]) for _ = 1, 3 do runTimers() end
check("left over: the game won't: it goes back in the bag, and the page says so", C.stuck and hand == nil and #gone == 1 and bag[1] ~= nil)
G.stubborn, C.stuck = nil, nil
J.Open("cleanup") for _ = 1, 600 do if C.CanGo() then break end runTimers() end J.Render()
check("left over: on the page, with the next one on the button", Says("quest items nobody asks for any more") and Button("Delete A Sealed Letter") ~= nil)
C.Keep(103, true) J.Render()
check("left over: kept when you say so", Button("Delete A Sealed Letter") == nil and Button("Delete ") ~= nil)
C.Keep(103, false)
J.Close()

------------------------------------------------------------------------
-- A list from before an update
------------------------------------------------------------------------
Swap(_G, "C_Container", nil)
L.Reset() Q.Reset()
G.quests[197].onQuest = true
MarchingOrdersCharDB.loopSkips = nil
MarchingOrdersCharDB.loop = { on = true, played = 0, gained = 0 }
local function At(m, x, y) local c, wx, wy = ns.MapToWorld(m, x, y) return { c = c, x = wx, y = wy, m = m, mx = x, my = y } end
local hard, easy = Q.Get(197), Q.Get(605)
local w1, w2 = { q = hard, xp = 3600, fight = 0, opens = 0, stops = {} }, { q = easy, xp = 2750, fight = 0, opens = 0, stops = {} }
L.SetPlan({ zone = 1434, xp = 1, kills = 1, seconds = 600, quests = 2, rate = 1, others = {}, left = {}, zones = {}, works = { w1, w2 }, stops = {
	{ at = At(1434, hard.parts[1].spots[1].x, hard.parts[1].spots[1].y), kind = "do", sec = 60, travel = 60, part = hard.parts[1], q = hard, work = w1 },
	{ at = At(1434, easy.parts[1].spots[1].x, easy.parts[1].spots[1].y), kind = "do", sec = 60, travel = 60, part = easy.parts[1], q = easy, work = w2 } } })
local saved = L.ListOut(L.Plan())
L.Reset()
MarchingOrdersCharDB.loopList = saved
check("update: the same version brings back the same list", L.Restore() and L.Plan().stops[1].q.id == 197, L.Plan() and L.Plan().stops[1].q.id)
L.Reset()
saved.version = "0.0.1"
check("update: after one, what's too dangerous now isn't first again", L.Restore() and L.Plan().stops[1].q.id == 605 and #L.Plan().stops == 1, L.Plan() and L.Plan().stops[1].q.id)

-- small things from the same evening
local been = {}
Swap(_G, "C_MapExplorationInfo", { GetExploredAreaIDsAtPosition = function(m) been[m] = true return { 1 } end })
check("flights: Moonglade's map is never dark, so it doesn't count", not ns.Flight.Been({ 1450, 0.48, 0.67, "Moonglade" }) and ns.Flight.Been({ 1434, 0.27, 0.77, "Booty Bay" }))
Swap(G, "chat", {})
ns.Notify("Marching Orders " .. ns.version, "What's new is on the Today page.")
check("chat: its name once", not table.concat(G.chat, "\n"):find("Marching Orders:|r .-Marching Orders"), table.concat(G.chat, " | "))
ns.Toast.Clear()

-- a quest for a profession you've dropped

do
	local trades = { { name = "Tailoring", rank = 60, max = 75 } }
	Swap(ns.Professions, "List", function() return trades end)
	G.now = G.now + 10
	Log(97921, "Herbalism learned", 0, 1)
	local function Look()
		C.Forget()
		C.List()
		for _ = 1, 600 do if C.CanGo() then break end runTimers() end
		local l = C.List()
		for _, e in ipairs(l and l.drop or {}) do if e.id == 97921 then return "drop", e end end
		for _, e in ipairs(l and l.keep or {}) do if e.id == 97921 then return "keep", e end end
	end
	local what, e = Look()
	check("clean-up: a quest for a profession you've dropped goes, and says which", what == "drop" and e.on and not e.ready and e.why == "needs Herbalism, and you don't have it", tostring(what) .. ": " .. tostring(e and e.why))
	local o = G.quests[97921].objectives[1]
	o.finished, o.numFulfilled = true, 1
	fire("QUEST_LOG_UPDATE")
	what, e = Look()
	check("clean-up: one the game calls done is never ticked, but says why no list has it", what == "keep" and not e.on and e.ready and e.why == "needs Herbalism, and you don't have it", tostring(what) .. ": " .. tostring(e and e.why))
	C.Tick(97921, true)
	local ticked = false
	for _, x in ipairs(C.Ticked()) do if x.id == 97921 then ticked = true end end
	check("clean-up: and can't be ticked by hand either", not ticked)
	trades = { { name = "Herbalism", rank = 40, max = 75 } }
	G.now = G.now + 10
	fire("QUEST_LOG_UPDATE")
	what, e = Look()
	check("clean-up: with the profession it's a quest to hand in", what == "keep" and e.ready and e.why:find("done: hand it in", 1, true) ~= nil, tostring(what) .. ": " .. tostring(e and e.why))
	G.quests[97921].onQuest = false
end

check("clean-up: nothing went wrong on the way", #(MarchingOrdersCharDB.errors or {}) == 0, (MarchingOrdersCharDB.errors or {})[1] and MarchingOrdersCharDB.errors[1].msg)
for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
L.Reset() Q.Reset() C.Forget()
ns:Fire("MarchingOrders_QuestsChanged")
