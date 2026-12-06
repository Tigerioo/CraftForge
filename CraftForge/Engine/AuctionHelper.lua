-- CraftForge Engine/AuctionHelper.lua
-- Forever 1.60.1 Brainless 1-Button AH Buyer Engine:
--   * Multi-path Blizzard CommoditiesBuyFrame quantity auto-fill (SetQuantitySelected + QuantityInput + Event)
--   * Exact multi-tier orderbook total price & partial-stock calculation
--   * Hardware-click-safe 1-button sequential buy loop:
--       Auto-load #1 -> [1/2] StartCommoditiesPurchase -> COMMODITY_PRICE_UPDATED -> [2/2] ConfirmCommoditiesPurchase
--       (or 1-click PlaceBid for non-commodity items) -> COMMODITY_PURCHASE_SUCCEEDED -> sessionBought (mail-aware) -> auto-load next!
--   * Automatic bag reconciliation once items are looted from mailbox
--   * Auctionator shopping list export & 1-click Merchant vendor mat purchasing

local _, ns = ...

local AuctionHelper = {}
ns.AuctionHelper = AuctionHelper

local ipairs, pairs, max, min, floor, tonumber, tostring = ipairs, pairs, math.max, math.min, math.floor, tonumber, tostring

local searching = {}       -- [itemID] = desiredQuantity
local keyWait = nil        -- itemID waiting on ITEM_KEY_ITEM_INFO_RECEIVED
local pending = nil        -- { itemID, qty, wire, token }
local waiting = nil        -- queued next search { itemID, qty }
local reqToken = 0

local readyListing = nil   -- { itemID, isCommodity, unitPrice, buyQty, totalCopper, stock, auctionID, buyoutAmount, rows }
local quotePending = nil   -- { itemID, qty, maxTotal, token } waiting on COMMODITY_PRICE_UPDATED
local quoteReady = nil     -- { itemID, qty, unitPrice, totalPrice } ready for hardware ConfirmCommoditiesPurchase
local inFlightBuy = nil    -- { itemID, qty, totalPrice } waiting on COMMODITY_PURCHASE_SUCCEEDED
local emptyItems = {}      -- [itemID] = true when 0 listings on AH this session
local skippedItems = {}    -- [itemID] = true when user skips out-of-stock item this session
local sessionBought = {}   -- [itemID] = { qty = N, baseHave = bagCountAtFirstBuy }
local lastFilled = nil     -- { itemID, qty, token }
local fillToken = 0

local function frameShown(f)
	return type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() and true or false
end

function AuctionHelper.IsAHOpen()
	return frameShown(AuctionHouseFrame) or frameShown(AuctionFrame)
end

function AuctionHelper.CanNativeSearch()
	local AH = C_AuctionHouse
	if not (frameShown(AuctionHouseFrame) and AH and AH.MakeItemKey and AH.GetItemKeyInfo) then
		return false
	end
	return AuctionHouseFrame.SelectBrowseResult ~= nil
end

function AuctionHelper.HasAuctionator()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	return (api and (api.CreateShoppingList or api.MultiSearchAdvanced)) and true or false
end

local function throttleReady()
	local AH = C_AuctionHouse
	if not (AH and AH.IsThrottledMessageSystemReady) then return true end
	return AH.IsThrottledMessageSystemReady() and true or false
end

function AuctionHelper.IsBusy()
	return pending ~= nil or waiting ~= nil or quotePending ~= nil or inFlightBuy ~= nil or not throttleReady()
end

---------------------------------------------------------------------------
-- Blizzard CommoditiesBuyFrame Real Quantity Auto-Fill (Fixes stuck-at-1 bug)
---------------------------------------------------------------------------

local function applyCommodityQuantityNow(qty)
	qty = max(1, floor(tonumber(qty) or 1))
	local F = _G.AuctionHouseFrame
	if not F then return false end
	local applied = false

	local cbf = F.CommoditiesBuyFrame
	local bd = cbf and cbf.BuyDisplay
	if bd then
		-- 1. Blizzard CommoditiesBuyDisplayMixin:SetQuantitySelected
		if type(bd.SetQuantitySelected) == "function" then
			if pcall(bd.SetQuantitySelected, bd, qty) then applied = true end
		end
		-- 2. Direct QuantityInput widget (supports both QuantityInput:SetQuantity and EditBox:SetNumber)
		local qi = bd.QuantityInput
		if qi then
			if type(qi.SetQuantity) == "function" then
				if pcall(qi.SetQuantity, qi, qty) then applied = true end
			end
			local eb = qi.InputBox or qi
			if eb and type(eb.SetNumber) == "function" then
				if pcall(eb.SetNumber, eb, qty) then applied = true end
			elseif eb and type(eb.SetText) == "function" then
				if pcall(eb.SetText, eb, tostring(qty)) then applied = true end
			end
			if type(qi.OnTextChanged) == "function" then
				pcall(qi.OnTextChanged, qi)
			end
		end
		if type(bd.UpdateTotalPrice) == "function" then
			pcall(bd.UpdateTotalPrice, bd)
		end
		if type(bd.UpdateBuyButton) == "function" then
			pcall(bd.UpdateBuyButton, bd)
		end
	end

	-- 3. Notify Commodity list so right-side price tiers highlight the exact rows for `qty`
	local M = _G.AuctionHouseFrameMixin
	local ev = M and M.Event and M.Event.CommoditiesQuantitySelectionChanged
	if ev and F.TriggerEvent then
		if pcall(F.TriggerEvent, F, ev, qty) then applied = true end
	end
	return applied
end

function AuctionHelper.FillCommodityQuantity(itemID, qty)
	qty = max(1, floor(tonumber(qty) or 1))
	fillToken = fillToken + 1
	local myFill = fillToken
	lastFilled = { itemID = itemID, qty = qty, token = myFill }
	local ok = applyCommodityQuantityNow(qty)
	-- Re-apply after Blizzard's own COMMODITY_SEARCH_RESULTS_UPDATED reset pass finishes
	for _, delay in ipairs({ 0, 0.08, 0.22 }) do
		ns.After(delay, function()
			if lastFilled and lastFilled.token == myFill and AuctionHelper.IsAHOpen() then
				applyCommodityQuantityNow(qty)
			end
		end)
	end
	return ok
end

---------------------------------------------------------------------------
-- Session Purchased-in-Mail Reconciliation (Prevents double-buying before looting mail!)
---------------------------------------------------------------------------

local function currentBagCount(itemID)
	local C = ns.Compat
	if C and C.GetItemCounts then
		local bags = C.GetItemCounts(itemID, false)
		return bags or 0
	end
	return 0
end

local function recordSessionBought(itemID, qty)
	qty = floor(tonumber(qty) or 0)
	if not itemID or qty <= 0 then return end
	local rec = sessionBought[itemID]
	if not rec then
		sessionBought[itemID] = { qty = qty, baseHave = currentBagCount(itemID) }
	else
		rec.qty = rec.qty + qty
	end
end

function AuctionHelper.GetPendingInMail(itemID)
	local rec = sessionBought[itemID]
	if not rec then return 0 end
	local gained = max(0, currentBagCount(itemID) - (rec.baseHave or 0))
	local rem = max(0, (rec.qty or 0) - gained)
	if rem == 0 then
		sessionBought[itemID] = nil
	end
	return rem
end

function AuctionHelper.GetEffectiveMissing(item)
	if not item then return 0, 0 end
	local raw = max(0, floor(item.missing or 0))
	local inMail = AuctionHelper.GetPendingInMail(item.itemID)
	return max(0, raw - inMail), inMail
end

function AuctionHelper.HasSessionBought()
	for id in pairs(sessionBought) do
		if AuctionHelper.GetPendingInMail(id) > 0 then return true end
	end
	return false
end

function AuctionHelper.ClearSessionBought()
	sessionBought = {}
	skippedItems = {}
	emptyItems = {}
	ns.Fire("AH_SEARCH_STATE")
end

function AuctionHelper.SkipItem(itemID)
	if not itemID then return end
	skippedItems[itemID] = true
	if readyListing and readyListing.itemID == itemID then readyListing = nil end
	if quoteReady and quoteReady.itemID == itemID then quoteReady = nil end
	ns.Fire("AH_SEARCH_STATE")
end

function AuctionHelper.ClearSkips()
	skippedItems = {}
	emptyItems = {}
	ns.Fire("AH_SEARCH_STATE")
end

---------------------------------------------------------------------------
-- Multi-Tier Commodity Orderbook Exact Total Calculator
---------------------------------------------------------------------------

local function computeTieredCommodityCost(rows, desiredQty)
	local want = max(1, floor(tonumber(desiredQty) or 1))
	local rem = want
	local totalCopper = 0
	local totalStock = 0
	local firstPrice = nil
	for _, r in ipairs(rows or {}) do
		local up = tonumber(r.unitPrice) or 0
		local q = max(0, floor(tonumber(r.quantity) or 0))
		if up > 0 and q > 0 then
			if not firstPrice then firstPrice = up end
			totalStock = totalStock + q
			if rem > 0 then
				local take = min(rem, q)
				totalCopper = totalCopper + take * up
				rem = rem - take
			end
		end
	end
	local buyQty = min(want, totalStock)
	return buyQty, totalCopper, totalStock, firstPrice
end

AuctionHelper.ComputeTieredCommodityCost = computeTieredCommodityCost

---------------------------------------------------------------------------
-- Native AH Search & Preload Queue
---------------------------------------------------------------------------

local function openAHItem(itemID)
	local AH = C_AuctionHouse
	if not (AH and AH.MakeItemKey and AH.GetItemKeyInfo) then return false end
	local F = AuctionHouseFrame
	-- Ensure AH is on Buy tab if player was on Sell/Auctions tab
	local DM = _G.AuctionHouseFrameDisplayMode
	if DM and DM.Buy and F and F.GetDisplayMode and F.SetDisplayMode then
		local okM, mode = pcall(F.GetDisplayMode, F)
		if okM and mode ~= DM.Buy and mode ~= DM.CommoditiesBuy and mode ~= DM.ItemBuy then
			pcall(F.SetDisplayMode, F, DM.Buy)
		end
	end
	local key = AH.MakeItemKey(itemID)
	local info = AH.GetItemKeyInfo(key)
	if not info then
		keyWait = itemID
		return true
	end
	keyWait = nil
	local ctx = AuctionHouseSearchContext
	local alreadyUp = frameShown(info.isCommodity and F.CommoditiesBuyFrame or F.ItemBuyFrame)
	pcall(F.SelectBrowseResult, F, { itemKey = key, minPrice = 0, totalQuantity = 0 })
	if alreadyUp and ctx and F.RefreshSearchResults then
		pcall(F.RefreshSearchResults, F, info.isCommodity and ctx.BuyCommodities or ctx.BuyItems, key)
	end
	return true
end

local sendSearch
local function pumpQueue()
	if pending or not waiting or not throttleReady() or not AuctionHelper.CanNativeSearch() then return end
	local nextReq = waiting
	waiting = nil
	sendSearch(nextReq.itemID, nextReq.qty)
end

local function settlePending()
	pending = nil
	ns.Fire("AH_SEARCH_STATE")
	pumpQueue()
end

sendSearch = function(itemID, qty)
	reqToken = reqToken + 1
	local myToken = reqToken
	pending = { itemID = itemID, qty = qty, wire = false, token = myToken }
	searching[itemID] = qty
	emptyItems[itemID] = nil
	skippedItems[itemID] = nil
	if readyListing and readyListing.itemID ~= itemID then readyListing = nil end
	if quoteReady and quoteReady.itemID ~= itemID then quoteReady = nil end
	quotePending = nil
	ns.Fire("AH_SEARCH_STATE")

	openAHItem(itemID)

	-- Safety timeout so UI never stays locked if an item has zero listings
	ns.After(4.5, function()
		if pending and pending.token == myToken then
			settlePending()
		end
	end)
end

-- Public: Search an item in the open Auction House and auto-fill buy quantity
function AuctionHelper.SearchItem(itemID, quantity)
	quantity = max(1, floor(tonumber(quantity) or 1))
	if not AuctionHelper.IsAHOpen() then
		ns.Print("请先打开拍卖行窗口，再点击搜索材料。")
		return false
	end

	-- If already loaded on this exact commodity, refresh quantity fill immediately!
	if readyListing and readyListing.itemID == itemID and readyListing.isCommodity then
		local buyQty, totalCopper, stock = computeTieredCommodityCost(readyListing.rows, quantity)
		readyListing.buyQty = buyQty
		readyListing.totalCopper = totalCopper
		readyListing.stock = stock
		AuctionHelper.FillCommodityQuantity(itemID, max(1, buyQty))
		ns.Fire("AH_SEARCH_STATE")
		return true
	end

	if AuctionHelper.CanNativeSearch() then
		if pending or not throttleReady() then
			waiting = { itemID = itemID, qty = quantity }
			ns.Fire("AH_SEARCH_STATE")
			return true
		end
		sendSearch(itemID, quantity)
		return true
	end

	-- Fallback: Auctionator search
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.MultiSearchAdvanced then
		local name = ns.Compat.GetItemName(itemID)
		if name then
			pcall(api.MultiSearchAdvanced, "CraftForge", {
				{ searchString = name, isExact = true, quantity = quantity },
			})
			return true
		end
	end

	return false
end

---------------------------------------------------------------------------
-- Hardware-Click-Safe 1-Button Sequential Buy Pipeline
---------------------------------------------------------------------------

function AuctionHelper.GetReadyListing(itemID)
	if not readyListing then return nil end
	if itemID and readyListing.itemID ~= itemID then return nil end
	return readyListing
end

function AuctionHelper.GetItemBuyState(itemID, effectiveQty)
	effectiveQty = max(1, floor(tonumber(effectiveQty) or 1))
	if inFlightBuy and inFlightBuy.itemID == itemID then
		return "buying", inFlightBuy
	end
	if quotePending and quotePending.itemID == itemID then
		return "quoting", quotePending
	end
	if quoteReady and quoteReady.itemID == itemID then
		return "confirm", quoteReady
	end
	if pending and pending.itemID == itemID then
		return "searching", pending
	end
	if readyListing and readyListing.itemID == itemID then
		if readyListing.isCommodity then
			local buyQty, totalCopper, stock = computeTieredCommodityCost(readyListing.rows, effectiveQty)
			if buyQty <= 0 then return "empty", nil end
			readyListing.buyQty = buyQty
			readyListing.totalCopper = totalCopper
			readyListing.stock = stock
		end
		return "ready_buy", readyListing
	end
	if emptyItems[itemID] then
		return "empty", nil
	end
	return "idle", nil
end

-- Next unskipped item that still has effectiveMissing > 0
function AuctionHelper.GetNextMissingItem(missingItems)
	if not missingItems then return nil, 0, 0, 0 end
	local remKinds, skippedKinds = 0, 0
	local first = nil
	for _, item in ipairs(missingItems) do
		local eff = AuctionHelper.GetEffectiveMissing(item)
		if eff > 0 then
			remKinds = remKinds + 1
			if skippedItems[item.itemID] then
				skippedKinds = skippedKinds + 1
			elseif not first then
				first = item
			end
		end
	end
	return first, (first and 1 or 0), remKinds, skippedKinds
end

local function autoPreloadNext()
	if not AuctionHelper.IsAHOpen() then return end
	if ns.PriceEngine and ns.PriceEngine.IsScanning and ns.PriceEngine.IsScanning() then return end
	local rep = ns.FocusCompiler and ns.FocusCompiler.GetShoppingReport and ns.FocusCompiler.GetShoppingReport()
	if not (rep and rep.missingAH) then return end
	local nxt = AuctionHelper.GetNextMissingItem(rep.missingAH)
	if not nxt then
		ns.Print("本阶段拍卖行材料已全部下单买齐！请前往邮箱取信后开始冲级。")
		ns.Fire("AH_SEARCH_STATE")
		return
	end
	local eff = AuctionHelper.GetEffectiveMissing(nxt)
	if eff > 0 then
		ns.After(0.25, function()
			if AuctionHelper.IsAHOpen() and not pending and not quotePending and not inFlightBuy then
				AuctionHelper.SearchItem(nxt.itemID, eff)
			end
		end)
	end
end

-- Execute the exact next hardware-click step for `itemID`:
--   idle -> SearchItem (and auto-fill qty)
--   ready_buy (commodity) -> StartCommoditiesPurchase (hardware click #1 -> triggers COMMODITY_PRICE_UPDATED)
--   confirm (commodity) -> ConfirmCommoditiesPurchase (hardware click #2 -> instant buy + auto-advance!)
--   ready_buy (item) -> PlaceBid (single hardware click -> instant buyout + auto-advance!)
function AuctionHelper.ActOnItem(itemID, effectiveQty)
	effectiveQty = max(1, floor(tonumber(effectiveQty) or 1))
	if not AuctionHelper.IsAHOpen() then
		ns.Print("请先打开拍卖行窗口。")
		return false
	end

	local AH = C_AuctionHouse
	local state, data = AuctionHelper.GetItemBuyState(itemID, effectiveQty)
	local money = (ns.Compat and ns.Compat.GetMoney and ns.Compat.GetMoney()) or 0
	local itemName = (ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(itemID)) or ("物品 #" .. tostring(itemID))

	if state == "searching" or state == "quoting" or state == "buying" then
		return false
	end

	-- Step 2/2 (Commodity): Hardware-click ConfirmCommoditiesPurchase
	if state == "confirm" and data and AH and AH.ConfirmCommoditiesPurchase then
		if money > 0 and data.totalPrice > money then
			ns.Print("当前金币不足以支付 " .. ns.Compat.FormatMoney(data.totalPrice) .. "，已取消购买。")
			quoteReady = nil
			ns.Fire("AH_SEARCH_STATE")
			return false
		end
		inFlightBuy = { itemID = data.itemID, qty = data.qty, totalPrice = data.totalPrice }
		quoteReady = nil
		ns.Fire("AH_SEARCH_STATE")
		local ok = pcall(AH.ConfirmCommoditiesPurchase, data.itemID, data.qty, data.totalPrice)
		if not ok then
			inFlightBuy = nil
			ns.Print("确认购买未成功，请点击左侧拍卖行【购买】按钮完成。")
			ns.Fire("AH_SEARCH_STATE")
			return false
		end
		-- Safety timeout in case server drops event
		local snapBuy = inFlightBuy
		ns.After(4.0, function()
			if inFlightBuy == snapBuy then
				inFlightBuy = nil
				ns.Fire("AH_SEARCH_STATE")
			end
		end)
		return true
	end

	-- Step 1/2 (Commodity) or 1-Click (Non-Commodity Item)
	if state == "ready_buy" and data and AH then
		if data.isCommodity then
			local buyQty = max(1, min(effectiveQty, data.stock or effectiveQty))
			local _, totalCopper = computeTieredCommodityCost(data.rows, buyQty)
			if money > 0 and totalCopper > money then
				ns.Print("当前金币不足（需约 " .. ns.Compat.FormatMoney(totalCopper) .. "），已取消锁价。")
				return false
			end
			AuctionHelper.FillCommodityQuantity(itemID, buyQty)
			if AH.StartCommoditiesPurchase then
				reqToken = reqToken + 1
				local myTok = reqToken
				quotePending = { itemID = itemID, qty = buyQty, maxTotal = totalCopper * 1.35 + 200, token = myTok }
				ns.Fire("AH_SEARCH_STATE")
				local ok = pcall(AH.StartCommoditiesPurchase, itemID, buyQty)
				if not ok then
					quotePending = nil
					ns.Print("已自动填好数量 x" .. tostring(buyQty) .. "，请直接点击左侧【购买】按钮。")
					ns.Fire("AH_SEARCH_STATE")
					return false
				end
				ns.After(4.0, function()
					if quotePending and quotePending.token == myTok then
						quotePending = nil
						ns.Fire("AH_SEARCH_STATE")
					end
				end)
				return true
			end
		else
			-- Non-commodity item (e.g. Silver Rod / recipe / equipment): 1-click PlaceBid!
			local buyout = data.buyoutAmount
			if not (data.auctionID and buyout and buyout > 0) then
				ns.Print("【" .. itemName .. "】暂无一口价，请在左侧拍卖列表手动选择。")
				return false
			end
			if money > 0 and buyout > money then
				ns.Print("当前金币不足（需 " .. ns.Compat.FormatMoney(buyout) .. "），无法拍下。")
				return false
			end
			if AH.PlaceBid then
				local ok = pcall(AH.PlaceBid, data.auctionID, buyout)
				if ok then
					local boughtQty = max(1, floor(data.quantity or 1))
					recordSessionBought(itemID, boughtQty)
					readyListing = nil
					ns.Compat.PlayCue(8959)
					ns.Print(string.format("已一口价拍下【%s】x%d（%s），已发往邮箱！",
						itemName, boughtQty, ns.Compat.FormatMoney(buyout)))
					ns.Fire("AH_SEARCH_STATE")
					autoPreloadNext()
					return true
				end
			end
		end
	end

	-- Idle / Empty: open & search item in AH and auto-fill quantity
	return AuctionHelper.SearchItem(itemID, effectiveQty)
end

function AuctionHelper.SearchNextMissing(missingItems)
	local nextItem = AuctionHelper.GetNextMissingItem(missingItems)
	if not nextItem then
		ns.Print("当前清单的所有拍卖行材料均已下单买齐！")
		return false
	end
	local eff = AuctionHelper.GetEffectiveMissing(nextItem)
	return AuctionHelper.ActOnItem(nextItem.itemID, max(1, eff))
end

function AuctionHelper.PreloadFirstMissing(missingItems)
	if not AuctionHelper.CanNativeSearch() then return false end
	if pending or waiting or quotePending or inFlightBuy then return false end
	if ns.PriceEngine and ns.PriceEngine.IsScanning and ns.PriceEngine.IsScanning() then return false end
	local nextItem = AuctionHelper.GetNextMissingItem(missingItems)
	if not nextItem then return false end
	local eff = AuctionHelper.GetEffectiveMissing(nextItem)
	if eff <= 0 then return false end
	return AuctionHelper.SearchItem(nextItem.itemID, eff)
end

---------------------------------------------------------------------------
-- Auctionator Export & Price Cache
---------------------------------------------------------------------------

function AuctionHelper.ExportToAuctionator(title, missingItems)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not api then
		ns.Print("未检测到 Auctionator 插件，可直接使用匠途连买助手一键连点买齐。")
		return false
	end
	if not missingItems or #missingItems == 0 then
		ns.Print("当前没有缺失的拍卖行材料。")
		return false
	end

	if api.MultiSearchAdvanced then
		local terms = {}
		for _, item in ipairs(missingItems) do
			local eff = AuctionHelper.GetEffectiveMissing(item)
			if eff > 0 then
				terms[#terms + 1] = {
					searchString = item.name,
					isExact = true,
					quantity = eff,
				}
			end
		end
		if #terms > 0 then
			pcall(api.MultiSearchAdvanced, "CraftForge", terms)
			ns.Print(string.format("已向 Auctionator 发送 %d 项精确购物搜索！", #terms))
			return true
		end
	end

	if api.CreateShoppingList then
		local names = {}
		for _, item in ipairs(missingItems) do
			local eff = AuctionHelper.GetEffectiveMissing(item)
			if eff > 0 then
				names[#names + 1] = '"' .. item.name .. '"'
			end
		end
		pcall(api.CreateShoppingList, "CraftForge", title or "CraftForge 冲级清单", names)
		ns.Print(string.format("已创建 Auctionator 清单【%s】（%d 项）！", title or "CraftForge 冲级清单", #names))
		return true
	end
	return false
end

function AuctionHelper.RecordPrice(itemID, unitCopper)
	if not (itemID and unitCopper and unitCopper > 0) then return end
	local db = ns.GetDB()
	db.prices[itemID] = {
		price = floor(unitCopper),
		seenAt = ns.Compat.Now(),
	}
	ns.Fire("PRICE_UPDATED", itemID, unitCopper)
end

function AuctionHelper.GetCachedPrice(itemID)
	local db = ns.GetDB()
	local rec = db.prices and db.prices[itemID]
	return rec and rec.price or nil
end

---------------------------------------------------------------------------
-- 1-Click Merchant Vendor Mat Purchase
---------------------------------------------------------------------------

function AuctionHelper.GetAvailableMerchantBuys(missingVendorItems)
	local out = {}
	if not missingVendorItems or #missingVendorItems == 0 then return out end
	local needById = {}
	for _, m in ipairs(missingVendorItems) do
		if m.missing and m.missing > 0 then
			needById[m.itemID] = m
		end
	end

	local n = ns.Compat.GetMerchantItemCount()
	for idx = 1, n do
		local info = ns.Compat.GetMerchantItem(idx)
		if info and needById[info.itemID] then
			local m = needById[info.itemID]
			local stacksToBuy = math.ceil(m.missing / info.perStack)
			out[#out + 1] = {
				merchantIndex = idx,
				itemID = info.itemID,
				name = m.name or info.name,
				icon = m.icon,
				missing = m.missing,
				perStack = info.perStack,
				buyCount = stacksToBuy,
				totalPrice = stacksToBuy * info.price,
			}
		end
	end
	return out
end

function AuctionHelper.BuyVendorMats(missingVendorItems)
	local avail = AuctionHelper.GetAvailableMerchantBuys(missingVendorItems)
	if #avail == 0 then
		ns.Print("当前商人未出售本阶段所需材料。")
		return 0
	end
	local bought = 0
	for _, entry in ipairs(avail) do
		if ns.Compat.BuyMerchantItem(entry.merchantIndex, entry.buyCount) then
			bought = bought + 1
			ns.Print(string.format("已向商人购买：%s x%d", entry.name, entry.buyCount * entry.perStack))
		end
	end
	if bought > 0 then
		ns.Fire("STATE_DIRTY", "merchant_buy")
	end
	return bought
end

---------------------------------------------------------------------------
-- WoW AH Events (Orderbook capture + Real Quantity Fill + Quote/Buy State Machine)
---------------------------------------------------------------------------

ns.RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
	itemID = ns.Compat.Readable(itemID)
	local wasPending = (pending and pending.itemID == itemID)
	if wasPending then settlePending() end
	local AH = C_AuctionHouse
	if type(itemID) ~= "number" or not AH then return end

	local num = ns.Compat.Readable(AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(itemID)) or 0
	local rows = {}
	if num > 0 and AH.GetCommoditySearchResultInfo then
		for i = 1, num do
			local info = AH.GetCommoditySearchResultInfo(itemID, i)
			if type(info) == "table" and info.unitPrice and info.unitPrice > 0 then
				rows[#rows + 1] = { unitPrice = info.unitPrice, quantity = info.quantity or 1 }
			end
		end
	end

	local want = searching[itemID]
	local seenPrice = rows[1] and rows[1].unitPrice or nil
	if seenPrice then
		AuctionHelper.RecordPrice(itemID, seenPrice)
	end
	if ns.PriceEngine and ns.PriceEngine.OnAHResult then
		ns.PriceEngine.OnAHResult(itemID, seenPrice)
	end

	-- Don't overwrite active buy display if this result belongs to background bulk price scan
	local bulkScanning = ns.PriceEngine and ns.PriceEngine.IsScanning and ns.PriceEngine.IsScanning()
	if want or (not bulkScanning and (wasPending or (readyListing and readyListing.itemID == itemID))) then
		searching[itemID] = nil
		local targetQty = want or (readyListing and readyListing.buyQty) or 1
		local buyQty, totalCopper, stock, firstPrice = computeTieredCommodityCost(rows, targetQty)
		if buyQty > 0 then
			emptyItems[itemID] = nil
			readyListing = {
				itemID = itemID,
				isCommodity = true,
				unitPrice = firstPrice,
				buyQty = buyQty,
				totalCopper = totalCopper,
				stock = stock,
				rows = rows,
			}
			AuctionHelper.FillCommodityQuantity(itemID, buyQty)
		else
			readyListing = nil
			emptyItems[itemID] = true
		end
		ns.Fire("AH_SEARCH_STATE")
	end
end)

ns.RegisterEvent("COMMODITY_PRICE_UPDATED", function(_, unitPrice, totalPrice)
	if not quotePending then return end
	local req = quotePending
	quotePending = nil
	unitPrice = ns.Compat.Readable(unitPrice)
	totalPrice = ns.Compat.Readable(totalPrice)
	if type(totalPrice) == "number" and totalPrice > 0 then
		quoteReady = {
			itemID = req.itemID,
			qty = req.qty,
			unitPrice = unitPrice or floor(totalPrice / max(1, req.qty)),
			totalPrice = totalPrice,
		}
		if totalPrice > (req.maxTotal or totalPrice) then
			ns.Print("提示：该商品单价刚出现波动，请核对按钮上的最新总价后再确认买入。")
		end
	else
		quoteReady = nil
	end
	ns.Fire("AH_SEARCH_STATE")
end)

ns.RegisterEvent("COMMODITY_PRICE_UNAVAILABLE", function()
	if quotePending or quoteReady then
		quotePending = nil
		quoteReady = nil
		ns.Print("该数量暂时无法锁价（可能已被抢购），请再点一次重新查价。")
		ns.Fire("AH_SEARCH_STATE")
	end
end)

ns.RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED", function()
	local bought = inFlightBuy
	inFlightBuy = nil
	quoteReady = nil
	if not bought and lastFilled and lastFilled.itemID then
		-- Player clicked Blizzard's own left-side Buy button directly!
		bought = { itemID = lastFilled.itemID, qty = lastFilled.qty }
	end
	if bought and bought.itemID then
		recordSessionBought(bought.itemID, bought.qty)
		local nm = (ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(bought.itemID)) or ("物品 #" .. tostring(bought.itemID))
		local priceStr = bought.totalPrice and ("（" .. ns.Compat.FormatMoney(bought.totalPrice) .. "）") or ""
		ns.Compat.PlayCue(8959)
		ns.Print(string.format("已买入【%s】x%d%s，已发往邮箱！", nm, bought.qty, priceStr))
		readyListing = nil
		ns.Fire("AH_SEARCH_STATE")
		autoPreloadNext()
	end
end)

ns.RegisterEvent("COMMODITY_PURCHASE_FAILED", function()
	if inFlightBuy or quoteReady or quotePending then
		inFlightBuy = nil
		quoteReady = nil
		quotePending = nil
		ns.Print("购买未完成（价格可能变动或已被买走），已自动重置，请再点一次。")
		ns.Fire("AH_SEARCH_STATE")
	end
end)

ns.RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
	local itemID = type(itemKey) == "table" and ns.Compat.Readable(itemKey.itemID) or nil
	local wasPending = (pending and pending.itemID == itemID)
	if wasPending then settlePending() end
	local AH = C_AuctionHouse
	if type(itemID) ~= "number" or not AH then return end
	local want = searching[itemID]
	searching[itemID] = nil

	local num = ns.Compat.Readable(AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(itemKey)) or 0
	local bestPrice, bestBuyout, bestAuctionID, bestQty = nil, nil, nil, 1
	local validCount = 0
	if num > 0 and AH.GetItemSearchResultInfo then
		for i = 1, num do
			local info = AH.GetItemSearchResultInfo(itemKey, i)
			if type(info) == "table" and info.buyoutAmount and info.buyoutAmount > 0 then
				validCount = validCount + 1
				local q = max(1, info.quantity or 1)
				local unit = floor(info.buyoutAmount / q)
				if not bestPrice or unit < bestPrice then
					bestPrice = unit
					bestBuyout = info.buyoutAmount
					bestAuctionID = info.auctionID
					bestQty = q
				end
			end
		end
	end
	if bestPrice then
		AuctionHelper.RecordPrice(itemID, bestPrice)
	end
	if ns.PriceEngine and ns.PriceEngine.OnAHResult then
		ns.PriceEngine.OnAHResult(itemID, bestPrice)
	end

	local bulkScanning = ns.PriceEngine and ns.PriceEngine.IsScanning and ns.PriceEngine.IsScanning()
	if want or (not bulkScanning and wasPending) then
		if bestBuyout and bestAuctionID then
			emptyItems[itemID] = nil
			readyListing = {
				itemID = itemID,
				isCommodity = false,
				unitPrice = bestPrice,
				buyoutAmount = bestBuyout,
				auctionID = bestAuctionID,
				quantity = bestQty,
				stock = validCount,
			}
		else
			readyListing = nil
			emptyItems[itemID] = true
		end
		ns.Fire("AH_SEARCH_STATE")
	end
end)

ns.RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED", function(_, itemID)
	if keyWait and ns.Compat.Readable(itemID) == keyWait and AuctionHelper.CanNativeSearch() then
		openAHItem(keyWait)
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function()
	if pending then pending.wire = true end
	ns.Fire("AH_SEARCH_STATE")
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", function()
	if pending and pending.wire then settlePending() end
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
	if pending and not pending.wire then
		pending = nil
		ns.Fire("AH_SEARCH_STATE")
		pumpQueue()
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	pumpQueue()
	ns.Fire("AH_SEARCH_STATE")
end)

ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
	-- Reconcile any mail-looted items so sessionBought never double-counts
	for id in pairs(sessionBought) do
		AuctionHelper.GetPendingInMail(id)
	end
end)

ns.RegisterEvent("MAIL_CLOSED", function()
	for id in pairs(sessionBought) do
		AuctionHelper.GetPendingInMail(id)
	end
	ns.Fire("AH_SEARCH_STATE")
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	searching, keyWait, pending, waiting = {}, nil, nil, nil
	readyListing, quotePending, quoteReady, inFlightBuy, lastFilled = nil, nil, nil, nil, nil
	emptyItems, skippedItems = {}, {}
	ns.Fire("AH_SEARCH_STATE")
end)
