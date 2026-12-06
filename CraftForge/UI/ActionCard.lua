-- CraftForge UI/ActionCard.lua
-- Original Obsidian Forge Docked Compact Shopping Notification Ribbon:
--   * Replaces any screen-center modal with a sleek 344x56 ribbon docked flush above FocusWindow
--   * Signature 3px left forge amber glow bar + square artisan badge + 1-click AH/Vendor CTA
--   * Zero screen-center obstruction; hover for full shortage breakdown, right-click opens Mats drawer

local _, ns = ...

local ActionCard = {}
ns.ActionCard = ActionCard

local min = math.min

local ribbon
local snoozeUntil = 0
local lastShownKey = nil
local currentItems = nil

function ActionCard.Reanchor()
	if not ribbon then return end
	local anchor = ns.FocusWindow and ns.FocusWindow.GetFrame and ns.FocusWindow.GetFrame()
	ribbon:ClearAllPoints()
	if anchor and anchor:IsShown() then
		local topY = anchor.GetTop and anchor:GetTop() or nil
		local screenH = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 900
		if topY and (screenH - topY) < 68 then
			-- Near top edge of screen: dock smoothly underneath FocusWindow
			ribbon:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
		else
			-- Default: dock flush right above FocusWindow
			ribbon:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 6)
		end
	else
		ribbon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -36, -78)
	end
end

local function createRibbon()
	if ribbon or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	ribbon = CreateFrame("Frame", "CraftForgeShoppingRibbon", UIParent)
	ribbon:SetSize(344, 56)
	ribbon:SetFrameStrata("MEDIUM")
	ribbon:SetClampedToScreen(true)
	ribbon:EnableMouse(true)
	T.StylePanel(ribbon, T.Colors.bgRibbon, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amber })
	ribbon:Hide()

	-- Compact 26x26 square artisan icon badge
	local badge = T.CreateSquareBadge(ribbon, 26, "Interface\\Icons\\INV_Misc_Coin_02")
	badge:SetPoint("LEFT", ribbon, "LEFT", 11, 0)
	ribbon._badge = badge

	-- Close / snooze button (rightmost)
	local closeBtn = T.CreateIconButton(ribbon, 20, "close", T.Colors.textSub, "稍后提醒（Shift+点击永久关闭此类通知条）")
	closeBtn:SetPoint("RIGHT", ribbon, "RIGHT", -8, 0)
	closeBtn:SetScript("OnClick", function()
		if IsShiftKeyDown and IsShiftKeyDown() then
			local db = ns.GetDB()
			if ribbon._mode == "vendor" then db.prompts.cityVendorCard = false else db.prompts.cityAHCard = false end
			ns.Print("已关闭主城采购通知条（可在「设置」抽屉随时重新开启）。")
		else
			snoozeUntil = ns.Compat.GetTime() + 180
		end
		ribbon:Hide()
	end)
	ribbon._closeBtn = closeBtn

	-- Compact 1-click primary CTA button
	local ctaBtn = T.CreatePrimaryButton(ribbon, 74, 24, "去拍卖行")
	ctaBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
	ctaBtn:SetScript("OnClick", function()
		if ribbon._mode == "vendor" then
			ns.FocusCompiler.NavigateToVendor()
		else
			ns.FocusCompiler.NavigateToAuctioneer()
		end
		ribbon:Hide()
		snoozeUntil = ns.Compat.GetTime() + 240
	end)
	ribbon._ctaBtn = ctaBtn

	-- Two crisp single-line summaries (explicit right anchor before CTA -> zero overlap!)
	local line1 = T.CreateFontString(ribbon, 12, T.Colors.text, "LEFT")
	line1:SetPoint("TOPLEFT", badge, "TOPRIGHT", 9, 1)
	line1:SetPoint("RIGHT", ctaBtn, "LEFT", -8, 0)
	line1:SetWordWrap(false)
	ribbon._line1 = line1

	local line2 = T.CreateFontString(ribbon, 10, T.Colors.textSub, "LEFT")
	line2:SetPoint("TOPLEFT", line1, "BOTTOMLEFT", 0, -4)
	line2:SetPoint("RIGHT", ctaBtn, "LEFT", -8, 0)
	line2:SetWordWrap(false)
	ribbon._line2 = line2

	-- Hover tooltip shows full breakdown; click body opens Mats drawer cleanly
	ribbon:SetScript("OnEnter", function(self)
		if not (GameTooltip and currentItems and #currentItems > 0) then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(self._line1:GetText() or "主城采购清单", T.Unpack(T.Colors.amberBright))
		for i = 1, min(8, #currentItems) do
			local it = currentItems[i]
			local tag = (it.profNames and #it.profNames > 0) and (" [" .. table.concat(it.profNames, "/") .. "]") or ""
			GameTooltip:AddDoubleLine(
				(it.name or "?") .. tag,
				string.format("缺 %d (%d/%d)", it.missing, it.haveTotal, it.needed),
				0.96, 0.94, 0.91, 0.95, 0.67, 0.38
			)
		end
		if #currentItems > 8 then
			GameTooltip:AddLine(string.format("…其余 %d 种请点击通知条查看完整清单", #currentItems - 8), 0.72, 0.67, 0.63)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("点击通知条：打开「材料总览」抽屉", 0.26, 0.83, 0.77)
		GameTooltip:Show()
	end)
	ribbon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	ribbon:SetScript("OnMouseUp", function()
		if ns.DrawerPanel then ns.DrawerPanel.Open("mats") end
	end)

	ActionCard.Reanchor()
end

function ActionCard.Evaluate()
	createRibbon()
	if not ribbon then return end
	if ns.Compat.InCombat() then return end
	if ns.AuctionHelper.IsAHOpen() then ribbon:Hide(); return end
	if ns.Compat.GetTime() < snoozeUntil then return end

	local db = ns.GetDB()
	-- Only surface city shopping ribbon when player has actively started leveling/navigating
	if not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then
		ribbon:Hide()
		return
	end
	local mapID = ns.Compat.GetPlayerMapPosition()
	if not (mapID and ns.Zones.IsCity(mapID)) then
		ribbon:Hide()
		lastShownKey = nil
		return
	end

	local st = ns.FocusCompiler.GetState()
	local rep = ns.FocusCompiler.GetShoppingReport()
	if not rep then
		ribbon:Hide()
		return
	end

	local mode, items
	if db.prompts.cityAHCard and rep.missingAH and #rep.missingAH > 0 then
		mode, items = "ah", rep.missingAH
	elseif db.prompts.cityVendorCard and rep.missingVendor and #rep.missingVendor > 0 then
		mode, items = "vendor", rep.missingVendor
	else
		ribbon:Hide()
		return
	end

	local cityName = ns.Zones.GetName(mapID) or "主城"
	local key = string.format("%s:%d:%s:%d", st.activeProf or "", mapID, mode, #items)
	if key == lastShownKey and not ribbon:IsShown() then return end
	lastShownKey = key
	currentItems = items

	local T = ns.Theme
	ribbon._mode = mode
	local profTag = ""
	if rep.combined and rep.profKeys and #rep.profKeys > 0 then
		local shorts = {}
		for i = 1, min(3, #rep.profKeys) do
			local d = ns.Professions.Get(rep.profKeys[i])
			if d then shorts[#shorts + 1] = d.short or d.name end
		end
		if #shorts > 0 then profTag = " · " .. table.concat(shorts, "/") end
	elseif st.profDef then
		profTag = " · " .. (st.profDef.short or st.profDef.name)
	end

	if mode == "ah" then
		ribbon._badge:SetIcon(items[1] and items[1].icon or "Interface\\Icons\\INV_Misc_Coin_02")
		ribbon._line1:SetText(string.format("%s可购 %d 种材料%s", cityName, #items, profTag))
		ribbon._ctaBtn:SetLabel("去拍卖行")
		T.AddLeftAccentBar(ribbon, T.Colors.amber)
	else
		ribbon._badge:SetIcon(items[1] and items[1].icon or "Interface\\Icons\\INV_Misc_Bag_10")
		ribbon._line1:SetText(string.format("%s商人补给 %d 种%s", cityName, #items, profTag))
		ribbon._ctaBtn:SetLabel("去材料商")
		T.AddLeftAccentBar(ribbon, T.Colors.jade)
	end

	local parts = {}
	for i = 1, min(3, #items) do
		parts[#parts + 1] = string.format("%s x%d", items[i].name, items[i].missing)
	end
	if #items > 3 then
		parts[#parts + 1] = string.format("等%d项", #items)
	end
	ribbon._line2:SetText(table.concat(parts, "、"))

	ActionCard.Reanchor()
	ribbon:Show()
end

ns.On("ADDON_READY", createRibbon)
ns.On("FOCUS_UPDATED", function() ns.After(0.4, ActionCard.Evaluate) end)
ns.RegisterEvent("AUCTION_HOUSE_SHOW", function() if ribbon then ribbon:Hide() end end)
ns.RegisterEvent("MERCHANT_SHOW", function() if ribbon then ribbon:Hide() end end)

---------------------------------------------------------------------------
-- Part 2: Subtle Status Reminder Strip (CraftForgeLagBanner)
-- Shows two lightweight, non-intrusive reminders out of combat/instance:
--   1. Missing Gather Tracking Buff (Find Herbs / Find Minerals) — active whenever
--      player learned Herbalism/Mining and tracking is OFF (1-click enable!)
--   2. Profession Lag Reminder — shown ONLY while idle (not actively navigating)
--      when any learned profession lags behind the character's level pace.
---------------------------------------------------------------------------

local lagBanner
local lagRows = {}
local lagDismissedSession = false
local trackDismissedSession = false
local lastBannerEntries = {}

local function saveLagPosition()
	if not lagBanner then return end
	local db = ns.GetDB()
	local pt, _, relPt, x, y = lagBanner:GetPoint(1)
	if pt and x and y then
		db.ui.lagPoint = { pt, "UIParent", relPt or pt, math.floor(x + 0.5), math.floor(y + 0.5) }
	end
end

function ActionCard.ResetLagPosition()
	lagDismissedSession = false
	trackDismissedSession = false
	if not lagBanner then return end
	lagBanner:ClearAllPoints()
	lagBanner:SetPoint("TOP", UIParent, "TOP", 0, -52)
	saveLagPosition()
	ActionCard.EvaluateLag()
end

function ActionCard.GetBannerEntries()
	return lastBannerEntries
end

local function createLagBanner()
	if lagBanner or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme
	local db = ns.GetDB()

	lagBanner = CreateFrame("Frame", "CraftForgeLagBanner", UIParent)
	lagBanner:SetSize(292, 48)
	lagBanner:SetFrameStrata("LOW")
	lagBanner:SetClampedToScreen(true)
	lagBanner:SetMovable(true)
	lagBanner:EnableMouse(true)
	lagBanner:RegisterForDrag("LeftButton")
	lagBanner:SetScript("OnDragStart", function(self)
		if not ns.GetDB().ui.locked then self:StartMoving() end
	end)
	lagBanner:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveLagPosition()
	end)

	-- Minimal Obsidian dark surface + thin warm amber bottom accent rule (clean, non-intrusive)
	local bg = lagBanner:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints(lagBanner)
	bg:SetTexture(T.WHITE)
	bg:SetVertexColor(0.075, 0.064, 0.056, 0.84)

	local bottomRule = lagBanner:CreateTexture(nil, "BORDER")
	bottomRule:SetTexture(T.WHITE)
	bottomRule:SetPoint("BOTTOMLEFT", lagBanner, "BOTTOMLEFT", 0, 0)
	bottomRule:SetPoint("BOTTOMRIGHT", lagBanner, "BOTTOMRIGHT", 0, 0)
	bottomRule:SetHeight(1.5)
	bottomRule:SetVertexColor(T.Unpack(T.Colors.amber, 0.78))
	lagBanner._bottomRule = bottomRule

	local bottomSub = lagBanner:CreateTexture(nil, "BORDER")
	bottomSub:SetTexture(T.WHITE)
	bottomSub:SetPoint("BOTTOMLEFT", lagBanner, "BOTTOMLEFT", 0, 3)
	bottomSub:SetPoint("BOTTOMRIGHT", lagBanner, "BOTTOMRIGHT", 0, 3)
	bottomSub:SetHeight(1)
	bottomSub:SetVertexColor(T.Unpack(T.Colors.amberMuted, 0.35))

	T.AddLeftAccentBar(lagBanner, T.Colors.amber, 2)

	local p = db.ui.lagPoint or { "TOP", "UIParent", "TOP", 0, -52 }
	lagBanner:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])

	local closeBtn = T.CreateIconButton(lagBanner, 16, "close", T.Colors.textDim, "本次会话隐藏（Shift+点击永久关闭当前提示）")
	closeBtn:SetPoint("TOPRIGHT", lagBanner, "TOPRIGHT", -4, -4)
	closeBtn:SetScript("OnClick", function()
		local curDB = ns.GetDB()
		if IsShiftKeyDown and IsShiftKeyDown() then
			if lagBanner._hasTracking then
				curDB.prompts.trackingReminder = false
				ns.Print("已关闭采药/采矿追踪未开启提醒（可在 /cf settings 随时重新开启）。")
			end
			if lagBanner._hasLag then
				curDB.prompts.lagReminder = false
				ns.Print("已关闭专业进度落后提示（可在 /cf settings 随时重新开启）。")
			end
		else
			if lagBanner._hasTracking then trackDismissedSession = true end
			if lagBanner._hasLag then lagDismissedSession = true end
		end
		lagBanner:Hide()
	end)
	lagBanner._closeBtn = closeBtn
	lagBanner:Hide()
end

function ActionCard.EvaluateLag()
	createLagBanner()
	if not lagBanner then return end

	local db = ns.GetDB()
	local C = ns.Compat
	if (C and C.InCombat and C.InCombat())
		or (C and C.IsInInstance and C.IsInInstance()) then
		lastBannerEntries = {}
		lagBanner:Hide()
		return
	end

	local st = ns.FocusCompiler and ns.FocusCompiler.GetState()
	local learned = (st and st.learnedProfs) or (C and C.GetPlayerProfessions and C.GetPlayerProfessions()) or {}
	local navOn = (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) and true or false
	local dead = (C and C.IsDeadOrGhost and C.IsDeadOrGhost()) and true or false

	local entries = {}
	local hasTracking, hasLag = false, false

	-- Priority 1: Missing Find Herbs / Find Minerals tracking buff (shown even during active nav!)
	if not dead and (db.prompts == nil or db.prompts.trackingReminder ~= false) and C and C.GetMissingGatherTrackings then
		local missingTracks = C.GetMissingGatherTrackings(learned, st and st.activeProf, navOn)
		if #missingTracks == 0 then
			-- Auto re-arm once tracking is restored so future loss (e.g. after death) will remind again
			trackDismissedSession = false
		elseif not trackDismissedSession then
			for _, m in ipairs(missingTracks) do
				entries[#entries + 1] = { kind = "tracking", data = m }
				hasTracking = true
			end
		end
	end

	-- Priority 2: Profession skill lagging behind character level (idle mode only)
	local pLevel = (C and C.GetPlayerLevel and C.GetPlayerLevel()) or 1
	if not navOn and not lagDismissedSession and (db.prompts == nil or db.prompts.lagReminder ~= false) then
		local includeSec = db.prompts and db.prompts.lagIncludeSecondary == true
		local lagging = ns.Professions.GetLaggingProfessions(learned, pLevel, includeSec)
		for _, lg in ipairs(lagging) do
			entries[#entries + 1] = { kind = "lag", data = lg }
			hasLag = true
		end
	end

	lastBannerEntries = entries
	lagBanner._hasTracking = hasTracking
	lagBanner._hasLag = hasLag

	if #entries == 0 then
		lagBanner:Hide()
		return
	end

	local T = ns.Theme
	T.AddLeftAccentBar(lagBanner, hasTracking and T.Colors.orange or T.Colors.amber, 2)
	if lagBanner._bottomRule then
		lagBanner._bottomRule:SetVertexColor(T.Unpack(hasTracking and T.Colors.orange or T.Colors.amber, 0.82))
	end

	local count = min(6, #entries)
	local y = 6
	for i = 1, count do
		local entry = entries[i]
		local row = lagRows[i]
		if not row then
			row = CreateFrame("Button", nil, lagBanner)
			row:SetSize(260, 20)
			local hl = row:CreateTexture(nil, "BACKGROUND")
			hl:SetAllPoints(row)
			hl:SetTexture(T.WHITE)
			hl:SetVertexColor(0.24, 0.17, 0.11, 0.0)
			row._hl = hl

			local txt = T.CreateFontString(row, 12, T.Colors.text, "LEFT")
			txt:SetPoint("LEFT", row, "LEFT", 4, 0)
			txt:SetPoint("RIGHT", row, "RIGHT", -56, 0)
			txt:SetWordWrap(false)
			row._txt = txt

			local go = T.CreateFontString(row, 10, T.Colors.jade, "RIGHT")
			go:SetPoint("RIGHT", row, "RIGHT", -2, 0)
			row._go = go

			row:SetScript("OnEnter", function(self)
				self._hl:SetVertexColor(0.24, 0.17, 0.11, 0.65)
				if GameTooltip and self._entry then
					local e = self._entry
					GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
					if e.kind == "tracking" then
						local m = e.data
						GameTooltip:SetText("未开启【" .. m.trackName .. "】追踪", T.Unpack(T.Colors.orange))
						GameTooltip:AddLine("你已学习" .. m.profName .. "，但当前未开启【" .. m.trackName .. "】追踪 Buff，小地图不会显示刷新中的资源点。", 0.96, 0.94, 0.91, true)
						GameTooltip:AddLine("左键点击：一键开启【" .. m.trackName .. "】", 0.26, 0.83, 0.77)
					else
						local it = e.data
						local lv = (ns.Compat and ns.Compat.GetPlayerLevel and ns.Compat.GetPlayerLevel()) or 1
						GameTooltip:SetText(it.name .. " 进度提醒", T.Unpack(T.Colors.amberBright))
						GameTooltip:AddLine(string.format("当前角色 %d 级，参考专业进度约 %d 点（当前 %d/%d）",
							lv, it.refSkill, it.rank, it.maxCap), 0.96, 0.94, 0.91, true)
						GameTooltip:AddLine("左键点击：立即切换到该专业并开启冲级导航", 0.26, 0.83, 0.77)
					end
					GameTooltip:Show()
				end
			end)
			row:SetScript("OnLeave", function(self)
				self._hl:SetVertexColor(0.24, 0.17, 0.11, 0.0)
				if GameTooltip then GameTooltip:Hide() end
			end)
			row:SetScript("OnClick", function(self)
				local e = self._entry
				if not e then return end
				if e.kind == "tracking" then
					local m = e.data
					if ns.Compat and ns.Compat.EnableGatherTracking and ns.Compat.EnableGatherTracking(m.key) then
						ns.Print("已开启【" .. m.trackName .. "】追踪。")
					else
						ns.Print("请在小地图放大镜追踪菜单中勾选【" .. m.trackName .. "】。")
					end
					ns.After(0.15, ActionCard.EvaluateLag)
				elseif e.kind == "lag" and ns.FocusCompiler then
					ns.FocusCompiler.SetActiveProfession(e.data.key)
					if ns.FocusWindow and ns.FocusWindow.ShowTab then ns.FocusWindow.ShowTab() end
					ns.FocusCompiler.StartNav()
				end
			end)
			lagRows[i] = row
		end

		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", lagBanner, "TOPLEFT", 8, -y)
		row._entry = entry
		if entry.kind == "tracking" then
			local m = entry.data
			if m.switching then
				row._txt:SetText(string.format("|cffF2B653未开启|r %s（当前%s）", m.trackName, m.profName))
				row._go:SetText("一键切换")
			else
				row._txt:SetText(string.format("|cffF2B653未开启|r %s 追踪", m.trackName))
				row._go:SetText("一键开启")
			end
		else
			local item = entry.data
			if item.capStuck then
				row._txt:SetText(string.format("%s 已满上限 |cffF2B653%d/%d|r（可进阶）", item.name, item.rank, item.maxCap))
			else
				row._txt:SetText(string.format("%s 低于参考进度 |cffF2AA61%d/%d|r", item.name, item.rank, item.refSkill))
			end
			row._go:SetText("去冲级")
		end
		row:Show()
		y = y + 21
	end
	for i = count + 1, #lagRows do lagRows[i]:Hide() end

	lagBanner:SetHeight(y + 8)
	lagBanner:Show()
end

local auraQueued = false
ns.On("ADDON_READY", createLagBanner)
ns.On("FOCUS_UPDATED", function() ns.After(0.3, ActionCard.EvaluateLag) end)
ns.On("NAV_CHANGED", ActionCard.EvaluateLag)
ns.RegisterEvent("MINIMAP_UPDATE_TRACKING", function() ns.After(0.1, ActionCard.EvaluateLag) end)
ns.RegisterEvent("PLAYER_ALIVE", function() ns.After(0.4, ActionCard.EvaluateLag) end)
ns.RegisterEvent("PLAYER_UNGHOST", function() ns.After(0.4, ActionCard.EvaluateLag) end)
ns.RegisterEvent("PLAYER_ENTERING_WORLD", function() ns.After(0.8, ActionCard.EvaluateLag) end)
ns.RegisterEvent("SKILL_LINES_CHANGED", function() ns.After(0.3, ActionCard.EvaluateLag) end)
ns.RegisterEvent("LEARNED_SPELL_IN_TAB", function() ns.After(0.3, ActionCard.EvaluateLag) end)
ns.RegisterEvent("UNIT_AURA", function(_, unit)
	if unit ~= "player" or auraQueued then return end
	auraQueued = true
	ns.After(0.5, function()
		auraQueued = false
		ActionCard.EvaluateLag()
	end)
end)
ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() if lagBanner then lagBanner:Hide() end end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() ns.After(0.5, ActionCard.EvaluateLag) end)
ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function() ns.After(0.5, ActionCard.EvaluateLag) end)
