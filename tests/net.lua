-- v0.70.3: what used to go unseen. The game's "blocked" events in the log, frame scripts that leave nothing behind every frame, and one
-- plain line on a game client in another language. Run by tests/run.lua: NET = { check, ns, G, fire, runTimers }.
local check, ns, G, fire, runTimers = unpack(NET)
local char, db = MarchingOrdersCharDB, MarchingOrdersDB

-- the game stops a call of ours: it's in the log; somebody else's isn't
local before = #(char.errors or {})
fire("ADDON_ACTION_BLOCKED", "SomebodyElse", "boom:SetPoint()")
check("net: another addon's blocked call isn't ours", #(char.errors or {}) == before)
fire("ADDON_ACTION_BLOCKED", ns.name, "boom:SetPoint()")
fire("ADDON_ACTION_FORBIDDEN", ns.name, "boom()")
local blocked, forbidden
for _, e in ipairs(char.errors or {}) do
	if e.msg:find("blocked", 1, true) and e.msg:find("boom:SetPoint()", 1, true) then blocked = true end
	if e.msg:find("forbidden", 1, true) and e.msg:find("boom()", 1, true) then forbidden = true end
end
check("net: a blocked call of ours is in the log", blocked == true)
check("net: and a forbidden one", forbidden == true)

-- every frame: the arguments arrive, an error is caught and logged, and nothing is left for the garbage collector
local got
local steady = ns.Steady(function(a, b, c) got = { a, b, c } return "x", "y" end)
local r1, r2 = steady(1, 2, 3)
check("net: a per-frame script gets its arguments and gives its answers", got[1] == 1 and got[2] == 2 and got[3] == 3 and r1 == "x" and r2 == "y")
local n = 0
local quiet = ns.Steady(function(_, elapsed) n = n + elapsed end)
quiet(nil, 1) -- (warm)
collectgarbage("collect") collectgarbage("stop")
local kb = collectgarbage("count")
for _ = 1, 5000 do quiet(nil, 1) end
local left = (collectgarbage("count") - kb) * 1024
collectgarbage("restart")
check("net: 5,000 frames leave nothing behind", n == 5001 and left < 2048, string.format("%d bytes", left))
local loud = ns.Steady(function() error("boom every frame") end)
loud() loud()
local logged
for _, e in ipairs(char.errors or {}) do if e.msg:find("boom every frame", 1, true) then logged = e end end
check("net: an error in one is logged once and counted", logged ~= nil and logged.count == 2)

-- another language: said once, and not on an English client
local keepLocale, keepTold = _G.GetLocale, db.localeTold
local function Said()
	G.chat = {}
	ns:Fire("MarchingOrders_Ready") for _ = 1, 3 do runTimers() end
	return table.concat(G.chat, "\n"):find("English game", 1, true) ~= nil
end
db.localeTold = nil
_G.GetLocale = function() return "enUS" end
check("net: nothing to say on an English client", not Said())
_G.GetLocale = function() return "deDE" end
check("net: a German client is told once what works", Said() and db.localeTold == "deDE")
check("net: and not again", not Said())
_G.GetLocale, db.localeTold = keepLocale, keepTold
