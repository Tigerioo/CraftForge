-- CraftForge UI/Companions.lua
-- V2 Four-Window Companion Suite (Zero tofu, 4px smooth scroll):
--   1. Auction House Sequential Buyer Sidebar ("搜索下一缺口" pipeline + multi-prof toggle + Auctionator)
--   2. Merchant 1-Click Supplies Bar (with gold balance check)
--   3. Trainer Smart Filter Bar (highlights & learns ONLY recipes/tiers needed by current leveling plan)
--   4. TradeSkill / Professions Companion Bar (live skill progress + craftable count + 1-click recipe focus)

local _, ns = ...

local Companions = {}
ns.Companions = Companions
ns.AuctionSidebar = Companions -- compatibility alias

local ipairs, max, min, floor = ipairs, math.max, math.min, math.floor

local ahPanel, ahRows = nil, {}
local merchantBar = nil
local trainerBar = nil
local craftBar = nil

---------------------------------------------------------------------------
-- 1. Auction House Sequential Buyer Sidebar
---------------------------------------------------------------------------

local function createAHPanel()
	if ahPanel or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	ahPanel = CreateFrame("Frame", "CraftForgeAuctionSidebar", UIParent)
	ahPanel:SetSize(316, 444)
	ahPanel:SetFrameStrata("HIGH")
	ahPanel:SetClampedToScreen(true)
	T.StylePanel(ahPanel, T.Colors.bg, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amber })
	ahPanel:Hide()

	local title = T.CreateFontString(ahPanel, 13, T.Colors.gold, "LEFT")
	title:SetPoint("TOPLEFT", ahPanel, "TOPLEFT", 12, -10)
	title:SetText("匠途连买助手 · 拍卖行")
	ahPanel._title = title

	local closeBtn = T.CreateIconButton(ahPanel, 22, "close", T.Colors.textSub, "关闭侧边栏")
	closeBtn:SetPoint("TOPRIGHT", ahPanel, "TOPRIGHT", -6, -6)
	closeBtn:SetScript("OnClick", function() ahPanel:Hide() end)

	-- Sequential 1-Button Brainless Buy Hero Button (Search+Fill -> [1/2] Quote -> [2/2] Confirm Buy -> Auto-Next!)
	local nextBtn = T.CreatePrimaryButton(ahPanel, 292, 32, "搜索下一缺口材料")
	nextBtn:SetPoint("TOPLEFT", ahPanel, "TOPLEFT", 12, -34)
	nextBtn:SetScript("OnClick", function()
		local rep = ns.FocusCompiler.GetShoppingReport()
		local AH = ns.AuctionHelper
		if not (rep and rep.missingAH and AH) then return end
		local nxt, _, remCnt, skippedCnt = AH.GetNextMissingItem(rep.missingAH)
		if nxt then
			local eff = AH.GetEffectiveMissing(nxt)
			local stKey = AH.GetItemBuyState(nxt.itemID, eff)
			if stKey == "empty" then
				AH.SkipItem(nxt.itemID)
				local after = AH.GetNextMissingItem(rep.missingAH)
				if after then
					AH.SearchItem(after.itemID, AH.GetEffectiveMissing(after))
				end
			else
				AH.ActOnItem(nxt.itemID, eff)
			end
		elseif skippedCnt and skippedCnt > 0 then
			AH.ClearSkips()
			local first = AH.GetNextMissingItem(rep.missingAH)
			if first then AH.SearchItem(first.itemID, AH.GetEffectiveMissing(first)) end
		elseif AH.HasSessionBought() then
			ns.Print("本阶段材料已全部下单！请前往邮箱取信，入包后打开专业界面点「一键制造」即可冲级。")
		end
	end)
	ahPanel._nextBtn = nextBtn

	-- Scope & Multi-Prof toggles
	local combineBtn = T.CreateGhostButton(ahPanel, 142, 22, "仅当前专业", T.Colors.textSub, true)
	combineBtn:SetPoint("TOPLEFT", nextBtn, "BOTTOMLEFT", 0, -6)
	combineBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		db.mats.combineProfs = not db.mats.combineProfs
		Companions.RefreshAH()
	end)
	ahPanel._combineBtn = combineBtn

	local scopeBtn = T.CreateGhostButton(ahPanel, 142, 22, "范围：当前阶段", T.Colors.gold, true)
	scopeBtn:SetPoint("LEFT", combineBtn, "RIGHT", 8, 0)
	scopeBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		db.mats.scope = (db.mats.scope == "all") and "stage" or "all"
		ns.FocusCompiler.Rebuild("ah_scope")
	end)
	ahPanel._scopeBtn = scopeBtn

	-- V3.0 Native Throttled AH Bulk Price Scanner Button
	local scanBtn = T.CreateGhostButton(ahPanel, 292, 22, "扫描本专业物价（解锁动态最省金）", T.Colors.jade, true)
	scanBtn:SetPoint("TOPLEFT", combineBtn, "BOTTOMLEFT", 0, -5)
	scanBtn:SetScript("OnClick", function()
		if not ns.PriceEngine then return end
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelBulkScan()
			Companions.RefreshAH()
			return
		end
		local st = ns.FocusCompiler.GetState()
		local db = ns.GetDB()
		local pKey = (st.profDef and st.profDef.category ~= "gathering") and st.activeProf or nil
		if not pKey and st.combinedMatReport and st.combinedMatReport.profKeys and st.combinedMatReport.profKeys[1] then
			pKey = st.combinedMatReport.profKeys[1]
		end
		if pKey then
			local info = st.learnedProfs and st.learnedProfs[pKey]
			local sk = info and info.rank or (st.skill or 1)
			local cap = info and info.maxRank or (st.maxCap or 75)
			local target = ns.MaterialCalc.GetScopeTarget(sk, cap, db.mats.scope)
			ns.PriceEngine.StartBulkScan(pKey, sk, target)
		end
	end)
	ahPanel._scanBtn = scanBtn

	local div1 = T.CreateDivider(ahPanel)
	div1:SetPoint("TOPLEFT", ahPanel, "TOPLEFT", 10, -124)
	div1:SetPoint("TOPRIGHT", ahPanel, "TOPRIGHT", -10, -124)

	local scroll, child = T.CreateSmoothScroll(ahPanel)
	scroll:SetPoint("TOPLEFT", ahPanel, "TOPLEFT", 10, -130)
	scroll:SetPoint("BOTTOMRIGHT", ahPanel, "BOTTOMRIGHT", -10, 66)
	ahPanel._scroll = scroll
	ahPanel._child = child

	local div2 = T.CreateDivider(ahPanel)
	div2:SetPoint("BOTTOMLEFT", ahPanel, "BOTTOMLEFT", 10, 60)
	div2:SetPoint("BOTTOMRIGHT", ahPanel, "BOTTOMRIGHT", -10, 60)

	local totalTxt = T.CreateFontString(ahPanel, 11, T.Colors.gold, "LEFT")
	totalTxt:SetPoint("BOTTOMLEFT", ahPanel, "BOTTOMLEFT", 12, 40)
	totalTxt:SetPoint("BOTTOMRIGHT", ahPanel, "BOTTOMRIGHT", -68, 40)
	ahPanel._totalTxt = totalTxt

	local resetBuyBtn = T.CreateGhostButton(ahPanel, 54, 18, "清已买", T.Colors.textSub, true)
	resetBuyBtn:SetPoint("BOTTOMRIGHT", ahPanel, "BOTTOMRIGHT", -12, 37)
	resetBuyBtn:SetScript("OnClick", function()
		ns.AuctionHelper.ClearSessionBought()
		ns.Print("已重置本次拍卖行下单记录。")
		Companions.RefreshAH()
	end)
	resetBuyBtn:Hide()
	ahPanel._resetBuyBtn = resetBuyBtn

	local exportBtn = T.CreateGhostButton(ahPanel, 292, 26, "导出至 Auctionator 购物清单", T.Colors.text, true)
	exportBtn:SetPoint("BOTTOMLEFT", ahPanel, "BOTTOMLEFT", 12, 9)
	exportBtn:SetScript("OnClick", function()
		local rep = ns.FocusCompiler.GetShoppingReport()
		local st = ns.FocusCompiler.GetState()
		local name = (rep and rep.combined) and "CraftForge-全专业清单" or ("CraftForge-" .. (st.profDef and st.profDef.name or "专业"))
		ns.AuctionHelper.ExportToAuctionator(name, rep and rep.missingAH or {})
	end)
	ahPanel._exportBtn = exportBtn
end

function Companions.RefreshAH()
	createAHPanel()
	if not ahPanel then return end
	if not ns.AuctionHelper.IsAHOpen() then ahPanel:Hide(); return end

	local rep = ns.FocusCompiler.GetShoppingReport()
	local st = ns.FocusCompiler.GetState()
	if not rep or not rep.ah or #rep.ah == 0 then ahPanel:Hide(); return end

	local anchor = (AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame)
		or (AuctionFrame and AuctionFrame:IsShown() and AuctionFrame)
	ahPanel:ClearAllPoints()
	if anchor then ahPanel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
	else ahPanel:SetPoint("RIGHT", UIParent, "RIGHT", -36, 0) end

	local T = ns.Theme
	local db = ns.GetDB()
	local busy = ns.AuctionHelper.IsBusy()

	ahPanel._title:SetText(rep.combined and "匠途连买 · 合并全部专业" or ("匠途连买 · " .. (st.profDef and st.profDef.name or "专业")))
	ahPanel._combineBtn:SetLabel(db.mats.combineProfs and "合并全专业" or "仅当前专业")
	ahPanel._combineBtn:SetActive(db.mats.combineProfs)
	ahPanel._scopeBtn:SetLabel((db.mats.scope == "all") and "范围：全程300" or "范围：当前阶段")

	if ahPanel._scanBtn and ns.PriceEngine then
		local sc = ns.PriceEngine.GetScanStatus()
		local ext = ns.PriceEngine.HasExternalPriceSource()
		if sc.running then
			ahPanel._scanBtn:SetLabel(string.format("扫价中 %d/%d · %s（点此取消）", sc.done, sc.total, sc.currentName or ""))
			ahPanel._scanBtn:SetActive(true)
		elseif ext then
			ahPanel._scanBtn:SetLabel("已联动 " .. ext .. " 物价 · 点此实时重扫")
			ahPanel._scanBtn:SetActive(false)
		else
			local opt = st.optResult
			if opt and opt.pricedCount and opt.totalReagents and opt.totalReagents > 0 then
				ahPanel._scanBtn:SetLabel(string.format("扫描本专业物价（已缓存 %d/%d 项）", opt.pricedCount, opt.totalReagents))
			else
				ahPanel._scanBtn:SetLabel("扫描本专业物价（解锁动态最省金）")
			end
			ahPanel._scanBtn:SetActive(false)
		end
	end

	local AH = ns.AuctionHelper
	local nextItem, _, remCnt, skippedCnt = AH.GetNextMissingItem(rep.missingAH)
	if nextItem then
		local eff = AH.GetEffectiveMissing(nextItem)
		local stKey, stData = AH.GetItemBuyState(nextItem.itemID, eff)
		if stKey == "confirm" and stData then
			ahPanel._nextBtn:SetTone("green")
			ahPanel._nextBtn:SetLabel(string.format("[2/2] 确认买入：%s x%d（%s）",
				nextItem.name, stData.qty, ns.Compat.FormatMoney(stData.totalPrice)))
			ahPanel._nextBtn:SetDisabled(false)
		elseif stKey == "buying" then
			ahPanel._nextBtn:SetTone("green")
			ahPanel._nextBtn:SetLabel("正在成交：" .. nextItem.name .. "...")
			ahPanel._nextBtn:SetDisabled(true)
		elseif stKey == "quoting" then
			ahPanel._nextBtn:SetTone("jade")
			ahPanel._nextBtn:SetLabel("正在向服务器锁价：" .. nextItem.name .. "...")
			ahPanel._nextBtn:SetDisabled(true)
		elseif stKey == "searching" then
			ahPanel._nextBtn:SetTone("amber")
			ahPanel._nextBtn:SetLabel(string.format("正在查价填数：%s x%d...", nextItem.name, eff))
			ahPanel._nextBtn:SetDisabled(true)
		elseif stKey == "ready_buy" and stData then
			if stData.isCommodity then
				local buyQty = stData.buyQty or eff
				local stockNote = (buyQty < eff) and (" 余" .. tostring(buyQty)) or ""
				ahPanel._nextBtn:SetTone("amber")
				ahPanel._nextBtn:SetLabel(string.format("[1/2] 锁价买入：%s x%d（%s%s）",
					nextItem.name, buyQty, ns.Compat.FormatMoney(stData.totalCopper or 0), stockNote))
			else
				ahPanel._nextBtn:SetTone("green")
				ahPanel._nextBtn:SetLabel(string.format("一键拍下：%s（%s）",
					nextItem.name, ns.Compat.FormatMoney(stData.buyoutAmount or 0)))
			end
			ahPanel._nextBtn:SetDisabled(false)
		elseif stKey == "empty" then
			ahPanel._nextBtn:SetTone("amber")
			ahPanel._nextBtn:SetLabel(string.format("%s 暂无货 · 跳过搜下一项", nextItem.name))
			ahPanel._nextBtn:SetDisabled(false)
		else
			ahPanel._nextBtn:SetTone("amber")
			ahPanel._nextBtn:SetLabel(busy and "正在查询拍卖行..." or string.format("搜索下一缺口：%s x%d（剩 %d 项）", nextItem.name, eff, remCnt))
			ahPanel._nextBtn:SetDisabled(busy)
		end
	elseif skippedCnt and skippedCnt > 0 then
		ahPanel._nextBtn:SetTone("amber")
		ahPanel._nextBtn:SetLabel(string.format("剩余 %d 项暂无货 · 点此全部重查", skippedCnt))
		ahPanel._nextBtn:SetDisabled(false)
	elseif AH.HasSessionBought() then
		ahPanel._nextBtn:SetTone("green")
		ahPanel._nextBtn:SetLabel("已全部下单 · 去邮箱取信开造")
		ahPanel._nextBtn:SetDisabled(false)
	else
		ahPanel._nextBtn:SetTone("green")
		ahPanel._nextBtn:SetLabel("当前清单已全部买齐")
		ahPanel._nextBtn:SetDisabled(true)
	end

	local y = 0
	local remEstCopper = 0
	for i, item in ipairs(rep.ah) do
		local row = ahRows[i]
		if not row then
			row = CreateFrame("Frame", nil, ahPanel._child)
			row:SetSize(286, 38)
			local bg = row:CreateTexture(nil, "BACKGROUND")
			bg:SetAllPoints(row)
			bg:SetTexture(T.WHITE)
			row._bg = bg

			local ic = row:CreateTexture(nil, "ARTWORK")
			ic:SetSize(24, 24)
			ic:SetPoint("LEFT", row, "LEFT", 5, 0)
			ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			row._ic = ic

			local nm = T.CreateFontString(row, 11, T.Colors.text, "LEFT")
			nm:SetPoint("TOPLEFT", ic, "TOPRIGHT", 6, 1)
			nm:SetWidth(166)
			nm:SetWordWrap(false)
			row._nm = nm

			local info = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
			info:SetPoint("TOPLEFT", nm, "BOTTOMLEFT", 0, -2)
			info:SetWidth(166)
			info:SetWordWrap(false)
			row._info = info

			local btn = T.CreateGhostButton(row, 68, 22, "查价买", T.Colors.gold, true)
			btn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
			btn:SetScript("OnClick", function(self)
				if self._item then
					local effQty = ns.AuctionHelper.GetEffectiveMissing(self._item)
					if effQty > 0 then
						ns.AuctionHelper.ActOnItem(self._item.itemID, effQty)
					end
				end
			end)
			row._btn = btn

			local okG = T.CreateGlyph(row, "check", 12, T.Colors.green)
			okG:SetPoint("RIGHT", row, "RIGHT", -24, 0)
			row._okG = okG

			ahRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", ahPanel._child, "TOPLEFT", 0, -y)
		local eff, inMail = AH.GetEffectiveMissing(item)
		local rowState, rowData = AH.GetItemBuyState(item.itemID, max(1, eff))
		local isNext = (nextItem and nextItem.itemID == item.itemID)
		row._bg:SetVertexColor(isNext and 0.25 or 0.11, isNext and 0.16 or 0.095, isNext and 0.09 or 0.082, isNext and 0.72 or 0.52)
		row._ic:SetTexture(item.icon or 134400)
		row._nm:SetText(item.name or "?")
		row._btn._item = item

		if eff <= 0 then
			if inMail > 0 then
				row._info:SetText(string.format("|cff58C98F已下单 x%d（邮箱待取）|r", inMail))
			else
				row._info:SetText(string.format("|cff58C98F已买齐 %d/%d|r", item.haveTotal, item.needed))
			end
			row._btn:Hide()
			row._okG:Show()
		else
			if item.unitPrice and item.unitPrice > 0 then
				remEstCopper = remEstCopper + item.unitPrice * eff
			end
			local priceStr = item.unitPrice and (" · " .. ns.Compat.FormatMoney(item.unitPrice)) or ""
			local mailTag = (inMail > 0) and string.format(" 邮箱%d", inMail) or ""
			row._info:SetText(string.format("|cffF2B653缺 %d|r（%d/%d%s）%s", eff, item.haveTotal, item.needed, mailTag, priceStr))
			if rowState == "confirm" then
				row._btn:SetLabel("确认买")
				row._btn:SetActive(true)
			elseif rowState == "ready_buy" then
				row._btn:SetLabel((rowData and rowData.isCommodity) and "锁价买" or "一键拍")
				row._btn:SetActive(true)
			elseif rowState == "searching" or rowState == "quoting" or rowState == "buying" then
				row._btn:SetLabel("处理中")
				row._btn:SetActive(true)
			elseif rowState == "empty" then
				row._btn:SetLabel("暂无货")
				row._btn:SetActive(false)
			else
				row._btn:SetLabel("查价买")
				row._btn:SetActive(false)
			end
			row._btn:Show()
			row._okG:Hide()
		end
		row:Show()
		y = y + 41
	end
	for i = #rep.ah + 1, #ahRows do ahRows[i]:Hide() end
	ahPanel._scroll:SetContentHeight(y)

	if ahPanel._resetBuyBtn then
		ahPanel._resetBuyBtn:SetShown(AH.HasSessionBought())
	end
	local costStr = (remEstCopper > 0)
		and ns.Compat.FormatMoney(remEstCopper)
		or (remCnt == 0 and "|cff58C98F0|r" or "|cff7D7066点上方扫描物价估算|r")
	local wallet = ns.Compat.GetMoney()
	local budgetWarn = (wallet > 0 and remEstCopper > 0 and remEstCopper > wallet)
		and (" |cffE8635D(余额 " .. ns.Compat.FormatMoney(wallet) .. " 不足)|r") or ""
	ahPanel._totalTxt:SetText(string.format("余 %d 种 · 估价：%s%s", remCnt, costStr, budgetWarn))
	ahPanel:Show()
end

---------------------------------------------------------------------------
-- 2. Merchant 1-Click Supplies Bar (with gold balance check)
---------------------------------------------------------------------------

local function createMerchantBar()
	if merchantBar or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	merchantBar = CreateFrame("Frame", "CraftForgeMerchantBar", UIParent)
	merchantBar:SetSize(344, 72)
	merchantBar:SetFrameStrata("HIGH")
	T.StylePanel(merchantBar, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.jade })
	merchantBar:Hide()

	merchantBar._title = T.CreateFontString(merchantBar, 12, T.Colors.gold, "LEFT")
	merchantBar._title:SetWidth(202)
	merchantBar._title:SetPoint("TOPLEFT", merchantBar, "TOPLEFT", 10, -8)
	merchantBar._title:SetWordWrap(false)

	merchantBar._desc = T.CreateFontString(merchantBar, 11, T.Colors.textSub, "LEFT")
	merchantBar._desc:SetWidth(202)
	merchantBar._desc:SetPoint("TOPLEFT", merchantBar._title, "BOTTOMLEFT", 0, -4)
	merchantBar._desc:SetWordWrap(true)
	merchantBar._desc:SetMaxLines(2)

	merchantBar._buyBtn = T.CreatePrimaryButton(merchantBar, 116, 30, "一键买齐材料")
	merchantBar._buyBtn:SetPoint("RIGHT", merchantBar, "RIGHT", -10, 0)
	merchantBar._buyBtn:SetScript("OnClick", function()
		local rep = ns.FocusCompiler.GetShoppingReport()
		if rep and rep.missingVendor then
			ns.AuctionHelper.BuyVendorMats(rep.missingVendor)
			ns.After(0.3, Companions.RefreshMerchant)
		end
	end)
end

function Companions.RefreshMerchant()
	createMerchantBar()
	if not merchantBar then return end
	if not (MerchantFrame and MerchantFrame:IsShown()) then merchantBar:Hide(); return end

	local rep = ns.FocusCompiler.GetShoppingReport()
	local avail = rep and ns.AuctionHelper.GetAvailableMerchantBuys(rep.missingVendor) or {}
	if #avail == 0 then merchantBar:Hide(); return end

	local parts, totalCost = {}, 0
	for _, a in ipairs(avail) do
		parts[#parts + 1] = string.format("%s x%d", a.name, a.buyCount * a.perStack)
		totalCost = totalCost + (a.totalPrice or 0)
	end
	local money = ns.Compat.GetMoney()
	local canAfford = (money == 0 or money >= totalCost)

	merchantBar._title:SetText(string.format("匠途补给 · 匹配 %d 种材料（%s）", #avail, ns.Compat.FormatMoney(totalCost)))
	merchantBar._desc:SetText(table.concat(parts, "、"))
	merchantBar._buyBtn:SetDisabled(not canAfford)
	merchantBar._buyBtn:SetLabel(canAfford and "一键买齐材料" or "金币不足")
	merchantBar:ClearAllPoints()
	merchantBar:SetPoint("BOTTOMLEFT", MerchantFrame, "TOPLEFT", 0, 6)
	merchantBar:Show()
end

---------------------------------------------------------------------------
-- 3. Trainer Smart Highlight & 1-Click Learn Strip (Fixes D-10: normalized match + gold check!)
---------------------------------------------------------------------------

local function normalizeName(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("[%s%p·%-—（）%(%)【】]", ""))
end

function Companions.MatchTrainerServices()
	local st = ns.FocusCompiler.GetState()
	local def = st and st.profDef
	if not def then return {} end

	local normProf = normalizeName(def.name)
	local plan = (st.activePlan and #st.activePlan > 0) and st.activePlan or (ns.LevelingGuides.GetPlan(def.key) or {})
	local recipeWant = {}
	for _, step in ipairs(plan) do
		if (st.skill or 0) < step.to then
			recipeWant[normalizeName(step.name)] = true
		end
	end

	local services = ns.Compat.GetTrainerServices()
	local matched = {}
	for _, svc in ipairs(services) do
		if svc.status == "available" then
			local normSvc = normalizeName(svc.name)
			local isTier = normProf ~= "" and normSvc:find(normProf, 1, true) ~= nil
			local isRecipe = recipeWant[normSvc] == true
			if not isRecipe then
				for wantKey in pairs(recipeWant) do
					if wantKey ~= "" and normSvc:find(wantKey, 1, true) then
						isRecipe = true
						break
					end
				end
			end
			if isTier or isRecipe then
				matched[#matched + 1] = svc
			end
		end
	end
	return matched
end

local function createTrainerBar()
	if trainerBar or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	trainerBar = CreateFrame("Frame", "CraftForgeTrainerBar", UIParent)
	trainerBar:SetSize(344, 68)
	trainerBar:SetFrameStrata("HIGH")
	T.StylePanel(trainerBar, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amber })
	trainerBar:Hide()

	trainerBar._title = T.CreateFontString(trainerBar, 12, T.Colors.gold, "LEFT")
	trainerBar._title:SetWidth(202)
	trainerBar._title:SetPoint("TOPLEFT", trainerBar, "TOPLEFT", 10, -8)
	trainerBar._title:SetWordWrap(false)

	trainerBar._desc = T.CreateFontString(trainerBar, 11, T.Colors.textSub, "LEFT")
	trainerBar._desc:SetWidth(202)
	trainerBar._desc:SetPoint("TOPLEFT", trainerBar._title, "BOTTOMLEFT", 0, -4)
	trainerBar._desc:SetWordWrap(true)
	trainerBar._desc:SetMaxLines(2)

	trainerBar._btn = T.CreatePrimaryButton(trainerBar, 116, 30, "学必需配方")
	trainerBar._btn:SetPoint("RIGHT", trainerBar, "RIGHT", -10, 0)
	trainerBar._btn:SetScript("OnClick", function()
		local list = Companions.MatchTrainerServices()
		local n = 0
		for _, svc in ipairs(list) do
			if ns.Compat.BuyTrainerService(svc.index) then n = n + 1 end
		end
		if n > 0 then
			ns.Print(string.format("已学习 %d 项冲级必需技能/配方，已避开多余过渡配方！", n))
			ns.After(0.3, Companions.RefreshTrainer)
		end
	end)
end

function Companions.RefreshTrainer()
	createTrainerBar()
	if not trainerBar then return end
	if not (ClassTrainerFrame and ClassTrainerFrame:IsShown()) then trainerBar:Hide(); return end

	local matched = Companions.MatchTrainerServices()
	if #matched == 0 then
		trainerBar._title:SetText("匠途训练师筛选 · 暂无必需新配方")
		trainerBar._desc:SetText("其他配方非冲级必需，可省下金币不必全学。")
		trainerBar._btn:SetDisabled(true)
		trainerBar._btn:SetLabel("无需学习")
	else
		local names, totalCost = {}, 0
		for i = 1, min(3, #matched) do names[#names + 1] = matched[i].name end
		for _, m in ipairs(matched) do totalCost = totalCost + (m.cost or 0) end
		local money = ns.Compat.GetMoney()
		local canAfford = (money == 0 or money >= totalCost)
		trainerBar._title:SetText(string.format("匠途精选 · %d 项必需（%s）", #matched, ns.Compat.FormatMoney(totalCost)))
		trainerBar._desc:SetText(table.concat(names, "、") .. (#matched > 3 and " 等" or ""))
		trainerBar._btn:SetDisabled(not canAfford)
		trainerBar._btn:SetLabel(canAfford and "学必需配方" or "金币不足")
	end

	trainerBar:ClearAllPoints()
	trainerBar:SetPoint("BOTTOMLEFT", ClassTrainerFrame, "TOPLEFT", 0, 6)
	trainerBar:Show()
end

---------------------------------------------------------------------------
-- 4. Profession / TradeSkill Crafting Companion Strip (Fixes D-09!)
---------------------------------------------------------------------------

local hookedFrames = {}
local function ensureFrameHooks()
	for _, fname in ipairs({ "ProfessionsFrame", "TradeSkillFrame" }) do
		local f = _G[fname]
		if f and not hookedFrames[fname] and f.HookScript then
			hookedFrames[fname] = true
			pcall(f.HookScript, f, "OnShow", function() ns.After(0.1, Companions.RefreshCraft) end)
			pcall(f.HookScript, f, "OnHide", function() if craftBar then craftBar:Hide() end end)
		end
	end
end

local function createCraftBar()
	if craftBar or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	craftBar = CreateFrame("Frame", "CraftForgeCraftBar", UIParent)
	craftBar:SetSize(400, 58)
	craftBar:SetFrameStrata("HIGH")
	T.StylePanel(craftBar, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.green })
	craftBar:Hide()

	craftBar._title = T.CreateFontString(craftBar, 12, T.Colors.goldBright, "LEFT")
	craftBar._title:SetWidth(266)
	craftBar._title:SetPoint("TOPLEFT", craftBar, "TOPLEFT", 10, -8)
	craftBar._title:SetWordWrap(false)

	craftBar._sub = T.CreateFontString(craftBar, 11, T.Colors.textSub, "LEFT")
	craftBar._sub:SetWidth(266)
	craftBar._sub:SetPoint("TOPLEFT", craftBar._title, "BOTTOMLEFT", 0, -4)
	craftBar._sub:SetWordWrap(false)

	craftBar._btn = T.CreatePrimaryButton(craftBar, 114, 28, "一键制造")
	craftBar._btn:SetPoint("RIGHT", craftBar, "RIGHT", -10, 0)
	craftBar._btn:SetScript("OnClick", function()
		local st = ns.FocusCompiler.GetState()
		local f = st and st.focus
		if f and f.spellID then
			local targetN = min(f.crafts or 1, max(1, f.craftableNow or f.crafts or 1))
			if ns.Compat and ns.Compat.CraftRecipe then
				ns.Compat.CraftRecipe(f.spellID, targetN)
			else
				ns.Compat.SelectRecipe(f.spellID, targetN)
			end
		end
	end)
end

function Companions.RefreshCraft()
	ensureFrameHooks()
	createCraftBar()
	if not craftBar then return end
	local anchor = (ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame)
		or (TradeSkillFrame and TradeSkillFrame:IsShown() and TradeSkillFrame)
	if not anchor then craftBar:Hide(); return end

	local st = ns.FocusCompiler.GetState()
	local f = st and st.focus
	if not (f and f.kind == "craft") then craftBar:Hide(); return end

	local canNow = f.craftableNow or 0
	local targetN = min(f.crafts or 1, max(1, canNow))
	craftBar._title:SetText(string.format("匠途冲级 · 制作【%s】（%d / %d）", f.recipeName or "", st.skill or 0, f.to or 300))
	craftBar._sub:SetText(string.format("需约 %d 次 · 背包当前可做 %d 次 · 达 %d 点自动切下一步", f.crafts or 1, canNow, f.to or 300))
	if canNow > 0 then
		craftBar._btn:SetTone("green")
		craftBar._btn:SetLabel(string.format("一键制造 x%d", targetN))
		craftBar._btn:SetDisabled(false)
	else
		craftBar._btn:SetTone("amber")
		craftBar._btn:SetLabel("定位配方")
		craftBar._btn:SetDisabled(false)
	end
	craftBar:ClearAllPoints()
	craftBar:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 6)
	craftBar:Show()
end

function Companions.Show() Companions.RefreshAH() end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

ns.RegisterEvent("AUCTION_HOUSE_SHOW", function()
	ns.FocusCompiler.ClearOverrideWaypoint()
	ns.After(0.15, function()
		Companions.RefreshAH()
		local rep = ns.FocusCompiler and ns.FocusCompiler.GetShoppingReport and ns.FocusCompiler.GetShoppingReport()
		if rep and rep.missingAH and #rep.missingAH > 0 then
			ns.After(0.2, function()
				ns.AuctionHelper.PreloadFirstMissing(rep.missingAH)
			end)
		end
	end)
end)
ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function() if ahPanel then ahPanel:Hide() end end)

ns.RegisterEvent("MERCHANT_SHOW", function() ns.After(0.1, Companions.RefreshMerchant) end)
ns.RegisterEvent("MERCHANT_CLOSED", function() if merchantBar then merchantBar:Hide() end end)

ns.RegisterEvent("TRAINER_SHOW", function() ns.After(0.1, Companions.RefreshTrainer) end)
ns.RegisterEvent("TRAINER_UPDATE", function() ns.After(0.1, Companions.RefreshTrainer) end)
ns.RegisterEvent("TRAINER_CLOSED", function() if trainerBar then trainerBar:Hide() end end)

ns.RegisterEvent("TRADE_SKILL_SHOW", function() ns.After(0.12, Companions.RefreshCraft) end)
ns.RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED", function() ns.After(0.12, Companions.RefreshCraft) end)
ns.RegisterEvent("TRADE_SKILL_CLOSE", function() if craftBar then craftBar:Hide() end end)
ns.RegisterEvent("ADDON_LOADED", function(_, name)
	if name == "Blizzard_Professions" or name == "Blizzard_TradeSkillUI" then
		ns.After(0.1, ensureFrameHooks)
	end
end)

ns.On("FOCUS_UPDATED", function()
	if ns.AuctionHelper.IsAHOpen() then Companions.RefreshAH() end
	if MerchantFrame and MerchantFrame:IsShown() then Companions.RefreshMerchant() end
	if ClassTrainerFrame and ClassTrainerFrame:IsShown() then Companions.RefreshTrainer() end
	Companions.RefreshCraft()
end)

ns.On("AH_SEARCH_STATE", Companions.RefreshAH)
ns.On("PRICE_UPDATED", Companions.RefreshAH)
ns.On("SCAN_PROGRESS", Companions.RefreshAH)
ns.On("SCAN_COMPLETE", Companions.RefreshAH)
