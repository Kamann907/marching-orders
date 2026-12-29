-- One line a stop: what somebody who has done it would tell you.

-- Most of it comes from the data, so every quest has it, on both sides. What people who did it say (Data/QuestNotes.lua, 649 quests: where in
-- the cave, what starts the fight, how many of you) goes first; only what may kill you goes before that.
local _, ns = ...
local U = ns.Util
local Tips = {}
ns.Tips = Tips

local ESCORT = { Escort = true, Protect = true, Defend = true, Lead = true, Help = true, Rescue = true, Free = true, ["Reginald's"] = true }
function Tips.Escort(q)
	if ns.NoAutoAccept and ns.NoAutoAccept[q.id] then return true end
	for _, p in ipairs(q.parts or {}) do if p.kind == "e" and ESCORT[p.name:match("^%S+") or ""] then return true end end
	return false
end

-- The mob that got you here, and the level you were: only at this level or the one before, after that it's another fight.
local function Killer(part)
	local level = ns.PlayerLevel()
	local all = ns.char and ns.char.deaths or {}
	for i = #all, math.max(1, #all - 20), -1 do
		local d = all[i]
		if d.by and (d.l or 0) >= level - 1 then
			for _, m in ipairs(part.mobs or {}) do if m[1] == d.by then return d.by, d.l end end
		end
	end
end

local function Names(list)
	if #list <= 1 then return list[1] end
	return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

-- What to look out for at something you do, the most important first.
local function Doing(s)
	local part, level, out = s.part, ns.PlayerLevel(), {}
	local function Add(t) out[#out + 1] = t end
	local fight = part.kind == "k" or part.kind == "i"
	local by, at = Killer(part)
	local lv = fight and part.lv or nil
	if lv and part.elite then Add(string.format("Elite, level %d%s: everything you have.", lv, by and string.format(", it killed you at %d", at) or ""))
	elseif by then Add(string.format("%s killed you at %d: one at a time.", by, at))
	elseif lv and lv >= level + 2 then Add(string.format("Level %d, %d above you: one at a time.", lv, lv - level)) end
	if part.near and part.nearLv >= level - 4 then
		if fight then
			if part.near >= 2 and part.nearLv >= level + 1 then Add(string.format("Others of level %d close by.", part.nearLv)) end
		elseif part.near >= 2 then Add(string.format("%d of level %d around it: clear them first.", part.near, part.nearLv))
		else Add(string.format("One of level %d next to it.", part.nearLv)) end
	end
	if fight and part.seats and not (s.q.dungeon) then
		if part.one and part.seats > 1 then Add(string.format("Only one of it, at any of %d places.", part.seats))
		elseif part.one or part.seats == 1 then Add("There's only one. If it's gone, it comes back.")
		elseif (s.left or part.work) > part.seats then Add(string.format("Only %d places for them: you may have to wait.", part.seats)) end
	end
	if part.deep then Add(string.format("Under water, about %d yards down.", part.deep)) end
	if part.kind == "e" and Tips.Escort(s.q) then Add("Stay close, or it fails.") end
	if part.kind == "i" and part.fights and part.fights >= part.work * 1.5 then
		local left = s.left or part.work
		local kills = math.ceil(part.fights * left / part.work)
		if left == 1 then Add(string.format("Drops from about 1 in %d.", math.max(2, math.floor(part.fights / part.work + 0.5))))
		elseif kills > left then Add(string.format("About %d kills for %d.", kills, left)) end
	end
	if part.kind == "i" and part.mobs and #part.mobs > 1 then
		local also = {}
		for i = 2, math.min(3, #part.mobs) do if part.mobs[i][1] ~= part.mobs[1][1] then also[#also + 1] = part.mobs[i][1] end end
		if #also > 0 then Add(Names(also) .. (#also == 1 and " drops" or " drop") .. " it too.") end
	end
	return out
end

local function Walks(who)
	local yards = who and who.npc and ns.Walks and ns.Walks[who.npc]
	return yards and string.format("Walks a round of %d yards: look around.", math.floor(yards / 10 + 0.5) * 10) or nil
end

-- What people who did a quest say, for this moment of it: g pick up, d do, h hand in.
function Tips.Notes(id, when)
	local out, all = {}, ns.QuestNotes and ns.QuestNotes[id]
	for w, text in (all or ""):gmatch("(%a)([^|]+)") do
		if w == when or w == "a" and when ~= "h" then out[#out + 1] = text end
	end
	return out
end

-- Something these creatures drop starts a quest you could do.
local function Starts(part)
	if not ns.QuestStarts or not part.mobs then return nil end
	if not Tips.byMob then
		Tips.byMob = {}
		for id, e in pairs(ns.QuestStarts) do for _, n in ipairs(e.item and e.npc or {}) do Tips.byMob[n] = id end end
	end
	for _, m in ipairs(part.mobs) do
		local id = m[2] and Tips.byMob[m[2]]
		local q = id and ns.Quests.Get(id)
		if q and ns.Quests.CanStart(id) and q.level >= ns.PlayerLevel() - 7 then
			return string.format("%s from them starts a quest, %s XP: use it.", ns.QuestStarts[id].item, U.FormatNumber(ns.Quests.XP(id)))
		end
	end
end

-- Who walks close to where you'll be, and is too much for you.
local function Around(s)
	if not (ns.Peril and s.at) then return nil end
	local mine = { [s.part.name] = true }
	for _, m in ipairs(s.part.mobs or {}) do mine[m[1]] = true if m[2] then mine[m[2]] = true end end
	local e = ns.Peril.At(s.at.c, s.at.x, s.at.y, ns.PlayerLevel(), mine)
	return e and (e.town and string.format("Guards of the other side, level %d, next to it.", e.lv) or string.format("%s, %s%d, is close by.", e.name, e.rank > 0 and "elite " or "level ", e.lv)) or nil
end

-- A camp around the things you pick up there.
local function Camp(s)
	if s.part.kind ~= "o" or s.part.near or not (ns.Peril and ns.Peril.Camp) then return nil end
	local camp, n, all = nil, 0, 0
	for _, p in ipairs(ns.Quests.Places(s.part)) do
		local c, x, y = ns.MapToWorld(p.m, p.x, p.y)
		local e = c and ns.Peril.Camp(c, x, y)
		all = all + 1
		if e then camp, n = e, n + 1 end
	end
	if not camp or n * 3 < all then return nil end
	return string.format("A camp of %d (%s, level %s) is right there: take the ones outside it first.", camp.n, camp.names:match("^[^,]+"), camp.low == camp.lv and camp.lv or camp.low .. " to " .. camp.lv)
end

-- All there is to say about a stop, the most important first: { "…" }
function Tips.All(h)
	local out, seen = {}, {}
	local function Add(t) if t and not seen[t] then seen[t] = true out[#out + 1] = t end end
	for _, s in ipairs(h and h.acts or {}) do
		if s.q and s.q.parts then
			if s.kind == "do" and s.part then
				local own = Doing(s)
				if own[1] and (s.part.elite or own[1]:find("killed you", 1, true)) then Add(table.remove(own, 1)) end
				Add(Around(s))
				Add(Camp(s))
				for _, t in ipairs(Tips.Notes(s.q.id, "d")) do Add(t) end
				for _, t in ipairs(own) do Add(t) end
				Add(Starts(s.part))
			elseif s.kind == "hand" then for _, t in ipairs(Tips.Notes(s.q.id, "h")) do Add(t) end
			elseif s.kind == "get" and #Tips.Notes(s.q.id, "g") > 0 then for _, t in ipairs(Tips.Notes(s.q.id, "g")) do Add(t) end
				if Tips.Escort(s.q) then Add("Starts an escort as soon as you accept.") end
			elseif s.kind == "get" and Tips.Escort(s.q) then Add("Starts an escort as soon as you accept.")
			end
			if s.kind == "get" and s.q.found then Add("Pick it up, then click it in your bags: that starts the quest.") end
			if s.kind == "get" then Add(Walks(s.q.giver)) elseif s.kind == "hand" then Add(Walks(s.q.taker)) end
		end
	end
	for _, s in ipairs(h and h.acts or {}) do -- and why it's worth it
		if s.q and (s.kind == "get" or s.kind == "hand") and ns.Gear and ns.Gear.Quest then
			local ok, up = pcall(ns.Gear.Quest, s.q.id, true)
			if ok and up then Add("The reward is an upgrade for you.") end
		end
		if s.kind == "get" and s.work and (s.work.opens or 0) >= 2 then Add(string.format("Opens %d more quests%s.", s.work.opens, (s.work.line or 0) > 0 and string.format(", %s XP", U.FormatNumber(math.floor(s.work.line))) or "")) end
	end
	return out
end

-- For the box: two sentences for the stop you're on, one for those to come. nil: nothing to say.
function Tips.For(h, short)
	local all = Tips.All(h)
	if #all == 0 then return nil end
	if short then return #all[1] <= 90 and all[1] or ns.Toast.Short(all[1]) end
	local n, long = 1, #all[1]
	while n < 3 and all[n + 1] and long + #all[n + 1] < 260 do n = n + 1 long = long + #all[n] end
	return table.concat(all, " ", 1, n)
end
