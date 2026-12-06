-- CraftForge UI/DrawerPanel.lua
-- V2.1 Slide-out Companion Drawer (Zero Blizzard scrollbar, Zero anchor conflicts):
--   1. mats     (材料总览: 单/多专业合并 + 背包/银行 + 估价)
--   2. gather   (选区与路线: ZoneScorer 智能卡片 + 钓鱼定点/巡逻切换 + 水下过滤)
--   3. roadmap  (全步总览: 查看当前专业 1-300 全部步骤、点击跳转、一键恢复已跳过步骤 - fixes D-06!)
--   4. settings (偏好设置)

local _, ns = ...

local DrawerPanel = {}
ns.DrawerPanel = DrawerPanel

local ipairs, max = ipairs, math.max

local drawer
local openTab = nil
local matRows, zoneRows, roadRows, settingRows = {}, {}, {}, {}

local DRAWER_W, DRAWER_H = 352, 464

function DrawerPanel.GetOpenTab()
	return (drawer and drawer:IsShown()) and openTab or nil
end

function DrawerPanel.Reanchor()
	if not drawer then return end
	local anchor = ns.FocusWindow and ns.FocusWindow.GetFrame and ns.FocusWindow.GetFrame()
	drawer:ClearAllPoints()
	if anchor and anchor:IsShown() then
		local cx = anchor.GetCenter and select(1, anchor:GetCenter()) or 800
		local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 1400
		if cx and cx > sw * 0.5 then
			drawer:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -8, 0)
		else
			drawer:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, 0)
		end
	else
		drawer:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
end

local function createDrawer()
	if drawer or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	drawer = CreateFrame("Frame", "CraftForgeDrawerPanel", UIParent)
	drawer:SetSize(DRAWER_W, DRAWER_H)
	drawer:SetFrameStrata("MEDIUM")
	drawer:SetClampedToScreen(true)
	T.StylePanel(drawer, T.Colors.bg, T.Colors.borderAccent, { topSheen = true })
	drawer:Hide()

	local hdr = CreateFrame("Frame", nil, drawer)
	hdr:SetHeight(32)
	hdr:SetPoint("TOPLEFT", drawer, "TOPLEFT", 0, 0)
	hdr:SetPoint("TOPRIGHT", drawer, "TOPRIGHT", 0, 0)
	local hBg = hdr:CreateTexture(nil, "BACKGROUND")
	hBg:SetAllPoints(hdr)
	hBg:SetTexture(T.WHITE)
	hBg:SetVertexColor(T.Unpack(T.Colors.bgHeader))

	drawer._title = T.CreateFontString(hdr, 12, T.Colors.gold, "LEFT")
	drawer._title:SetPoint("LEFT", hdr, "LEFT", 12, 0)

	local closeBtn = T.CreateIconButton(hdr, 22, "close", T.Colors.textSub, "收起侧边抽屉")
	closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)
	closeBtn:SetScript("OnClick", function() DrawerPanel.Close() end)

	local div0 = T.CreateDivider(drawer)
	div0:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, 0)
	div0:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", 0, 0)

	local body = CreateFrame("Frame", nil, drawer)
	body:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 10, -8)
	body:SetPoint("BOTTOMRIGHT", drawer, "BOTTOMRIGHT", -10, 10)
	local innerW = DRAWER_W - 20

	-----------------------------------------------------------------------
	-- PAGE 1: 材料总览
	-----------------------------------------------------------------------
	local pMats = CreateFrame("Frame", nil, body)
	pMats:SetAllPoints(body)
	drawer._pMats = pMats

	local mCtrl = CreateFrame("Frame", nil, pMats)
	mCtrl:SetHeight(94)
	mCtrl:SetPoint("TOPLEFT", pMats, "TOPLEFT", 0, 0)
	mCtrl:SetPoint("TOPRIGHT", pMats, "TOPRIGHT", 0, 0)
	T.StylePanel(mCtrl, T.Colors.bgCard, T.Colors.border)

	local scopeBtn = T.CreateGhostButton(mCtrl, 102, 22, "当前阶段", T.Colors.gold, true)
	scopeBtn:SetPoint("TOPLEFT", mCtrl, "TOPLEFT", 6, -7)
	scopeBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		db.mats.scope = (db.mats.scope == "all") and "stage" or "all"
		ns.FocusCompiler.Rebuild("drawer_scope")
	end)
	drawer._scopeBtn = scopeBtn

	local combineBtn = T.CreateGhostButton(mCtrl, 114, 22, "仅当前专业", T.Colors.textSub, true)
	combineBtn:SetPoint("LEFT", scopeBtn, "RIGHT", 6, 0)
	combineBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		db.mats.combineProfs = not db.mats.combineProfs
		DrawerPanel.Refresh()
		ns.Fire("FOCUS_UPDATED", ns.FocusCompiler.GetState())
	end)
	drawer._combineBtn = combineBtn

	local bankBtn = T.CreateGhostButton(mCtrl, 84, 22, "含银行:开", T.Colors.textSub, true)
	bankBtn:SetPoint("LEFT", combineBtn, "RIGHT", 6, 0)
	bankBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		db.mats.includeBank = not db.mats.includeBank
		ns.FocusCompiler.Rebuild("drawer_bank")
	end)
	drawer._bankBtn = bankBtn

	-- Row 2: V3.0 Dynamic Minimum-Cost Toggle + Scan Shortcut
	local modeBtn = T.CreateGhostButton(mCtrl, 154, 22, "路线：智能省金", T.Colors.jade, true)
	modeBtn:SetPoint("TOPLEFT", scopeBtn, "BOTTOMLEFT", 0, -5)
	modeBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		db.mats.planMode = (db.mats.planMode == "static") and "dynamic" or "static"
		ns.FocusCompiler.Rebuild("drawer_plan_mode")
	end)
	drawer._modeBtn = modeBtn

	local scanQuickBtn = T.CreateGhostButton(mCtrl, 154, 22, "扫描拍卖行物价", T.Colors.amberBright, true)
	scanQuickBtn:SetPoint("LEFT", modeBtn, "RIGHT", 8, 0)
	scanQuickBtn:SetScript("OnClick", function()
		if ns.AuctionHelper and ns.AuctionHelper.IsAHOpen() and ns.PriceEngine then
			local st = ns.FocusCompiler.GetState()
			local db = ns.GetDB()
			local pKey = (st.profDef and st.profDef.category ~= "gathering") and st.activeProf or nil
			if pKey then
				local target = ns.MaterialCalc.GetScopeTarget(st.skill or 1, st.maxCap or 75, db.mats.scope)
				ns.PriceEngine.StartBulkScan(pKey, st.skill or 1, target)
			end
		else
			ns.FocusCompiler.NavigateToAuctioneer()
		end
	end)
	drawer._scanQuickBtn = scanQuickBtn

	local goAH = T.CreatePrimaryButton(mCtrl, 154, 25, "带我去拍卖师")
	goAH:SetPoint("BOTTOMLEFT", mCtrl, "BOTTOMLEFT", 6, 6)
	goAH:SetScript("OnClick", function() ns.FocusCompiler.NavigateToAuctioneer() end)

	local goVendor = T.CreateGhostButton(mCtrl, 154, 25, "带我去材料商", T.Colors.blue, true)
	goVendor:SetPoint("LEFT", goAH, "RIGHT", 8, 0)
	goVendor:SetScript("OnClick", function() ns.FocusCompiler.NavigateToVendor() end)

	local matStats = T.CreateFontString(pMats, 11, T.Colors.textSub, "LEFT")
	matStats:SetWidth(innerW - 4)
	matStats:SetPoint("TOPLEFT", mCtrl, "BOTTOMLEFT", 2, -7)
	matStats:SetWordWrap(true)
	drawer._matStats = matStats

	local mScroll, mContent = T.CreateSmoothScroll(pMats)
	mScroll:SetPoint("TOPLEFT", matStats, "BOTTOMLEFT", -2, -6)
	mScroll:SetPoint("BOTTOMRIGHT", pMats, "BOTTOMRIGHT", 0, 0)
	drawer._mScroll, drawer._mContent = mScroll, mContent

	-----------------------------------------------------------------------
	-- PAGE 2: 选区与路线
	-----------------------------------------------------------------------
	local pGather = CreateFrame("Frame", nil, body)
	pGather:SetAllPoints(body)
	drawer._pGather = pGather

	local gCtrl = CreateFrame("Frame", nil, pGather)
	gCtrl:SetHeight(68)
	gCtrl:SetPoint("TOPLEFT", pGather, "TOPLEFT", 0, 0)
	gCtrl:SetPoint("TOPRIGHT", pGather, "TOPRIGHT", 0, 0)
	T.StylePanel(gCtrl, T.Colors.bgCard, T.Colors.border)

	local gMapBtn = T.CreatePrimaryButton(gCtrl, 142, 25, "打开地图看路线")
	gMapBtn:SetPoint("TOPLEFT", gCtrl, "TOPLEFT", 8, -8)
	gMapBtn:SetScript("OnClick", function()
		local rp = ns.RoutePlanner.GetState()
		if rp and rp.mapID then ns.MapOverlay.OpenZoneMap(rp.mapID) end
	end)

	local gReplan = T.CreateGhostButton(gCtrl, 82, 25, "重算环线", T.Colors.gold, true)
	gReplan:SetPoint("LEFT", gMapBtn, "RIGHT", 6, 0)
	gReplan:SetScript("OnClick", function()
		local rp = ns.RoutePlanner.GetState()
		if rp and rp.profKey then
			ns.RoutePlanner.Build(rp.profKey, rp.skill, rp.mapID)
			ns.Print("已按当前坐标重新计算最优闭环！")
		end
	end)

	local gReset = T.CreateGhostButton(gCtrl, 76, 25, "清冷却", T.Colors.textSub, true)
	gReset:SetPoint("LEFT", gReplan, "RIGHT", 6, 0)
	gReset:SetScript("OnClick", function()
		ns.RoutePlanner.ClearVisited()
		ns.Print("已重置本图节点冷却。")
	end)

	local modeToggle = T.CreateGhostButton(gCtrl, 166, 22, "水下草药：已过滤", T.Colors.textSub, true)
	modeToggle:SetPoint("BOTTOMLEFT", gCtrl, "BOTTOMLEFT", 8, 6)
	modeToggle:SetScript("OnClick", function()
		local db = ns.GetDB()
		local st = ns.FocusCompiler.GetState()
		if st.activeProf == "fishing" then
			db.nav.fishingPatrolMode = not db.nav.fishingPatrolMode
			ns.FocusCompiler.Rebuild("fishing_mode")
		else
			db.nav.includeUnderwater = not db.nav.includeUnderwater
			local rp = ns.RoutePlanner.GetState()
			if rp and rp.profKey then ns.RoutePlanner.Build(rp.profKey, rp.skill, rp.mapID) end
		end
		DrawerPanel.Refresh()
	end)
	drawer._modeToggle = modeToggle

	drawer._gSummary = T.CreateFontString(gCtrl, 10, T.Colors.gold, "RIGHT")
	drawer._gSummary:SetPoint("BOTTOMRIGHT", gCtrl, "BOTTOMRIGHT", -8, 10)

	local zHdr = T.CreateFontString(pGather, 11, T.Colors.textSub, "LEFT")
	zHdr:SetWidth(innerW - 4)
	zHdr:SetPoint("TOPLEFT", gCtrl, "BOTTOMLEFT", 2, -8)
	zHdr:SetText("按「有效节点 + 角色等级安全 + 距离」智能排序（点击切换）：")

	local zScroll, zContent = T.CreateSmoothScroll(pGather)
	zScroll:SetPoint("TOPLEFT", zHdr, "BOTTOMLEFT", -2, -6)
	zScroll:SetPoint("BOTTOMRIGHT", pGather, "BOTTOMRIGHT", 0, 0)
	drawer._zScroll, drawer._zContent = zScroll, zContent

	-----------------------------------------------------------------------
	-- PAGE 3: 全步总览 Roadmap (Fixes D-06!)
	-----------------------------------------------------------------------
	local pRoad = CreateFrame("Frame", nil, body)
	pRoad:SetAllPoints(body)
	drawer._pRoad = pRoad

	local rTop = CreateFrame("Frame", nil, pRoad)
	rTop:SetHeight(32)
	rTop:SetPoint("TOPLEFT", pRoad, "TOPLEFT", 0, 0)
	rTop:SetPoint("TOPRIGHT", pRoad, "TOPRIGHT", 0, 0)
	T.StylePanel(rTop, T.Colors.bgCard, T.Colors.border)

	drawer._rInfo = T.CreateFontString(rTop, 11, T.Colors.textSub, "LEFT")
	drawer._rInfo:SetPoint("LEFT", rTop, "LEFT", 8, 0)

	local restoreBtn = T.CreateGhostButton(rTop, 104, 22, "恢复已跳过", T.Colors.gold, true)
	restoreBtn:SetPoint("RIGHT", rTop, "RIGHT", -6, 0)
	restoreBtn:SetScript("OnClick", function()
		ns.FocusCompiler.ClearSkips()
		DrawerPanel.Refresh()
	end)
	drawer._restoreBtn = restoreBtn

	local rScroll, rContent = T.CreateSmoothScroll(pRoad)
	rScroll:SetPoint("TOPLEFT", rTop, "BOTTOMLEFT", 0, -8)
	rScroll:SetPoint("BOTTOMRIGHT", pRoad, "BOTTOMRIGHT", 0, 0)
	drawer._rScroll, drawer._rContent = rScroll, rContent

	-----------------------------------------------------------------------
	-- PAGE 4: 偏好设置
	-----------------------------------------------------------------------
	local pSet = CreateFrame("Frame", nil, body)
	pSet:SetAllPoints(body)
	drawer._pSet = pSet

	local sScroll, sContent = T.CreateSmoothScroll(pSet)
	sScroll:SetPoint("TOPLEFT", pSet, "TOPLEFT", 0, 0)
	sScroll:SetPoint("BOTTOMRIGHT", pSet, "BOTTOMRIGHT", 0, 0)
	drawer._sScroll, drawer._sContent = sScroll, sContent
end

---------------------------------------------------------------------------
-- Render Pages
---------------------------------------------------------------------------

local function renderMatsPage()
	local T = ns.Theme
	local db = ns.GetDB()
	local st = ns.FocusCompiler.GetState()
	local rep = ns.FocusCompiler.GetShoppingReport()

	drawer._scopeBtn:SetLabel((db.mats.scope == "all") and "范围：全程300" or "范围：当前阶段")
	drawer._combineBtn:SetLabel(db.mats.combineProfs and "合并全专业" or "仅当前专业")
	drawer._combineBtn:SetActive(db.mats.combineProfs)
	drawer._bankBtn:SetLabel(db.mats.includeBank and "含银行:开" or "含银行:关")
	local isDyn = (db.mats.planMode ~= "static")
	drawer._modeBtn:SetLabel(isDyn and "路线：智能省金" or "路线：经典固定")
	drawer._modeBtn:SetActive(isDyn)
	if drawer._scanQuickBtn then
		local ahOpen = ns.AuctionHelper and ns.AuctionHelper.IsAHOpen()
		drawer._scanQuickBtn:SetLabel(ahOpen and "立即扫描物价" or "去拍卖行扫价")
	end

	local items = (rep and rep.all) or {}
	if #items == 0 then
		drawer._matStats:SetText("当前无待购制造材料（所有已学制造/辅助专业均已满级或尚未学习）。")
	else
		local costStr = (rep.missingEstCopper and rep.missingEstCopper > 0)
			and (" · 估价 " .. ns.Compat.FormatMoney(rep.missingEstCopper)) or ""
		local autoTag = (rep.combined and not db.mats.combineProfs) and "（已自动汇总）" or ""
		local line1 = string.format("共 %d 项材料 · 缺 %d 项（拍卖 %d / 商人 %d）%s%s",
			#items, rep.totalMissingCount or 0, #(rep.missingAH or {}), #(rep.missingVendor or {}), costStr, autoTag)
		local extraLines = { line1 }
		local opt = st and st.optResult
		if opt and not rep.combined then
			if opt.activeMode == "dynamic" then
				local saveTxt = (opt.savedCopper and opt.savedCopper > 0)
					and ("预计省 " .. ns.Compat.FormatMoney(opt.savedCopper)) or "已优先消化背包存货"
				extraLines[#extraLines + 1] = "|cff58C98F智能省金已启用|r · " .. saveTxt
			elseif opt.needsScan then
				extraLines[#extraLines + 1] = "|cffF2B653未扫物价|r · 暂用无限服推荐路线（拍卖行点「扫描物价」解锁省金）"
			end
		end
		local b = st and st.budget
		if b and b.status == "short" and not rep.combined then
			extraLines[#extraLines + 1] = string.format("|cffE8635D金币预警|r · 持 %s / 需 %s（当前可先冲至 %d 点）",
				ns.Compat.FormatMoney(b.walletCopper), ns.Compat.FormatMoney(b.totalRequiredCopper), b.affordableSkill)
		end
		drawer._matStats:SetText(table.concat(extraLines, "\n"))
	end

	local y = 0
	for i, item in ipairs(items) do
		local row = matRows[i]
		if not row then
			row = CreateFrame("Frame", nil, drawer._mContent)
			row:SetSize(DRAWER_W - 30, 38)
			local bg = row:CreateTexture(nil, "BACKGROUND")
			bg:SetAllPoints(row)
			bg:SetTexture(T.WHITE)
			row._bg = bg

			local ic = row:CreateTexture(nil, "ARTWORK")
			ic:SetSize(24, 24)
			ic:SetPoint("LEFT", row, "LEFT", 6, 0)
			ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			row._ic = ic

			local nm = T.CreateFontString(row, 11, T.Colors.text, "LEFT")
			nm:SetPoint("TOPLEFT", ic, "TOPRIGHT", 7, 1)
			nm:SetWidth(166)
			nm:SetWordWrap(false)
			row._nm = nm

			local meta = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
			meta:SetPoint("TOPLEFT", nm, "BOTTOMLEFT", 0, -2)
			meta:SetWidth(166)
			meta:SetWordWrap(false)
			row._meta = meta

			local cnt = T.CreateFontString(row, 11, T.Colors.gold, "RIGHT")
			cnt:SetPoint("RIGHT", row, "RIGHT", -56, 0)
			row._cnt = cnt

			local act = T.CreateGhostButton(row, 48, 22, "搜索", T.Colors.gold, true)
			act:SetPoint("RIGHT", row, "RIGHT", -4, 0)
			act:SetScript("OnClick", function(self)
				local it = self._item
				if not it then return end
				if it.vendor then ns.FocusCompiler.NavigateToVendor()
				elseif ns.AuctionHelper.IsAHOpen() then ns.AuctionHelper.SearchItem(it.itemID, max(1, it.missing))
				else ns.FocusCompiler.NavigateToAuctioneer() end
			end)
			row._act = act

			local okG = T.CreateGlyph(row, "check", 12, T.Colors.green)
			okG:SetPoint("RIGHT", row, "RIGHT", -20, 0)
			row._okG = okG
			matRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", drawer._mContent, "TOPLEFT", 0, -y)
		row._bg:SetVertexColor(0.11, 0.095, 0.082, (i % 2 == 0) and 0.74 or 0.46)
		row._ic:SetTexture(item.icon or 134400)
		local pTag = (item.profNames and #item.profNames > 0) and (" [" .. table.concat(item.profNames, "/") .. "]") or ""
		row._nm:SetText((item.name or "?") .. pTag)

		local src = item.vendor and "|cff42D4C4商人直购|r" or "|cffE08E45拍卖行|r"
		if item.unitPrice and not item.vendor then src = src .. " · " .. ns.Compat.FormatMoney(item.unitPrice) end
		row._meta:SetText(src)

		if item.missing <= 0 then
			row._cnt:SetText(string.format("|cff58C98F%d/%d|r", item.haveTotal, item.needed))
			row._act:Hide(); row._okG:Show()
		else
			local col = (item.haveTotal > 0) and "|cffF2B653" or "|cffE8635D"
			row._cnt:SetText(string.format("%s%d/%d|r", col, item.haveTotal, item.needed))
			row._act._item = item
			row._act:SetLabel(item.vendor and "商人" or (ns.AuctionHelper.IsAHOpen() and "搜索" or "拍卖"))
			row._act:Show(); row._okG:Hide()
		end
		row:Show()
		y = y + 41
	end
	for i = #items + 1, #matRows do matRows[i]:Hide() end
	drawer._mScroll:SetContentHeight(y)
end

local function renderGatherPage()
	local T = ns.Theme
	local db = ns.GetDB()
	local st = ns.FocusCompiler.GetState()
	local rp = ns.RoutePlanner.GetState()

	if st.activeProf == "fishing" then
		local patrol = db.nav.fishingPatrolMode == true
		drawer._modeToggle:SetLabel(patrol and "钓鱼：鱼群巡逻环线" or "钓鱼：定点原地连钓")
		drawer._modeToggle:SetActive(patrol)
	else
		drawer._modeToggle:SetLabel(db.nav.includeUnderwater and "水下草药：已包含" or "水下草药：已过滤")
		drawer._modeToggle:SetActive(db.nav.includeUnderwater)
	end

	local isGather = st.profDef and st.profDef.category == "gathering"
	if not isGather then
		drawer._gSummary:SetText("当前为制造专业")
		for i = 1, #zoneRows do zoneRows[i]:Hide() end
		drawer._zScroll:SetContentHeight(20)
		return
	end

	local scored = rp.scoredZones or {}
	drawer._gSummary:SetText(st.activeProf == "fishing" and not db.nav.fishingPatrolMode
		and "定点安全水域"
		or string.format("闭环 %d 点 · 已巡 %d", #(rp.nodes or {}), ns.RoutePlanner.GetVisitedCount()))

	local y = 0
	for i, z in ipairs(scored) do
		local row = zoneRows[i]
		if not row then
			row = CreateFrame("Button", nil, drawer._zContent)
			row:SetSize(DRAWER_W - 30, 62)
			T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border)

			row._nm = T.CreateFontString(row, 13, T.Colors.text, "LEFT")
			row._nm:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -7)

			row._cnt = T.CreateFontString(row, 11, T.Colors.gold, "RIGHT")
			row._cnt:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -8)

			row._badges = {}
			for b = 1, 3 do
				local bd = T.CreateBadge(row, "", nil, nil)
				bd:Hide()
				row._badges[b] = bd
			end

			row._note = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
			row._note:SetWidth(DRAWER_W - 50)
			row._note:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 10, 6)
			row._note:SetWordWrap(false)

			row:SetScript("OnClick", function(self)
				if self._mapID then
					ns.RoutePlanner.SelectZone(self._mapID)
					ns.MapOverlay.OpenZoneMap(self._mapID)
					DrawerPanel.Refresh()
				end
			end)
			zoneRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", drawer._zContent, "TOPLEFT", 0, -y)
		row._mapID = z.mapID
		local isSel = (z.mapID == rp.mapID)
		T.StylePanel(row, isSel and T.Colors.bgActive or T.Colors.bgSubCard, isSel and T.Colors.borderGold or T.Colors.border)
		row._nm:SetText(z.name)
		row._nm:SetTextColor(T.Unpack(isSel and T.Colors.goldBright or T.Colors.text))
		row._cnt:SetText(string.format("%d 有效点", z.nodeCount or 0))
		row._note:SetText(z.note or "")

		local bx = 10
		for b = 1, 3 do
			local tag = z.tags and z.tags[b]
			local bd = row._badges[b]
			if tag then
				local bgC, txtC
				if tag.kind == "recommend" then bgC, txtC = { 0.27, 0.17, 0.08, 0.95 }, T.Colors.amberBright
				elseif tag.kind == "gold" then bgC, txtC = { 0.09, 0.22, 0.20, 0.95 }, T.Colors.jade
				elseif tag.kind == "safe" then bgC, txtC = { 0.10, 0.22, 0.14, 0.95 }, T.Colors.green
				elseif tag.kind == "caution" then bgC, txtC = { 0.28, 0.18, 0.08, 0.95 }, T.Colors.orange
				elseif tag.kind == "danger" then bgC, txtC = { 0.30, 0.10, 0.10, 0.95 }, T.Colors.red
				else bgC, txtC = { 0.17, 0.145, 0.125, 0.90 }, T.Colors.textSub end
				bd:SetBadge(tag.text, bgC, txtC)
				bd:ClearAllPoints()
				bd:SetPoint("TOPLEFT", row, "TOPLEFT", bx, -26)
				bd:Show()
				bx = bx + bd:GetWidth() + 5
			else
				bd:Hide()
			end
		end

		row:Show()
		y = y + 68
	end
	for i = #scored + 1, #zoneRows do zoneRows[i]:Hide() end
	drawer._zScroll:SetContentHeight(y)
end

local function renderRoadmapPage()
	local T = ns.Theme
	local st = ns.FocusCompiler.GetState()
	local steps = st.allSteps or {}
	local skipped = ns.FocusCompiler.GetSkippedCount()
	drawer._rInfo:SetText(string.format("%s · 共 %d 步（当前第 %d 步）",
		st.profDef and st.profDef.name or "专业", #steps, st.liveStepIdx or 1))
	drawer._restoreBtn:SetShown(skipped > 0)
	if skipped > 0 then drawer._restoreBtn:SetLabel(string.format("恢复 %d 跳过", skipped)) end

	local y = 0
	for i, step in ipairs(steps) do
		local row = roadRows[i]
		if not row then
			row = CreateFrame("Button", nil, drawer._rContent)
			row:SetSize(DRAWER_W - 30, 42)
			local bg = row:CreateTexture(nil, "BACKGROUND")
			bg:SetAllPoints(row)
			bg:SetTexture(T.WHITE)
			row._bg = bg

			local glyph = T.CreateGlyph(row, "dot", 11, T.Colors.gold)
			glyph:SetPoint("LEFT", row, "LEFT", 7, 0)
			row._glyph = glyph

			local t1 = T.CreateFontString(row, 11, T.Colors.text, "LEFT")
			t1:SetWidth(DRAWER_W - 62)
			t1:SetPoint("TOPLEFT", row, "TOPLEFT", 24, -6)
			t1:SetWordWrap(false)
			row._t1 = t1

			local t2 = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
			t2:SetWidth(DRAWER_W - 62)
			t2:SetPoint("TOPLEFT", t1, "BOTTOMLEFT", 0, -2)
			t2:SetWordWrap(false)
			row._t2 = t2

			row:SetScript("OnClick", function(self)
				if self._idx then
					ns.FocusCompiler.JumpToStep(self._idx)
					DrawerPanel.Refresh()
				end
			end)
			roadRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", drawer._rContent, "TOPLEFT", 0, -y)
		row._idx = i
		local isLive = (i == st.liveStepIdx)
		local isView = (i == st.activeStepIdx)
		if isView then
			row._bg:SetVertexColor(T.Unpack(T.Colors.bgActive, 0.78))
			row._glyph:SetKind("chevron_right"); row._glyph:SetColor(T.Colors.goldBright)
			row._t1:SetTextColor(T.Unpack(T.Colors.goldBright))
		elseif step.done then
			row._bg:SetVertexColor(T.Unpack(T.Colors.greenBg, 0.32))
			row._glyph:SetKind("check"); row._glyph:SetColor(T.Colors.green)
			row._t1:SetTextColor(T.Unpack(T.Colors.textDim))
		elseif step.skipped then
			row._bg:SetVertexColor(0.11, 0.09, 0.08, 0.55)
			row._glyph:SetKind("minus"); row._glyph:SetColor(T.Colors.orange)
			row._t1:SetTextColor(T.Unpack(T.Colors.orange))
		else
			row._bg:SetVertexColor(0.11, 0.095, 0.082, (i % 2 == 0) and 0.70 or 0.45)
			row._glyph:SetKind("dot"); row._glyph:SetColor(isLive and T.Colors.gold or T.Colors.textDim)
			row._t1:SetTextColor(T.Unpack(T.Colors.text))
		end

		local prefix = string.format("%d. ", i)
		local suffix = step.skipped and "（已跳过 · 点击恢复）" or (isLive and " [当前]" or "")
		row._t1:SetText(prefix .. (step.title or "") .. suffix)
		row._t2:SetText(step.phaseTag or step.summary or "")
		row:Show()
		y = y + 45
	end
	for i = #steps + 1, #roadRows do roadRows[i]:Hide() end
	drawer._rScroll:SetContentHeight(y)
end

local function renderSettingsPage()
	local T = ns.Theme
	local db = ns.GetDB()
	local defs = {
		{ label = "启用动态最省金 DP 规划（含存货优先）", desc = "按实时物价与背包/银行库存动态算出花钱最少的冲级配方",
		  get = function() return db.mats.planMode ~= "static" end,
		  set = function(v) db.mats.planMode = v and "dynamic" or "static"; ns.FocusCompiler.Rebuild("set_plan_mode") end },
		{ label = "联动 Polestar_Nav 真实道路寻路", desc = "主城与野外优先沿道路规划而非穿墙直线",
		  get = function() return db.nav.usePolestarNav end,
		  set = function(v) db.nav.usePolestarNav = v; ns.Fire("NAV_CHANGED") end },
		{ label = "小地图实时雷达与流动轨迹点", desc = "野外采集时在小地图直接显示前方路线与矿草点",
		  get = function() return db.nav.showMinimapRadar end,
		  set = function(v) db.nav.showMinimapRadar = v end },
		{ label = "世界地图闭环路线与方向箭头", desc = "在世界地图绘制青玉导航线与琥珀采集闭环节点",
		  get = function() return db.nav.showWorldMapRoute end,
		  set = function(v) db.nav.showWorldMapRoute = v; ns.Fire("NAV_CHANGED") end },
		{ label = "钓鱼模式：沿海岸鱼群巡逻环线", desc = "关闭=推荐原地定点连钓；开启=沿海岸鱼群跑环",
		  get = function() return db.nav.fishingPatrolMode end,
		  set = function(v) db.nav.fishingPatrolMode = v; ns.FocusCompiler.Rebuild("fish_opt") end },
		{ label = "精简方向箭头模式", desc = "只显示方向盘与距离码数（也可右键箭头切换）",
		  get = function() return db.ui.arrowCompact end,
		  set = function(v) db.ui.arrowCompact = v; if ns.Arrow then ns.Arrow.Refresh() end end },
		{ label = "采集包含水下草药（荆棘藻等）", desc = "默认过滤水下点位，避免陆地跑环往海里绕",
		  get = function() return db.nav.includeUnderwater end,
		  set = function(v) db.nav.includeUnderwater = v; ns.Fire("STATE_DIRTY", "uw_opt") end },
		{ label = "采集未开启寻找草药/矿物时提醒", desc = "已学草药学或采矿但未开启对应追踪 Buff 时在顶部轻提示，点击一键开启",
		  get = function() return db.prompts.trackingReminder ~= false end,
		  set = function(v) db.prompts.trackingReminder = v; if ns.ActionCard and ns.ActionCard.EvaluateLag then ns.ActionCard.EvaluateLag() end end },
		{ label = "专业落后于角色等级时显示轻提示", desc = "未开启导航时，若已学主专业落后于当前等级参考进度则显示可点击轻提示",
		  get = function() return db.prompts.lagReminder ~= false end,
		  set = function(v) db.prompts.lagReminder = v; if ns.ActionCard and ns.ActionCard.EvaluateLag then ns.ActionCard.EvaluateLag() end end },
		{ label = "落后提示包含辅助专业（烹饪/急救/钓鱼）", desc = "默认仅提醒主专业，开启后也会提醒落后的辅助专业",
		  get = function() return db.prompts.lagIncludeSecondary == true end,
		  set = function(v) db.prompts.lagIncludeSecondary = v; if ns.ActionCard and ns.ActionCard.EvaluateLag then ns.ActionCard.EvaluateLag() end end },
		{ label = "主城自动滑出紧凑采购通知条", desc = "回暴风城/奥格等主城时紧贴指引仪顶部提醒缺口",
		  get = function() return db.prompts.cityAHCard end,
		  set = function(v) db.prompts.cityAHCard = v; db.prompts.cityVendorCard = v end },
		{ label = "到点轻音效提示", desc = "抵达导航点或自动切换采集节点时播放轻提示音",
		  get = function() return db.ui.soundCues end,
		  set = function(v) db.ui.soundCues = v end },
	}

	local y = 0
	for i, d in ipairs(defs) do
		local row = settingRows[i]
		if not row then
			row = CreateFrame("Button", nil, drawer._sContent)
			row:SetSize(DRAWER_W - 30, 44)
			T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border)

			row._nm = T.CreateFontString(row, 12, T.Colors.text, "LEFT")
			row._nm:SetWidth(DRAWER_W - 102)
			row._nm:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -7)
			row._nm:SetWordWrap(false)

			row._desc = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
			row._desc:SetWidth(DRAWER_W - 102)
			row._desc:SetPoint("TOPLEFT", row._nm, "BOTTOMLEFT", 0, -3)
			row._desc:SetWordWrap(false)

			row._badge = T.CreateBadge(row, "已开启", nil, nil)
			row._badge:SetPoint("RIGHT", row, "RIGHT", -10, 0)

			settingRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", drawer._sContent, "TOPLEFT", 0, -y)
		row._nm:SetText(d.label)
		row._desc:SetText(d.desc)
		local on = d.get() and true or false
		row._badge:SetBadge(on and "已开启" or "已关闭",
			on and { 0.10, 0.24, 0.16, 0.95 } or { 0.17, 0.145, 0.125, 0.90 },
			on and T.Colors.green or T.Colors.textDim)
		row:SetScript("OnClick", function()
			d.set(not d.get())
			renderSettingsPage()
		end)
		row:Show()
		y = y + 48
	end
	drawer._sScroll:SetContentHeight(y)
end

function DrawerPanel.Refresh()
	createDrawer()
	if not (drawer and drawer:IsShown()) then return end

	local titles = {
		mats = "材料总览与价格估算",
		gather = "智能采集选区与环线控制",
		roadmap = "当前专业 1-300 路线总览",
		settings = "匠途工坊 · 偏好设置",
	}
	drawer._title:SetText(titles[openTab] or "详情抽屉")
	drawer._pMats:SetShown(openTab == "mats")
	drawer._pGather:SetShown(openTab == "gather")
	drawer._pRoad:SetShown(openTab == "roadmap")
	drawer._pSet:SetShown(openTab == "settings")

	if openTab == "mats" then renderMatsPage()
	elseif openTab == "gather" then renderGatherPage()
	elseif openTab == "roadmap" then renderRoadmapPage()
	elseif openTab == "settings" then renderSettingsPage() end
end

function DrawerPanel.Open(tabKey)
	createDrawer()
	openTab = tabKey or "mats"
	DrawerPanel.Reanchor()
	if drawer then drawer:Show() end
	DrawerPanel.Refresh()
	ns.Fire("DRAWER_CHANGED", openTab)
end

function DrawerPanel.Close()
	openTab = nil
	if drawer then drawer:Hide() end
	ns.Fire("DRAWER_CHANGED", nil)
end

function DrawerPanel.Toggle(tabKey)
	if drawer and drawer:IsShown() and openTab == tabKey then
		DrawerPanel.Close()
	else
		DrawerPanel.Open(tabKey)
	end
end

ns.On("ADDON_READY", createDrawer)
ns.On("FOCUS_UPDATED", DrawerPanel.Refresh)
ns.On("GATHER_ROUTE_UPDATED", DrawerPanel.Refresh)
ns.On("PRICE_UPDATED", DrawerPanel.Refresh)
ns.On("AH_SEARCH_STATE", DrawerPanel.Refresh)
