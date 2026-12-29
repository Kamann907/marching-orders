-- Marching Orders: the step box. Compact, movable, resizable window showing what to do now and next.
local _, ns = ...
local T = ns.Theme

local StepBox = {}
ns.StepBox = StepBox

local f -- main frame
local PAD = 10
local MIN_H = 180
local LIST_LINES = 8

local function QuestLogSummary()
	local total, ready = 0, 0
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and info.questID and info.questID > 0 then
			total = total + 1
			if ns.QuestReady(info.questID) then
				ready = ready + 1
			end
		end
	end
	return total, ready
end

local function Build()
	f = T.Panel("MarchingOrdersStepBox")
	f:SetMovable(true)
	f:SetResizable(true)
	f:SetResizeBounds(240, MIN_H, 640, 380)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", ns.Protect(function(self)
		if not ns.db.options.locked then
			self:StartMoving()
		end
	end))
	f:SetScript("OnDragStop", ns.Protect(function(self)
		self:StopMovingOrSizing()
		T.SavePosition(self, ns.db.stepBox)
	end))

	-- Header: title and chapter on the left; recorder light, options and close on the right.
	f.title = T.Text(f, "GameFontNormal")
	f.title:SetPoint("TOPLEFT", PAD, -9)
	f.title:SetText("Marching Orders")
	f.chapter = T.Text(f, "GameFontDisableSmall")
	f.chapter:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
	f.chapter:SetPoint("RIGHT", -84, 0)
	f.chapter:SetMaxLines(1)

	f.close = T.CloseButton(f, function() StepBox.SetShown(false) end)
	f.close:SetSize(26, 26)
	f.close:SetPoint("TOPRIGHT", 0, 0)
	f.gear = T.GearButton(f, 16, function() ns.Options.Toggle() end, "Options")
	f.gear:SetPoint("RIGHT", f.close, "LEFT", 0, 0)

	-- Recorder light: an indicator only, not a button (it used to be clicked by mistake).
	f.rec = T.Text(f, "GameFontDisableSmall")
	f.rec:SetPoint("RIGHT", f.gear, "LEFT", -6, 0)
	f.rec:SetJustifyH("RIGHT")

	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(T.gold[1], T.gold[2], T.gold[3], 0.25)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", PAD, -27)
	line:SetPoint("TOPRIGHT", -PAD, -27)

	-- Current step: quest-tracker style, gold step line with white details under it.
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(16, 16)
	f.icon:SetPoint("TOPLEFT", PAD, -34)

	f.step = T.Text(f, "GameFontNormal")
	f.step:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 6, -1)
	f.step:SetPoint("RIGHT", -PAD, 0)
	f.step:SetMaxLines(2)

	f.detail = T.Text(f, "GameFontHighlightSmall")
	f.detail:SetPoint("TOPLEFT", f.step, "BOTTOMLEFT", 0, -4)
	f.detail:SetPoint("RIGHT", -PAD, 0)
	f.detail:SetMaxLines(5)

	-- Upcoming steps
	f.upcoming = T.Text(f, "GameFontDisableSmall")
	f.upcoming:SetPoint("TOPLEFT", f.detail, "BOTTOMLEFT", 0, -6)
	f.upcoming:SetPoint("RIGHT", -PAD, 0)
	f.upcoming:SetMaxLines(2)

	-- Footer: session pace, then the step buttons and progress.
	f.footer = T.Text(f, "GameFontHighlightSmall", T.dim)
	f.footer:SetPoint("BOTTOMLEFT", PAD, 34)
	f.footer:SetPoint("RIGHT", -PAD, 0)
	f.footer:SetMaxLines(1)

	f.prevBtn = T.Button(f, "Back", 56, function() ns.Route.Prev() end, "Go back one step", true)
	f.prevBtn:SetPoint("BOTTOMLEFT", PAD - 2, 8)
	f.nextBtn = T.Button(f, "Skip", 56, function() ns.Route.Next() end,
		"Skip this step. Skipping a quest's pickup or its work skips the rest of that quest.", true)
	f.nextBtn:SetPoint("LEFT", f.prevBtn, "RIGHT", 2, 0)
	f.listBtn = T.Button(f, "Steps", 60, function() StepBox.ToggleList() end, "Show the next steps", true)
	f.listBtn:SetPoint("LEFT", f.nextBtn, "RIGHT", 2, 0)

	f.progress = T.Text(f, "GameFontDisableSmall")
	f.progress:SetPoint("BOTTOMRIGHT", -20, 13)
	f.progress:SetJustifyH("RIGHT")

	-- Resize grip
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -1, 1)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", ns.Protect(function()
		if not ns.db.options.locked then
			f:StartSizing("BOTTOMRIGHT")
		end
	end))
	grip:SetScript("OnMouseUp", ns.Protect(function()
		f:StopMovingOrSizing()
		ns.db.stepBox.width, ns.db.stepBox.height = f:GetSize()
		T.SavePosition(f, ns.db.stepBox)
	end))
	f.grip = grip

	-- Boxes saved before the button row was added are too short for it.
	if ns.db.stepBox.height < MIN_H then
		ns.db.stepBox.height = MIN_H
	end
	f:SetSize(ns.db.stepBox.width, ns.db.stepBox.height)
	T.RestorePosition(f, ns.db.stepBox, { "TOPRIGHT", UIParent, "TOPRIGHT", -260, -220 })

	-- Step list: hangs under the box, shows what's coming.
	local list = T.Panel(nil, f, "hud")
	list:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -2)
	list:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -2)
	list:SetHeight(LIST_LINES * 16 + 12)
	list.lines = {}
	for i = 1, LIST_LINES do
		local fs = T.Text(list, "GameFontHighlightSmall", i == 1 and T.text or T.dim)
		fs:SetPoint("TOPLEFT", PAD, -6 - (i - 1) * 16)
		fs:SetPoint("RIGHT", -PAD, 0)
		fs:SetMaxLines(1)
		list.lines[i] = fs
	end
	list:Hide()
	f.list = list
	StepBox.ApplyLook()
end

-- Scale and background opacity from the options.
function StepBox.ApplyLook()
	if not f then
		return
	end
	local o = ns.db.options
	T.SetFit(f, "scale")
	if f.SetBackdropColor then
		f:SetBackdropColor(T.bg[1], T.bg[2], T.bg[3], o.opacity or T.bg[4])
		f.list:SetBackdropColor(T.bg[1], T.bg[2], T.bg[3], o.opacity or T.bg[4])
	end
end

function StepBox.ToggleList()
	ns.db.stepBox.listOpen = not ns.db.stepBox.listOpen
	StepBox.Refresh()
end

local function RefreshList(step)
	local list = f.list
	if not (ns.db.stepBox.listOpen and step) then
		list:Hide()
		f.listBtn.label:SetText("Steps")
		return
	end
	f.listBtn.label:SetText("Hide")
	local later = ns.Route.Upcoming(LIST_LINES)
	for i, fs in ipairs(list.lines) do
		local s = later[i]
		if s then
			fs:SetText(string.format("|T%s:12|t  %s", T.ICONS[s.type] or T.ICONS.note, ns.Route.Describe(s)))
		else
			fs:SetText(i == 1 and "Nothing after this step." or "")
		end
	end
	list:Show()
end

function StepBox.Refresh()
	if not f then
		return
	end
	-- Recorder light
	if ns.Recorder.IsActive() then
		f.rec:SetText("|TInterface\\COMMON\\Indicator-Red:12|t Rec")
	else
		f.rec:SetText("")
	end

	local step = ns.Route.Current()
	if step then
		f.icon:SetTexture(T.ICONS[step.type] or T.ICONS.note)
		f.icon:Show()
		f.step:SetText(ns.Route.Describe(step))
		local detail = ns.Route.Detail(step)
		if step.type == "note" or step.type == "train" or (step.type == "goto" and not step.mapID) then
			detail = (detail ~= "" and (detail .. "\n") or "") .. "|cff999999Press Skip when done.|r"
		end
		if step.type == "accept" and ns.Route.AcceptByHand(step.questID) then
			detail = "|cffffcc00Starts as soon as you accept. Get ready, then accept it yourself.|r"
				.. (detail ~= "" and ("\n" .. detail) or "")
		end
		local tip = ns.Route.Note(step)
		if tip then
			detail = (detail ~= "" and (detail .. "\n") or "") .. "|cffffcc00Tip:|r " .. tip
		end
		local progress = StepBox.ObjectiveText(step)
		if progress then
			detail = progress .. (detail ~= "" and ("\n" .. detail) or "")
		end
		local target = ns.Waypoint.Target()
		if target and target.flight then
			detail = string.format("|cff66ccff%s (saves about %s)|r", target.label, ns.Util.FormatDuration(target.saves))
				.. (detail ~= "" and ("\n" .. detail) or "")
		end
		local yards = f.lastYards
		if yards and step.mapID then
			detail = (detail ~= "" and (detail .. "  ·  ") or "") .. ns.Util.FormatDistance(yards)
		end
		f.detail:SetText(detail)
		local lines = {}
		local side = StepBox.TrainerLine() or (ns.Side and ns.Side.Line())
		for i, later in ipairs(ns.Route.Upcoming(side and 1 or 2)) do
			lines[i] = "then  " .. ns.Route.Describe(later)
		end
		if side then
			lines[#lines + 1] = side
		end
		f.upcoming:SetText(table.concat(lines, "\n"))
		local idx, total = ns.Route.Progress()
		f.progress:SetText(idx .. "/" .. total)
			f.chapter:SetText(ns.Route.Chapter() or "")
		f.prevBtn:Show()
		f.nextBtn:Show()
		f.listBtn:Show()
	else
		f.icon:SetTexture(T.ICONS.goto)
		f.chapter:SetText("")
		f.step:SetText(ns.Route.Name() and "Route finished" or "No route loaded")
		local total, ready = QuestLogSummary()
		f.detail:SetText(string.format("%d quests in log  ·  %d ready to turn in", total, ready))
		f.upcoming:SetText((ns.Side and ns.Side.Line()) or (ns.Recorder.IsActive()
			and "Recording your play. Right-click the minimap button for options."
			or "Recorder paused. Right-click the minimap button for options."))
		f.progress:SetText("")
		f.prevBtn:Hide()
		f.nextBtn:Hide()
		f.listBtn:Hide()
	end
	RefreshList(step)
	f.footer:SetText(ns.Session.Summary())
end

-- When new spells are waiting and your class trainer is close, say so where you'll see it.
function StepBox.TrainerLine()
	local H = ns.Helpers
	if not (H and H.TrainerDue and H.TrainerDue()) then return nil end
	local t = H.NearestTrainer(select(2, UnitClass("player")))
	if not (t and t.yards and t.yards < 500) then return nil end
	local _, _, unknown = H.TrainableSpells()
	local spells = H.TrainableSplit()
	local cost = H.CostOf(spells)
	local what = (spells and #spells > 0)
		and string.format("%d new spell%s", #spells, #spells == 1 and "" or "s") or "New spells"
	local price = (spells and cost and cost > 0) and ("  ·  " .. (unknown and "at least " or "") .. H.Money(cost)) or ""
	return string.format("|cff66ccffTrainer:|r %s at %s  ·  %s%s", what, t.name, ns.Util.FormatDistance(t.yards), price)
end

-- Live objective progress ("Dark Strand Cultist slain: 3/8") for quest work steps.
function StepBox.ObjectiveText(step)
	if (step.type ~= "objective" and step.type ~= "complete") or not ns.OnQuest(step.questID) then
		return nil
	end
	local objectives = C_QuestLog.GetQuestObjectives(step.questID)
	if not objectives then
		return nil
	end
	local lines = {}
	for i, obj in ipairs(objectives) do
		local text = ns.Util.SafeString(obj.text)
		if text and (step.type == "complete" and not obj.finished or i == step.objective) then
			lines[#lines + 1] = "- " .. text
		end
	end
	return #lines > 0 and table.concat(lines, "\n") or nil
end

-- The arrow reports distance here so the detail line can show it.
function StepBox.SetDistance(yards)
	if f then
		f.lastYards = yards
	end
end

local helperTold
function StepBox.SetShown(show)
	-- This box is for a list of steps you loaded. Without one there's nothing in it, and next to RestedXP it would be a second guide.
	if show and ns.NoRoute() then
		if ns.HelperMode() and ns.Route.Steps() and not helperTold then
			helperTold = true
			ns.Print("RestedXP is your guide, so the box with your list of steps stays closed.")
		end
		StepBox.Hide()
		return
	end
	ns.db.stepBox.shown = show and true or false
	if show then
		if not f then
			Build()
		end
		f.helperHidden = nil
		f:Show()
		StepBox.Refresh()
	elseif f then
		f:Hide()
	end
end

-- Hide for helper mode without changing the saved "shown" setting.
function StepBox.Hide()
	if f then
		f.helperHidden = true
		f:Hide()
	end
end

function StepBox.IsShown()
	return f and f:IsShown() or false
end

function StepBox.Toggle()
	StepBox.SetShown(not (f and f:IsShown()))
end

function StepBox.ResetPosition()
	ns.db.stepBox.point = nil
	ns.db.stepBox.width, ns.db.stepBox.height = 320, MIN_H
	if f then
		f:SetSize(320, MIN_H)
		T.RestorePosition(f, ns.db.stepBox, { "TOPRIGHT", UIParent, "TOPRIGHT", -260, -220 })
	end
end

for _, msg in ipairs({ "MarchingOrders_StepChanged", "MarchingOrders_Changed", "MarchingOrders_Recorded", "MarchingOrders_QuestsChanged" }) do
	ns:On(msg, StepBox.Refresh)
end

-- In a fight it stays where it is, a little see-through.
ns:On("PLAYER_REGEN_DISABLED", function()
	if f and ns.db.options.fadeInCombat then f:SetAlpha(0.72) end
end)
ns:On("PLAYER_REGEN_ENABLED", function()
	if f then f:SetAlpha(1) end
end)

ns:On("MarchingOrders_Ready", function()
	if ns.db.stepBox.shown and not ns.NoRoute() then
		StepBox.SetShown(true)
	end
	C_Timer.NewTicker(1, ns.Protect(StepBox.Refresh))
end)
