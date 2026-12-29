-- Marching Orders: the companion bar. One slim line that stays on screen, also next to RestedXP:
-- what needs attention first (in red), then pet, ammo, trainer, talent point, rested XP, time to level.
local _, ns = ...
local T, U = ns.Theme, ns.Util

local Bar = {}
ns.Bar = Bar

local f
local RED, YELLOW, GREEN, GRAY, WHITE = "|cffff6666", "|cffffd100", "|cff66dd66", "|cff999999", "|cffffffff"
local SEP = "   |cff777777|||r   "

local function Num(v)
	return U.AreNumbers(v) and v or nil
end

local function IsHunter()
	return select(2, UnitClass("player")) == "HUNTER"
end

local HAPPY = { [1] = { RED, "Unhappy" }, [2] = { YELLOW, "Content" }, [3] = { GREEN, "Happy" } }

-- The pieces of the bar, in order: { text, tip }.
function Bar.Segments()
	local out = {}
	local function Add(text, tip, kind)
		out[#out + 1] = { text = text, tip = tip, kind = kind }
	end
	local o = ns.db.options

	local problems = o.deathSense and ns.Deaths.Problems() or {}
	if #problems > 0 then
		Add(RED .. "Not ready: " .. table.concat(problems, ", ") .. "|r", "Fix these before the next pull.", "notready")
	end
	local spot, count = nil, 0
	if o.deathSense then spot, count = ns.Deaths.Near() end
	if spot then
		Add(RED .. "Danger|r", ns.Deaths.Describe(spot, count), "danger")
	end

	if IsHunter() and UnitExists and UnitExists("pet") then
		local h = HAPPY[ns.Pet.Mood() or 0]
		local text = h and (h[1] .. h[2] .. "|r") or ""
		local xp, xpMax
		if GetPetExperience then xp, xpMax = GetPetExperience() end
		if Num(xp) and Num(xpMax) and xpMax > 0 then
			text = text .. GRAY .. (h and "  XP " or "XP ") .. math.floor(xp / xpMax * 100) .. "%|r"
		end
		local food = ns.Macros.PetFood()
		Add(text == "" and "Pet out" or ("Pet " .. text), (h and h[2] == "Happy" and "Happy pets do the most damage." or "Feed your pet: happy pets do the most damage.")
			.. (food and " MO Feed has food ready." or " No food in your bags for this pet."), "pet")
	end
	if o.upkeep then
		local bagLine, free = ns.Insight.BagLine()
		if bagLine then Add((free <= 2 and RED or YELLOW) .. "Bags " .. free .. "|r", bagLine, "bags") end
		local mismatch = IsHunter() and ns.Upkeep.MismatchLine()
		if mismatch then Add(RED .. "Wrong ammo|r", mismatch, "ammo") end
		local questLine, log = ns.Upkeep.QuestLine()
		if questLine then
			Add((log.count >= 39 and RED or YELLOW) .. "Quests " .. log.count .. "/40|r", questLine .. " Click: which ones can go.", "quests")
		end
	end
	if ns.Warlock and ns.Warlock.Is() then
		local text, tip = ns.Warlock.ShardSegment()
		if text then Add(text, tip, "shards") end
	end
	if IsHunter() and ns.char.usesAmmo then
		local ammo = ns.Helpers.AmmoCount()
		local fights = ns.Upkeep.FightsLeft()
		Add("Ammo " .. (ammo < 100 and RED or ammo < 400 and YELLOW or WHITE) .. U.Commas(ammo) .. "|r",
			(fights and string.format("About %d fights left at your usual %.0f a fight. ", fights, ns.char.ammoPerFight) or "")
			.. "Marching Orders tops you up to about 1,000 at ammo vendors.", "ammo")
	end

	if o.trainerReminder and ns.ClassQuests then
		local text, tip = ns.ClassQuests.Segment()
		if text then Add(text, tip, "classquest") end
	end

	local due, optional = {}, {}
	if o.trainerReminder then due, optional = ns.Helpers.TrainableSplit(ns.PlayerLevel()) end
	if #due > 0 then
		local money = tonumber(GetMoney and GetMoney()) or 0
		local afford = ns.Helpers.TrainFirst and #(ns.Helpers.TrainFirst(money)) or 0
		-- Close to your trainer (in town): say how close, so it's an easy stop.
		local class = select(2, UnitClass("player"))
		local near = ns.Helpers.NearestTrainer(class)
		-- In town: close by, or anywhere in the same city
-- .
		local here = ns.GetPlayerMapPos and ns.GetPlayerMapPos()
		local inTown = near and (near.yards <= 400 or near.mapID == here)
		local close = inTown and string.format(" (%s, %s)", near.name, U.FormatDistance(near.yards)) or ""
		local away = not near and ns.Helpers.TrainerPlaces(class)
		local where = (away and #away > 0) and (" None on this continent: your trainers are in " .. table.concat(away, " and ") .. ".")
			or (" Menu > Point the arrow to > My class trainer" .. close .. ".")
		local key = ns.Helpers.KeySpell(due)
		Add(YELLOW .. "Trainer " .. #due .. (close ~= "" and (" · " .. U.FormatDistance(near.yards))
			or (key and (" · " .. key) or "")) .. "|r",
			(key and (key .. " is waiting: it saves your life, train it first. ") or "") ..
			string.format("%d new spell%s to train%s%s.", #due,
			#due == 1 and "" or "s", afford > 0 and (", you can afford " .. (afford >= #due and "all of them" or afford)) or "",
			#optional > 0 and string.format(" (plus %d optional%s)", #optional, (function()
				for _, id in ipairs(optional) do if ns.Helpers.Skipped(id) then return " or passed on" end end
				return ns.Helpers.WaitLine() and "" or ", like tracking"
			end)()) or "") .. where .. (ns.Helpers.WaitLine() and " " .. ns.Helpers.WaitLine() or ""), "trainer")
	end
	if o.trainerReminder and ns.Professions then
		local text, tip = ns.Professions.Segment()
		if text then Add(text, tip, "profession") end
	end
	local talent = o.talentHints and ns.Talents.Line()
	if talent then
		local plan = ns.Talents.Plan()
		Add(YELLOW .. "Talent: " .. talent .. "|r", talent:find("to spend$")
			and (plan and "Your points don't follow a Marching Orders plan: spend them in the talent window (N), or pick a plan on the Talents page."
				or "No leveling plan for your class yet: spend it in the talent window (N).")
			or string.format("Your next point in the %s %s.", plan and (plan.name or plan.spec) or "", plan and plan.raid and "raid build" or "leveling plan"), "talent")
	end

	if o.talentHints and ns.Legacy then
		local text, tip = ns.Legacy.Segment()
		if text then Add(text, tip, "legacy") end
	end

	local s = ns.Session.Stats() or {}
	local maxXP = Num(UnitXPMax("player"))
	if s.rested and maxXP and maxXP > 0 and s.rested / maxXP >= 0.01 then
		Add("Rested " .. GREEN .. math.floor(s.rested / maxXP * 100) .. "%|r", "Rested XP doubles kill XP until it runs out.", "rested")
	elseif maxXP then
		local where
		if IsResting and IsResting() then
			where = "You're in a rest area: log out here and rested XP builds while you're away."
		elseif ns.Upkeep.TentLine() then
			where = "Log out at an inn or in a city, or set your Camp Tent at a campfire, to build rested XP."
		else
			where = "Log out at an inn or in a city to build rested XP."
		end
		Add(GRAY .. "Not rested|r", where, "rested")
	end
	if s.timeToLevel then
		Add("Level in " .. WHITE .. U.FormatDuration(s.timeToLevel) .. "|r", s.byLoop and "With the quests of your loop." or "At this session's pace.", "level")
	end
	return out
end

function Bar.Text()
	local parts = {}
	for _, seg in ipairs(Bar.Segments()) do parts[#parts + 1] = seg.text end
	return table.concat(parts, SEP)
end

-- The tooltip, in short labeled sections: what needs doing now, this level, where you are, your
-- class, and stopping for the night. Empty sections don't show.
function Bar.TooltipSections()
	local sections = {}
	local function Section(title, lines)
		local kept = {}
		for i = 1, #lines do
			if lines[i] then kept[#kept + 1] = lines[i] end
		end
		if #kept > 0 then sections[#sections + 1] = { title = title, lines = kept } end
	end
	local nowLines = {}
	for _, seg in ipairs(Bar.Segments()) do
		if seg.tip then nowLines[#nowLines + 1] = { seg.text .. "  |cffbbbbbb" .. seg.tip .. "|r", 1, 1, 1 } end
	end
	if #nowLines > 0 then sections[#sections + 1] = { title = nil, lines = nowLines } end

	local function Gray(text) return text and { text, 0.8, 0.8, 0.8 } or nil end
	Section("This level", { Gray(ns.Levels.Line()), Gray(ns.Insight.SourcesLine()), Gray(ns.Insight.QuestLogLine()),
		Gray(ns.Insight.DungeonLine()) })

	local classQuest = ns.ClassQuests and ns.ClassQuests.Line()
	Section("Here", { Gray(ns.Deaths.ZoneLine()), classQuest and { classQuest, 1, 0.82, 0 } or nil })

	local classLines = { Gray(ns.PlayerLevel() >= ns.Talents.FirstLevel() and ns.Talents.PlanLine() or nil),
		Gray(ns.Legacy and ns.Legacy.Line() or nil) }
	if ns.Warlock and ns.Warlock.Is() then
		classLines[#classLines + 1] = Gray(ns.Warlock.DemonLine())
		classLines[#classLines + 1] = Gray(ns.Warlock.GrimoireLine())
	end
	if IsHunter() then
		for _, line in ipairs(Bar.PetSkillLines()) do classLines[#classLines + 1] = Gray(line) end
	end
	-- (classLines can have holes: count up to the highest index)
	local packed = {}
	for i = 1, table.maxn(classLines) do packed[#packed + 1] = classLines[i] end
	Section(UnitClass("player") or "Class", packed)

	if ns.Professions then
		local profLines = {}
		if ns.db.options.trainerReminder then
			for _, t in ipairs(ns.Professions.TooltipLines()) do profLines[#profLines + 1] = Gray(t) end
		end
		if ns.ProfGuide and ns.db.options.profTips then
			for _, t in ipairs(ns.ProfGuide.TooltipLines()) do profLines[#profLines + 1] = Gray(t) end
		end
		Section("Professions", profLines)
	end

	local goods = ns.Helpers.TradeGoodsLine()
	local inn = ns.Session.NearestInn()
	local tent = ns.Upkeep.TentLine()
	Section("Stopping for the night", {
		inn and Gray(string.format("Nearest inn: %s, %s away (menu > Point the arrow to).", inn.name, U.FormatDistance(inn.yards))) or nil,
		Gray(ns.Upkeep.RestLine()),
		tent and { tent, 0.4, 0.87, 0.4 } or nil,
		goods and Gray("Trade goods to sell: " .. goods .. ".") or nil,
	})
	return sections
end

-- The icon bar says the rest itself, each piece on its own, and the window has it all: what's next, how this level goes and
-- where to stop.
function Bar.Summary()
	local out = {}
	local p = ns.Loop and ns.Loop.On() and ns.Loop.Plan()
	local hub = p and ns.Loop.Hubs(1, p)[1]
	if hub then
		local leg = ns.Loop.LegLine(hub.leg)
		out[#out + 1] = { title = "Next stop", lines = { { ns.Loop.HubTitle(hub) .. (leg and ("  |cff7fb2ff" .. leg .. "|r") or ""), 1, 1, 1 } } }
	end
	local s = ns.Session.Stats() or {}
	local lines = { { ns.Levels.Line(), 1, 1, 1 } }
	if s.timeToLevel then lines[#lines + 1] = { "Next level in about " .. U.FormatDuration(s.timeToLevel) .. (s.byLoop and " with your loop." or " at this pace."), 1, 1, 1 } end
	local log = ns.Insight.QuestLogLine()
	if log then lines[#lines + 1] = { log, 0.8, 0.8, 0.8 } end
	out[#out + 1] = { title = "This level", lines = lines }
	local inn, rest = ns.Session.NearestInn(), ns.Upkeep.RestLine()
	if inn or rest then
		out[#out + 1] = { title = "Stopping for the night", lines = { { rest or string.format("Nearest inn: %s, %s away.", inn.name, U.FormatDistance(inn.yards)), 0.8, 0.8, 0.8 } } }
	end
	return out
end

local function ShowTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -4)
	if GameTooltip.SetMinimumWidth then GameTooltip:SetMinimumWidth(340) end
	GameTooltip:AddLine("Marching Orders", 1, 0.82, 0)
	for _, sec in ipairs(ns.db.options.barIcons ~= false and Bar.Summary() or Bar.TooltipSections()) do
		if sec.title then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(sec.title, 1, 0.82, 0)
		end
		for _, l in ipairs(sec.lines) do GameTooltip:AddLine(l[1], l[2], l[3], l[4], true) end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Drag to move. Settings > Companion bar hides it.", 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

function Bar.ShowTip()
	if f then ShowTip(f) end
end

-- Wild beasts on this continent that teach your pet's family a rank it doesn't have yet.
function Bar.PetSkillLines()
	local out = {}
	for _, t in ipairs(ns.Pet.SkillTips()) do out[#out + 1] = ns.Pet.SkillLine(t) end
	return out
end

-- Icon bar: each piece is an icon and its text; it glows when it needs you,
-- its tooltip says just that piece, and a click opens its Journal page. The book on the left opens
-- the Journal; hovering it shows the full summary. Options > Icon bar switches back to plain text.
local buttons = {}
local logo

local function Pulse(tex)
	local ag = tex.CreateAnimationGroup and tex:CreateAnimationGroup()
	if not ag then return nil end
	local a = ag:CreateAnimation("Alpha")
	if a then
		a:SetFromAlpha(0.25)
		a:SetToAlpha(0.95)
		a:SetDuration(0.7)
	end
	ag:SetLooping("BOUNCE")
	return ag
end

local function PassDrag(b)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", ns.Protect(function() if not ns.db.options.locked then f:StartMoving() end end))
	b:SetScript("OnDragStop", ns.Protect(function()
		f:StopMovingOrSizing()
		T.SavePosition(f, ns.db.bar)
	end))
end

local function SegButton(i)
	if buttons[i] then return buttons[i] end
	local b = CreateFrame("Button", nil, f)
	b:SetHeight(22)
	local glow = b:CreateTexture(nil, "BACKGROUND")
	glow:SetSize(34, 34)
	glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	glow:SetBlendMode("ADD")
	b.glow = glow
	b.pulse = Pulse(glow)
	local icon = ns.Kit.FramedIcon(b, 20) -- the game's own bronze icon frame
	icon:SetPoint("LEFT", 0, 0)
	b.icon = icon
	glow:SetPoint("CENTER", icon, "CENTER", 0, 0)
	b.text = T.Text(b, "GameFontHighlight")
	b.text:SetPoint("LEFT", b, "LEFT", 27, 0)
	b.text:SetWordWrap(false)
	b:SetScript("OnEnter", ns.Protect(function(self)
		if not self.seg then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -4)
		GameTooltip:AddLine(U.StripColors(self.seg.text), 1, 0.82, 0)
		if self.seg.tip then GameTooltip:AddLine(self.seg.tip, 1, 1, 1, true) end
		if self.tab then GameTooltip:AddLine("Click: open the Journal", 0.6, 0.6, 0.6) end
		GameTooltip:Show()
	end))
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", ns.Protect(function(self) if ns.Journal then ns.Journal.Open(self.tab or "today") end end))
	PassDrag(b)
	buttons[i] = b
	return b
end

local function Logo()
	if logo then return logo end
	logo = CreateFrame("Button", nil, f)
	logo:SetSize(22, 22)
	local tex = ns.Kit.FramedIcon(logo, 22)
	tex:SetPoint("CENTER")
	ns.Kit.SetIcon(tex, "Interface\\Icons\\INV_Misc_Book_09")
	local hl = logo:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.2)
	logo:SetScript("OnEnter", ns.Protect(function(self)
		ShowTip(self)
		GameTooltip:AddLine("Click: open the Marching Orders Journal", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end))
	logo:SetScript("OnLeave", function() GameTooltip:Hide() end)
	logo:SetScript("OnClick", ns.Protect(function() if ns.Journal then ns.Journal.Toggle() end end))
	PassDrag(logo)
	return logo
end

local function LayoutIcons(segs)
	local lg = Logo()
	lg:Show()
	lg:ClearAllPoints()
	lg:SetPoint("LEFT", f, "LEFT", 8, 0)
	local x = 8 + 22 + 14
	for i, seg in ipairs(segs) do
		local b = SegButton(i)
		local kind = ns.Journal and ns.Journal.KINDS[seg.kind or ""]
		b.seg, b.tab = seg, kind and kind[2] or "today"
		ns.Kit.SetIcon(b.icon, kind and kind[1] or "Interface\\Icons\\INV_Misc_Note_01")
		b.text:SetText(seg.text)
		local tw = Num(b.text.GetStringWidth and b.text:GetStringWidth()) or (#U.StripColors(seg.text) * 7)
		local w = 27 + tw
		b:SetWidth(w)
		b:ClearAllPoints()
		b:SetPoint("LEFT", f, "LEFT", x, 0)
		b:Show()
		local red = seg.text:find("|cffff6666", 1, true)
		local gold = not red and seg.text:find("|cffffd100", 1, true)
		b.glow:SetShown(red or gold and true or false)
		if red then b.glow:SetVertexColor(1, 0.25, 0.25) else b.glow:SetVertexColor(1, 0.82, 0) end
		if b.pulse then
			if red then b.pulse:Play() else b.pulse:Stop() b.glow:SetAlpha(0.45) end
		end
		x = x + w + 16
	end
	for i = #segs + 1, #buttons do buttons[i]:Hide() end
	return x - 16 + 10
end

local function Build()
	f = T.Panel("MarchingOrdersBar", UIParent)
	f:SetHeight(30)
	f:SetFrameStrata("MEDIUM")
	f.text = T.Text(f, "GameFontHighlight")
	f.text:SetPoint("CENTER", 0, 0)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", ns.Protect(function(self)
		if not ns.db.options.locked then self:StartMoving() end
	end))
	f:SetScript("OnDragStop", ns.Protect(function(self)
		self:StopMovingOrSizing()
		T.SavePosition(self, ns.db.bar)
	end))
	f:SetScript("OnEnter", ShowTip)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	T.RestorePosition(f, ns.db.bar, { "TOP", UIParent, "TOP", 0, -4 })
end

-- Saved with the character so a review can see what the bar showed and which game calls exist.
local function Diagnose(text, atLogout)
	local d = ns.char.diag or {}
	ns.char.diag = d
	d.bar, d.at, d.version = text, time(), ns.version
	d.api = d.api or {}
	for _, name in ipairs({ "GetPetHappiness", "GetPetExperience", "GetPetFoodTypes", "GetNumTalentTabs", "GetTalentInfo",
		"UnitCharacterPoints", "GetMerchantItemInfo", "GetInventoryItemID", "UnitClassification" }) do
		d.api[name] = _G[name] ~= nil
	end
	d.unspent = ns.Talents.Unspent()
	d.talent = ns.Talents.Next()
	d.petOut = UnitExists and UnitExists("pet") and true or false
	d.callPet = ns.Macros.KnownLike and ns.Macros.KnownLike("Call Pet") or nil
	for _, name in ipairs({ "C_SpecializationInfo", "C_ClassTalents", "C_Traits", "C_PetInfo", "C_StableInfo", "PetFrame",
		"GetNumUnspentTalents", "GetUnspentTalentPoints", "GetPetLoyalty", "GetPetTrainingPoints", "HasPetUI",
		"PlayerTalentFrame", "C_Talent", "GetPetActionInfo", "GetStablePetFoodTypes", "C_UnitAuras" }) do
		d.api[name] = _G[name] ~= nil
	end
	d.keys = {}
	for _, name in ipairs({ "C_SpecializationInfo", "C_ClassTalents", "C_PetInfo", "C_StableInfo", "C_Talent" }) do
		local t = _G[name]
		if type(t) == "table" then
			local keys = {}
			for k in pairs(t) do if type(k) == "string" then keys[#keys + 1] = k end end
			table.sort(keys)
			d.keys[name] = table.concat(keys, " "):sub(1, 1500)
		end
	end
	d.petSpells = ns.Macros.Matching and ns.Macros.Matching({ "Pet", "Beast", "Tame", "Call", "Dismiss" }) or nil
	d.ammo = ns.Helpers.AmmoCount()
	local hp = UnitHealth and UnitHealth("player")
	d.hpReadable = U.AreNumbers(hp) and true or false
	d.closeCalls = #(ns.char.closeCalls or {})
	-- At logout the bags and spellbook are already gone (shards read 0): keep the last minute's reading.
	if ns.Warlock and not atLogout then ns.Warlock.Diagnose(d) end
	if ns.Professions and not atLogout then ns.Professions.Diagnose(d) end
	if ns.ProfGuide and not atLogout then ns.ProfGuide.Diagnose(d) end
	if IsHunter() and not atLogout then ns.Pet.Diagnose(d) end
	if ns.Legacy and not atLogout then ns.Legacy.Diagnose(d) end
	if ns.Fights and not atLogout then ns.Fights.Diagnose(d) end
	local waitingQuests = {}
	for _, e in ipairs(ns.ClassQuests and ns.ClassQuests.Waiting() or {}) do waitingQuests[#waitingQuests + 1] = e[2] end
	d.classQuests = table.concat(waitingQuests, ", ")
	d.menuUtil = MenuUtil ~= nil and MenuUtil.CreateContextMenu ~= nil
	d.menuKind, d.menuOpens = ns.db.menuKind, ns.db.menuOpens
	d.minimapAngle = ns.db.minimap and ns.db.minimap.angle
	local plan, how = ns.Talents.Plan()
	d.plan = plan and (plan.spec .. " (" .. how .. (ns.Talents.OffPlan() and ", off plan" or "") .. ")") or nil
	d.castCheck = ns.char.castCheck and string.format("%d/%d", ns.char.castCheck.readable, ns.char.castCheck.seen) or nil
	-- Most-cast spells, top 15: "Shadow Bolt 120, Corruption 80...".
	local by = ns.char.castCheck and ns.char.castCheck.by
	if by then
		-- ranks of one spell count together ("Shadow Bolt 119", not 111 and 8)
		local spellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
		local byName, list = {}, {}
		for id, n in pairs(by) do
			local ok, name = pcall(spellName, id)
			name = ok and type(name) == "string" and name or tostring(id)
			if not byName[name] then
				byName[name] = { name = name, n = 0 }
				list[#list + 1] = byName[name]
			end
			byName[name].n = byName[name].n + n
		end
		table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
		local parts = {}
		for i = 1, math.min(15, #list) do parts[#parts + 1] = string.format("%s %d", list[i].name, list[i].n) end
		d.casts = table.concat(parts, ", ")
	end
	local due = ns.Helpers.TrainableSpells(ns.PlayerLevel())
	if due and not atLogout then
		local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
		local names = {}
		for i = 1, math.min(20, #due) do
			local ok, n = pcall(nameOf, due[i])
			names[#names + 1] = (ok and type(n) == "string" and n or "?") .. ":" .. due[i]
		end
		d.trainable = table.concat(names, ", ")
	end
	d.project = WOW_PROJECT_ID
	d.mood = ns.Pet.Mood()
	d.diets = table.concat(ns.Pet.Diets(), ",")
	-- At logout the talent data is already gone: keep the
	-- last reading.
	if not atLogout then
		local ranks, free = ns.Talents.Traits()
		d.traitUnspent = free
		local talentCount = 0
		for _ in pairs(ranks or {}) do talentCount = talentCount + 1 end
		d.traitTalents = talentCount
		d.traitRead = ns.Talents.lastRead
	end
	d.callPetKnown = ns.Macros.KnownID(883)
	-- bandages and potions by name
	if not atLogout then
		local kit = {}
		for _, word in ipairs({ "Bandage", "Potion" }) do
			for _, it in ipairs(ns.Helpers.BagNamed(word)) do kit[#kit + 1] = it.name .. ":" .. it.id .. "x" .. it.count end
		end
		d.firstAid = #kit > 0 and table.concat(kit, ", ") or "none"
		local skipped = {}
		local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
		for id in pairs(ns.char.skipped or {}) do
			local ok, n = pcall(nameOf, id)
			skipped[#skipped + 1] = (ok and type(n) == "string" and n or "?") .. ":" .. id
		end
		d.skipped = table.concat(skipped, ", ")
		-- which MO macros are on the action bars
		local on, bars = ns.Macros.OnBars and ns.Macros.OnBars(), {}
		for name, slot in pairs(on or {}) do
			if name:find("^MO ") then bars[#bars + 1] = name .. ":" .. slot end
		end
		table.sort(bars)
		d.onBars = on and table.concat(bars, ", ") or "unreadable"
	end
	d.map = (ns.GetPlayerMapPos())
	d.mapName = ns.MapName(d.map)
end

-- The review snapshot (char.diag) reads talents, the pet book, trainer lists and API tables: too much
-- for every 2-second refresh. It runs at most once a minute, and always at logout.
local lastText, lastDiag = "", -1000
function Bar.Diagnose(atLogout)
	lastDiag = GetTime()
	pcall(Diagnose, lastText, atLogout)
end

function Bar.Refresh()
	if not (f and f:IsShown()) then return end
	local segs = Bar.Segments()
	local parts = {}
	for _, seg in ipairs(segs) do parts[#parts + 1] = seg.text end
	local text = table.concat(parts, SEP)
	lastText = text
	if GetTime() - lastDiag >= 60 then Bar.Diagnose() end
	if ns.db.options.barIcons ~= false then
		f.text:SetText("")
		f.text:Hide()
		f:SetWidth(math.max(120, LayoutIcons(segs)))
	else
		f.text:Show()
		f.text:SetText(text)
		if logo then logo:Hide() end
		for _, b in ipairs(buttons) do b:Hide() end
		local w = f.text.GetStringWidth and Num(f.text:GetStringWidth()) or 300
		f:SetWidth(math.max(120, w + 32))
	end
	f:SetHeight(ns.db.options.barIcons ~= false and 30 or 26)
	f:SetAlpha(text == "" and 0 or (ns.db.options.opacity or 0.9))
	ns.Theme.SetFit(f, "scale")
end

function Bar.SetShown(show)
	ns.db.options.bar = show and true or false
	if show then
		if not f then Build() end
		f:Show()
		Bar.Refresh()
	elseif f then
		f:Hide()
	end
end

function Bar.ResetPosition()
	ns.db.bar.point = nil
	if f then T.RestorePosition(f, ns.db.bar, { "TOP", UIParent, "TOP", 0, -4 }) end
end

for _, msg in ipairs({ "MarchingOrders_Changed", "UNIT_HAPPINESS", "UNIT_PET", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED" }) do
	ns:On(msg, function() Bar.Refresh() end)
end

ns:On("MarchingOrders_Ready", function()
	if ns.db.options.bar then Bar.SetShown(true) end
	C_Timer.NewTicker(2, ns.Protect(Bar.Refresh))
end)
ns:On("PLAYER_LOGOUT", function() Bar.Diagnose(true) end)
