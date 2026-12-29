-- Marching Orders Journal: Clean up. Every quest in your log with a yes or a no and the reason, one press for all that's ticked, and the quest
-- items nobody asks for any more. Core/Cleanup.lua does the thinking. Opened from the Quests page, the Today page and the menu.
local _, ns = ...
local U, K, J, C = ns.Util, ns.Kit, ns.Journal, ns.Cleanup
local Icon = K.Path

local sure = false -- "Drop 6 quests" has been pressed, and it asks once
local MOST_NAMES = 8

local function Plural(n, word) return string.format("%d %s%s", n, word, n == 1 and "" or "s") end

local function Names(list, most)
	local out = {}
	for i = 1, math.min(most, #list) do out[i] = list[i] end
	return table.concat(out, ", ") .. (#list > most and string.format(" and %d more", #list - most) or "")
end

local function Row(e)
	local lines = {}
	local ok, parts = pcall(C_QuestLog.GetQuestObjectives or error, e.id)
	for _, o in ipairs(ok and type(parts) == "table" and parts or {}) do
		local text = U.SafeString(o.text)
		if text and text ~= "" then lines[#lines + 1] = (o.finished and "|cff66dd66" or "|cffffffff") .. text .. "|r" end
	end
	lines[#lines + 1] = "|cffa89a86" .. e.why:gsub("^%l", string.upper) .. ".|r"
	if #e.with > 0 then lines[#lines + 1] = "|cffff8a73Goes with it:|r " .. table.concat(e.with, ", ") end
	return { title = e.name, right = (e.progress and e.progress .. "  ·  " or "") .. (e.level > 0 and "level " .. e.level or ""), sub = e.why, on = e.on, subColor = e.ready and K.green or nil,
		fn = not e.ready and function()
			C.Tick(e.id, not e.on)
			sure, C.result = false, nil
			J.Render()
		end or nil,
		tip = { e.name, lines, not e.ready and "Click to " .. (e.on and "keep it." or "tick it.") or nil } }
end

-- What quests leave behind in your bags.
local function Leftovers()
	local list = C.Leftovers()
	if #list == 0 then return end
	local chips, first = {}, nil
	for _, e in ipairs(list) do
		local stays = C.Kept(e.id)
		if not first and not stays then first = e end
		if #chips < 14 then
			chips[#chips + 1] = { icon = e.icon or Icon("INV_Misc_QuestionMark"), count = e.count > 1 and tostring(e.count) or nil, gray = stays,
				tip = { e.name, e.why:gsub("^%l", string.upper) .. ".\n|cffa89a86" .. (stays and "Click: it can go after all." or "Click: keep it.") .. "|r" },
				onClick = function() C.Keep(e.id, not stays) J.Render() end }
		end
	end
	local body = first and string.format("Next: |cffffffff%s|r%s. %s.\n|cffa89a86The game wants a click for each one.|r", first.name, first.count > 1 and " (" .. first.count .. ")" or "", (first.why:gsub("^%l", string.upper)))
		or "You're keeping all of it."
	if C.stuck then body = "The game didn't let go of the last one. Drag it out of your bag, that always works.\n" .. body end
	K.Card({ icon = Icon("INV_Misc_Bag_10"), title = Plural(#list, "quest item") .. " nobody asks for any more", badge = Plural(#list, "bag slot"), body = body, chips = chips, accent = first and K.gold or nil,
		buttons = first and { { label = "Delete " .. (#first.name > 24 and "it" or first.name), fn = function()
			C.stuck = nil
			if not C.Throw(first) then
				ns.Notify("Still there", InCombatLockdown and InCombatLockdown() and "Not in a fight. Press it again when it's over." or "Your bags just moved. Press it again.", "Interface\\Icons\\INV_Misc_Bag_10")
			end
			J.Render()
		end, tip = "Throws away just this one. It's gone for good." } } or nil })
end

J.Aside.cleanup = function()
	return { key = "cleanup", under = "quests", label = "Clean up", sub = "What to drop from your quest log, and why", art = J.Continent }
end

J.Pages.cleanup = function()
	local list, count = C.List()
	local r = C.result
	if r then
		local body = string.format("Your log has %d of %d now. The ones you dropped don't come up again; the Quests page brings them back if you change your mind.", count, C.MAX)
		if r.still then body = body .. "\n|cffff8a73" .. Plural(r.still, "quest") .. " wouldn't go.|r Drop " .. (r.still == 1 and "it" or "them") .. " in the game's own quest log." end
		K.Card({ icon = Icon("INV_Misc_Note_01"), title = Plural(r.n, "quest") .. " dropped", body = body, accent = K.green, buttons = { { label = "Back to your loop", fn = function() J.Open("quests") end } } })
	end
	if not list then
		K.Card({ icon = Icon("INV_Misc_Note_01"), title = "Looking at each quest...", body = "What it pays, how far it is, and whether your road goes there. A few seconds." })
		return
	end
	local go, with, seen = {}, {}, {}
	for _, part in ipairs({ list.drop, list.keep }) do
		for _, e in ipairs(part) do
			if e.on then
				go[#go + 1] = e.name
				for _, name in ipairs(e.with) do if not seen[name] then seen[name] = true with[#with + 1] = name end end
			end
		end
	end
	local goes = #with > 0 and "\n|cffff8a73Goes with " .. (#go == 1 and "it" or "them") .. ":|r " .. Names(with, MOST_NAMES) .. "." or ""
	if sure and #go > 0 then
		K.Card({ icon = Icon("INV_Misc_Note_01"), title = "Drop " .. (#go == 1 and "this quest?" or "these " .. #go .. " quests?"), body = "|cffffffff" .. Names(go, MOST_NAMES) .. ".|r" .. goes, accent = K.red,
			buttons = { { label = #go == 1 and "Yes, drop it" or "Yes, drop them", fn = function()
				sure = false
				if C.Drop() == 0 then ns.Notify("Nothing dropped", "The game didn't take it. Try it in the game's own quest log.", "Interface\\Icons\\INV_Misc_Note_01") end
				J.Render()
			end }, { label = "No", fn = function() sure = false J.Render() end } } })
	elseif not r then
		K.Card({ icon = Icon("INV_Misc_Note_01"), title = string.format("%d of %d quests in your log", list.count, C.MAX), badge = #go > 0 and #go .. " ticked" or nil, badgeColor = K.gold, accent = #go > 0 and K.gold or K.green,
			body = (#go > 0 and "Ticked is what you skipped, what you've outgrown, and what pays too little for the way. Click a line to change it."
				or list.count == 0 and "Your log is empty." or "Nothing in it needs to go. Tick a line if you want it gone anyway.") .. goes,
			buttons = #go > 0 and { { label = "Drop " .. Plural(#go, "quest"), fn = function() sure = true J.Render() end, tip = "It asks once more before anything goes." } } or nil })
	end
	Leftovers()
	local function Rows(part, title, note)
		if #part == 0 then return end
		local rows = {}
		for i, e in ipairs(part) do rows[i] = Row(e) end
		K.Header(title, note)
		K.Ticks(rows)
	end
	Rows(list.drop, "Not worth it for you", Plural(#list.drop, "quest"))
	Rows(list.keep, "Keep these", Plural(#list.keep, "quest"))
end

J.Forget[#J.Forget + 1] = function() sure = false C.Forget() end

local function Again() if J.IsShown() and (J.Current() == "cleanup" or J.Current() == "quests" or J.Current() == "today") then J.Soon() end end
ns:On("MarchingOrders_Cleanup", Again)
local function Mine() if J.IsShown() and J.Current() == "cleanup" then J.Soon() end end
for _, event in ipairs({ "MarchingOrders_Loop", "MarchingOrders_QuestsChanged", "BAG_UPDATE_DELAYED" }) do ns:On(event, Mine) end
