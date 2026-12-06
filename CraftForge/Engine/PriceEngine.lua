-- CraftForge Engine/PriceEngine.lua
-- V3.0 Unified Live Price Resolver & Native Throttled AH Bulk Scanner:
--   * 5-tier price lookup: Vendor -> Fresh Scan -> Auctionator API -> TSM API -> Stale Cache
--   * Background throttled C_AuctionHouse.SendSearchQuery bulk scanner for all stage reagents
--   * Captures live merchant unit prices & out-of-stock AH signals for DP CostOptimizer

local _, ns = ...

local PriceEngine = {}
ns.PriceEngine = PriceEngine

local ipairs, pairs, floor, max, pcall, type = ipairs, pairs, math.floor, math.max, pcall, type

local FRESH_TTL_SEC = 86400 -- 24h considered fresh

local scan = {
	running = false,
	profKey = nil,
	queue = {},
	idx = 0,
	total = 0,
	priced = 0,
	inFlightItemID = nil,
	token = 0,
	currentName = "",
}

---------------------------------------------------------------------------
-- 1. Multi-Source Price Resolution
---------------------------------------------------------------------------

function PriceEngine.HasExternalPriceSource()
	if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
		return "Auctionator"
	end
	if TSM_API and TSM_API.GetCustomPriceValue then
		return "TSM"
	end
	return nil
end

local function readExternalPrice(itemID)
	local aApi = Auctionator and Auctionator.API and Auctionator.API.v1
	if aApi and aApi.GetAuctionPriceByItemID then
		local ok, val = pcall(aApi.GetAuctionPriceByItemID, "CraftForge", itemID)
		if ok and type(val) == "number" and val > 0 then
			return floor(val), "auctionator"
		end
	end
	if TSM_API and TSM_API.GetCustomPriceValue then
		local ok, val = pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", "i:" .. tostring(itemID))
		if ok and type(val) == "number" and val > 0 then
			return floor(val), "tsm"
		end
	end
	return nil, nil
end

-- Returns: unitCopper (number|nil), source ("vendor"|"scan"|"auctionator"|"tsm"|"stale"|nil), ageSec (number|nil)
function PriceEngine.GetUnitPrice(itemID, opts)
	if not itemID then return nil, nil, nil end
	local db = ns.GetDB and ns.GetDB() or {}
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0

	-- Tier 1: Known / observed vendor price (exact copper, zero AH wait)
	local observedVendor = db.vendorPrices and db.vendorPrices[itemID]
	if observedVendor and observedVendor > 0 then
		return observedVendor, "vendor", 0
	end
	local staticVendor = ns.CandidateRecipes and ns.CandidateRecipes.GetVendorPrice(itemID)
	if staticVendor and staticVendor > 0 then
		return staticVendor, "vendor", 0
	end

	-- Tier 2: Fresh CraftForge AH scan cache
	local rec = db.prices and db.prices[itemID]
	if rec and rec.price and rec.price > 0 then
		local age = (now > 0 and rec.seenAt and rec.seenAt > 0) and max(0, now - rec.seenAt) or 0
		if age <= FRESH_TTL_SEC then
			return rec.price, "scan", age
		end
	end

	-- Tier 3 & 4: External zero-wait live price addons (Auctionator / TSM)
	if not (opts and opts.skipExternal) then
		local extPrice, extSrc = readExternalPrice(itemID)
		if extPrice then
			return extPrice, extSrc, 0
		end
	end

	-- Tier 5: Stale cache (>24h old)
	if rec and rec.price and rec.price > 0 then
		local age = (now > 0 and rec.seenAt and rec.seenAt > 0) and max(0, now - rec.seenAt) or FRESH_TTL_SEC
		return rec.price, "stale", age
	end

	return nil, nil, nil
end

function PriceEngine.IsOutOfStock(itemID)
	local db = ns.GetDB and ns.GetDB()
	local rec = db and db.prices and db.prices[itemID]
	if not (rec and rec.unlisted and rec.seenAt) then return false end
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0
	return (now - rec.seenAt) <= 1800 -- 30 min window
end

function PriceEngine.RecordUnlisted(itemID)
	if not itemID then return end
	local db = ns.GetDB and ns.GetDB()
	if not db then return end
	db.prices = db.prices or {}
	local prev = db.prices[itemID]
	db.prices[itemID] = {
		price = prev and prev.price or nil,
		unlisted = true,
		seenAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
	}
end

---------------------------------------------------------------------------
-- 2. Stage Candidate Reagent Discovery & Coverage Reporting
---------------------------------------------------------------------------

function PriceEngine.CollectStageReagents(profKey, currentSkill, targetSkill)
	currentSkill = currentSkill or 1
	targetSkill = targetSkill or 300
	local seen = {}
	local list = {}

	local function addItem(itemID)
		if not itemID or seen[itemID] then return end
		if ns.LevelingGuides and ns.LevelingGuides.IsVendorItem(itemID) then return end
		if ns.CandidateRecipes and ns.CandidateRecipes.GetVendorPrice(itemID) then return end
		seen[itemID] = true
		list[#list + 1] = itemID
	end

	-- First include baseline plan reagents for this stage (highest priority)
	local basePlan = ns.LevelingGuides and ns.LevelingGuides.GetPlan(profKey)
	if basePlan then
		for _, st in ipairs(basePlan) do
			if st.from <= targetSkill and st.to >= currentSkill then
				for _, rg in ipairs(st.reagents or {}) do addItem(rg[1]) end
			end
		end
	end

	-- Then include all candidate pool reagents reachable in this stage
	local pool = ns.CandidateRecipes and ns.CandidateRecipes.GetPool(profKey)
	if pool then
		for _, rec in ipairs(pool) do
			if rec.req <= targetSkill and rec.grey > currentSkill then
				for _, rg in ipairs(rec.reagents or {}) do addItem(rg[1]) end
			end
		end
	end

	return list
end

function PriceEngine.GetCoverage(profKey, currentSkill, targetSkill)
	local items = PriceEngine.CollectStageReagents(profKey, currentSkill, targetSkill)
	local total = #items
	if total == 0 then return 0, 0, 1.0 end
	local priced = 0
	for _, iid in ipairs(items) do
		local p = PriceEngine.GetUnitPrice(iid)
		if p and p > 0 then priced = priced + 1 end
	end
	return priced, total, priced / total
end

---------------------------------------------------------------------------
-- 3. Native Throttled AH Bulk Price Scanner (Background, Zero Flicker)
---------------------------------------------------------------------------

function PriceEngine.IsScanning()
	return scan.running == true
end

function PriceEngine.GetScanStatus()
	return {
		running = scan.running,
		profKey = scan.profKey,
		done = scan.idx,
		total = scan.total,
		priced = scan.priced,
		currentName = scan.currentName,
	}
end

local function finishScan(cancelled)
	local profKey = scan.profKey
	local done, total, priced = scan.idx, scan.total, scan.priced
	scan.running = false
	scan.queue = {}
	scan.inFlightItemID = nil
	scan.currentName = ""
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	if not cancelled then
		ns.Print(string.format("物价扫描完成（%d/%d 项已获取价格），已自动重算最省金冲级方案！", priced, total))
		ns.Fire("SCAN_COMPLETE", profKey, priced, total)
		if ns.FocusCompiler and ns.FocusCompiler.Rebuild then
			ns.FocusCompiler.Rebuild("price_scan")
		end
	end
end

function PriceEngine.CancelBulkScan()
	if not scan.running then return end
	scan.token = scan.token + 1
	finishScan(true)
end

local dispatchNext
dispatchNext = function()
	if not scan.running then return end
	if not (ns.AuctionHelper and ns.AuctionHelper.IsAHOpen()) then
		PriceEngine.CancelBulkScan()
		return
	end
	if scan.inFlightItemID then return end

	if scan.idx >= scan.total then
		finishScan(false)
		return
	end

	local AH = C_AuctionHouse
	if AH and AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
		return -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY will re-trigger dispatchNext
	end

	scan.idx = scan.idx + 1
	local itemID = scan.queue[scan.idx]
	local meta = ns.LevelingGuides and ns.LevelingGuides.GetItemMeta(itemID)
	scan.currentName = (ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(itemID, meta and meta.name)) or (meta and meta.name) or ("#" .. tostring(itemID))
	scan.inFlightItemID = itemID
	scan.token = scan.token + 1
	local myToken = scan.token
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())

	local sent = false
	if AH and AH.SendSearchQuery and AH.MakeItemKey then
		local ok = pcall(AH.SendSearchQuery, AH.MakeItemKey(itemID), {}, false)
		sent = ok
	elseif AH and AH.SendBrowseQuery then
		local ok = pcall(AH.SendBrowseQuery, { searchString = scan.currentName, sorts = {}, filters = {} })
		sent = ok
	end

	if not sent then
		scan.inFlightItemID = nil
		ns.After(0.05, dispatchNext)
		return
	end

	-- Per-item safety timeout so unlisted/empty items never stall the scan
	ns.After(2.6, function()
		if scan.running and scan.token == myToken and scan.inFlightItemID == itemID then
			PriceEngine.RecordUnlisted(itemID)
			scan.inFlightItemID = nil
			dispatchNext()
		end
	end)
end

function PriceEngine.OnAHResult(itemID, unitPrice)
	if not scan.running then return end
	if scan.inFlightItemID ~= itemID then return end
	if unitPrice and unitPrice > 0 then
		scan.priced = scan.priced + 1
	else
		PriceEngine.RecordUnlisted(itemID)
	end
	scan.inFlightItemID = nil
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	ns.After(0.08, dispatchNext)
end

function PriceEngine.StartBulkScan(profKey, currentSkill, targetSkill)
	if not (ns.AuctionHelper and ns.AuctionHelper.IsAHOpen()) then
		ns.Print("请先打开拍卖行窗口，再点击「扫描本专业物价」。")
		return false
	end
	if scan.running then
		ns.Print(string.format("物价正在扫描中（%d/%d）...", scan.idx, scan.total))
		return true
	end

	local rawItems = PriceEngine.CollectStageReagents(profKey, currentSkill, targetSkill)
	if #rawItems == 0 then
		ns.Print("当前阶段无需拍卖行材料（全为商人直购或已满级）。")
		return false
	end

	-- Skip items that already have a very fresh (<10 min) CraftForge scan price
	local db = ns.GetDB()
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0
	local queue = {}
	local alreadyFresh = 0
	for _, iid in ipairs(rawItems) do
		local rec = db.prices and db.prices[iid]
		if rec and rec.price and rec.price > 0 and rec.seenAt and (now - rec.seenAt) < 600 then
			alreadyFresh = alreadyFresh + 1
		else
			queue[#queue + 1] = iid
		end
	end

	if #queue == 0 then
		ns.Print(string.format("本阶段全部 %d 种材料物价均在 10 分钟内刷新过，已直接重算最省金方案！", #rawItems))
		if ns.FocusCompiler and ns.FocusCompiler.Rebuild then
			ns.FocusCompiler.Rebuild("price_scan_cached")
		end
		return true
	end

	scan.running = true
	scan.profKey = profKey
	scan.queue = queue
	scan.idx = 0
	scan.total = #queue
	scan.priced = alreadyFresh
	scan.inFlightItemID = nil
	scan.currentName = ""

	ns.Print(string.format("开始扫描本阶段 %d 种候选材料实时最低价（请保持拍卖行打开）...", #queue))
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	dispatchNext()
	return true
end

---------------------------------------------------------------------------
-- 4. Events (Throttle Pump, AH Close Auto-Cancel, Live Merchant Price Capture)
---------------------------------------------------------------------------

ns.RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
	if not (scan.running and scan.inFlightItemID) then return end
	local AH = C_AuctionHouse
	if not (AH and AH.GetNumBrowseResults and AH.GetBrowseResultInfo) then return end
	local targetID = scan.inFlightItemID
	local n = ns.Compat.Readable(AH.GetNumBrowseResults()) or 0
	local foundPrice = nil
	for i = 1, n do
		local info = AH.GetBrowseResultInfo(i)
		if type(info) == "table" and info.itemKey and info.itemKey.itemID == targetID then
			if info.minPrice and info.minPrice > 0 then
				foundPrice = info.minPrice
				if ns.AuctionHelper and ns.AuctionHelper.RecordPrice then
					ns.AuctionHelper.RecordPrice(targetID, foundPrice)
				end
				break
			end
		end
	end
	PriceEngine.OnAHResult(targetID, foundPrice)
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	if scan.running and not scan.inFlightItemID then
		dispatchNext()
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	if scan.running then
		PriceEngine.CancelBulkScan()
	end
end)

ns.RegisterEvent("MERCHANT_SHOW", function()
	local db = ns.GetDB()
	db.vendorPrices = db.vendorPrices or {}
	local n = ns.Compat and ns.Compat.GetMerchantItemCount and ns.Compat.GetMerchantItemCount() or 0
	for i = 1, n do
		local info = ns.Compat.GetMerchantItem(i)
		if info and info.itemID and info.price and info.price > 0 then
			local unit = max(1, floor(info.price / max(1, info.perStack or 1)))
			db.vendorPrices[info.itemID] = unit
		end
	end
end)
