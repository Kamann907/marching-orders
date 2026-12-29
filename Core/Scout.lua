-- Marching Orders: the scout
-- . While you travel it looks for things worth a short detour and slides in one card with
-- the arrow a click away: a flight path you don't have, your trainer when spells are waiting, a trainer for a
-- profession rank you can learn (or First Aid and Cooking when you don't have them), and for a hunter a pet
-- worth taming. One card at a time, each thing once a session, never in a fight, in a dungeon or in the air.
local _, ns = ...
local U = ns.Util

local S = {}
ns.Scout = S

local EVERY = 4 -- seconds between looks
local QUIET = 90 -- seconds between two cards
local FLIGHT_YARDS, TRAINER_YARDS, PET_YARDS = 600, 160, 300
local told, lastCard = {}, -1000
local grabbing -- the flight path the arrow points at

local function On()
	return ns.char and ns.db.options.scout ~= false
end

local function Busy()
	if InCombatLockdown and InCombatLockdown() then return true end
	if UnitOnTaxi and UnitOnTaxi("player") then return true end
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return true end
	if IsInInstance and IsInInstance() then return true end
	return false
end

local function Seconds(yards)
	local s = yards / (ns.PlayerLevel() >= 40 and 11 or 7) * 1.2
	return s < 50 and (math.max(1, math.floor(s / 10 + 0.5)) * 10 .. " seconds") or s < 90 and "a minute" or (math.floor(s / 60 + 0.5) .. " minutes")
end

local function Go(t, label, radius)
	return function() ns.Journal.PointAt(t.mapID, t.x, t.y, label, radius) end
end

-- What's worth a detour right now, best first: { key, title, text, icon, fn }.
function S.Look()
	local out = {}
	local function Add(key, title, text, icon, fn, town) if not told[key] and not (town and ns.Loop.HasTown(town)) then out[#out + 1] = { key = key, title = title, text = text, icon = icon, fn = fn } end end
	local horde = UnitFactionGroup("player") == "Horde"
	-- (close by on the map can be up a cliff: count the yards you'd walk)
	local function Walk(t) return ns.Ways.FromHere(t.mapID, t.x, t.y, t.yards) end
	for _, f in ipairs(ns.Flight.MissingNear(FLIGHT_YARDS)) do
		f.yards = Walk(f)
		-- not the flight master you're standing at: you're about to talk to them anyway
		if f.yards > 25 and f.yards <= FLIGHT_YARDS * 1.6 then
			Add("flight:" .. f.name, "Grab this flight path: " .. f.name, string.format("%s is %s away, about %s. Talk to them once and you can fly here from now on. Click for the arrow.",
				f.npc, U.FormatDistance(f.yards), Seconds(f.yards)), "Interface\\Icons\\" .. (horde and "Ability_Mount_Wyvern_01" or "Ability_Mount_Gryphon_01"), function()
				grabbing = f.name
				Go(f, f.npc .. ", flight master", 8)()
			end, "path:" .. f.name)
		end
	end
	if ns.db.options.trainerReminder then
		local class = select(2, UnitClass("player"))
		local due = ns.Helpers.TrainableSplit(ns.PlayerLevel())
		if due and #due > 0 then
			local t = ns.Helpers.NearestTrainer(class)
			if t and t.yards <= TRAINER_YARDS then t.yards = Walk(t) end
			if t and t.yards <= TRAINER_YARDS * 1.6 then
				Add("class", "Your trainer is right here", string.format("%s, %s away: %d new spell%s waiting. Click for the arrow.", t.name, U.FormatDistance(t.yards), #due, #due == 1 and "" or "s"),
					"Interface\\Icons\\INV_Misc_Book_09", Go(t, t.name .. " (your trainer)"), "train:" .. ns.PlayerLevel())
			end
		end
	end
	local G, P = ns.ProfGuide, ns.Professions
	if G and P and ns.db.options.profTips ~= false then
		local pMap, px, py = ns.GetPlayerMapPos()
		local pc, wx, wy = ns.MapToWorld(pMap, px, py)
		local function Near(t)
			local c, x, y = ns.MapToWorld(t.mapID, t.x, t.y)
			return pc and c == pc and U.Distance(wx, wy, x, y) or math.huge
		end
		local have = {}
		for _, p in ipairs(P.List()) do
			have[p.name] = true
			local r = G.NextRank(p)
			if r and r.trainer and p.rank >= r.learnAt and ns.PlayerLevel() >= (r.level or 0) then
				local yards = Near(r.trainer)
				if yards <= TRAINER_YARDS then
					Add("prof:" .. p.name .. r.rank, r.name .. " " .. p.name .. " is right here", string.format("%s, %s away. You're at %d: learn it now or your skill stops at %d. Click for the arrow.",
						r.trainer.npc, U.FormatDistance(yards), p.rank, p.max), "Interface\\Icons\\INV_Misc_Book_11", Go(r.trainer, r.trainer.npc .. " (" .. p.name .. " trainer)"), "rank:" .. p.name .. p.max)
				end
			end
		end
		for _, name in ipairs({ "First Aid", "Cooking" }) do
			local t = not have[name] and ns.PlayerLevel() >= 5 and G.TrainerFor(name, 1)
			local yards = t and Near(t) or math.huge
			if yards <= TRAINER_YARDS then
				Add("learn:" .. name, "Learn " .. name .. " while you're here", string.format("%s, %s away. It doesn't use up a profession slot. Click for the arrow.", t.npc, U.FormatDistance(yards)),
					"Interface\\Icons\\" .. (name == "Cooking" and "INV_Misc_Food_15" or "Spell_Holy_SealOfSacrifice"), Go(t, t.npc .. " (" .. name .. " trainer)"), "learn:" .. name)
			end
		end
		if ns.PetFinder and select(2, UnitClass("player")) == "HUNTER" and pc then
			for _, p in ipairs(ns.PetFinder.Lists().now) do
				for _, s in ipairs(p.spots or {}) do
					local yards = Near({ mapID = p.mapID, x = s[1], y = s[2] })
					if yards <= PET_YARDS then
						Add("pet:" .. p.name, p.name .. " roams right here", string.format("%s, level %d, %s from you. Stable your pet first if you want to keep it. Click for the arrow.", p.family, p.level, U.FormatDistance(yards)),
							"Interface\\Icons\\" .. (p.tiger and "Ability_Mount_JungleTiger" or "Ability_Hunter_BeastTaming"), Go({ mapID = p.mapID, x = s[1], y = s[2] }, p.name, 40))
						break
					end
				end
			end
		end
	end
	return out
end

function S.Tick()
	if not On() or Busy() or GetTime() - lastCard < QUIET then return end
	local best = S.Look()[1]
	if not best then return end
	told[best.key], lastCard = true, GetTime()
	ns.Notify(best.title, best.text, best.icon, nil, best.fn)
	return best
end

-- Talked to the flight master the arrow was for: say so and take the arrow down.
ns:On("TAXIMAP_OPENED", function()
	if not grabbing then return end
	local name = grabbing
	grabbing = nil
	ns.After(0.5, function()
		if ns.Flight.Knows(name) then
			ns.Waypoint.ClearManual()
			ns.Notify("Flight path learned", name .. " is yours. Marching Orders sends you flying when it's faster.", "Interface\\Icons\\Ability_Mount_Gryphon_01")
		end
	end)
end)

function S.Reset() told, lastCard, grabbing = {}, -1000, nil end -- tests

ns:On("MarchingOrders_Ready", function()
	ns.After(8, function() C_Timer.NewTicker(EVERY, ns.Protect(S.Tick)) end)
end)
