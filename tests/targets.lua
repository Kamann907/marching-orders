-- Target buttons (UI/Tracker.lua, Core/StepMacros.lua), the arrow that holds still (Core/Ways.lua, UI/Arrow.lua) and the way back to your
-- body (Core/Waypoint.lua). Run by tests/run.lua, on the real map and quests: TARGETS = { check, ns, G, fire, runTimers }.
local check, ns, G, fire, runTimers = unpack(TARGETS)
local L, M, Q, T, U = ns.Loop, ns.Macros, ns.Quests, ns.Tracker, ns.Util
local keep = {}
local function Swap(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end

local BOUNDS = dofile("tests/bounds.lua")
Swap(C_Map, "GetWorldPosFromMapPos", function(m, v)
	local b, x, y = BOUNDS[m], v:GetXY()
	if not b then return nil end
	return b[1], CreateVector2D(b[4] + (b[5] - b[4]) * y, b[2] + (b[3] - b[2]) * x)
end)
local who, guid, marked = {}, {}, nil
Swap(_G, "UnitName", function(u) return who[u] or (u == "player" and "Pet Owlet") or nil end)
Swap(_G, "UnitGUID", function(u) return guid[u] end)
Swap(_G, "UnitIsDead", function(u) return u == "target" and who.dead or false end)
Swap(_G, "GetRaidTargetIndex", function() return marked end)
Swap(_G, "IsInRaid", function() return false end)
Swap(_G, "IsInInstance", function() return false end)
local fighting = false
Swap(_G, "InCombatLockdown", function() return fighting end)
Swap(G, "quests", {}) Swap(G, "now", G.now + 9000) Swap(G, "mapID", 1434) Swap(G, "px", 0.449) Swap(G, "py", 0.375) Swap(G, "level", 39)
Swap(MarchingOrdersDB, "options", U.CopyDefaults({}, MarchingOrdersDB.options))
Swap(MarchingOrdersDB, "faces", nil) Swap(MarchingOrdersDB, "markBy", nil) Swap(MarchingOrdersDB, "tracker", nil)
Swap(MarchingOrdersCharDB, "loop", { on = true, played = 0, gained = 0 })
Swap(MarchingOrdersCharDB, "gold", nil) Swap(MarchingOrdersCharDB, "targetLog", nil) Swap(MarchingOrdersCharDB, "manualWaypoint", nil)
MarchingOrdersDB.options.targets, MarchingOrdersDB.options.mark, MarchingOrdersDB.options.fadeInCombat = true, true, true
Q.Reset() L.Reset()
MarchingOrdersCharDB.loop = { on = true, played = 0, gained = 0 }

local function Log(id, list)
	local o = {}
	for i, e in ipairs(list or {}) do o[i] = { text = e[1], finished = e[2] >= e[3], numFulfilled = e[2], numRequired = e[3] } end
	G.quests[id] = { title = Q.Get(id).name, onQuest = true, objectives = o }
end
local function At(m, x, y) local c, wx, wy = ns.MapToWorld(m, x, y) return { c = c, x = wx, y = wy, m = m, mx = x, my = y } end
local function Do(id, i) local q = Q.Get(id) local p = q.parts[i or 1] return { at = At(p.spots[1].m, p.spots[1].x, p.spots[1].y), kind = "do", sec = 200, travel = 60, part = p, q = q, work = { xp = 1, q = q, stops = {} } } end
local function Talk(kind, id) local q = Q.Get(id) local w = kind == "hand" and q.taker or q.giver return { at = At(w.m, w.x, w.y), kind = kind, sec = 9, travel = 60, q = q, work = { xp = 1, q = q, stops = {} } } end
local function Set(stops)
	L.SetPlan({ zone = 1434, rate = 36000, seconds = 7200, total = 21, xp = 1, kills = 1, quests = 3, others = {}, left = {}, works = {}, stops = stops })
	T.Update()
	T.Refresh()
end
local function Shown() local n = 0 for _, c in ipairs(T.Cards()) do if c.entry and c:IsShown() then n = n + 1 end end return n end

-- the data behind it
local fetish = Q.Get(205).parts[1]
check("targets: a quest knows who drops it, with numbers", fetish.mobs and #fetish.mobs >= 2 and fetish.mobs[1][1]:find("^Skullsplitter") and fetish.mobs[1][2] == 780 and fetish.mob == fetish.mobs[1][1], fetish.mob)
check("targets: a kill quest too, by the name it says", Q.Get(192).parts[1].mobs[1][1] == "Shadowmaw Panther" and Q.Get(192).parts[1].mobs[1][2] == 684)
check("targets: somebody to talk to has a number, a board doesn't", Q.Get(205).giver.npc == 739 and Q.Get(200).giver.npc == 469 and Q.Get(200).taker.npc == nil, tostring(Q.Get(200).taker.name))
check("targets: names with quotes are the names in the game", Q.Get(40).giver.name == 'Remy "Two Times"', Q.Get(40).giver.name)
local bad = 0
for id in pairs(ns.QuestLines) do
	local q = Q.Get(id)
	for _, p in ipairs(q.parts) do for _, m in ipairs(p.mobs or {}) do if type(m[2]) ~= "number" or m[1] == "" or m[1]:find("[%[%];#`]") then bad = bad + 1 end end end
	for _, w in ipairs({ q.giver or {}, q.taker or {} }) do if w.name and w.name:find("[#`]") then bad = bad + 1 end end
end
check("targets: every name in the data can be targeted", bad == 0, bad)

-- the list
Log(205, { { "Skullsplitter Fetish: 2/4", 2, 4 } }) Log(196, { { "Jungle Stalker slain: 3/10", 3, 10 } }) Log(188, { { "Paw of Sin'Dall: 1/1", 1, 1 } })
Set({ Do(205), Do(196), Talk("hand", 205) })
local list = M.Targets()
check("targets: the mobs of the stop, as one, with the count", #list == 1 and list[1].label == "Any Skullsplitter" and list[1].have == 2 and list[1].need == 4 and list[1].mark == 8, list[1] and list[1].label)
check("targets: a button for them, in place", Shown() == 1 and _G.MarchingOrdersTarget1.attr.macrotext:find("/targetexact Skullsplitter Mystic\n/targetexact [noexists][dead] Skullsplitter", 1, true) ~= nil, _G.MarchingOrdersTarget1 and _G.MarchingOrdersTarget1.attr.macrotext)
check("targets: a click marks what it found, nobody else", _G.MarchingOrdersTarget1.attr.macrotext:find("/cleartarget [dead]\n/click [exists] MarchingOrdersMark8\n/targetlasttarget [noexists]", 1, true) ~= nil)
check("targets: the mark is put on by the game's own kind of button", _G.MarchingOrdersMark8 and _G.MarchingOrdersMark8.secure and _G.MarchingOrdersMark8.attr.type == "raidtarget" and _G.MarchingOrdersMark8.attr.marker == 8 and _G.MarchingOrdersMark8.attr.action == "set")
local wf
for _, m in ipairs(M.COMMON) do if m.name == "MO Target" then wf = m end end
check("targets: MO Target does the same as the first button", wf.build() == _G.MarchingOrdersTarget1.attr.macrotext, wf.build())

-- as many names as fit into a macro, the most common first
local long = {}
for i = 1, 6 do long[i] = "Somebody With A Very Long Name " .. i end
local text = M.TargetText(long, 8)
check("targets: a macro never gets too long", #text <= 255 and text:find("Name 1", 1, true) and not text:find("Name 6", 1, true) and text:find("MarchingOrdersMark8"), #text)
check("targets: what they have in common", M.Together({ "Ironjaw Basilisk", "Cold Eye Basilisk" }) == "Any Basilisk" and M.Together({ "Venture Co. Miner", "Venture Co. Geologist" }) == "Any Venture Co."
	and M.Together({ "Rat", "Bat" }) == "Rat +1" and M.Together({ "Rat" }) == "Rat")

-- the count follows the quest log, in the box too (it was one behind)
G.quests[205].objectives[1] = { text = "Skullsplitter Fetish: 3/4", finished = false, numFulfilled = 3, numRequired = 4 }
fire("MarchingOrders_QuestsChanged")
check("targets: the count is today's, not yesterday's", _G.MarchingOrdersTarget1.entry.have == 3 and L.Plan().stops[1].left == 1, L.Plan().stops[1].left)

-- people: one button each, whatever number of quests; boards and crates get none
Log(200, {})
G.px, G.py = 0.357, 0.107
Set({ Talk("hand", 188), Talk("get", 193), Talk("hand", 200) })
G.quests[188].objectives[1].finished = true
list = M.Targets()
check("targets: people get a star and a circle", #list == 2 and list[1].npc and list[1].label == "Ajeck Rouack" and list[1].mark == 1 and list[2].label == "Sir S. J. Erlgadin" and list[2].mark == 2, #list .. " " .. tostring(list[1] and list[1].label))
Set({ Talk("hand", 188), Talk("get", 188), Talk("get", 193) })
G.quests[188].onQuest = false
list = M.Targets()
check("targets: two quests, one button", #list == 2 and list[1].note == "2 quests" and #list[1].jobs == 2, list[1] and list[1].note)
G.quests[188].onQuest = true
Set({ Talk("hand", 200) })
check("targets: nobody to target, no button", #M.Targets() == 0 and Shown() == 0, Shown())

-- the skull stays where it is while the list changes around it
Set({ Do(205), Do(196) })
M.Targets()
G.px, G.py = Q.Get(205).parts[1].spots[1].x, Q.Get(205).parts[1].spots[1].y
Log(189, { { "Bloodscalp Ear: 4/19", 4, 19 } })
local before = M.Targets()[1].mark
G.quests[205].objectives[1].finished = true
check("targets: what's done is off the list", (M.Targets()[1] or {}).label ~= "Any Skullsplitter")
G.quests[205].objectives[1].finished = false
check("targets: and back with the same kind of mark", M.Targets()[1].mark == before and before == 8, M.Targets()[1].mark)

-- another quest's mobs close by
local ears = Q.Get(189).parts[1].spots[1]
G.px, G.py = ears.x, ears.y
Set({ Do(188) })
G.quests[188].objectives[1].finished = false
list = M.Targets()
local near
for _, e in ipairs(list) do if e.label == "Any Bloodscalp" then near = e end end
check("targets: another quest's mobs, when you're next to them", near and near.near and near.have == 4 and near.need == 19 and near.mark ~= list[1].mark, #list)

-- in a fight nothing about the buttons themselves changes, only what's written on them
Set({ Do(205), Do(196) })
G.px, G.py = 0.449, 0.375
T.Refresh()
fighting = true
G.quests[205].objectives[1] = { text = "Skullsplitter Fetish: 4/4", finished = true, numFulfilled = 4, numRequired = 4 }
local errors = #(MarchingOrdersCharDB.errors or {})
fire("MarchingOrders_QuestsChanged")
Set({ Talk("get", 193) })
check("targets: a fight blocks nothing and breaks nothing", #(MarchingOrdersCharDB.errors or {}) == errors and Shown() == 1 and _G.MarchingOrdersTarget1.entry.done and _G.MarchingOrdersTarget1.entry.label == "Any Skullsplitter")
fighting = false
fire("PLAYER_REGEN_ENABLED")
runTimers()
check("targets: after it they're the new ones", _G.MarchingOrdersTarget1.entry.label == "Sir S. J. Erlgadin", _G.MarchingOrdersTarget1.entry.label)
MarchingOrdersDB.options.hideInCombat = true
fire("PLAYER_REGEN_DISABLED")
check("targets: the box stays in a fight, a little see-through", T.IsShown() and _G.MarchingOrdersGuide:GetAlpha() < 1, _G.MarchingOrdersGuide:GetAlpha())
MarchingOrdersDB.options.hideInCombat = nil
fire("PLAYER_REGEN_ENABLED")
check("targets: and is solid again after it", _G.MarchingOrdersGuide:GetAlpha() == 1)
runTimers()
check("targets: and back with it", Shown() == 1 and T.IsShown())

-- in sight, targeted, clicked
G.quests[205].objectives[1] = { text = "Skullsplitter Fetish: 2/4", finished = false, numFulfilled = 2, numRequired = 4 }
Set({ Do(205) })
local c = _G.MarchingOrdersTarget1
check("targets: nobody there yet", not c.seen and not c.mine)
who.nameplate3 = "Skullsplitter Witch Doctor"
fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
check("targets: lit when one comes into sight", c.seen)
who.target = "Skullsplitter Mystic"
fire("PLAYER_TARGET_CHANGED")
check("targets: gold when it's your target", c.mine)
marked = 8
c.scripts.PostClick(c, "LeftButton", false)
runTimers()
check("targets: the click is logged for the review", MarchingOrdersCharDB.targetLog and MarchingOrdersCharDB.targetLog[1]:find("|Any Skullsplitter|hit|8|8|click"), MarchingOrdersCharDB.targetLog and MarchingOrdersCharDB.targetLog[1])
who.target, marked = nil, nil
fire("PLAYER_TARGET_CHANGED")
fire("NAME_PLATE_UNIT_REMOVED", "nameplate3")
check("targets: and dark again", not c.seen and not c.mine)
G.timers = {}
c.scripts.PostClick(c, "LeftButton", false)
runTimers()
check("targets: a click that finds nobody says so", c.missed and MarchingOrdersCharDB.targetLog[2]:find("|none|"), MarchingOrdersCharDB.targetLog[2])
runTimers()
check("targets: for a moment", not c.missed)
-- the mark didn't take, twice: the other way of putting it there
who.target = "Skullsplitter Mystic"
for _ = 1, 2 do c.scripts.PostClick(c, "LeftButton", false) runTimers() end
check("targets: a mark that doesn't take gets a second way", MarchingOrdersDB.markBy == "tm" and M.TargetText({ "Rat" }, 8):find("/tm [exists] !8", 1, true) ~= nil, MarchingOrdersDB.markBy)
MarchingOrdersDB.markBy = nil
who.target = nil

-- no marks where they mean something else, and none when you don't want them
IsInInstance = function() return true, "party" end
check("targets: no marks in a dungeon", not M.MarkOn() and not wf.build():find("MarchingOrdersMark"))
IsInInstance = function() return false end
MarchingOrdersDB.options.mark = false
T.Refresh()
check("targets: switched off, a click only targets", not c.attr.macrotext:find("MarchingOrdersMark"))
MarchingOrdersDB.options.mark, MarchingOrdersDB.options.targets = true, false
T.Refresh()
check("targets: no buttons when you don't want any", Shown() == 0)
MarchingOrdersDB.options.targets = true

-- a gold run: everybody in the camp on one button; its face once you've seen one
MarchingOrdersCharDB.gold = { on = true, key = "x", spot = { 1434, 45, 37, 38, 39, 12, "h", "Skullsplitter Warrior, Skullsplitter Hunter", {} }, t = 0, coins = 0, loot = {} }
T.Refresh()
check("targets: a gold run has one for the whole camp", Shown() == 1 and c.entry.label == "Any Skullsplitter" and #c.entry.names == 2 and not c.entry.id, c.entry and c.entry.label)
who.nameplate1, guid.nameplate1 = "Skullsplitter Warrior", "Creature-0-3726-0-12-667-0000123456"
fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
check("targets: and learns what they look like", MarchingOrdersDB.faces and MarchingOrdersDB.faces["Skullsplitter Warrior"] == 667)
MarchingOrdersCharDB.gold = nil

------------------------------------------------------------------------
-- The arrow
------------------------------------------------------------------------
local W = ns.Ways
Swap(_G, "C_EncodingUtil", dofile("tests/inflate.lua"))
W.Forget()
W.Load(0)
-- somebody who runs straight for it, all over Stranglethorn: how often does it change its mind?
local from, to = At(1434, 0.449, 0.375), At(1434, 0.357, 0.107)
local x, y, turns, last, steps = from.x, from.y, 0, nil, 0
local there = false
G.now = G.now + 100
for _ = 1, 900 do
	G.now, steps = G.now + 0.5, steps + 1
	local ax, ay = W.Aim(0, x, y, { mapID = 1434, x = 0.357, y = 0.107 }, to.x, to.y, 1434)
	if not ax then ax, ay = to.x, to.y end
	if last and (math.abs(last[1] - ax) > 0.5 or math.abs(last[2] - ay) > 0.5) then turns = turns + 1 end
	last = { ax, ay }
	local d = math.sqrt((ax - x) ^ 2 + (ay - y) ^ 2)
	if math.sqrt((to.x - x) ^ 2 + (to.y - y) ^ 2) < 14 then there = true break end
	local s = math.min(3.5, d)
	x, y = x + (ax - x) / d * s, y + (ay - y) / d * s
end
check("arrow: from the trolls to the hunters it changes its mind a few times, not at every rock", there and turns <= 9 and steps > 300, turns .. " turns in " .. math.floor(steps / 2) .. " s")
-- standing still it stands still
G.now = G.now + 10
local a1, b1 = W.Aim(0, from.x, from.y, { mapID = 1434, x = 0.357, y = 0.107 }, to.x, to.y, 1434)
local moved = 0
for i = 1, 60 do
	G.now = G.now + 0.5
	local a2, b2 = W.Aim(0, from.x + (i % 5) * 3, from.y - (i % 7) * 2, { mapID = 1434, x = 0.357, y = 0.107 }, to.x, to.y, 1434)
	if a2 ~= a1 or b2 ~= b1 then moved, a1, b1 = moved + 1, a2, b2 end
end
check("arrow: a fight on the way doesn't move it", moved <= 1, moved) -- (once: that turn was right there)

-- on the screen: smooth, and at rest where it's at
local f = _G.MarchingOrdersArrow
ns.Arrow.SetShown(true)
G.px, G.py, G.now = 0.40, 0.30, G.now + 10
G.quests[205].objectives[1] = { text = "Skullsplitter Fetish: 2/4", finished = false, numFulfilled = 2, numRequired = 4 }
Set({ Do(205) })
local facing = 0
Swap(_G, "GetPlayerFacing", function() return facing end)
Swap(_G, "UnitPosition", nil)
f.scripts.OnUpdate(f, 0.2)
local before2 = f.tex.turned
facing = 0.5
f.scripts.OnUpdate(f, 0.01)
check("arrow: it turns with you in the same frame", before2 and math.abs(U.WrapAngle(f.tex.turned - before2) + 0.5) < 0.02, tostring(before2) .. " then " .. tostring(f.tex.turned))
local target = ns.Waypoint.Target()

------------------------------------------------------------------------
-- Where they all stand: the arrow goes to the closest known place, rests among them, and leads on when nothing is left around
------------------------------------------------------------------------
local places = Q.Places(Q.Get(205).parts[1])
check("places: every spot the data knows", #places > 40 and places[1].m == 1434 and places[1].x > 0.3 and places[1].x < 0.6, #places)
local function World(p) local _, wx, wy = ns.MapToWorld(p.mapID or p.m, p.x, p.y) return wx, wy end
local function Known(t) for _, p in ipairs(places) do if math.abs(p.x - t.x) < 1e-6 and math.abs(p.y - t.y) < 1e-6 then return true end end return false end
local function Yards(t) local _, wx, wy = ns.MapToWorld(G.mapID, G.px, G.py) local tx, ty = World(t) return math.sqrt((wx - tx) ^ 2 + (wy - ty) ^ 2) end
local middle = Q.Get(205).parts[1].spots[1]
check("places: from afar it's one of them, closer than the middle", Known(target) and target.rest == false and Yards(target) < Yards(middle), Yards(target))
check("places: the count comes along", target.count == "Skullsplitter Fetish: 2/4", target.count)
-- walk there, straight: it stays the same one all the way
local start, same2 = { target.x, target.y }, true
for i = 1, 40 do
	G.px, G.py, G.now = G.px + (start[1] - G.px) * 0.1, G.py + (start[2] - G.py) * 0.1, G.now + 1
	local t = ns.Waypoint.Target()
	if t.rest then break end
	if t.x ~= start[1] or t.y ~= start[2] then same2 = false end
end
check("places: it holds that one all the way", same2)
target = ns.Waypoint.Target()
f.scripts.OnUpdate(f, 0.2)
check("arrow: among them it hangs still", target.rest and math.abs(f.tex.turned - math.pi) < 1e-6 and f.dist.text == "You're there" and f.label.text == "Skullsplitter Fetish: 2/4", tostring(f.dist.text))
facing = 2
f.scripts.OnUpdate(f, 0.01)
check("arrow: whichever way you look", math.abs(f.tex.turned - math.pi) < 1e-6)
G.now = G.now + 9
target = ns.Waypoint.Target()
check("places: nothing around for a while, and it leads on to the next one", target.rest == false and Known(target) and Yards(target) > 30 and Yards(target) < 250, Yards(target))
local went = { [target.x .. ":" .. target.y] = true }
who.nameplate7 = "Skullsplitter Mystic"
fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
G.now = G.now + 1
check("places: one in sight, and it rests again", ns.Waypoint.Target().rest == true)
fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
-- round the camp: a new place each time, none of them twice
local twice, stops = false, 0
for _ = 1, 8 do
	G.now = G.now + 9
	target = ns.Waypoint.Target()
	if target.rest == false then
		local key = target.x .. ":" .. target.y
		if went[key] and stops > 0 then twice = true end
		went[key], stops = true, stops + 1
		G.px, G.py, G.now = target.x, target.y, G.now + 1
		ns.Waypoint.Target()
	end
end
check("places: round the camp without going back to where you've just been", stops >= 6 and not twice, stops)
G.now = G.now + 1
G.quests[205].objectives[1] = { text = "Skullsplitter Fetish: 3/4", finished = false, numFulfilled = 3, numRequired = 4 }
check("places: another one on the count, and it stays a while", ns.Waypoint.Target().rest == true)
local field = L.Field()
local been = 0
for _, p in ipairs(field.pts) do if p.at then been = been + 1 end end
check("places: the maps get them all", #field.pts == #places and not field.things and been >= stops, #field.pts)
local drawn = pcall(ns.Markers.RefreshSpots)
check("places: and draw them", drawn)

-- things on the ground: from one to the next
local gather
for id in pairs(ns.QuestLines) do
	local q = Q.Get(id)
	if not gather and #q.parts == 1 and q.parts[1].kind == "o" and q.parts[1].work >= 4 and q.parts[1].spots[1] and q.parts[1].spots[1].m == 1434 and #Q.Places(q.parts[1]) >= 8 then gather = id end
end
check("places: things on the ground have them too", gather ~= nil and Q.Get(gather).parts[1].thing ~= nil and Q.Get(gather).parts[1].mobs == nil, gather)
Log(gather, { { "Thing: 0/" .. Q.Get(gather).parts[1].work, 0, Q.Get(gather).parts[1].work } })
Set({ Do(gather) })
local first = ns.Waypoint.Target()
G.px, G.py, G.now = first.x, first.y, G.now + 1
local at = ns.Waypoint.Target()
G.now = G.now + 4
local next_ = ns.Waypoint.Target()
check("places: at one it waits a moment, then on to the next", at.rest and next_.rest == false and (next_.x ~= first.x or next_.y ~= first.y) and L.Field().things, tostring(at.rest))

-- a camp the data has no places for (a gold run's) still has an edge that doesn't flicker
MarchingOrdersCharDB.gold = { on = true, key = "x", spot = { 1434, 45, 37, 38, 39, 12, "h", "Skullsplitter Warrior", {} }, t = 0, coins = 0, loot = {} }
target = ns.Waypoint.Target()
G.px, G.py = target.x + 0.004, target.y
G.now = G.now + 1
f.scripts.OnUpdate(f, 0.2)
check("arrow: in the middle of a camp it hangs still", f.dist.text == "You're there", f.dist.text)
G.px = target.x + 0.0145 -- (92 yards)
G.now = G.now + 1
f.scripts.OnUpdate(f, 0.2)
check("arrow: on its edge it doesn't change its mind", f.dist.text == "You're there", f.dist.text)
G.px, G.now = target.x + 0.03, G.now + 1
f.scripts.OnUpdate(f, 0.2)
check("arrow: outside it points again", f.dist.text ~= "You're there" and f.dist.text:find("yd"), f.dist.text)
MarchingOrdersCharDB.gold = nil
G.quests[205].objectives[1] = { text = "Skullsplitter Fetish: 2/4", finished = false, numFulfilled = 2, numRequired = 4 }
Set({ Do(205) })

------------------------------------------------------------------------
-- You died
------------------------------------------------------------------------
local ghost, dead, body = false, false, nil
Swap(_G, "UnitIsGhost", function() return ghost end)
_G.UnitIsDead = function(u) return u == "player" and dead or false end
Swap(_G, "UnitIsDeadOrGhost", function() return dead or ghost end)
Swap(_G, "C_DeathInfo", { GetCorpseMapPosition = function(m) return body and body[1] == m and CreateVector2D(body[2], body[3]) or nil end })
G.px, G.py = 0.44, 0.36
dead = true
fire("PLAYER_DEAD")
runTimers()
target = ns.Waypoint.Target()
check("body: dead, the arrow says what to do", target.corpse and target.say == "You died" and ns.Waypoint.Compute() == nil)
f.scripts.OnUpdate(f, 0.2)
check("body: on the screen too", f.dist.text == "You died", f.dist.text)
dead, ghost, body = false, true, { 1434, 0.441, 0.362 }
G.px, G.py = 0.38, 0.10
fire("PLAYER_ALIVE")
runTimers()
target = ns.Waypoint.Target()
check("body: released, it leads back to it by itself", target.corpse and target.x == 0.441 and target.label == "Back to your body", target.label)
G.now = G.now + 1
T.Distance()
f.scripts.OnUpdate(f, 0.2)
check("body: with the yards", f.dist.text:find("yd") and T.Frame().sub.text:find("body"), tostring(f.dist.text) .. " / " .. tostring(T.Frame().sub.text))
check("body: a ghost needs no Aspect and no pet", #ns.Deaths.Problems() == 0, table.concat(ns.Deaths.Problems(), ", "))
body = nil
target = ns.Waypoint.Target()
check("body: where it happened, when the game doesn't say", target.corpse and target.x == 0.44 and target.y == 0.36, target.x)
ns.Waypoint.SetManual(1434, 0.27, 0.77, "An inn")
check("body: first of all, also when you asked for an inn", ns.Waypoint.Target().corpse)
ns.Waypoint.ClearManual()
ghost = false
fire("PLAYER_UNGHOST")
runTimers()
target = ns.Waypoint.Target()
check("body: up again, and it's back on your quest", target.loop and not target.corpse, target.label)

do
	local function To(x, y, corpse) local c, wx, wy = ns.MapToWorld(1434, x, y) return { mapID = 1434, x = x, y = y, corpse = corpse }, wx, wy, c end
	local t, tx, ty = To(0.317, 0.4428, true)
	local function Left(x, y)
		local _, wx, wy = ns.MapToWorld(1434, x, y)
		local ax, ay, left = W.Aim(0, wx, wy, t, tx, ty, 1434)
		return left, ax, ay, wx, wy
	end
	W.Load(0)
	G.now = G.now + 100
	local left = Left(0.330, 0.495)
	check("body: around the hill by the arena, and not around half the zone", left and left > 380 and left < 500, left)
	local walk = { { 30.28, 73.25 }, { 30.36, 71.32 }, { 30.29, 70.76 }, { 30.76, 69.88 }, { 30.76, 69.48 }, { 30.66, 68.92 }, { 31.15, 68.32 }, { 31.89, 68.44 }, { 32.22, 68.59 }, { 31.83, 67.69 } }
	G.now = G.now + 100
	local px, py = walk[1][1] / 100, walk[1][2] / 100
	local south, last = 0, nil
	for i = 2, #walk do
		local gx, gy = walk[i][1] / 100, walk[i][2] / 100
		for k = 1, 8 do
			G.now = G.now + 0.5
			local l, ax, _, wx = Left(px + (gx - px) * k / 8, py + (gy - py) * k / 8)
			if ax and ax < wx - 20 then south = south + 1 end
			last = l
		end
		px, py = gx, gy
	end
	check("body: it goes with him through the valley instead of sending him back out", south == 0 and last < 1450, south .. ", " .. tostring(last))
end

do
	local keep = { G.px, G.py }
	G.now, G.px, G.py = G.now + 400, 0.357, 0.107
	Log(213, { { "Tumbled Crystal: 0/8", 0, 8 } })
	Set({ Do(213), Talk("hand", 213) })
	local t = ns.Waypoint.Target()
	check("places: it stays with the camp the plan picked", t.rest == false and t.x > 0.40 and t.y > 0.17, string.format("%.3f %.3f", t.x, t.y))
	G.px, G.py = keep[1], keep[2]
end

------------------------------------------------------------------------
------------------------------------------------------------------------
do
	local savedPurse, savedLevel, savedRep = MarchingOrdersCharDB.purse, G.level, C_Reputation
	G.level = 39
	MarchingOrdersCharDB.purse = { [37] = { t = 9000, e = 40000, s = 60000 }, [38] = { t = 21000, e = 54000, s = 90000 }, [39] = { t = 9500, e = 89000, s = 4000 } }
	local earn, keep = ns.Road.Pace()
	check("gold: the pace is this level's once it's two hours old", math.abs(earn - 89000 / 9500 * 3600) < 1 and math.abs(keep - 85000 / 9500 * 3600) < 1, earn)
	MarchingOrdersCharDB.purse[39] = { t = 1800, e = 30000, s = 0 }
	check("gold: before that the one before it counts too", math.abs(ns.Road.Pace() - 84000 / 22800 * 3600) < 1, (ns.Road.Pace()))
	C_Reputation = { GetFactionDataByID = function() return { reaction = 6 } end }
	local cost = ns.Road.Price(ns.Road.Mount())
	local at = ns.Road.At(40)
	local said = at and at.body or ""
	check("gold: the road says it too", said:find("Apprentice Riding costs 90g", 1, true) ~= nil, said)
	for _, line in ipairs(ns.ProfGuide.GoldLines and ns.ProfGuide.GoldLines({}) or {}) do said = said .. " " .. line end
	check("gold: honored with your people, the mount costs the same on every page", cost == 900000 and not said:find("100g") and said:find("90g"), said)
	MarchingOrdersCharDB.purse, G.level, C_Reputation = savedPurse, savedLevel, savedRep
	local d = { l = 39, m = 1434, x = 0.3, y = 0.4, e6 = { { 339, "melee", "Tethis", 6, 0 }, { 211, "melee", "Tethis", 17, 2 } } }
	check("deaths: the last hit names who did it", ns.Deaths.Killer(d) == "Tethis" and ns.Deaths.Killer({ by = "Murloc", bl = 7, e6 = d.e6 }) == "Murloc" and ns.Deaths.Killer({}) == nil)
end

------------------------------------------------------------------------
-- Flights: only the ones you have, taken for you, with the time left
------------------------------------------------------------------------
do
	local F, keep, tune = ns.Flight, {}, 0
	local function Put(t, k, v) keep[#keep + 1] = { t, k, t[k] } t[k] = v end
	Put(MarchingOrdersCharDB, "taxi", { ["booty bay"] = true, ["everlook"] = true, ["cenarion hold"] = true, ["farholde keep"] = true })
	Put(MarchingOrdersCharDB, "paths", nil) Put(MarchingOrdersCharDB, "pathsTold", nil) Put(MarchingOrdersDB, "flown", nil)
	Put(MarchingOrdersCharDB, "recording", { events = { { k = "F", n = "Darkshire, Duskwood", m = 1434, x = 0.275, y = 0.778, t = 1 } } })
	check("flight: the old list is forgotten, the flights you've taken aren't", F.Knows("Darkshire") and F.Knows("Booty Bay") and not F.Knows("Farholde Keep") and not F.Knows("Everlook") and MarchingOrdersCharDB.taxi == nil, table.concat(F.Names(), ", "))
	-- at Gyll's, with a stop in Duskwood
	local took, shift, up, money = {}, false, false, 500000
	local nodes = { { "Booty Bay, Stranglethorn", "CURRENT" }, { "Darkshire, Duskwood", "REACHABLE" }, { "Stormwind, Elwynn", "REACHABLE" }, { "Farholde Keep, Riverglades", "NONE" }, { "zzOLDRiverglades", "REACHABLE" } }
	Put(_G, "C_TaxiMap", nil)
	Put(_G, "NumTaxiNodes", function() return #nodes end)
	Put(_G, "TaxiNodeName", function(i) return nodes[i] and nodes[i][1] or "INVALID" end)
	Put(_G, "TaxiNodeGetType", function(i) return nodes[i] and nodes[i][2] or "NONE" end)
	Put(_G, "TaxiNodeCost", function() return 220 end)
	Put(_G, "GetMoney", function() return money end)
	Put(_G, "IsShiftKeyDown", function() return shift end)
	Put(_G, "UnitOnTaxi", function() return up end)
	Put(_G, "TakeTaxiNode", function(i) took[#took + 1] = nodes[i][1] ns:Fire("MarchingOrders_Flight", i) end)
	Put(MarchingOrdersDB.options, "autoFly", true) Put(MarchingOrdersDB.options, "useFlights", true)
	local function Later(s) G.now = G.now + s for _ = 1, 3 do runTimers() end end
	G.now, G.mapID, G.px, G.py = G.now + 300, 1434, 0.275, 0.778
	F.ResetWorld()
	local Make, made = L.Make, 0
	Put(L, "Make", function() made = made + 1 end) -- (the first flight map makes a new loop: counted here, this one stays)
	local q
	for _, id in ipairs({ 58, 165, 148, 154, 66 }) do local o = Q.Get(id) if not q and o and o.taker and o.taker.m == 1431 then q = o end end
	G.quests[q.id] = { title = q.name, onQuest = true, objectives = {} }
	Set({ Talk("hand", q.id) })
	local t = ns.Waypoint.Target()
	check("flight: a long way to a place you can fly to", t and t.flight and t.to == "Darkshire", t and t.label)
	ns:Fire("TAXIMAP_OPENED") Later(1)
	check("flight: it's taken for you", #took == 1 and took[1] == "Darkshire, Duskwood", #took .. " " .. tostring(took[1]))
	check("flight: the first map of a continent, and the loop is planned again with what it shows", made == 1, made)
	check("flight: his map shows which ones you have", F.Knows("Stormwind") and not F.Knows("Farholde Keep") and not F.Knows("zzOLDRiverglades"))
	local missing = {} for _, m in ipairs(F.Missing()) do missing[m.name] = true end
	check("flight: and from then on it's sure which ones you don't", missing["Farholde Keep"] and not missing["Stormwind"] and not missing["Everlook"])
	-- up there
	up = true Later(2)
	t = ns.Waypoint.Target()
	local where, left = F.Air()
	check("flight: the arrow says how long it still is", t.air and where == "Darkshire" and left and left > 20 and t.say:find("^Darkshire in %d+:%d%d$") and t.label:find("^Then "), tostring(t.say) .. " / " .. tostring(t.label))
	ns.Arrow.OnUpdate(nil, 1)
	T.Refresh() T.Distance()
	check("flight: the box too", T.Frame().sub.text:find("In the air, %d+:%d%d to Darkshire"), T.Frame().sub.text)
	-- down again: what it took counts from now on
	G.now = G.now + 97
	for _, m in ipairs(ns.FlightMasters) do if m[4] == "Darkshire" then G.mapID, G.px, G.py = m[1], m[2], m[3] end end
	up = false Later(1)
	check("flight: what it really took is kept", F.Air() == nil and F.Seconds("Booty Bay", "Darkshire") >= 97 and F.Seconds("Booty Bay", "Darkshire") <= 100, F.Seconds("Booty Bay", "Darkshire"))
	G.now, G.mapID, G.px, G.py = G.now + 300, 1434, 0.275, 0.778
	ns:Fire("TAXIMAP_CLOSED") ns:Fire("TAXIMAP_OPENED") Later(1)
	up = true Later(2)
	local kept = MarchingOrdersCharDB.air
	check("flight: it's kept for after a reload", kept and kept[3] == "Darkshire" and kept[5] and kept[5] > 0)
	local plan = L.Plan()
	L.Make = Make
	L.Make(nil, "hold")
	check("flight: no plan from the air", L.Plan() == plan and not select(3, L.Plan()))
	L.Make = function() made = made + 1 end
	check("flight: only the first map does that", made == 1, made)
	up = false Later(1) up = true
	MarchingOrdersCharDB.air = { kept[1], kept[2], kept[3], time() - 30, 97 }
	MarchingOrdersDB.flown = nil
	F.Resume()
	where, left = F.Air()
	check("flight: after a reload it knows where it's going", where == "Darkshire" and left and left > 60 and left < 75, tostring(where) .. " " .. tostring(left))
	up = false Later(1)
	check("flight: a flight nobody timed from the start isn't kept", F.Air() == nil and MarchingOrdersDB.flown == nil and MarchingOrdersCharDB.air == nil)
	up = true
	check("flight: in the air without knowing where, the arrow doesn't point", F.Air() == false and ns.Waypoint.Target().say == "In the air")
	up = false
	-- Shift, no money, not that one, or switched off: you do it
	local function Again(what) G.now, G.mapID, G.px, G.py = G.now + 300, 1434, 0.275, 0.778 took = {} ns:Fire("TAXIMAP_CLOSED") what() ns.Waypoint.Target() ns:Fire("TAXIMAP_OPENED") Later(1) return #took end
	check("flight: not with Shift held", Again(function() shift = true end) == 0)
	check("flight: not without the money", Again(function() shift, money = false, 100 end) == 0)
	check("flight: not when it's switched off", Again(function() money = 500000 MarchingOrdersDB.options.autoFly = false end) == 0)
	check("flight: not where it doesn't go from here", Again(function() MarchingOrdersDB.options.autoFly = true nodes[2][2] = "DISTANT" end) == 0)
	check("flight: and again when all of that is fine", Again(function() nodes[2][2] = "REACHABLE" end) == 1)
	do
		local been, cards = { [1431] = true, [1434] = true, [1429] = true }, {}
		Put(_G, "C_MapExplorationInfo", { GetExploredAreaIDsAtPosition = function(m) return been[m] and { 1 } or nil end })
		Put(ns, "Notify", function(title, text) cards[#cards + 1] = title .. ": " .. text end)
		MarchingOrdersCharDB.paths, MarchingOrdersCharDB.pathsTold = {}, nil
		F.Forget()
		check("flight: new here, the paths where you've been count", F.Knows("Darkshire") and F.Knows("Booty Bay") and F.Knows("Stormwind") and not F.Knows("Refuge Pointe") and not F.Sure("Darkshire"))
		check("flight: his own city too, been there or not", F.Knows("Rut'theran Village") and not F.Knows("Ironforge"), tostring(select(2, UnitRace("player"))))
		check("flight: but nothing is said to be missing yet", #F.Missing() == 0 and #F.MissingNear(5000) == 0)
		nodes[2][2], made, took = "NONE", 0, {}
		G.now, G.mapID, G.px, G.py = G.now + 300, 1434, 0.275, 0.778
		ns:Fire("TAXIMAP_CLOSED")
		t = ns.Waypoint.Target()
		check("flight: so the arrow flies there", t and t.flight and t.to == "Darkshire", t and t.label)
		ns:Fire("TAXIMAP_OPENED") Later(1)
		check("flight: his map says no: the loop is made again without it, and you hear why", #took == 0 and not F.Knows("Darkshire") and made == 1 and cards[1] and cards[1]:find("No flight to Darkshire yet", 1, true), made .. " " .. tostring(cards[1]))
		check("flight: what it does show is yours", F.Sure("Stormwind") and F.Sure("Booty Bay"))
		nodes[2][2] = "REACHABLE"
		F.Learn("Darkshire")
	end
	check("flight: a map you closed takes you nowhere", Again(function() ns.After(0, function() ns:Fire("TAXIMAP_CLOSED") end) end) <= 1)

	-- the talk in between
	local picked, options, offers, active = nil, {}, {}, {}
	Put(_G, "C_GossipInfo", { GetOptions = function() return options end, GetAvailableQuests = function() return offers end, GetActiveQuests = function() return active end, SelectOption = function(id) picked = id end,
		SelectAvailableQuest = function() end, SelectActiveQuest = function() end })
	Put(MarchingOrdersDB.options, "skipTalk", true)
	local function Hello(o, a, b) G.now = G.now + 5 picked, options, offers, active = nil, o, a or {}, b or {} ns:Fire("GOSSIP_SHOW") return picked end
	local fly, shop, train, home = { gossipOptionID = 1, icon = 132057, name = "Show me where I can fly." }, { gossipOptionID = 2, icon = 132060, name = "Let me browse your goods." }, { gossipOptionID = 3, icon = 999, name = "I would like to train." }, { gossipOptionID = 4, icon = 132052, name = "Make this inn your home." }
	local chat = { gossipOptionID = 5, icon = 132053, name = "What can I do at an inn?" }
	G.mapID, G.px, G.py = 1434, 0.275, 0.778
	check("talk: a vendor with nothing else to say opens", Hello({ shop }) == 2)
	check("talk: a trainer too, by his words", Hello({ train }) == 3)
	check("talk: never past a quest", Hello({ shop }, { { questID = 1 } }) == nil and Hello({ shop }, {}, { { questID = 1, isComplete = true } }) == nil and Hello({ shop }, {}, { { questID = 1 } }) == 2)
	check("talk: an inn isn't your home by accident", Hello({ home }) == nil and Hello({ home, shop, chat }) == nil)
	check("talk: somebody with a story keeps it", Hello({ chat }) == nil)
	check("talk: at the flight master the flights, whatever else he has", ns.Waypoint.Target().flight and Hello({ chat, fly }) == 1, tostring(picked))
	shift = true
	check("talk: with Shift you talk", Hello({ shop }) == nil)
	shift = false
	MarchingOrdersDB.options.skipTalk = false
	check("talk: off means off", Hello({ shop }) == nil)
	G.quests[q.id] = nil
	for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
	F.ResetWorld() ns.Loop.TravelBetween(1434, 0.3, 0.3, 1434, 0.3, 0.31)
	G.now = G.now + 300
end

------------------------------------------------------------------------
-- The list in the box: back to what you did, ahead to the end of the loop
------------------------------------------------------------------------
do
	local saved = { MarchingOrdersCharDB.loopLog, MarchingOrdersCharDB.loopSkips, MarchingOrdersDB.trackerH, MarchingOrdersDB.trackerFold }
	local now = time()
	MarchingOrdersCharDB.loopLog = { (now - 90000) .. "|hand|339|9|1|0", (now - 900) .. "|get|205|9|60|0", (now - 800) .. "|do|202|279|45|2190", (now - 700) .. "|do|202|265|99|1222", (now - 600) .. "|sell|-2002|85|0|0",
		(now - 500) .. "|hand|188|41|123|462", (now - 400) .. "|skipped|193|145|867|3512" }
	MarchingOrdersCharDB.loopSkips = { [193] = 39 }
	MarchingOrdersDB.trackerH, MarchingOrdersDB.trackerFold = 160, nil
	G.px, G.py = 0.40, 0.30
	Q.Get(196) Log(196, { { "Jungle Stalker slain: 3/10", 3, 10 } }) Log(189, { { "Bloodscalp Ear: 4/19", 4, 19 } }) Log(205, { { "Skullsplitter Fetish: 2/4", 2, 4 } })
	Set({ Do(205), Do(196), Do(189), Talk("hand", 196), Talk("hand", 189), Talk("hand", 205) })
	local did = L.Did()
	check("list: what you did, the latest first, one line a quest", #did == 5 and did[1].text == "Skipped Panther Mastery" and did[1].skipped and did[2].text == "Handed in Tiger Mastery" and did[3].text == "Sold and repaired"
		and did[4].text:find("^Done: ") and did[4].xp == 3412, #did .. ": " .. tostring(did[1] and did[1].text))
	local box = T.Frame()
	local function Rows() return T.Rows() end
	local function Kinds() local o = {} for i, r in ipairs(Rows()) do o[i] = r.entry.kind end return table.concat(o, " ") end
	local function Wheel(way, n) for _ = 1, n or 1 do box.scripts.OnMouseWheel(box, way) end for _ = 1, 90 do box.scripts.OnUpdate(box, 0.05) end end
	T.Refresh()
	local r = Rows()
	check("list: what comes next is on top, with its number and its quest", T.Roll() == 0 and r[1].entry.kind == "stop" and r[1].num.text == "2" and U.StripColors(r[1].text.text) == "Kill 7 Jungle Stalker" and r[1].lines[1].text.text == "Raptor Mastery",
		Kinds() .. " / " .. tostring(r[1] and r[1].text.text))
	check("list: how many there are", U.StripColors(box.strip.text.text):find("^Next   5 stops, about "), box.strip.text.text)
	check("list: hostile names are red, friendly ones green", r[1].text.text:find("|cffff9a86Jungle Stalker|r", 1, true) ~= nil and box.title.text:find("|cff", 1, true) ~= nil)
	check("list: only the rows you can see exist", #r >= 3 and #r <= 7, #r)
	Wheel(1)
	check("list: the wheel rolls back to where you are", Kinds():find("^did did now stop"), Kinds())
	check("list: and there's a way back", box.now:IsShown())
	Wheel(1, 20)
	r = Rows()
	check("list: it ends at the first thing you did", select(2, T.Roll()).cur == 0 and r[1].text.text == "Picked up Troll Witchery" and r[5].text.text == "Skipped Panther Mastery" and r[6].entry.kind == "now", Kinds() .. " / " .. tostring(r[1].text.text))
	check("list: a hand-in shows what it paid", r[4].text.text == "Handed in Tiger Mastery" and r[4].right.text:find("^%+") and r[2].right.text == "", r[4].right.text)
	Wheel(-1, 40)
	local at, roll = T.Roll()
	check("list: and at the last stop", at > 0 and roll.cur == roll.max and Rows()[#Rows()].num.text == "6", at)
	G.now = G.now + 30
	for _ = 1, 90 do box.scripts.OnUpdate(box, 0.05) end
	check("list: left alone it's back at what's next", T.Roll() == 0, T.Roll())
	-- folded, and pulled by its corner
	local tall = box.h or box.height
	box.fold.scripts.OnClick(box.fold)
	check("list: folded there's only the stop you're on", MarchingOrdersDB.trackerFold and not box.view:IsShown() and not box.strip:IsShown())
	box.fold.scripts.OnClick(box.fold)
	check("list: and it's back", not MarchingOrdersDB.trackerFold and box.view:IsShown() and T.Roll() == 0)
	-- a click: that one next, with what has to come before it
	T.Roll(400)
	local want = Rows()[#Rows()]
	check("list: a stop further down has a click", want.fn ~= nil and want.text.text ~= nil, want.text.text)
	want.fn("LeftButton")
	local order = {}
	for i, s in ipairs(L.Plan().stops) do order[i] = s.kind .. s.q.id end
	order = table.concat(order, " ")
	check("list: a hand-in comes first together with the kills it needs", order:find("^do196 hand196 ") or order:find("^do189 hand189 ") or order:find("^do205 hand205 "), order)
	-- a right click: not this one; and back from the list of what you did
	local skip = L.Plan().stops[#L.Plan().stops].q.id
	T.Refresh() T.Roll(400)
	for _, e in ipairs(Rows()) do if e.stop and e.stop.acts[1].q.id == skip then e.fn("RightButton") break end end
	local gone = true
	for _, s in ipairs(L.Plan().stops) do if s.q.id == skip then gone = false end end
	check("list: a right click leaves it out", gone and L.IsSkipped(skip), skip)
	check("list: and it's on the list of what you did, to bring back", L.Did()[1].skipped and L.Did()[1].id == skip, L.Did()[1].text)
	L.Unskip(skip)
	check("list: which works", not L.IsSkipped(skip) and not L.Did()[1].skipped)
	for _ = 1, 60 do runTimers() if not select(3, L.Plan()) then break end end
	MarchingOrdersCharDB.loopLog, MarchingOrdersCharDB.loopSkips, MarchingOrdersDB.trackerH, MarchingOrdersDB.trackerFold = saved[1], saved[2], saved[3], saved[4]
end

-- Under water: more than one breath's worth is left out until you can breathe there
do
	local items = {}
	Swap(G, "quests", {}) Swap(G, "level", 40) Swap(G, "mapID", 1417) Swap(G, "px", 0.32) Swap(G, "py", 0.81)
	Swap(_G, "C_Item", setmetatable({ GetItemCount = function(id) return items[id] or 0 end }, { __index = C_Item }))
	Swap(_G, "C_SpellBook", { IsSpellKnown = function(id) return id == 6603 end })
	local function Planned(have)
		G.quests = { [666] = { title = "Sunken Treasure", onQuest = true, objectives = { { text = have .. "/10 Elven Gem", finished = false, numFulfilled = have, numRequired = 10, type = "object" } } } }
		G.now = G.now + 600
		L.Reset() L.Start(true)
		for _ = 1, 400 do runTimers() if not select(3, L.Plan()) then break end end
		local p, why = L.Plan(), nil
		for _, l in ipairs(p and p.left or {}) do if l.q.id == 666 then why = l.why end end
		for _, st in ipairs(p and p.stops or {}) do if st.q and st.q.id == 666 then return true, L.Describe(st) end end
		return false, why
	end
	check("under water: the data knows how deep", Q.Get(666).parts[1].deep == 46 and Q.Get(662).parts[4].deep == 48 and Q.Get(665).parts[1].deep == nil)
	local on, why = Planned(0)
	check("under water: ten gems on the sea floor aren't in the loop", not on and why == "water", tostring(on) .. " " .. tostring(why))
	on, why = Planned(8)
	check("under water: the last two are, that's one breath", on and why:find("underwater", 1, true), tostring(why))
	items[5996] = 1
	on, why = Planned(0)
	check("under water: with an elixir in your bags it's no longer the water", on or why ~= "water", tostring(why))
end

-- Inns
do
	local farholde
	for _, i in ipairs(ns.Inns) do if i[1] == 2548 and i[4] == "Barracks Master Harlan" then farholde = i end end
	check("inns: Farholde Keep has one, for the Alliance", farholde and farholde[5] == "A" and math.abs(farholde[2] - 0.646) < 0.01, farholde and farholde[5])
	local n = #ns.Inns
	Swap(_G, "C_GossipInfo", { GetOptions = function() return { { name = "Make this inn your home.", icon = 132052 } } end, GetAvailableQuests = function() return {} end, GetActiveQuests = function() return {} end })
	Swap(_G, "UnitName", function() return "Innkeeper Nobody" end)
	Swap(G, "mapID", 1427) Swap(G, "px", 0.42) Swap(G, "py", 0.31)
	fire("GOSSIP_SHOW") fire("GOSSIP_SHOW")
	check("inns: one nobody has written down is learned, once", #ns.Inns == n + 1 and ns.Inns[n + 1][4] == "Innkeeper Nobody" and ns.Inns[n + 1][1] == 1427, #ns.Inns - n)
	table.remove(ns.Inns) MarchingOrdersDB.inns = nil
	-- a home in a town without a flight master is where you stood when you set it
	Swap(_G, "GetBindLocation", function() return "The Hollow Stump" end)
	Swap(MarchingOrdersCharDB, "bindAt", nil)
	check("inns: a home nobody can place isn't one", L.Home() == nil)
	MarchingOrdersCharDB.bindAt = { name = "The Hollow Stump", m = 1427, x = 0.42, y = 0.31 }
	check("inns: where you set it is", L.Home() == "The Hollow Stump")
end

-- Nobody there, time away from the keyboard, and leftovers far away
do
	local p = L.Plan()
	local W = { giver = nil }
	Swap(G, "quests", {}) Swap(G, "level", 30) Swap(G, "mapID", 1431) Swap(G, "px", 0.75) Swap(G, "py", 0.45)
	Swap(_G, "UnitName", function() return "Somebody Else" end)
	G.now = G.now + 600
	L.Reset() L.Start(true)
	for _ = 1, 600 do runTimers() if L.Plan() and not select(3, L.Plan()) then break end end
	p = L.Plan()
	while p and p.stops[1] and p.stops[1].kind ~= "get" do table.remove(p.stops, 1) end
	local s = p and p.stops[1]
	check("absent: there's somebody to look for", s ~= nil)
	if s then
		local id, n = s.q.id, #p.stops
		local all = {}
		for i, o in ipairs(p.stops) do all[i] = o end
		local asked, gone = {}, {}
		Swap(ns, "Notify", function(title, text, _, _, fn, hold)
			local list = title:find("^Can't find") and asked or gone
			list[#list + 1] = { title = title, text = text, fn = fn, hold = hold }
			return true
		end)
		local function Look(ticks) for i = 1, ticks do G.now = G.now + 3 G.px = s.at.mx + (i % 2) * 0.002 L.Absent() end end
		G.mapID, G.px, G.py = s.at.m, s.at.mx, s.at.my
		Look(6)
		check("absent: a look around first", L.Plan().stops[1].q.id == id and #asked == 0)
		for i = 1, 40 do G.now = G.now + 3 G.px = s.at.mx L.Absent() end
		check("absent: standing still isn't looking", L.Plan().stops[1].q.id == id and #asked == 0)
		--

		Look(12)
		check("absent: half a minute of looking asks, and takes nothing off the list", L.Plan().stops[1].q.id == id and not L.IsSkipped(id) and #asked == 1 and #gone == 0
			and asked[1].title == "Can't find " .. s.q.giver.name .. "?" and asked[1].fn ~= nil and (asked[1].hold or 0) >= 15, #asked .. " asked, " .. #gone .. " gone")
		Look(20)
		check("absent: it asks once", #asked == 1 and not L.IsSkipped(id) and L.Plan().stops[1].q.id == id, #asked)
		-- there after all, upstairs: seen, and the looking starts from nothing
		Swap(_G, "UnitName", function(u) return u == "target" and s.q.giver.name or "Somebody Else" end)
		fire("PLAYER_TARGET_CHANGED")
		Swap(_G, "UnitName", function() return "Somebody Else" end)
		asked[1].fn()
		check("absent: found after all: a late click on the question does nothing", not L.IsSkipped(id) and L.Plan().stops[1].q.id == id)
		Look(35)
		check("absent: found after all: nothing goes, and nothing is asked while you stand there", not L.IsSkipped(id) and #gone == 0 and #asked == 1, #asked .. " asked, " .. #gone .. " gone")
		-- nobody there, and no answer: three minutes of looking, then on to the next
		G.now = G.now + 200
		Look(12)
		check("absent: later on it asks again", #asked == 2 and not L.IsSkipped(id), #asked)
		Look(45)
		check("absent: not yet after two and a half minutes", not L.IsSkipped(id) and #gone == 0)
		Look(8)
		check("absent: nobody there for three minutes, on to the next", L.IsSkipped(id) and MarchingOrdersDB.absent[id] ~= nil and #gone == 1 and gone[1].title == s.q.giver.name .. " isn't here", #gone)
		-- nobody there, and a click on the question: on to the next there and then
		L.Unskip(id, true) MarchingOrdersDB.absent = nil
		p.stops = all
		L.SetPlan(p)
		G.now = G.now + 200
		Look(12)
		check("absent: asked again at the next look", #asked == 3 and not L.IsSkipped(id) and L.Plan().stops[1].q.id == id, #asked)
		asked[3].fn()
		check("absent: a click on the question: on to the next", L.IsSkipped(id) and MarchingOrdersDB.absent[id] ~= nil and (not L.Plan().stops[1] or L.Plan().stops[1].q.id ~= id))
		L.Unskip(id, true) MarchingOrdersDB.absent = nil
	end
	local l = { on = true, played = 100, gained = 0, usual = 22000 }
	MarchingOrdersCharDB.loop = l
	local xp = 500
	Swap(_G, "UnitXP", function() return xp end) Swap(_G, "UnitXPMax", function() return 40000 end)
	L.Clock()
	local from = l.played
	for _ = 1, 400 do L.Clock() end
	check("idle: twenty minutes away count for a minute and a half", l.played - from <= 96, l.played - from)
	xp = 600 L.Clock()
	check("idle: and then it goes on", l.gained >= 100, l.gained)
end

-- Elites alone
do
	local class = "HUNTER"
	Swap(G, "quests", {}) Swap(G, "level", 40) Swap(G, "mapID", 1418) Swap(G, "px", 0.38) Swap(G, "py", 0.108)
	Swap(_G, "UnitClass", function() return class, class end)
	local function Why(level)
		G.level, G.quests, G.now = level, { [721] = { done = true }, [722] = { title = "Amulet of Secrets", onQuest = true, objectives = { { text = "0/1 Hammertoe's Amulet", finished = false, numFulfilled = 0, numRequired = 1, type = "item" } } } }, G.now + 600
		local got
		L.Reset() L.Judge(function(t) got = t end)
		for _ = 1, 600 do runTimers() if got then break end end
		return got and got[722] and (got[722].why or "fine")
	end
	check("elites: a pet holds one two levels below you", Why(40) == "fine", Why(40))
	check("elites: not one of your own level", Why(39) == "elite", Why(39))
	class = "WARRIOR"
	check("elites: without a pet it takes four", Why(40) == "elite" and Why(42) == "fine", tostring(Why(40)) .. " " .. tostring(Why(42)))
end

-- Hearthed: the arrow goes on from the inn
do
	local cooling = 0
	Swap(G, "quests", {}) Swap(G, "level", 40) Swap(G, "mapID", 1417) Swap(G, "px", 0.32) Swap(G, "py", 0.81)
	Swap(_G, "UnitClass", function() return "Warrior", "WARRIOR" end) -- (a hunter has elites to do in Arathi at 40, and no reason to go home)
	Swap(_G, "GetBindLocation", function() return "Booty Bay" end)
	Swap(_G, "C_Container", setmetatable({ GetItemCooldown = function() return cooling, cooling > 0 and 3600 or 0 end }, { __index = C_Container }))
	Swap(_G, "C_SpellBook", { IsSpellKnown = function(id) return id == 6603 end })
	G.quests = { [605] = { title = "Singing Blue Shards", onQuest = true, objectives = { { text = "10/10 Singing Crystal Shard", finished = true, numFulfilled = 10, numRequired = 10, type = "item" } } } }
	G.now = G.now + 600
	Swap(MarchingOrdersCharDB, "loopZone", 1434) -- (town by town, Arathi would come first: this is somebody who wants to hand it in now)
	L.Reset() L.Start(true)
	for _ = 1, 400 do runTimers() if not select(3, L.Plan()) then break end end
	local p = L.Plan()
	local n for i, st in ipairs(p and p.stops or {}) do if st.leg and st.leg.kind == "hearth" then n = i break end end
	check("hearth: the loop uses the stone to get to Booty Bay", n ~= nil, p and #p.stops)
	if n then
		while p.stops[1] ~= p.stops[n] and n > 1 do table.remove(p.stops, 1) n = n - 1 end
		p.stops[1].leg = { kind = "hearth", to = "Booty Bay" }
		G.now = G.now + 1
		local t = L.Target()
		check("hearth: the arrow says to use it", t and t.say == "Use your hearthstone", t and (t.say or t.label))
		check("hearth: and keeps saying so until you do", L.Homed() == false)
		G.mapID, G.px, G.py, cooling = 1434, 0.271, 0.773, G.now
		G.now = G.now + 4
		check("hearth: at the inn it's done", L.Homed() == true and p.stops[1].leg == nil)
		G.now = G.now + 1
		t = L.Target()
		check("hearth: and the arrow points again", t and t.say == nil and t.mapID == 1434, t and (t.say or t.label))
	end
end

-- Dangerous places: the real creatures around it decide, and one line a stop says so
do
	local P = ns.Tips
	Swap(G, "quests", {}) Swap(G, "mapID", 1425) Swap(G, "px", 0.10) Swap(G, "py", 0.45) Swap(G, "level", 40)
	Swap(_G, "C_SpellBook", { IsSpellKnown = function(id) return id == 6603 end })
	Swap(MarchingOrdersCharDB, "deaths", {})
	local function Planned(level)
		G.level, G.now = level, G.now + 600
		G.quests = { [2988] = { title = "Witherbark Cages", onQuest = true, objectives = {} } }
		for i, n in ipairs({ "First", "Second", "Third" }) do G.quests[2988].objectives[i] = { text = "0/1 Check " .. n .. " Cage", finished = false, numFulfilled = 0, numRequired = 1, type = "object" } end
		L.Reset() L.Start(true)
		for _ = 1, 400 do runTimers() if not select(3, L.Plan()) then break end end
		local p, why = L.Plan(), nil
		for _, l in ipairs(p and p.left or {}) do if l.q.id == 2988 then why = l.why end end
		for _, st in ipairs(p and p.stops or {}) do if st.q and st.q.id == 2988 and st.kind == "do" and st.part.name:find("Third") then return true, st end end
		return false, why
	end
	local part = Q.Get(2988).parts[3]
	check("danger: the data has who stands around it", part.near == 5 and part.nearLv == 43 and part.lv == nil and Q.Get(197).parts[1].elite and Q.Get(197).parts[1].lv == 43, tostring(part.near))
	local on, why = Planned(40)
	check("danger: not at 40", not on and why == "danger", tostring(on) .. " " .. tostring(why))
	local st
	on, st = Planned(42)
	check("danger: at 42 that's no reason any more", on or st ~= "danger", tostring(st))
	if on then check("danger: the trolls count as time", st.sec > 60, st.sec) end
	local cage = P.For({ acts = { { kind = "do", q = Q.Get(2988), part = part } } })
	check("tips: and it says who's there", cage and cage:find("5 of level 43 around it", 1, true), cage)
	MarchingOrdersCharDB.deaths = { { m = 1425, x = 0.32, y = 0.572, l = 42, t = time() - 600 }, { m = 1425, x = 0.321, y = 0.575, l = 42, t = time() - 300 } }
	on, why = Planned(42)
	check("danger: died there twice: not again at this level", not on and why == "died", tostring(on) .. " " .. tostring(why))
	MarchingOrdersCharDB.deaths = { { m = 1434, x = 0.31, y = 0.43, l = 40, by = "Tethis", t = time() - 300 } }
	G.level = 40
	local q = Q.Get(197)
	local tip = P.For({ acts = { { kind = "do", q = q, part = q.parts[1] } } })
	check("tips: an elite, and that it got you", tip and tip:find("Elite, level 43, it killed you at 40", 1, true), tip)
	q = Q.Get(660)
	check("tips: an escort starts when you accept", (P.For({ acts = { { kind = "get", q = q } } }, true) or ""):find("escort", 1, true))
	q = Q.Get(231) -- from Watcher Ladimore
	check("tips: who walks around", (P.For({ acts = { { kind = "get", q = q } } }) or ""):find("Walks a round of 70 yards", 1, true), P.For({ acts = { { kind = "get", q = q } } }))
	check("tips: nothing to say, nothing said", P.For({ acts = { { kind = "hand", q = Q.Get(665) } } }) == nil and P.For(nil) == nil)
end

-- XP an hour: a loading screen that says 0 for a moment isn't a level
do
	local xp, most = 18000, 90700
	Swap(_G, "UnitXP", function() return xp end) Swap(_G, "UnitXPMax", function() return most end)
	Swap(MarchingOrdersCharDB, "loop", { on = false, played = 0, gained = 0 }) Swap(MarchingOrdersCharDB, "gold", nil)
	L.Clock() MarchingOrdersCharDB.loop.on = true -- (forget what it saw before)
	L.Clock() xp = 18500 L.Clock()
	local before = MarchingOrdersCharDB.loop.gained
	xp = 0 L.Clock() xp = 18500 L.Clock() xp = 18900 L.Clock()
	check("pace: a zero on a loading screen counts for nothing", before == 500 and MarchingOrdersCharDB.loop.gained == 900, MarchingOrdersCharDB.loop.gained)
	xp, most = 0, 0 L.Clock() xp, most = 18900, 90700 L.Clock()
	check("pace: nor does a zero of zero", MarchingOrdersCharDB.loop.gained == 900, MarchingOrdersCharDB.loop.gained)
	xp, most = 300, 95800 L.Clock()
	check("pace: new numbers wait for the new level", MarchingOrdersCharDB.loop.gained == 900, MarchingOrdersCharDB.loop.gained)
	Swap(G, "level", G.level + 1) L.Clock()
	check("pace: a real level does", MarchingOrdersCharDB.loop.gained == 900 + 90700 - 18900 + 300, MarchingOrdersCharDB.loop.gained)
	-- the last hour counts, not the slow evening before it
	MarchingOrdersCharDB.loop = { on = true, played = 18000, gained = 60000, usual = 22000 }
	for _ = 1, 1200 do xp = xp + 37 most = 95800 L.Clock() end
	local now = L.Score(2700)
	check("pace: your last hour, not the evening before", now and now > 43000 and now < 45500, now)
	check("pace: a dozen marks are enough", #MarchingOrdersCharDB.loop.marks <= 14, #MarchingOrdersCharDB.loop.marks)
end

-- Saving up for the first mount: at 40 only armor and what you fight with counts as waiting at the trainer
do
	local H = ns.Helpers
	local names = { [8737] = "Mail", [14324] = "Hunter's Mark", [13159] = "Aspect of the Pack", [15630] = "Distracting Shot", [14310] = "Freezing Trap", [14264] = "Raptor Strike",
		[1510] = "Volley", [19506] = "Trueshot Aura", [1299445] = "Aspect of the Beast", [19882] = "Track Giants", [24500] = "Arcane Resistance", [24444] = "Fire Resistance",
		[24448] = "Frost Resistance", [14919] = "Growl", [24503] = "Nature Resistance", [24506] = "Shadow Resistance" }
	Swap(_G, "UnitClass", function() return "Hunter", "HUNTER", 3 end)
	Swap(_G, "UnitRace", function() return "Night Elf", "NightElf", 4 end)
	Swap(_G, "C_Spell", { GetSpellName = function(id) return names[id] or "Spell" .. id end, DoesSpellExist = function() return true end })
	Swap(_G, "C_SpellBook", { IsSpellKnown = function(id) return names[id] == nil and id ~= 33388 and id ~= 33391 end })
	Swap(G, "level", 40) Swap(G, "money", 440000) Swap(_G, "GetMoney", function() return G.money end)
	Swap(MarchingOrdersCharDB, "rides", nil) Swap(MarchingOrdersCharDB, "skipped", nil)
	local function Names(list) local out = {} for i, id in ipairs(list) do out[i] = names[id] or id end table.sort(out) return table.concat(out, ", ") end
	local main, optional = H.TrainableSplit(40)
	check("mount first: only armor and what you fight with is waiting", Names(main) == "Hunter's Mark, Mail", Names(main))
	check("mount first: the rest is optional for now", #optional == 8, Names(optional))
	local line, n, keepIt = H.WaitLine(40)
	check("mount first: and it says what that keeps", n == 7 and keepIt == 112000 and line:find("7 more can wait until you have your mount", 1, true), line)
	local first, cost = H.TrainFirst(440000)
	check("mount first: what to train, armor first", table.concat(first, ", ") == "Mail, Hunter's Mark" and cost == 32000, table.concat(first, ", ") .. " " .. cost)
	local card = table.concat(ns.LevelUp.Lines(40), "\n")
	check("mount first: the level card says it too", card:find("Trainer: 2 new spells", 1, true) and card:find("7 more can wait", 1, true), card)
	G.money = 1300000
	check("mount first: with gold for both, everything counts", #H.TrainableSplit(40) == 9 and H.WaitLine(40) == nil, Names(H.TrainableSplit(40)))
	G.money = 20000
	check("mount first: still so with next to nothing", #H.TrainableSplit(40) == 2)
	MarchingOrdersCharDB.rides = 40 G.now = G.now + 10
	check("mount first: once you ride, the rest is back", #H.TrainableSplit(40) == 9 and H.WaitLine(40) == nil, Names(H.TrainableSplit(40)))
	MarchingOrdersCharDB.rides = nil G.level = 30
	check("mount first: not before 36", H.Saving() == false)
	G.level = 40
	UnitClass = function() return "Paladin", "PALADIN", 2 end
	G.now = G.now + 10
	check("mount first: not for those who get theirs from a quest", H.Saving() == false)
end

for i = #keep, 1, -1 do keep[i][1][keep[i][2]] = keep[i][3] end
L.Reset() Q.Reset() W.Forget()
T.Update()
