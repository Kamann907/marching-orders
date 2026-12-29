-- Marching Orders Journal: Road to 60. Your mount fund, how your levels went, and what every level ahead brings.
local _, ns = ...
local U, K, J = ns.Util, ns.Kit, ns.Journal

local function MountCard()
	local m = ns.Road.Mount()
	local level = ns.PlayerLevel()
	local have = K.Num(GetMoney and GetMoney()) or 0
	if m.free then
		return { icon = m.icon, title = m.name, badge = level >= 40 and "ready now" or ("at level " .. m.level), badgeColor = level >= 40 and K.green or K.body,
			body = m.text, accent = level >= 40 and K.green or nil }
	end
	local cost, honored = ns.Road.Price(m)
	local need = cost - have
	local lines = {}
	local t = ns.RidingTrainers and ns.RidingTrainers[ns.Road.Race()]
	local who = t and string.format("%s in %s", t[4], ns.MapName(t[1])) or "your race's riding trainer"
	if need <= 0 then
		lines[1] = level >= m.level and ("You have the gold. Learn " .. m.skill .. " from " .. who .. ".")
			or string.format("You already have the gold. Keep %s aside until level %d, then see %s.", ns.Helpers.Money(cost), m.level, who)
	else
		lines[1] = string.format("%s costs %s%s. |cffffffff%s|r to go.", m.skill, ns.Helpers.Money(cost), m.level == 40 and ", first mount included" or "", ns.Helpers.Money(need))
		lines[2] = ns.Road.When(need)
	end
	local earn, keep = ns.Road.Pace()
	if earn then
		lines[#lines + 1] = string.format("|cffa89a86You earn about %s an hour and %s.|r", ns.Helpers.Money(math.floor(earn)), ns.Road.KeepLine(earn, keep))
	else
		lines[#lines + 1] = "|cffa89a86MarchingOrders starts timing your gold now: your pace shows after half an hour of play.|r"
	end
	lines[#lines + 1] = honored and "|cffa89a86Your 10% off for being honored with their people is in that price.|r"
		or string.format("|cffa89a86Honored with the trainer's city takes 10%% off (%s).|r", ns.Helpers.Money(m.honored))
	local goods = ns.Helpers.TradeGoodsLine()
	return { icon = m.icon, title = m.name, badge = "level " .. m.level, badgeColor = K.body, accent = need <= 0 and K.green or K.gold, body = table.concat(lines, "\n"),
		progress = { value = math.min(have, cost), max = cost, color = need <= 0 and K.green or { 0.95, 0.72, 0.18 },
			text = string.format("%s of %s", ns.Helpers.Money(have), ns.Helpers.Money(cost)) },
		buttons = need <= 0 and level >= m.level and not m.quest and { { label = ns.Trip.On() and "Stop the trip" or "Take me there", fn = function() if ns.Trip.On() then ns.Trip.Stop() else ns.Trip.Start() end J.Render() end,
			tip = "Your mount, and whatever else you need in town, in the quickest order." }, { label = "What else is on it", fn = function() J.Open("professions") end } } or need > 0 and ns.GoldSpots and { { label = "Where to farm gold", fn = function() J.Open("gold") end, tip = goods and ("In your bags already: " .. goods .. ".") or "The best spots for your level, with a live count." } } or nil }
end

local function LevelChart(level)
	local hist = ns.Levels.History() or {}
	local list = {}
	for lvl = math.max(1, level - 13), level do
		local l = hist[lvl]
		if l and l.t and l.t > 60 then
			local d = l.d or 0
			local mins = math.floor(l.t / 60 + 0.5)
			list[#list + 1] = {
				value = l.t, foot = tostring(lvl), top = mins >= 60 and string.format("%dh%02d", math.floor(mins / 60), mins % 60) or (mins .. "m"),
				color = lvl == level and K.gold or d >= 3 and K.red or K.blue, mark = d > 0 and "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" or nil,
				tip = { "Level " .. lvl .. (lvl == level and " (so far)" or ""), { U.FormatDuration(l.t), string.format("%d quests", l.q or 0), string.format("%d death%s", d, d == 1 and "" or "s") } },
			}
		end
	end
	return list
end

J.Pages.road = function()
	local level = ns.PlayerLevel()
	K.Card(MountCard())
	ns.Safe(J.MoneyCards)
	local chart = LevelChart(level)
	if #chart >= 2 then
		local _, avg = ns.Levels.Averages()
		K.Header("How your levels went", avg and ("about " .. U.FormatDuration(avg) .. " a level lately") or nil)
		K.Chart("Time on each level. A skull means you died there; red is three or more. Hover for details.", chart, 168)
	end
	if level >= 60 then
		K.Header("The road ahead")
		K.Card({ icon = K.Path("Spell_Holy_SurgeOfLight"), title = "Level 60", body = "You made it.", accent = K.green })
		return
	end
	K.Header("The road ahead", (60 - level) .. " levels to go")
	local shown = 0
	for lvl = level + 1, 60 do
		local stop = ns.Road.At(lvl)
		-- the next ten in full, after that only the big moments
		if stop and (lvl <= level + 10 or stop.weight >= 40) then
			shown = shown + 1
			K.Stop(lvl, { icon = stop.icon, title = stop.title, body = stop.body, chips = stop.chips, art = stop.art }, lvl == level + 1)
		end
	end
	if shown == 0 then K.Quiet("Nothing on file for the levels ahead.") end
end
