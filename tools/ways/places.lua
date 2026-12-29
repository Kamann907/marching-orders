-- every place Marching Orders may send you to: map x y rank (1 = flight masters, inns, doors, docks ... 4 = quest spots; 8 = camps and
-- 9 = ore and herbs, which get no point of their own: only which floor they're on)
local side = arg[1]
UnitFactionGroup = function() return side end
local ns = { Util = { }, }
local function Load(p) local f = assert(loadfile(arg[2] .. "/" .. p)) f("Marching Orders", ns) end
for _, p in ipairs({ "Data/FlightMasters.lua", "Data/Flights.lua", "Data/Inns.lua", "Data/Town.lua", "Data/Trainers.lua", "Data/ProfTrainers.lua", "Data/Quests.lua", "Data/QuestsHorde.lua", "Data/GoldSpots.lua", "Data/GatherRuns.lua" }) do Load(p) end
local out = {}
local function P(m, x, y, r) m, x, y = tonumber(m), tonumber(x), tonumber(y) if m and x and y and x > 0 and y > 0 then print(m, x, y, r) end end
for _, m in ipairs(ns.FlightMasters) do P(m[1], m[2], m[3], 1) end
for _, d in ipairs(ns.Doors) do P(d[2], d[3], d[4], 1) end
for _, d in ipairs(ns.Inns) do P(d[1], d[2], d[3], 1) end
for _, k in ipairs({ "Repairers", "Auctions", "Banks", "Shops" }) do for _, d in ipairs(ns[k] or {}) do P(d[1], d[2], d[3], 2) end end
local function Walk(t, r, depth) if type(t) ~= "table" or depth > 5 then return end if type(t[1]) == "number" and type(t[2]) == "number" and type(t[3]) == "number" and t[1] > 1400 and t[2] <= 1 and t[3] <= 1 then P(t[1], t[2], t[3], r) elseif type(t[2]) == "number" and type(t[3]) == "number" and type(t[4]) == "number" and t[2] > 1400 and t[3] <= 1 and t[4] <= 1 then P(t[2], t[3], t[4], r) end for _, v in pairs(t) do Walk(v, r, depth + 1) end end
Walk(ns.Trainers, 3, 0) Walk(ns.ProfTrainers, 3, 0)
for _, list in ipairs({ ns.GoldSpots, ns.SkinCamps }) do for _, c in ipairs(list) do P(c[1], c[2] / 100, c[3] / 100, 8) end end
for _, r in ipairs(ns.GatherRuns) do for x, y in r[7]:gmatch("(%d+),(%d+)") do P(r[1], x / 1000, y / 1000, 9) end end
for id, line in pairs(ns.QuestLines) do for m, x, y in line:gmatch("(%d%d%d%d),(%d+),(%d+)") do P(m, x / 1000, y / 1000, 4) end end
