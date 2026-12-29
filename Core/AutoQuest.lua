-- Marching Orders: accepts and hands in quests for you: the ones of your loop while the planner is on, else the ones on the loaded
-- route. Hold Shift while talking to an NPC to do it by hand. Reward choices are left to the player.
local _, ns = ...

local AutoQuest = {}
ns.AutoQuest = AutoQuest

-- (next to RestedXP the planner still does its own quests: you started it)
local function Planner() return ns.Loop and ns.Loop.On() and ns.Loop.Plan() ~= nil end
local function On()
	return ns.db.options.autoQuest and (Planner() or not ns.HelperMode()) and not (IsShiftKeyDown and IsShiftKeyDown())
end
local function WantsAccept(id)
	if Planner() then return ns.Loop.Wants("get", id) end
	return ns.Route.WantsAccept(id)
end
local function WantsTurnin(id)
	if Planner() then return ns.Loop.Wants("hand", id) end
	return ns.Route.WantsTurnin(id)
end

local function Num(v)
	return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v or nil
end

local function CurrentQuest()
	return Num(GetQuestID and GetQuestID())
end

-- Gossip window (modern NPC dialog): hand in finished route quests first, then pick up route quests.
ns:On("GOSSIP_SHOW", function()
	if not On() or not C_GossipInfo then
		return
	end
	for _, q in ipairs(C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}) do
		local id = Num(q.questID)
		if id and q.isComplete and WantsTurnin(id) then
			return C_GossipInfo.SelectActiveQuest(id)
		end
	end
	for _, q in ipairs(C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}) do
		local id = Num(q.questID)
		if id and WantsAccept(id) then
			return C_GossipInfo.SelectAvailableQuest(id)
		end
	end
end)

-- The talk in between: somebody with wares, training or flights and nothing else to say opens right
-- away; somebody with several things to offer only when your loop is here for one of them. Never when they have a quest for you.
-- What a line is for: its little picture says it, or its words.
local PICTURE = { [132050] = "bank", [132052] = "home", [132057] = "fly", [132058] = "train", [132060] = "shop" }
local WORDS = { { "i can fly", "fly" }, { "a ride", "fly" }, { "like to train", "train" }, { "seek training", "train" }, { "browse your goods", "shop" }, { "want to buy", "shop" }, { "my deposit box", "bank" }, { "this inn your home", "home" } }
local FOR = { train = "train", rank = "train", learn = "train", mount = "train", sell = "shop", buy = "shop", ammo = "shop", bank = "bank", home = "home", path = "fly" }
local function LineFor(o)
	local kind = PICTURE[Num(o.icon) or 0]
	local words = (ns.Util.SafeString(o.name) or ""):lower()
	for _, w in ipairs(WORDS) do if not kind and words:find(w[1], 1, true) then kind = w[2] end end
	return kind
end
local skippedAt = -10
function AutoQuest.SkipTalk()
	if not ns.db.options.skipTalk or (IsShiftKeyDown and IsShiftKeyDown()) or not (C_GossipInfo and C_GossipInfo.GetOptions) or GetTime() - skippedAt < 0.5 then return end
	if #(C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}) > 0 then return end
	for _, q in ipairs(C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}) do if q.isComplete then return end end
	local list, want = C_GossipInfo.GetOptions() or {}, {}
	local target = ns.Waypoint.Target()
	if target and target.flight then want.fly = true end
	for _, e in ipairs(ns.Loop.TownStop()) do want[FOR[e.key:match("^%a+")] or "none"] = true end
	for _, o in ipairs(list) do
		local kind = LineFor(o)
		if kind and (want[kind] or #list == 1 and kind ~= "home") then
			skippedAt = GetTime()
			if Num(o.gossipOptionID) and C_GossipInfo.SelectOption then C_GossipInfo.SelectOption(o.gossipOptionID)
			elseif Num(o.orderIndex) and C_GossipInfo.SelectOptionByIndex then C_GossipInfo.SelectOptionByIndex(o.orderIndex) end
			return kind
		end
	end
end
ns:On("GOSSIP_SHOW", AutoQuest.SkipTalk)

-- Older-style quest greeting (NPCs with several quests and no gossip).
ns:On("QUEST_GREETING", function()
	if not On() then
		return
	end
	for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
		local _, complete = GetActiveTitle(i)
		local id = GetActiveQuestID and Num(GetActiveQuestID(i))
		if complete and id and WantsTurnin(id) then
			return SelectActiveQuest(i)
		end
	end
	for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
		local id = GetAvailableQuestInfo and Num(select(5, GetAvailableQuestInfo(i)))
		if id and WantsAccept(id) then
			return SelectAvailableQuest(i)
		end
	end
end)

local told = {}
local function TellOnce(id, fmt, ...)
	if told[id] then
		return
	end
	told[id] = true
	ns.Print(fmt, ...)
end

ns:On("QUEST_DETAIL", function()
	local id = CurrentQuest()
	if not (On() and id and WantsAccept(id) and not ns.OnQuest(id)) then
		return
	end
	if ns.Route.AcceptByHand(id) then
		-- Escorts start walking the moment you accept: let the player eat, drink and get ready.
		TellOnce(id, "%s starts as soon as you accept. Get ready, then accept it yourself.",
			ns.QuestTitle(id) or "This quest")
		return
	end
	AcceptQuest()
end)

-- Quests that cost gold to hand in are left to the player.
local function GoldCost()
	return Num(GetQuestMoneyToGet and GetQuestMoneyToGet()) or 0
end

ns:On("QUEST_PROGRESS", function()
	local id = CurrentQuest()
	if not (On() and id and WantsTurnin(id) and IsQuestCompletable()) then
		return
	end
	local cost = GoldCost()
	if cost > 0 then
		TellOnce(-id, "%s costs %s to turn in. Turn it in yourself if you want to pay.",
			ns.QuestTitle(id) or "This quest", AutoQuest.Money(cost))
		return
	end
	CompleteQuest()
end)

ns:On("QUEST_COMPLETE", function()
	local id = CurrentQuest()
	if not (On() and id and WantsTurnin(id)) then
		return
	end
	local choices = Num(GetNumQuestChoices()) or 0
	if choices <= 1 then
		GetQuestReward(1)
	else
		ns.Print("Pick your reward for %s.", ns.QuestTitle(id) or "this quest")
		AutoQuest.ReportChoices(choices)
	end
end)

-- Vendor value of each reward choice, so "none of these are upgrades" has an easy answer.
local function SellPrice(link)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not (link and info) then
		return nil
	end
	local ok, price = pcall(function() return select(11, info(link)) end)
	return ok and Num(price) or nil
end

local function Money(copper) return ns.Helpers.Money(copper) end
AutoQuest.Money = Money

-- Auction house price from Auctionator, when it's installed and has scanned the item.
local function AuctionPrice(link)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (link and api and api.GetAuctionPriceByItemLink) then
		return nil
	end
	local ok, price = pcall(api.GetAuctionPriceByItemLink, "MarchingOrders", link)
	return ok and Num(price) or nil
end
AutoQuest.AuctionPrice = AuctionPrice

function AutoQuest.ReportChoices(choices)
	local best, bestValue
	local lines = {}
	for i = 1, choices do
		local link = GetQuestItemLink and GetQuestItemLink("choice", i)
		local name = link or (GetQuestItemInfo and GetQuestItemInfo("choice", i)) or ("Choice " .. i)
		local price, ah = SellPrice(link), AuctionPrice(link)
		lines[i] = { name = ns.Util.SafeString(name) or ("Choice " .. i), price = price, ah = ah }
		-- Worth the most: the auction price when Auctionator knows it and it beats the vendor.
		local value = math.max(price or 0, ah or 0)
		if value > 0 and (not bestValue or value > bestValue) then
			best, bestValue = i, value
		end
	end
	for i, l in ipairs(lines) do
		local worth = {}
		if l.price then
			worth[#worth + 1] = "sells for " .. Money(l.price)
		end
		if l.ah and l.ah > (l.price or 0) then
			worth[#worth + 1] = "auction about " .. Money(l.ah)
		end
		ns.Line(string.format("%d. %s%s%s", i, l.name,
			#worth > 0 and ("  -  " .. table.concat(worth, ", ")) or "",
			i == best and "  |cff66dd66(best to sell)|r" or ""))
	end
	return best
end
