-- CraftForge UI/FocusWindow.lua
-- V2.1 Obsidian Forge Compact Guide Instrument:
--   * Fixes D-01: Zero conflicting TOPLEFT+TOPRIGHT anchors (explicit widths + clean vertical flow)
--   * Fixes D-06: Built-in step navigator (< X / N > + Return to Live + Roadmap drawer button)
--   * Fixes D-08: Adaptive profession capsule bar (supports 6-7+ professions without hiding any)

local _, ns = ...

local FocusWindow = {}
ns.FocusWindow = FocusWindow
ns.MainFrame = FocusWindow

local ipairs, max, min, floor = ipairs, math.max, math.min, math.floor

local frame
local collapsed = false
local profPills = {}
local subGoalRows = {}
local upNextRows = {}
local pickerMenu

local WIN_W = 344
local CARD_INNER_W = WIN_W - 40
local COLLAPSED_H = 32

local function savePosition()
	if not frame then return end
	local db = ns.GetDB()
	local pt, _, relPt, x, y = frame:GetPoint(1)
	if pt and x and y then
		db.ui.point = { pt, "UIParent", relPt or pt, floor(x + 0.5), floor(y + 0.5) }
	end
end

function FocusWindow.ResetPosition()
	if not frame then return end
	frame:ClearAllPoints()
	frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -36, -140)
	savePosition()
	if ns.DrawerPanel and ns.DrawerPanel.Reanchor then ns.DrawerPanel.Reanchor() end
	if ns.ActionCard and ns.ActionCard.Reanchor then ns.ActionCard.Reanchor() end
end

function FocusWindow.GetFrame() return frame end

---------------------------------------------------------------------------
-- Compact All-12 Profession Picker Popup
---------------------------------------------------------------------------

local function toggleProfessionPicker(anchor)
	if not pickerMenu then
		local T = ns.Theme
		pickerMenu = CreateFrame("Frame", "CraftForgeProfPicker", UIParent)
		pickerMenu:SetSize(216, 326)
		pickerMenu:SetFrameStrata("DIALOG")
		T.StylePanel(pickerMenu, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true })
		pickerMenu:Hide()

		local hdr = T.CreateFontString(pickerMenu, 11, T.Colors.gold, "LEFT")
		hdr:SetPoint("TOPLEFT", pickerMenu, "TOPLEFT", 10, -8)
		hdr:SetText("选择专业路线（全 12 专业）")

		local closeP = T.CreateIconButton(pickerMenu, 18, "close", T.Colors.textSub, "关闭")
		closeP:SetPoint("TOPRIGHT", pickerMenu, "TOPRIGHT", -6, -6)
		closeP:SetScript("OnClick", function() pickerMenu:Hide() end)

		local yOff = -28
		for _, key in ipairs(ns.Professions.Order) do
			local def = ns.Professions.Get(key)
			local btn = CreateFrame("Button", nil, pickerMenu)
			btn:SetSize(198, 23)
			btn:SetPoint("TOPLEFT", pickerMenu, "TOPLEFT", 9, yOff)

			local hl = btn:CreateTexture(nil, "BACKGROUND")
			hl:SetAllPoints(btn)
			hl:SetTexture(T.WHITE)
			hl:SetVertexColor(0.24, 0.19, 0.15, 0.0)
			btn._hl = hl

			local ic = btn:CreateTexture(nil, "ARTWORK")
			ic:SetSize(16, 16)
			ic:SetPoint("LEFT", btn, "LEFT", 4, 0)
			ic:SetTexture(def.icon)
			ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			local lbl = T.CreateFontString(btn, 12, T.Colors.text, "LEFT")
			lbl:SetPoint("LEFT", ic, "RIGHT", 6, 0)
			lbl:SetText(def.name)

			local rankTxt = T.CreateFontString(btn, 11, T.Colors.textSub, "RIGHT")
			rankTxt:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
			btn._rankTxt = rankTxt
			btn._profKey = key

			btn:SetScript("OnEnter", function(self) self._hl:SetVertexColor(0.24, 0.19, 0.15, 0.78) end)
			btn:SetScript("OnLeave", function(self) self._hl:SetVertexColor(0.24, 0.19, 0.15, 0.0) end)
			btn:SetScript("OnClick", function(self)
				pickerMenu:Hide()
				ns.FocusCompiler.SetActiveProfession(self._profKey)
			end)
			pickerMenu["_btn_" .. key] = btn
			yOff = yOff - 24
		end
	end

	if pickerMenu:IsShown() then pickerMenu:Hide(); return end

	local st = ns.FocusCompiler.GetState()
	local learned = st.learnedProfs or {}
	for _, key in ipairs(ns.Professions.Order) do
		local btn = pickerMenu["_btn_" .. key]
		if btn then
			local info = learned[key]
			if info then
				btn._rankTxt:SetText(string.format("%d/%d", info.rank, info.maxRank))
				btn._rankTxt:SetTextColor(ns.Theme.Unpack(ns.Theme.Colors.gold))
			else
				btn._rankTxt:SetText("预览")
				btn._rankTxt:SetTextColor(ns.Theme.Unpack(ns.Theme.Colors.textDim))
			end
		end
	end

	pickerMenu:ClearAllPoints()
	pickerMenu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
	pickerMenu:Show()
end

---------------------------------------------------------------------------
-- Frame Creation (Clean Non-Conflicting Anchors: Fixes D-01!)
---------------------------------------------------------------------------

local function createFrame()
	if frame or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme
	local db = ns.GetDB()

	frame = CreateFrame("Frame", "CraftForgeFocusWindow", UIParent)
	frame:SetSize(WIN_W, 340)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not ns.GetDB().ui.locked then self:StartMoving() end
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition()
		if ns.DrawerPanel and ns.DrawerPanel.Reanchor then ns.DrawerPanel.Reanchor() end
		if ns.ActionCard and ns.ActionCard.Reanchor then ns.ActionCard.Reanchor() end
	end)
	T.StylePanel(frame, T.Colors.bg, T.Colors.borderAccent, { topSheen = true })

	local p = db.ui.point or { "TOPRIGHT", "UIParent", "TOPRIGHT", -36, -140 }
	frame:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])
	frame:SetScale(db.ui.scale or 1.0)

	-- 1. Header Bar
	local header = CreateFrame("Frame", nil, frame)
	header:SetHeight(32)
	header:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)

	local hBg = header:CreateTexture(nil, "BACKGROUND")
	hBg:SetAllPoints(header)
	hBg:SetTexture(T.WHITE)
	hBg:SetVertexColor(T.Unpack(T.Colors.bgHeader))

	local logo = header:CreateTexture(nil, "ARTWORK")
	logo:SetSize(16, 16)
	logo:SetPoint("LEFT", header, "LEFT", 10, 0)
	logo:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
	logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local title = T.CreateFontString(header, 12, T.Colors.gold, "LEFT")
	title:SetPoint("LEFT", logo, "RIGHT", 7, 0)
	title:SetText("匠途工坊")

	local closeBtn = T.CreateIconButton(header, 22, "close", T.Colors.textSub, "隐藏面板（/cf 重新打开）")
	closeBtn:SetPoint("RIGHT", header, "RIGHT", -6, 0)
	closeBtn:SetScript("OnClick", function()
		db.ui.shown = false
		frame:Hide()
		if pickerMenu then pickerMenu:Hide() end
		if ns.DrawerPanel and ns.DrawerPanel.Close then ns.DrawerPanel.Close() end
		if ns.ActionCard and ns.ActionCard.Reanchor then ns.ActionCard.Reanchor() end
	end)

	local collapseBtn = T.CreateIconButton(header, 22, "minus", T.Colors.textSub, "折叠 / 展开指引仪")
	collapseBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
	collapseBtn:SetScript("OnClick", function()
		collapsed = not collapsed
		collapseBtn:SetGlyph(collapsed and "plus" or "minus")
		if collapsed then
			frame._body:Hide()
			frame:SetHeight(COLLAPSED_H)
			if ns.DrawerPanel and ns.DrawerPanel.Close then ns.DrawerPanel.Close() end
		else
			frame._body:Show()
			FocusWindow.Refresh()
		end
	end)

	local lockBtn = T.CreateIconButton(header, 22, db.ui.locked and "lock" or "unlock", T.Colors.textSub, "锁定 / 解锁拖动")
	lockBtn:SetPoint("RIGHT", collapseBtn, "LEFT", -2, 0)
	lockBtn:SetScript("OnClick", function()
		db.ui.locked = not db.ui.locked
		lockBtn:SetGlyph(db.ui.locked and "lock" or "unlock", db.ui.locked and T.Colors.gold or T.Colors.textSub)
		ns.Print(db.ui.locked and "窗口位置已锁定。" or "窗口已解锁，可拖动。")
	end)

	-- Explicit 1-Click Start / Stop Navigation Toggle (keeps arrow & map 100% quiet until clicked!)
	local navBtn = T.CreateGhostButton(header, 68, 20, "开启导航", T.Colors.amberBright, true)
	navBtn:SetPoint("RIGHT", lockBtn, "LEFT", -6, 0)
	navBtn:SetScript("OnClick", function()
		if ns.FocusCompiler then ns.FocusCompiler.ToggleNav() end
	end)
	frame._navBtn = navBtn

	local body = CreateFrame("Frame", nil, frame)
	body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
	body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	frame._body = body

	local div0 = T.CreateDivider(body)
	div0:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	div0:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)

	-- 2. Profession Capsule Strip
	local profStrip = CreateFrame("Frame", nil, body)
	profStrip:SetHeight(30)
	profStrip:SetPoint("TOPLEFT", body, "TOPLEFT", 10, -6)
	profStrip:SetPoint("TOPRIGHT", body, "TOPRIGHT", -10, -6)
	frame._profStrip = profStrip

	local addProfBtn = T.CreateIconButton(profStrip, 24, "plus", T.Colors.amber, "预览或切换全部 12 个专业")
	addProfBtn:SetPoint("RIGHT", profStrip, "RIGHT", 0, 0)
	T.StylePanel(addProfBtn, T.Colors.bgSubCard, T.Colors.border)
	addProfBtn:SetScript("OnClick", function(self) toggleProfessionPicker(self) end)

	-- 3. Active Profession Progress Strip
	local progWrap = CreateFrame("Frame", nil, body)
	progWrap:SetHeight(24)
	progWrap:SetPoint("TOPLEFT", profStrip, "BOTTOMLEFT", 0, -4)
	progWrap:SetPoint("TOPRIGHT", profStrip, "BOTTOMRIGHT", 0, -4)

	frame._profName = T.CreateFontString(progWrap, 13, T.Colors.text, "LEFT")
	frame._profName:SetPoint("TOPLEFT", progWrap, "TOPLEFT", 0, 0)

	frame._profSkill = T.CreateFontString(progWrap, 12, T.Colors.goldBright, "RIGHT")
	frame._profSkill:SetPoint("TOPRIGHT", progWrap, "TOPRIGHT", 0, 0)

	frame._progBar = T.CreateProgressBar(progWrap, WIN_W - 20, 5)
	frame._progBar:SetPoint("BOTTOMLEFT", progWrap, "BOTTOMLEFT", 0, 0)
	frame._progBar:SetPoint("BOTTOMRIGHT", progWrap, "BOTTOMRIGHT", 0, 0)

	-- 4. THE FOCUS CARD (Obsidian Forge card with 3px vertical left glow stripe!)
	local card = CreateFrame("Frame", nil, body)
	card:SetPoint("TOPLEFT", progWrap, "BOTTOMLEFT", 0, -8)
	card:SetPoint("TOPRIGHT", progWrap, "BOTTOMRIGHT", 0, -8)
	card:SetHeight(180)
	T.StylePanel(card, T.Colors.bgCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amber })
	frame._card = card

	-- Top Row inside Card: Phase Badge (left) + Step Browser '< 2/12 >' & Skip (right)
	local cardTop = CreateFrame("Frame", nil, card)
	cardTop:SetHeight(20)
	cardTop:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -8)
	cardTop:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)

	local phaseBadge = T.CreateBadge(cardTop, "当前指引", { 0.26, 0.17, 0.09, 0.90 }, T.Colors.amberBright)
	phaseBadge:SetPoint("LEFT", cardTop, "LEFT", 0, 0)
	frame._phaseBadge = phaseBadge

	local skipBtn = T.CreateGhostButton(cardTop, 36, 18, "跳过", T.Colors.textDim, false)
	skipBtn:SetPoint("RIGHT", cardTop, "RIGHT", 0, 0)
	skipBtn:SetScript("OnClick", function() ns.FocusCompiler.SkipCurrent() end)
	frame._skipBtn = skipBtn

	local nextBtn = T.CreateIconButton(cardTop, 18, "chevron_right", T.Colors.textSub, "预览下一步")
	nextBtn:SetPoint("RIGHT", skipBtn, "LEFT", -2, 0)
	nextBtn:SetScript("OnClick", function() ns.FocusCompiler.NextStep() end)

	local stepCounter = T.CreateFontString(cardTop, 10, T.Colors.textSub, "CENTER")
	stepCounter:SetWidth(36)
	stepCounter:SetPoint("RIGHT", nextBtn, "LEFT", -1, 0)
	frame._stepCounter = stepCounter

	local prevBtn = T.CreateIconButton(cardTop, 18, "chevron_left", T.Colors.textSub, "查看上一步")
	prevBtn:SetPoint("RIGHT", stepCounter, "LEFT", -1, 0)
	prevBtn:SetScript("OnClick", function() ns.FocusCompiler.PrevStep() end)

	-- Browse Banner (shown only when viewing non-live step or when steps are skipped)
	local browseBar = CreateFrame("Frame", nil, card)
	browseBar:SetHeight(20)
	browseBar:SetWidth(CARD_INNER_W)
	browseBar:SetPoint("TOPLEFT", cardTop, "BOTTOMLEFT", 0, -4)
	browseBar:Hide()
	frame._browseBar = browseBar

	local browseTxt = T.CreateFontString(browseBar, 10, T.Colors.orange, "LEFT")
	browseTxt:SetPoint("LEFT", browseBar, "LEFT", 2, 0)
	browseBar._txt = browseTxt

	local liveBtn = T.CreateGhostButton(browseBar, 74, 18, "回到当前步", T.Colors.goldBright, true)
	liveBtn:SetPoint("RIGHT", browseBar, "RIGHT", 0, 0)
	liveBtn:SetScript("OnClick", function()
		local st = ns.FocusCompiler.GetState()
		if st.isBrowsing then ns.FocusCompiler.JumpToLive() else ns.FocusCompiler.ClearSkips() end
	end)
	browseBar._btn = liveBtn

	-- Focus Title (Explicit width -> clean wrapping, zero anchor conflict!)
	local fTitle = T.CreateFontString(card, 13, T.Colors.text, "LEFT")
	fTitle:SetWidth(CARD_INNER_W)
	fTitle:SetPoint("TOPLEFT", cardTop, "BOTTOMLEFT", 0, -8)
	fTitle:SetWordWrap(true)
	frame._fTitle = fTitle

	-- Focus Summary (Anchored cleanly below fTitle, explicit width!)
	local fSummary = T.CreateFontString(card, 11, T.Colors.textSub, "LEFT")
	fSummary:SetWidth(CARD_INNER_W)
	fSummary:SetPoint("TOPLEFT", fTitle, "BOTTOMLEFT", 0, -5)
	fSummary:SetWordWrap(true)
	frame._fSummary = fSummary

	-- SubGoals Container (Anchored cleanly below fSummary, explicit width!)
	local goalsHolder = CreateFrame("Frame", nil, card)
	goalsHolder:SetWidth(CARD_INNER_W)
	goalsHolder:SetHeight(1)
	goalsHolder:SetPoint("TOPLEFT", fSummary, "BOTTOMLEFT", 0, -8)
	frame._goalsHolder = goalsHolder

	-- Action Buttons Row (Anchored cleanly below goalsHolder!)
	local btnRow = CreateFrame("Frame", nil, card)
	btnRow:SetWidth(CARD_INNER_W)
	btnRow:SetHeight(28)
	btnRow:SetPoint("TOPLEFT", goalsHolder, "BOTTOMLEFT", 0, -8)
	frame._btnRow = btnRow

	local ctaBtn = T.CreatePrimaryButton(btnRow, 182, 28, "开始引导")
	ctaBtn:SetPoint("LEFT", btnRow, "LEFT", 0, 0)
	ctaBtn:SetScript("OnClick", function()
		local st = ns.FocusCompiler.GetState()
		if st.focus and st.focus.primaryAction and st.focus.primaryAction.run then
			st.focus.primaryAction.run()
		end
	end)
	frame._ctaBtn = ctaBtn

	local secBtn = T.CreateGhostButton(btnRow, 114, 28, "查看详情", T.Colors.text, true)
	secBtn:SetPoint("LEFT", ctaBtn, "RIGHT", 8, 0)
	secBtn:SetScript("OnClick", function()
		local st = ns.FocusCompiler.GetState()
		if st.focus and st.focus.secondaryAction and st.focus.secondaryAction.run then
			st.focus.secondaryAction.run()
		end
	end)
	frame._secBtn = secBtn

	-- 5. Up-Next Compact Preview
	local nextWrap = CreateFrame("Frame", nil, body)
	nextWrap:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 2, -8)
	nextWrap:SetWidth(WIN_W - 24)
	nextWrap:SetHeight(20)
	frame._nextWrap = nextWrap

	-- 6. Bottom 4-Button Drawer Toolbar (材料 / 选区 / 路线 / 设置)
	local barDiv = T.CreateDivider(body)
	barDiv:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 34)
	barDiv:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 34)

	local bottomBar = CreateFrame("Frame", nil, body)
	bottomBar:SetHeight(32)
	bottomBar:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 10, 2)
	bottomBar:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -10, 2)

	local drawerBtns = {
		{ key = "mats",     label = "材料总览", w = 78 },
		{ key = "gather",   label = "选区路线", w = 78 },
		{ key = "roadmap",  label = "全步总览", w = 78 },
		{ key = "settings", label = "设置",     w = 72 },
	}
	local xOff = 0
	for _, info in ipairs(drawerBtns) do
		local b = T.CreateGhostButton(bottomBar, info.w, 24, info.label, T.Colors.textSub, true)
		b:SetPoint("LEFT", bottomBar, "LEFT", xOff, 0)
		b:SetScript("OnClick", function()
			if ns.DrawerPanel then ns.DrawerPanel.Toggle(info.key) end
		end)
		frame["_drawerBtn_" .. info.key] = b
		xOff = xOff + info.w + 6
	end

	if not db.ui.shown then frame:Hide() end
end

---------------------------------------------------------------------------
-- Dynamic Adaptive Rendering (Fixes D-01 & D-08!)
---------------------------------------------------------------------------

local function renderProfStrip(st)
	local T = ns.Theme
	local learned = st.learnedProfs or {}
	local list = {}
	for _, key in ipairs(ns.Professions.Order) do
		if learned[key] then list[#list + 1] = key end
	end
	if st.activeProf and not learned[st.activeProf] then
		table.insert(list, 1, st.activeProf)
	end

	local count = #list
	local availW = WIN_W - 50 -- space left of '+' button
	local gap = (count >= 6) and 3 or 4
	local pillW = (count > 0) and min(54, max(36, floor((availW - (count - 1) * gap) / count))) or 52
	local compactPill = (pillW < 45)

	local x = 0
	for i = 1, max(count, #profPills) do
		local key = list[i]
		if key then
			local def = ns.Professions.Get(key)
			local info = learned[key]
			local pill = profPills[i]
			if not pill then
				pill = CreateFrame("Button", nil, frame._profStrip)
				pill:SetSize(50, 24)
				T.StylePanel(pill, T.Colors.bgSubCard, T.Colors.border)

				local ic = pill:CreateTexture(nil, "ARTWORK")
				ic:SetSize(16, 16)
				ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				pill._ic = ic

				local num = T.CreateFontString(pill, 10, T.Colors.text, "LEFT")
				pill._num = num

				pill:SetScript("OnClick", function(self) ns.FocusCompiler.SetActiveProfession(self._key) end)
				pill:SetScript("OnEnter", function(self)
					if GameTooltip and self._tip then
						GameTooltip:SetOwner(self, "ANCHOR_TOP")
						GameTooltip:SetText(self._tip, T.Unpack(T.Colors.amberBright))
						GameTooltip:Show()
					end
				end)
				pill:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
				profPills[i] = pill
			end

			pill:SetSize(pillW, 24)
			pill:ClearAllPoints()
			pill:SetPoint("LEFT", frame._profStrip, "LEFT", x, 0)
			pill._ic:ClearAllPoints()
			pill._num:ClearAllPoints()
			if compactPill then
				pill._ic:SetSize(14, 14)
				pill._ic:SetPoint("LEFT", pill, "LEFT", 3, 0)
				pill._num:SetPoint("LEFT", pill._ic, "RIGHT", 2, 0)
			else
				pill._ic:SetSize(16, 16)
				pill._ic:SetPoint("LEFT", pill, "LEFT", 4, 0)
				pill._num:SetPoint("LEFT", pill._ic, "RIGHT", 4, 0)
			end

			pill._key = key
			pill._ic:SetTexture(def.icon)
			pill._num:SetText(info and tostring(info.rank) or "--")
			pill._tip = info and string.format("%s (%d/%d)", def.name, info.rank, info.maxRank) or (def.name .. "（未学预览）")

			local isSel = (key == st.activeProf)
			T.StylePanel(pill, isSel and T.Colors.bgActive or T.Colors.bgSubCard, isSel and T.Colors.borderGold or T.Colors.border)
			pill._num:SetTextColor(T.Unpack(isSel and T.Colors.goldBright or T.Colors.textSub))
			pill:Show()
			x = x + pillW + gap
		elseif profPills[i] then
			profPills[i]:Hide()
		end
	end
end

local function renderSubGoals(goals)
	local T = ns.Theme
	local y = 0
	for i, g in ipairs(goals or {}) do
		local row = subGoalRows[i]
		if not row then
			row = CreateFrame("Frame", nil, frame._goalsHolder)
			row:SetHeight(21)
			row:SetWidth(CARD_INNER_W)

			local bg = row:CreateTexture(nil, "BACKGROUND")
			bg:SetAllPoints(row)
			bg:SetTexture(T.WHITE)
			row._bg = bg

			local glyph = T.CreateGlyph(row, "dot", 10, T.Colors.gold)
			glyph:SetPoint("LEFT", row, "LEFT", 5, 0)
			row._glyph = glyph

			local rightTxt = T.CreateFontString(row, 10, T.Colors.textSub, "RIGHT")
			rightTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
			rightTxt:SetWidth(84)
			rightTxt:SetWordWrap(false)
			row._rightTxt = rightTxt

			local leftTxt = T.CreateFontString(row, 11, T.Colors.text, "LEFT")
			leftTxt:SetPoint("LEFT", glyph, "RIGHT", 6, 0)
			leftTxt:SetPoint("RIGHT", rightTxt, "LEFT", -6, 0)
			leftTxt:SetWordWrap(false)
			row._leftTxt = leftTxt

			subGoalRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", frame._goalsHolder, "TOPLEFT", 0, -y)
		row._leftTxt:SetText(g.text or "")
		row._rightTxt:SetText(g.rightText or "")

		if g.status == "done" then
			row._bg:SetVertexColor(T.Unpack(T.Colors.greenBg, 0.35))
			row._glyph:SetKind("check")
			row._glyph:SetColor(T.Colors.green)
			row._leftTxt:SetTextColor(T.Unpack(T.Colors.textDim))
			row._rightTxt:SetTextColor(T.Unpack(T.Colors.green))
		elseif g.status == "active" then
			row._bg:SetVertexColor(T.Unpack(T.Colors.bgActive, 0.60))
			row._glyph:SetKind("chevron_right")
			row._glyph:SetColor(T.Colors.goldBright)
			row._leftTxt:SetTextColor(T.Unpack(T.Colors.text))
			row._rightTxt:SetTextColor(T.Unpack(T.Colors.goldBright))
		elseif g.status == "warn" then
			row._bg:SetVertexColor(T.Unpack(T.Colors.redBg, 0.45))
			row._glyph:SetKind("dot")
			row._glyph:SetColor(T.Colors.orange)
			row._leftTxt:SetTextColor(T.Unpack(T.Colors.orange))
			row._rightTxt:SetTextColor(T.Unpack(T.Colors.orange))
		else
			row._bg:SetVertexColor(0.10, 0.086, 0.075, 0.72)
			row._glyph:SetKind("dot")
			row._glyph:SetColor(T.Colors.textDim)
			row._leftTxt:SetTextColor(T.Unpack(T.Colors.textSub))
			row._rightTxt:SetTextColor(T.Unpack(T.Colors.textSub))
		end
		row:Show()
		y = y + 24
	end
	for i = #(goals or {}) + 1, #subGoalRows do subGoalRows[i]:Hide() end
	frame._goalsHolder:SetHeight(max(1, y))
	return y
end

local function renderUpNext(upNext)
	local T = ns.Theme
	local y = 0
	for i, step in ipairs(upNext or {}) do
		local row = upNextRows[i]
		if not row then
			row = CreateFrame("Frame", nil, frame._nextWrap)
			row:SetHeight(17)
			row:SetWidth(WIN_W - 24)
			local lbl = T.CreateFontString(row, 10, T.Colors.textDim, "LEFT")
			lbl:SetAllPoints(row)
			lbl:SetWordWrap(false)
			row._lbl = lbl
			upNextRows[i] = row
		end
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", frame._nextWrap, "TOPLEFT", 0, -y)
		row._lbl:SetText("接下来：" .. (step.title or ""))
		row:Show()
		y = y + 18
	end
	for i = #(upNext or {}) + 1, #upNextRows do upNextRows[i]:Hide() end
	frame._nextWrap:SetHeight(max(4, y))
	return y
end

function FocusWindow.Refresh()
	createFrame()
	if not frame then return end
	local T = ns.Theme
	local st = ns.FocusCompiler.GetState()
	local def = st.profDef

	renderProfStrip(st)

	if frame._navBtn and ns.FocusCompiler and ns.FocusCompiler.IsNavActive then
		local on = ns.FocusCompiler.IsNavActive()
		frame._navBtn:SetLabel(on and "停止导航" or "开启导航")
		frame._navBtn:SetActive(on)
	end

	if def then
		frame._profName:SetText(def.name)
		if st.isLearned then
			local pLv = ns.Compat and ns.Compat.GetPlayerLevel and ns.Compat.GetPlayerLevel() or 1
			local ref = ns.Professions.GetReferenceSkillForLevel(pLv)
			local behind = (ref > 0 and (st.skill or 0) < 300 and (ref - (st.skill or 0)) >= 25)
			local refTag = behind and string.format(" |cffF2B653(参考 %d)|r", ref) or ""
			frame._profSkill:SetText(string.format("%d / %d%s", st.skill, st.maxCap, refTag))
		else
			frame._profSkill:SetText("未学习 · 预览")
		end
		frame._progBar:SetProgress((st.skill or 0) / 300, def.category == "gathering" and T.Colors.gatherRoute or T.Colors.gold)
	end

	local totalSteps = #(st.allSteps or {})
	local curIdx = st.activeStepIdx or 1
	frame._stepCounter:SetText(totalSteps > 0 and string.format("%d/%d", curIdx, totalSteps) or "0/0")

	local skippedCnt = ns.FocusCompiler.GetSkippedCount()
	local browseH = 0
	frame._fTitle:ClearAllPoints()
	if st.isBrowsing then
		frame._browseBar._txt:SetText("正在预览非当前步骤")
		frame._browseBar._btn:SetLabel("回到当前步")
		frame._browseBar:Show()
		frame._fTitle:SetPoint("TOPLEFT", frame._browseBar, "BOTTOMLEFT", 0, -6)
		browseH = 24
	elseif skippedCnt > 0 then
		frame._browseBar._txt:SetText(string.format("本专业已跳过 %d 个步骤", skippedCnt))
		frame._browseBar._btn:SetLabel("恢复跳过")
		frame._browseBar:Show()
		frame._fTitle:SetPoint("TOPLEFT", frame._browseBar, "BOTTOMLEFT", 0, -6)
		browseH = 24
	else
		frame._browseBar:Hide()
		frame._fTitle:SetPoint("TOPLEFT", frame._phaseBadge, "BOTTOMLEFT", 0, -8)
	end

	local f = st.focus
	local goalsH = 0
	if f then
		local isWarn = (f.kind == "tracking" or f.kind == "train" or f.kind == "level_gate")
		local isJade = (f.kind == "travel" or f.kind == "ah" or f.kind == "vendor")
		local isDone = (f.kind == "complete") or (f.kind == "craft" and (f.craftableNow or 0) >= 1)
		local stripeCol = isDone and T.Colors.green or (isJade and T.Colors.jade or (isWarn and T.Colors.orange or T.Colors.amber))
		T.AddLeftAccentBar(frame._card, stripeCol)
		frame._phaseBadge:SetBadge(
			f.phaseTag or "当前步骤",
			isWarn and { 0.30, 0.16, 0.09, 0.92 } or { 0.25, 0.16, 0.09, 0.92 },
			isWarn and T.Colors.orange or T.Colors.amberBright
		)
		frame._fTitle:SetText(f.title or "")
		frame._fSummary:SetText(f.summary or "")
		goalsH = renderSubGoals(f.subGoals)

		if f.primaryAction then
			frame._ctaBtn:SetLabel(f.primaryAction.label)
			frame._ctaBtn:Show()
			frame._btnRow:Show()
		else
			frame._ctaBtn:Hide()
			frame._btnRow:Hide()
		end
		if f.secondaryAction then
			frame._secBtn:SetLabel(f.secondaryAction.label)
			frame._secBtn:Show()
		else
			frame._secBtn:Hide()
		end
	else
		frame._phaseBadge:SetBadge("匠途工坊")
		frame._fTitle:SetText("请选择一个专业开始冲级引导")
		frame._fSummary:SetText("点击顶部专业胶囊，或点右上角 + 号预览全部 12 专业。")
		goalsH = renderSubGoals({})
		frame._btnRow:Hide()
	end

	-- Exact top-down height accumulation (prevents overlap and clipping!)
	local titleH = max(18, (frame._fTitle.GetStringHeight and frame._fTitle:GetStringHeight()) or 20)
	local sumH = max(16, (frame._fSummary.GetStringHeight and frame._fSummary:GetStringHeight()) or 28)
	local btnH = (f and f.primaryAction) and 38 or 8
	local cardH = 34 + browseH + titleH + 6 + sumH + 10 + goalsH + btnH + 6
	frame._card:SetHeight(cardH)

	local nextH = renderUpNext(st.upNext)

	local drawerTab = ns.DrawerPanel and ns.DrawerPanel.GetOpenTab and ns.DrawerPanel.GetOpenTab()
	for _, k in ipairs({ "mats", "gather", "roadmap", "settings" }) do
		local b = frame["_drawerBtn_" .. k]
		if b then b:SetActive(drawerTab == k) end
	end

	if not collapsed then
		local totalH = 32 + 36 + 28 + 8 + cardH + 8 + nextH + 44
		frame:SetHeight(max(246, totalH))
	end
	if ns.ActionCard and ns.ActionCard.Reanchor then ns.ActionCard.Reanchor() end
end

function FocusWindow.ShowTab(tabKey)
	createFrame()
	local db = ns.GetDB()
	db.ui.shown = true
	if frame then frame:Show() end
	if tabKey == "mats" or tabKey == "gather" or tabKey == "roadmap" or tabKey == "settings" then
		if ns.DrawerPanel then ns.DrawerPanel.Open(tabKey) end
	end
	FocusWindow.Refresh()
end

function FocusWindow.Toggle()
	createFrame()
	if not frame then return end
	local db = ns.GetDB()
	if frame:IsShown() then
		frame:Hide()
		db.ui.shown = false
		if pickerMenu then pickerMenu:Hide() end
		if ns.DrawerPanel and ns.DrawerPanel.Close then ns.DrawerPanel.Close() end
		if ns.ActionCard and ns.ActionCard.Reanchor then ns.ActionCard.Reanchor() end
	else
		frame:Show()
		db.ui.shown = true
		FocusWindow.Refresh()
	end
end

ns.On("ADDON_READY", createFrame)
ns.On("FOCUS_UPDATED", FocusWindow.Refresh)
ns.On("GATHER_ROUTE_UPDATED", FocusWindow.Refresh)
ns.On("PRICE_UPDATED", FocusWindow.Refresh)
ns.On("DRAWER_CHANGED", FocusWindow.Refresh)
