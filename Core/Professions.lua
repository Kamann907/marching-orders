-- On Forever the ranks are Apprentice 75, Journeyman 150, Expert 225, Artisan 300.
local _, ns = ...
local U = ns.Util
local P = {}
ns.Professions = P

local KNOWN = {
	Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Herbalism = true,
	Leatherworking = true, Mining = true, Skinning = true, Tailoring = true, Jewelcrafting = true,
	Cooking = true, Fishing = true, ["First Aid"] = true,
}
local GATHERING = { Herbalism = true, Mining = true, Skinning = true, Fishing = true }
-- The cap you're at -> the next rank: name, character level for crafting, for gathering.
local NEXT = {
	[75] = { "Journeyman", 10, 0 },
	[150] = { "Expert", 20, 10 },
	[225] = { "Artisan", 35, 25 },
}
P.NEXT = NEXT

local function Num(v) return U.AreNumbers(v) and v or nil end

-- { { name, rank, max } } from whichever API this client has, and which one it was.
function P.List()
	local out, seen = {}, {}
	local function Put(name, rank, max, icon)
		name, rank, max = U.SafeString(name), Num(rank), Num(max)
		if name and KNOWN[name] and rank and max and max > 0 and not seen[name] then
			seen[name] = true
			out[#out + 1] = { name = name, rank = rank, max = max, icon = (type(icon) == "number" or type(icon) == "string") and icon or nil }
		end
	end
	if GetProfessions and GetProfessionInfo then
		local got = { pcall(GetProfessions) }
		if got[1] then
			for i = 2, 8 do
				local index = got[i]
				if index then
					local ok, name, icon, rank, max = pcall(GetProfessionInfo, index)
					if ok then Put(name, rank, max, icon) end
				end
			end
		end
		if #out > 0 then return out, "GetProfessions" end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		local ok, n = pcall(GetNumSkillLines)
		for i = 1, (ok and Num(n)) or 0 do
			local ok2, name, header, _, rank, _, _, max = pcall(GetSkillLineInfo, i)
			if ok2 and not header then Put(name, rank, max) end
		end
		if #out > 0 then return out, "GetSkillLineInfo" end
	end
	return out, "none"
end

-- The highest beast level you can skin at this skill (Forever, as on the original game: level 1-10
-- needs 1, 11-19 needs (level - 10) x 10, 20 and up needs level x 5).
function P.SkinUpTo(skill)
	if skill >= 100 then return math.floor(skill / 5) end
	if skill >= 10 then return 10 + math.floor(skill / 10) end
	return 10
end

local CITIES = { Alliance = "Stormwind, Ironforge or Darnassus", Horde = "Orgrimmar, Thunder Bluff or Undercity" }
-- The cities on the continent you're on.
local CITIES_HERE = {
	Alliance = { kalimdor = "Darnassus", ek = "Stormwind or Ironforge" },
	Horde = { kalimdor = "Orgrimmar or Thunder Bluff", ek = "Undercity" },
}
local EXTRA = {
	Skinning = { Alliance = { kalimdor = "Jayla at Silverwind Refuge, Ashenvale", ek = "Helene Peltskinner in Goldshire, Elwynn Forest" } },
}
local function CitiesFor(name, faction)
	local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
	local by = CITIES_HERE[faction]
	if not (here and by and ns.OnKalimdor) then return CITIES[faction] or CITIES.Alliance end
	local side = ns.OnKalimdor() and "kalimdor" or "ek"
	local extra = EXTRA[name] and EXTRA[name][faction] and EXTRA[name][faction][side]
	return by[side] .. (extra and (", or " .. extra) or "")
end
P.CitiesFor = CitiesFor

-- First Aid, Cooking and Fishing aren't trained past 150: Expert is a book from one vendor and
-- Artisan is a quest
-- [name][cap] = { rank, level, how, where per faction { npc, place, mapID, x, y } }
local SPECIAL = {
	["First Aid"] = {
		[150] = { "Expert", 1, "the book Expert First Aid - Under Wraps",
			Alliance = { "Deneb Walker", "Stromgarde Keep, Arathi Highlands", 1417, 0.270, 0.588 },
			Horde = { "Balai Lok'Wein", "Brackenwall Village, Dustwallow Marsh", 1445, 0.364, 0.304 } },
		[225] = { "Artisan", 35, "the quest Triage",
			Alliance = { "Doctor Gustaf VanHowzen", "Theramore, Dustwallow Marsh" },
			Horde = { "Doctor Gregory Victor", "Hammerfall, Arathi Highlands" } },
	},
	Cooking = {
		[150] = { "Expert", 20, "the Expert Cookbook",
			Alliance = { "Shandrina", "Mystral Lake, Ashenvale", 1440, 0.495, 0.671 },
			Horde = { "Wulan", "Shadowprey Village, Desolace", 1443, 0.262, 0.697 } },
		[225] = { "Artisan", 35, "the quest Clamlette Surprise" },
	},
	Fishing = {
		[150] = { "Expert", 20, "the book Expert Fishing - The Bass and You",
			Alliance = { "Old Man Heming", "Booty Bay, Stranglethorn Vale", 1434, 0.274, 0.770 },
			Horde = { "Old Man Heming", "Booty Bay, Stranglethorn Vale", 1434, 0.274, 0.770 } },
		[225] = { "Artisan", 35, "the quest Nat Pagle, Angler Extreme",
			Alliance = { "Nat Pagle", "Dustwallow Marsh" }, Horde = { "Nat Pagle", "Dustwallow Marsh" } },
	},
}
P.SPECIAL = SPECIAL

local function Faction()
	return (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
end

-- Where the next rank of a capped profession comes from, when it's one vendor or quest giver:
-- { rank, level, how, npc, place, mapID, x, y } or nil.
function P.Source(name, cap)
	local sp = SPECIAL[name] and SPECIAL[name][cap]
	if not sp then return nil end
	local w = sp[Faction()] or {}
	return { rank = sp[1], level = sp[2], how = sp[3], npc = w[1], place = w[2], mapID = w[3], x = w[4], y = w[5] }
end

-- Professions at or within 5 of their cap: { name, rank, max, nextRank, needLevel, tip }.
function P.Capped()
	local out = {}
	local level = ns.PlayerLevel()
	local faction = Faction()
	local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
	local plan = ns.ProfGuide and ns.ProfGuide.Plan and ns.ProfGuide.Plan(P.List())
	for _, p in ipairs((P.List())) do
		local nxt = NEXT[p.max]
		--
		if nxt and p.rank >= p.max - 5 and not (plan and plan.drop[p.name]) then
			local need = GATHERING[p.name] and nxt[3] or nxt[2]
			local where
			local src = P.Source(p.name, p.max)
			if src then
				need = src.level
				where = "No trainer teaches it: it comes from " .. src.how
					.. (src.npc and (", " .. (src.how:find("^the quest") and "from " or "sold by ") .. src.npc
						.. (src.place and (" in " .. src.place) or "")
						.. (src.x and string.format(" (%.1f, %.1f)", src.x * 100, src.y * 100) or "")) or "") .. "."
				if src.mapID and here == src.mapID then where = where .. " That's this zone." end
				if src.mapID then where = where .. " Menu > Point the arrow to > Where to learn " .. p.name .. "." end
			elseif ns.ProfGuide and ns.ProfGuide.Specialist(p.name, p.max) then
				-- Only one or two trainers teach this rank
-- .
				local t = ns.ProfGuide.Specialist(p.name, p.max)
				where = (t.count > 1 and "Only two trainers teach it; the nearer one is " or "Only one trainer teaches it: ")
					.. ns.ProfGuide.TrainerText(t) .. ". Menu > Point the arrow to."
			elseif nxt[1] == "Artisan" then
				where = "Artisan isn't taught in every city: ask a " .. p.name .. " trainer where."
			else
				where = "A " .. p.name .. " trainer in " .. CitiesFor(p.name, faction) .. " teaches it."
			end
			local now = p.rank >= p.max
				and string.format("%s is stuck at %d: it won't go up until you learn %s %s.", p.name, p.max, nxt[1], p.name)
				or string.format("%s is %d of %d: learn %s %s before %d or it stops.", p.name, p.rank, p.max, nxt[1], p.name, p.max)
			local tip = now .. " " .. where
			if level < need then tip = tip .. string.format(" (needs character level %d.)", need) end
			if p.name == "Skinning" then
				tip = tip .. string.format(" At %d you can skin beasts up to level %d.", p.rank, P.SkinUpTo(p.rank))
			end
			out[#out + 1] = { name = p.name, rank = p.rank, max = p.max, nextRank = nxt[1], needLevel = need, tip = tip, source = src }
		end
	end
	return out
end

-- Where a trainer for the next rank stands: the faction's cities, plus Goldshire and Astranaar for
-- Alliance Skinning.
local TRAINER_MAPS = {
	Alliance = { [1453] = true, [1455] = true, [1457] = true },
	Horde = { [1454] = true, [1456] = true, [1458] = true },
}
local EXTRA_MAPS = { Skinning = { Alliance = { [1429] = true, [1440] = true } } }
function P.TrainerHere(name, mapID)
	local faction = Faction()
	if TRAINER_MAPS[faction] and TRAINER_MAPS[faction][mapID] then return true end
	local extra = EXTRA_MAPS[name] and EXTRA_MAPS[name][faction]
	return extra and extra[mapID] or false
end

-- Is it worth bar space right now? Only where you can do something about it: in the zone where the
-- book is sold, or where a trainer
-- for the next rank stands.
local function OnBar(c, here)
	if c.source then return c.source.mapID ~= nil and c.source.mapID == here end
	return P.TrainerHere(c.name, here)
end

-- Bar piece: text, tip (or nil). The rest stay in the tooltip (P.TooltipLines) and the chat line.
function P.Segment()
	local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
	local list = {}
	for _, c in ipairs(P.Capped()) do
		if OnBar(c, here) then list[#list + 1] = c end
	end
	if #list == 0 then return nil end
	local tips = {}
	for _, c in ipairs(list) do tips[#tips + 1] = c.tip end
	local text = #list == 1 and string.format("%s %d/%d", list[1].name, list[1].rank, list[1].max)
		or string.format("%d skills capped", #list)
	return "|cffffd100" .. text .. "|r", table.concat(tips, "\n")
end

-- Capped professions that aren't on the bar right now, for the tooltip.
function P.TooltipLines()
	local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
	local out = {}
	for _, c in ipairs(P.Capped()) do
		if not OnBar(c, here) then out[#out + 1] = c.tip end
	end
	return out
end

-- Say it once when a profession reaches its cap (per profession, per cap).
local function Check()
	if not (ns.char and ns.db and ns.db.options.trainerReminder) then return end
	ns.char.capTold = ns.char.capTold or {}
	for _, c in ipairs(P.Capped()) do
		local key = c.name .. c.max .. ":2" -- ":2": Dec 3 corrected the First Aid/Cooking/Fishing text
		if c.rank >= c.max and not ns.char.capTold[key] then
			ns.char.capTold[key] = true
			ns.Print(c.tip)
		end
	end
end
P.Check = Check

ns:On("PLAYER_ENTERING_WORLD", function() ns.After(8, Check) end)
ns:On("SKILL_LINES_CHANGED", function() ns.After(1, Check) end)
ns:On("CHAT_MSG_SKILL", function() ns.After(1, Check) end)

-- The first capped profession whose next rank comes from one vendor: { name, npc, place, mapID, x, y }.
function P.BookTarget()
	for _, c in ipairs(P.Capped()) do
		local s = c.source
		if s and s.mapID and c.rank >= c.max then
			return { name = c.name, npc = s.npc, place = s.place, mapID = s.mapID, x = s.x, y = s.y, how = s.how }
		end
	end
end

-- For the review.
function P.Diagnose(d)
	local list, api = P.List()
	local parts = {}
	for _, p in ipairs(list) do parts[#parts + 1] = string.format("%s %d/%d", p.name, p.rank, p.max) end
	d.professions = table.concat(parts, ", ")
	d.profApi = api
end
