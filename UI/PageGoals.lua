-- Marching Orders Journal: Goals
-- . What's worth going out of your way for, with a plain verdict, how
-- far along you are, and a button that plans the way there.
local _, ns = ...
local K, J = ns.Kit, ns.Journal
local Icon = K.Path

local VERDICT = {
	yes = { "Do it", K.green }, way = { "If it's on your way", K.gold }, key = { "For dungeons and raids", K.blue }, fun = { "For the fun of it", { 0.8, 0.62, 0.95 } },
}

local function Card(e)
	local g, s = e.goal, e.state
	local v = VERDICT[g.verdict] or VERDICT.way
	local on = ns.Goals.On(g)
	local lines = { "|cffffffff" .. g.gives .. "|r " .. g.say }
	if g.bring then lines[#lines + 1] = "|cffa89a86" .. g.bring .. "|r" end
	local blocked = ns.Goals.Blocked(g, s)
	local nextUp = s.next[1] and ns.Quests.Get(s.next[1])
	if blocked then lines[#lines + 1] = "|cffffd100" .. blocked .. "|r"
	elseif nextUp then
		lines[#lines + 1] = string.format("|cffffd100Next:|r %s%s", nextUp.name, ns.OnQuest(nextUp.id) and " (in your log)"
			or nextUp.giver and string.format(", from %s in %s", nextUp.giver.name or "the quest giver", ns.MapName(nextUp.giver.m)) or "")
	end
	local buttons = {}
	if nextUp and nextUp.giver or (s.next[1] and ns.OnQuest(s.next[1])) then
		buttons[1] = { label = "Go for it now", fn = function()
			ns.Loop.RunGoal(g.key)
			J.Open("quests")
		end, tip = "Plans the way to its next step, with good quests along the way." }
	end
	buttons[#buttons + 1] = { label = on and "Leave it out" or "Work it in", fn = function()
		ns.Goals.Set(g, not on)
		J.Render()
	end, tip = on and "The planner picks up its quests when you're close. Click to leave them out." or "The planner picks up its quests when they're on your way." }
	return { icon = Icon(g.icon), title = g.name, badge = v[1], badgeColor = v[2], accent = on and v[2] or nil, body = table.concat(lines, "\n"), buttons = buttons,
		progress = s.done > 0 and s.total > 1 and { value = s.done, max = s.total, color = v[2], text = string.format("%d of %d", s.done, s.total) } or nil }
end

J.Pages.goals = function()
	if not ns.QuestLines then
		K.Quiet("The quest data didn't load. Close the game completely and start it again.")
		return
	end
	local level = ns.PlayerLevel()
	local now, later, done = {}, {}, {}
	for _, e in ipairs(ns.Goals.List()) do
		if e.state.finished then done[#done + 1] = e
		elseif e.goal.level > level + 2 and not e.state.started then later[#later + 1] = e
		else now[e.goal.kind] = now[e.goal.kind] or {} table.insert(now[e.goal.kind], e) end
	end
	local any = false
	for _, kind in ipairs(ns.GoalKinds) do
		local list = now[kind[1]]
		if list then
			any = true
			K.Header(kind[2])
			local cards = {}
			for _, e in ipairs(list) do cards[#cards + 1] = Card(e) end
			K.Grid(cards, #cards > 1 and 2 or 1)
		end
	end
	if not any then K.Quiet("Nothing special to go for at your level. The next ones are below.") end
	ns.Safe(J.GearGoals)
	if select(2, UnitClass("player")) == "HUNTER" then
		K.Header("Pets worth the trip")
		K.Card({ icon = Icon("Ability_Mount_JungleTiger"), title = "Broken Tooth, the tigers, Ta'shkal", body = "What each one looks like, how to tame it and where it roams is on the Pets page.",
			onClick = function() J.Open("pets") end, buttons = { { label = "Show me", fn = function() J.Open("pets") end } } })
	end
	if #later > 0 then
		table.sort(later, function(a, b) if a.goal.level ~= b.goal.level then return a.goal.level < b.goal.level end return a.goal.name < b.goal.name end)
		K.Header("Later")
		local rows = {}
		for _, e in ipairs(later) do
			rows[#rows + 1] = { string.format("|cffffd100%d|r   %s  |cffa89a86%s|r", e.goal.level, e.goal.name, (e.goal.gives:match("^(.-[%.!])%s") or e.goal.gives):gsub("%.$", "")), Icon(e.goal.icon) }
		end
		K.Rows(rows, 1)
	end
	if #done > 0 then
		K.Header("Done")
		local rows = {}
		for _, e in ipairs(done) do rows[#rows + 1] = { e.goal.name, "Interface\\RaidFrame\\ReadyCheck-Ready", K.green } end
		K.Rows(rows, 2)
	end
	K.Quiet("Goals that say Do it are worked into your loops when you're close. Molten Core isn't open on Forever yet, so its attunement can wait.")
end
