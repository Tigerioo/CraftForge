-- CraftForge Nav/Arrow.lua
-- V2 Obsidian Forge smooth spring-damped floating direction arrow HUD:
--   * Zero-tofu vector skip icon
--   * Supports Full Pill Mode & Compact Minimal Mode (right-click arrow to switch)
--   * Road-following lookahead via NavBridge + live ETA + arrival cues

local _, ns = ...

local Arrow = {}
ns.Arrow = Arrow

local atan2, pi, sqrt, abs, floor, max = math.atan2, math.pi, math.sqrt, math.abs, math.floor, math.max
local TWO_PI = pi * 2

function Arrow.ComputeRelativeAngle(pwx, pwy, twx, twy, playerFacing)
	if not (pwx and pwy and twx and twy and playerFacing) then return 0 end
	local dx, dy = twx - pwx, twy - pwy
	if dx == 0 and dy == 0 then return 0 end
	local rel = atan2(dy, dx) - playerFacing
	while rel > pi do rel = rel - TWO_PI end
	while rel < -pi do rel = rel + TWO_PI end
	return rel
end

local frame
local curAngle = 0
local lastPosX, lastPosY, lastSampleT, smoothSpeed = nil, nil, 0, 7
local navTickAccum = 0

local function savePosition()
	if not frame then return end
	local db = ns.GetDB()
	local pt, _, relPt, x, y = frame:GetPoint(1)
	if pt and x and y then
		db.ui.arrowPoint = { pt, "UIParent", relPt or pt, floor(x + 0.5), floor(y + 0.5) }
	end
end

function Arrow.ResetPosition()
	if not frame then return end
	frame:ClearAllPoints()
	frame:SetPoint("TOP", UIParent, "TOP", 0, -100)
	savePosition()
end

local function applyMode()
	if not frame then return end
	local db = ns.GetDB()
	local compact = db.ui.arrowCompact == true
	if compact then
		frame:SetSize(168, 48)
		frame._title:Hide()
		frame._sub:Hide()
		frame._meta:ClearAllPoints()
		frame._meta:SetPoint("LEFT", frame._dial, "RIGHT", 8, 0)
		frame._meta:SetPoint("RIGHT", frame._skipBtn, "LEFT", -4, 0)
	else
		frame:SetSize(278, 58)
		frame._title:Show()
		frame._sub:Show()
		frame._meta:ClearAllPoints()
		frame._meta:SetPoint("TOPLEFT", frame._title, "BOTTOMLEFT", 0, -2)
		frame._meta:SetPoint("RIGHT", frame._skipBtn, "LEFT", -6, 0)
	end
end

local function createFrame()
	if frame or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	frame = CreateFrame("Frame", "CraftForgeArrowFrame", UIParent)
	frame:SetSize(256, 56)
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
	end)
	frame:SetScript("OnMouseUp", function(_, btn)
		if btn == "RightButton" then
			local db = ns.GetDB()
			db.ui.arrowCompact = not db.ui.arrowCompact
			applyMode()
		end
	end)

	T.StylePanel(frame, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amber })

	local db = ns.GetDB()
	local p = db.ui.arrowPoint or { "TOP", "UIParent", "TOP", 0, -100 }
	frame:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])
	frame:SetScale(db.ui.arrowScale or 1.0)

	local dial = CreateFrame("Frame", nil, frame)
	dial:SetSize(40, 40)
	dial:SetPoint("LEFT", frame, "LEFT", 10, 0)
	frame._dial = dial

	local dialBg = dial:CreateTexture(nil, "BACKGROUND")
	dialBg:SetAllPoints(dial)
	dialBg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	dialBg:SetVertexColor(0.055, 0.047, 0.043, 0.96)

	local dialRing = dial:CreateTexture(nil, "BORDER")
	dialRing:SetAllPoints(dial)
	dialRing:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	dialRing:SetVertexColor(T.Unpack(T.Colors.amber))
	dialRing:SetTexCoord(0.05, 0.60, 0.05, 0.60)

	local tex = dial:CreateTexture(nil, "ARTWORK")
	tex:SetSize(28, 28)
	tex:SetPoint("CENTER", dial, "CENTER", 0, 0)
	tex:SetTexture("Interface\\Minimap\\MinimapArrow")
	tex:SetVertexColor(T.Unpack(T.Colors.amber))
	frame._arrowTex = tex

	local stopBtn = T.CreateIconButton(frame, 20, "close", T.Colors.textSub, "停止全部冲级导航并隐藏箭头（/cf stop）")
	stopBtn:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
	stopBtn:SetScript("OnClick", function()
		ns.FocusCompiler.StopNav()
	end)
	frame._stopBtn = stopBtn

	local skipBtn = T.CreateIconButton(frame, 20, "chevron_right", T.Colors.textSub, "跳过当前导航点（右键箭头可切换精简样式）")
	skipBtn:SetPoint("RIGHT", stopBtn, "LEFT", -3, 0)
	skipBtn:SetScript("OnClick", function()
		ns.FocusCompiler.SkipCurrent()
	end)
	frame._skipBtn = skipBtn

	local title = T.CreateFontString(frame, 12, T.Colors.text, "LEFT")
	title:SetPoint("TOPLEFT", dial, "TOPRIGHT", 10, -1)
	title:SetPoint("RIGHT", skipBtn, "LEFT", -6, 0)
	title:SetWordWrap(false)
	frame._title = title

	local meta = T.CreateFontString(frame, 11, T.Colors.gold, "LEFT")
	meta:SetWordWrap(false)
	frame._meta = meta

	local sub = T.CreateFontString(frame, 10, T.Colors.textSub, "LEFT")
	sub:SetPoint("TOPLEFT", meta, "BOTTOMLEFT", 0, -2)
	sub:SetPoint("RIGHT", skipBtn, "LEFT", -6, 0)
	sub:SetWordWrap(false)
	frame._sub = sub

	applyMode()

	frame:SetScript("OnUpdate", function(_, elapsed)
		Arrow.OnUpdate(elapsed)
	end)
end

function Arrow.OnUpdate(elapsed)
	if not frame then return end
	local db = ns.GetDB()
	local C = ns.Compat
	local wp = ns.FocusCompiler and ns.FocusCompiler.GetActiveWaypoint()

	-- R-02: Never float outdoor navigation arrows inside dungeons/raids/arenas
	if (C and C.IsInInstance and C.IsInInstance()) or not db.ui.arrowShown or not wp or not wp.mapID then
		if frame:IsShown() then frame:Hide() end
		return
	end
	if not frame:IsShown() then frame:Show() end

	local pMap, px, py = C.GetPlayerMapPosition()
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	local tc, twx, twy = C.MapToWorld(wp.mapID, wp.x, wp.y)

	frame._title:SetText(wp.title or "目标点")

	navTickAccum = navTickAccum + (elapsed or 0.016)
	if navTickAccum >= 0.35 then
		navTickAccum = 0
		if ns.NavBridge then ns.NavBridge.Update(false) end

		if wp.isGather and pMap and px and py then
			ns.RoutePlanner.CheckArrival(pMap, px, py)
		elseif pc and tc and pc == tc and pwx and twx then
			local st = ns.FocusCompiler.GetState()
			if st.overrideWaypoint then
				local d = C.WorldDistance(pc, pwx, pwy, tc, twx, twy)
				if d and d <= ((db.nav and db.nav.arrivalYards) or 16) then
					C.PlayCue(8959)
					ns.Print("已抵达：" .. (wp.title or "目的地"))
					ns.FocusCompiler.ClearOverrideWaypoint()
					return
				end
			end
		end
	end

	if not (pc and tc and pc == tc and pwx and pwy and twx and twy) then
		local zoneName = C.GetMapName(wp.mapID)
		frame._meta:SetText(string.format("%s (%.1f, %.1f)", zoneName, wp.x, wp.y))
		frame._sub:SetText(wp.subtitle or "跨大陆目标 · 请查看主指引行程")
		frame._arrowTex:SetRotation(0)
		frame._arrowTex:SetVertexColor(ns.Theme.Unpack(ns.Theme.Colors.jade))
		ns.Theme.AddLeftAccentBar(frame, ns.Theme.Colors.jade)
		return
	end

	local now = C.GetTime()
	if lastPosX and (now - lastSampleT) >= 0.25 then
		local moved = sqrt((pwx - lastPosX)^2 + (pwy - lastPosY)^2)
		local spd = moved / max(0.05, now - lastSampleT)
		if spd >= 1.0 and spd <= 35.0 then smoothSpeed = smoothSpeed * 0.75 + spd * 0.25 end
		lastPosX, lastPosY, lastSampleT = pwx, pwy, now
	elseif not lastPosX then
		lastPosX, lastPosY, lastSampleT = pwx, pwy, now
	end

	local navState = ns.NavBridge and ns.NavBridge.GetState()
	local aimX, aimY, remYards
	if navState and navState.points and #navState.points >= 2 then
		aimX, aimY, remYards = ns.NavBridge.GetAimPoint(pwx, pwy)
	end
	aimX, aimY = aimX or twx, aimY or twy
	remYards = remYards or C.WorldDistance(pc, pwx, pwy, tc, twx, twy) or 0

	local facing = C.GetPlayerFacing()
	if facing then
		local targetAngle = Arrow.ComputeRelativeAngle(pwx, pwy, aimX, aimY, facing)
		local diff = targetAngle - curAngle
		while diff > pi do diff = diff - TWO_PI end
		while diff < -pi do diff = diff + TWO_PI end
		curAngle = curAngle + diff * (1 - math.exp(-14 * (elapsed or 0.016)))
		frame._arrowTex:SetRotation(curAngle)

		local absA = abs(targetAngle)
		if absA < 0.28 then
			frame._arrowTex:SetVertexColor(ns.Theme.Unpack(ns.Theme.Colors.green))
			ns.Theme.AddLeftAccentBar(frame, ns.Theme.Colors.green)
		elseif absA < 1.35 then
			frame._arrowTex:SetVertexColor(ns.Theme.Unpack(ns.Theme.Colors.amber))
			ns.Theme.AddLeftAccentBar(frame, ns.Theme.Colors.amber)
		else
			frame._arrowTex:SetVertexColor(ns.Theme.Unpack(ns.Theme.Colors.orange))
			ns.Theme.AddLeftAccentBar(frame, ns.Theme.Colors.orange)
		end
	end

	local etaSec = (smoothSpeed > 1.5) and floor(remYards / smoothSpeed + 0.5) or 0
	local etaStr = ""
	if etaSec >= 60 then
		etaStr = string.format(" · %d分%02d秒", floor(etaSec / 60), etaSec % 60)
	elseif etaSec > 2 then
		etaStr = string.format(" · %d秒", etaSec)
	end
	local roadTag = (navState and navState.isRoadPath) and " |cff42D4C4[道路]|r" or ""
	frame._meta:SetText(C.FormatYards(remYards) .. etaStr .. roadTag)
	frame._sub:SetText(wp.subtitle or "")
end

function Arrow.Refresh()
	createFrame()
	applyMode()
	Arrow.OnUpdate(0.016)
end

ns.On("ADDON_READY", createFrame)
ns.On("NAV_CHANGED", Arrow.Refresh)
ns.On("FOCUS_UPDATED", Arrow.Refresh)
