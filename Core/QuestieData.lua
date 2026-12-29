-- Marching Orders: reads Questie's quest database (the QuestieDB addon, global LibQuestieDB) when it's
-- installed. It knows every quest in Forever, including the new ones: who starts and finishes
-- each quest, where those NPCs stand, and which races and classes can take it.
-- Everything here is optional: without QuestieDB these return nil and Marching Orders runs as before.
local _, ns = ...

local QDB = {}
ns.QDB = QDB

local function Lib()
	local L = rawget(_G, "LibQuestieDB")
	if type(L) == "table" and type(L.Quest) == "table" and type(L.Npc) == "table" then
		return L
	end
end

function QDB.Available()
	return Lib() ~= nil
end

local function Read(entity, field, id)
	local f = entity and entity[field]
	if type(f) ~= "function" then
		return nil
	end
	local ok, v = pcall(f, id)
	if ok then
		return v
	end
end

-- Bitwise AND for race and class masks (WoW has bit.band; plain Lua 5.1 doesn't).
local function Band(a, b)
	if bit and bit.band then
		return bit.band(a, b)
	end
	local r, p = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then
			r = r + p
		end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return r
end
QDB.Band = Band

-- Can this character take the quest, by Questie's race and class data?
-- true / false, or nil when Questie has no answer (then the route's own tags decide).
local fitsCache = {}
function QDB.FitsPlayer(questID)
	local L = Lib()
	if not (L and questID) then
		return nil
	end
	local cached = fitsCache[questID]
	if cached ~= nil then
		if cached == "unknown" then return nil end
		return cached
	end
	local fits = true
	local races = Read(L.Quest, "requiredRaces", questID)
	local raceID = select(3, UnitRace("player"))
	local raceBits = L.Enum and L.Enum.raceMaskById and raceID and L.Enum.raceMaskById[raceID]
	if type(races) == "number" and races > 0 and type(raceBits) == "number" and Band(races, raceBits) == 0 then
		fits = false
	end
	local classes = Read(L.Quest, "requiredClasses", questID)
	local classID = select(3, UnitClass("player"))
	if fits and type(classes) == "number" and classes > 0 and type(classID) == "number" then
		if Band(classes, 2 ^ (classID - 1)) == 0 then
			fits = false
		end
	end
	if races == nil and classes == nil and not Read(L.Quest, "name", questID) then
		fitsCache[questID] = "unknown" -- not in Questie's data: no opinion
		return nil
	end
	fitsCache[questID] = fits
	return fits
end

function QDB.ResetCache()
	fitsCache = {}
end

-- Every spawn of an NPC or object, as { mapID, x, y } on the game's maps (0-1 coordinates).
local function Spawns(entity, id, out)
	local list = Read(entity, "spawns", id)
	if type(list) ~= "table" then
		return
	end
	for area, points in pairs(list) do
		local mapID = ns.AreaToMap and ns.AreaToMap[area]
		if mapID and type(points) == "table" then
			for _, p in ipairs(points) do
				local x, y = tonumber(p[1]), tonumber(p[2])
				if x and y and x >= 0 and y >= 0 then
					out[#out + 1] = { mapID = mapID, x = x / 100, y = y / 100, id = id }
				end
			end
		end
	end
end

local function Nearest(points)
	local pm, px, py = ns.GetPlayerMapPos()
	local pc, pwx, pwy
	if px then
		pc, pwx, pwy = ns.MapToWorld(pm, px, py)
	end
	local best, bestYards
	for _, p in ipairs(points) do
		local c, wx, wy = ns.MapToWorld(p.mapID, p.x, p.y)
		local yards = (pc and c == pc) and ns.Util.Distance(pwx, pwy, wx, wy) or nil
		if yards and (not bestYards or yards < bestYards) then
			best, bestYards = p, yards
		end
	end
	if best then
		best.yards = bestYards
		return best
	end
	return points[1]
end

-- Where to hand a quest in: the nearest spawn of the NPC (or object) that finishes it.
-- { mapID, x, y, npc = name, yards } or nil.
function QDB.TurninPoint(questID)
	local L = Lib()
	if not (L and questID) then
		return nil
	end
	local fin = Read(L.Quest, "finishedBy", questID)
	if type(fin) ~= "table" then
		return nil
	end
	local points = {}
	for _, npcID in ipairs(fin[1] or {}) do
		Spawns(L.Npc, npcID, points)
	end
	local objects = #points == 0 and L.Object
	for _, objID in ipairs(objects and fin[2] or {}) do
		Spawns(L.Object, objID, points)
	end
	local p = Nearest(points)
	if not p then
		return nil
	end
	local entity = (fin[1] and #fin[1] > 0) and L.Npc or L.Object
	return { mapID = p.mapID, x = p.x, y = p.y, yards = p.yards, npc = Read(entity, "name", p.id) }
end
