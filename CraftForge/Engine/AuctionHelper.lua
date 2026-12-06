-- CraftForge Engine/AuctionHelper.lua
-- Forever 1.60.1 native C_AuctionHouse smart search + quantity auto-fill + live price capture,
-- Auctionator shopping list export, and 1-click Merchant vendor mat purchasing.

local _, ns = ...

local AuctionHelper = {}
ns.AuctionHelper = AuctionHelper

local ipairs, max, floor = ipairs, math.max, math.floor

local searching = {}   -- [itemID] = desiredQuantity
local keyWait = nil    -- itemID waiting on ITEM_KEY_ITEM_INFO_RECEIVED
local pending = nil    -- { itemID, qty, wire, token }
local waiting = nil    -- queued next click { itemID, qty }
local reqToken = 0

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
	return pending ~= nil or waiting ~= nil or not throttleReady()
end

local function openAHItem(itemID)
	local AH = C_AuctionHouse
	if not (AH and AH.MakeItemKey and AH.GetItemKeyInfo) then return false end
	local key = AH.MakeItemKey(itemID)
	local info = AH.GetItemKeyInfo(key)
	if not info then
		keyWait = itemID
		return true
	end
	keyWait = nil
	local F = AuctionHouseFrame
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

-- Public: Export all missing AH items as an Auctionator Shopping List
function AuctionHelper.GetNextMissingItem(missingItems)
	if not missingItems then return nil, 0, 0 end
	local total = 0
	local first = nil
	for _, item in ipairs(missingItems) do
		if item.missing and item.missing > 0 then
			total = total + 1
			if not first then first = item end
		end
	end
	return first, (first and 1 or 0), total
end

function AuctionHelper.SearchNextMissing(missingItems)
	local nextItem = AuctionHelper.GetNextMissingItem(missingItems)
	if not nextItem then
		ns.Print("当前清单的所有拍卖行材料均已买齐！")
		return false
	end
	return AuctionHelper.SearchItem(nextItem.itemID, nextItem.missing)
end

function AuctionHelper.ExportToAuctionator(title, missingItems)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not api then
		ns.Print("未检测到 Auctionator 插件，可直接使用匠途侧边栏逐项搜索。")
		return false
	end
	if not missingItems or #missingItems == 0 then
		ns.Print("当前没有缺失的拍卖行材料。")
		return false
	end

	if api.MultiSearchAdvanced then
		local terms = {}
		for _, item in ipairs(missingItems) do
			if item.missing and item.missing > 0 then
				terms[#terms + 1] = {
					searchString = item.name,
					isExact = true,
					quantity = item.missing,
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
			if item.missing and item.missing > 0 then
				names[#names + 1] = '"' .. item.name .. '"'
			end
		end
		pcall(api.CreateShoppingList, "CraftForge", title or "CraftForge 冲级清单", names)
		ns.Print(string.format("已创建 Auctionator 清单【%s】（%d 项）！", title or "CraftForge 冲级清单", #names))
		return true
	end
	return false
end

-- Save observed cheapest unit price to account DB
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

-- Returns list of needed vendor items that the currently open merchant sells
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
			ns.Print(string.format("已向商人购买：%s × %d", entry.name, entry.buyCount * entry.perStack))
		end
	end
	if bought > 0 then
		ns.Fire("STATE_DIRTY", "merchant_buy")
	end
	return bought
end

---------------------------------------------------------------------------
-- WoW AH Events (Price capture + Quantity auto-fill + Throttle pump)
---------------------------------------------------------------------------

ns.RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
	itemID = ns.Compat.Readable(itemID)
	if pending and pending.itemID == itemID then settlePending() end
	local AH = C_AuctionHouse
	if type(itemID) ~= "number" or not AH then return end

	local num = ns.Compat.Readable(AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(itemID)) or 0
	local seenPrice = nil
	if num > 0 and AH.GetCommoditySearchResultInfo then
		local first = AH.GetCommoditySearchResultInfo(itemID, 1)
		if type(first) == "table" and first.unitPrice and first.unitPrice > 0 then
			seenPrice = first.unitPrice
			AuctionHelper.RecordPrice(itemID, first.unitPrice)
		end
	end
	if ns.PriceEngine and ns.PriceEngine.OnAHResult then
		ns.PriceEngine.OnAHResult(itemID, seenPrice)
	end

	-- Auto-fill quantity in Blizzard's Commodities Buy panel
	local want = searching[itemID]
	if want then
		searching[itemID] = nil
		local F, M = AuctionHouseFrame, AuctionHouseFrameMixin
		local ev = M and M.Event and M.Event.CommoditiesQuantitySelectionChanged
		if ev and F and F.TriggerEvent then
			ns.After(0, function()
				if AuctionHelper.CanNativeSearch() then
					pcall(F.TriggerEvent, F, ev, want)
				end
			end)
		end
	end
end)

ns.RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
	local itemID = type(itemKey) == "table" and ns.Compat.Readable(itemKey.itemID) or nil
	if pending and pending.itemID == itemID then settlePending() end
	local AH = C_AuctionHouse
	if type(itemID) ~= "number" or not AH then return end
	local wasSearching = searching[itemID] ~= nil
	searching[itemID] = nil

	local num = ns.Compat.Readable(AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(itemKey)) or 0
	local seenPrice = nil
	if num > 0 and AH.GetItemSearchResultInfo then
		local first = AH.GetItemSearchResultInfo(itemKey, 1)
		if type(first) == "table" and first.buyoutAmount and first.buyoutAmount > 0 then
			local q = max(1, first.quantity or 1)
			seenPrice = floor(first.buyoutAmount / q)
			AuctionHelper.RecordPrice(itemID, seenPrice)
		end
		if wasSearching then
			local nm = ns.Compat.GetItemName(itemID)
			ns.Print("已打开非堆叠物品【" .. tostring(nm) .. "】，请在拍卖行列表点击最低一口价条目购买。")
		end
	end
	if ns.PriceEngine and ns.PriceEngine.OnAHResult then
		ns.PriceEngine.OnAHResult(itemID, seenPrice)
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

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	searching, keyWait, pending, waiting = {}, nil, nil, nil
	ns.Fire("AH_SEARCH_STATE")
end)
