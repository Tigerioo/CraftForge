-- CraftForge Nav/MapOverlay.lua
-- Original Obsidian Forge WorldMapFrame canvas overlay:
--   * Quenched Jade (#42D4C4) city/overland navigation routes (zero color clash with Polestar!)
--   * Forge Amber (#F09D46) gathering TSP closed-loop + directional chevrons + clickable numbered pins
--   * Top-centered dismissible obsidian legend pill (D-07)

local _, ns = ...

local MapOverlay = {}
ns.MapOverlay = MapOverlay

local ipairs, max, min, sqrt = ipairs, math.max, math.min, math.sqrt

local overlay
local linePool = {}
local chevronPool = {}
local pinPool = {}
local dotPool = {}
local pulseRing, legendBar
local pulseT = 0
local lastMapID, lastW, lastH, lastScale, lastVersion = nil, 0, 0, 0, 0
local renderVersion = 1
local legendDismissed = false

local function bumpVersion() renderVersion = renderVersion + 1 end

local function acquireLine(index)
	local pair = linePool[index]
	if not pair then
		local outline = overlay:CreateLine(nil, "ARTWORK", nil, -1)
		outline:SetTexture(ns.Theme.WHITE)
		local line = overlay:CreateLine(nil, "ARTWORK", nil, 1)
		line:SetTexture(ns.Theme.WHITE)
		pair = { line = line, outline = outline }
		linePool[index] = pair
	end
	return pair
end

local function acquireChevron(index)
	local pair = chevronPool[index]
	if not pair then
		local a = overlay:CreateLine(nil, "OVERLAY", nil, 2)
		a:SetTexture(ns.Theme.WHITE)
		local b = overlay:CreateLine(nil, "OVERLAY", nil, 2)
		b:SetTexture(ns.Theme.WHITE)
		pair = { a = a, b = b }
		chevronPool[index] = pair
	end
	return pair
end

local function acquireDot(index)
	local dot = dotPool[index]
	if not dot then
		dot = overlay:CreateTexture(nil, "ARTWORK", nil, 0)
		dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		dotPool[index] = dot
	end
	return dot
end

local function acquirePin(index)
	local pin = pinPool[index]
	if not pin then
		pin = CreateFrame("Button", nil, overlay)
		pin:SetSize(20, 20)
		pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")

		local ring = pin:CreateTexture(nil, "BACKGROUND")
		ring:SetAllPoints(pin)
		ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		pin._ring = ring

		local inner = pin:CreateTexture(nil, "BORDER")
		inner:SetPoint("TOPLEFT", pin, "TOPLEFT", 2, -2)
		inner:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", -2, 2)
		inner:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		inner:SetVertexColor(0.09, 0.078, 0.071, 0.96)

		local icon = pin:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("TOPLEFT", pin, "TOPLEFT", 3, -3)
		icon:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", -3, 3)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		pin._icon = icon

		local num = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		if num.SetFont and STANDARD_TEXT_FONT then
			num:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
		end
		num:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", 3, -2)
		pin._num = num

		pin:SetScript("OnEnter", function(self)
			if GameTooltip and self._tipTitle then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self._tipTitle, 0.95, 0.67, 0.38)
				if self._tipBody then
					GameTooltip:AddLine(self._tipBody, 0.92, 0.88, 0.84, true)
				end
				if self._gatherIdx then
					GameTooltip:AddLine("左键：设为下一个采集目标", 0.35, 0.79, 0.56)
					GameTooltip:AddLine("右键：跳过此节点（标为冷却）", 0.72, 0.67, 0.63)
				end
				GameTooltip:Show()
			end
		end)
		pin:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		pin:SetScript("OnClick", function(self, btn)
			if self._gatherIdx and ns.RoutePlanner then
				local st = ns.RoutePlanner.GetState()
				if st.nodes and st.nodes[self._gatherIdx] then
					st.currentIdx = self._gatherIdx
					if btn == "RightButton" then
						ns.RoutePlanner.MarkCurrentVisited()
					else
						ns.Fire("GATHER_ROUTE_UPDATED", st)
						ns.Fire("NAV_CHANGED")
					end
					bumpVersion()
				end
			end
		end)

		pinPool[index] = pin
	end
	return pin
end

local function hideUnused(usedLines, usedChevrons, usedDots, usedPins)
	for i = usedLines + 1, #linePool do
		linePool[i].line:Hide()
		linePool[i].outline:Hide()
	end
	for i = usedChevrons + 1, #chevronPool do
		chevronPool[i].a:Hide()
		chevronPool[i].b:Hide()
	end
	for i = usedDots + 1, #dotPool do dotPool[i]:Hide() end
	for i = usedPins + 1, #pinPool do pinPool[i]:Hide() end
end

local function drawSegment(lineIdx, x1, y1, x2, y2, width, color, outlineColor)
	local pair = acquireLine(lineIdx)
	local ol, ln = pair.outline, pair.line
	ol:SetStartPoint("TOPLEFT", overlay, x1, -y1)
	ol:SetEndPoint("TOPLEFT", overlay, x2, -y2)
	ol:SetThickness(width + 2.4)
	ol:SetVertexColor(outlineColor[1], outlineColor[2], outlineColor[3], outlineColor[4] or 0.85)
	ol:Show()

	ln:SetStartPoint("TOPLEFT", overlay, x1, -y1)
	ln:SetEndPoint("TOPLEFT", overlay, x2, -y2)
	ln:SetThickness(width)
	ln:SetVertexColor(color[1], color[2], color[3], color[4] or 0.95)
	ln:Show()
end

-- Draw a crisp small directional arrowhead '>' at midpoint of segment (x1,y1)->(x2,y2)
local function drawChevron(chevIdx, x1, y1, x2, y2, armLen, thickness, color)
	local dx, dy = x2 - x1, y2 - y1
	local len = sqrt(dx * dx + dy * dy)
	if len < armLen * 3.5 then return false end
	local ux, uy = dx / len, dy / len
	local px, py = -uy, ux
	local mx, my = (x1 + x2) * 0.5, (y1 + y2) * 0.5
	local bx = mx - ux * armLen
	local by = my - uy * armLen

	local ch = acquireChevron(chevIdx)
	ch.a:SetStartPoint("TOPLEFT", overlay, bx + px * armLen * 0.75, -(by + py * armLen * 0.75))
	ch.a:SetEndPoint("TOPLEFT", overlay, mx, -my)
	ch.a:SetThickness(thickness)
	ch.a:SetVertexColor(color[1], color[2], color[3], 0.95)
	ch.a:Show()

	ch.b:SetStartPoint("TOPLEFT", overlay, bx - px * armLen * 0.75, -(by - py * armLen * 0.75))
	ch.b:SetEndPoint("TOPLEFT", overlay, mx, -my)
	ch.b:SetThickness(thickness)
	ch.b:SetVertexColor(color[1], color[2], color[3], 0.95)
	ch.b:Show()
	return true
end

local function render(mapID, w, h)
	local db = ns.GetDB()
	local T = ns.Theme
	local C = ns.Compat
	local usedLines, usedChevrons, usedDots, usedPins = 0, 0, 0, 0
	if pulseRing then pulseRing:Hide() end
	if legendBar then legendBar:Hide() end

	if not (mapID and w > 10 and h > 10) then
		hideUnused(0, 0, 0, 0)
		return
	end

	-- Explicit opt-in guard: hide ALL map routes, loops, pins, and legend when player has not started leveling nav!
	if not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then
		hideUnused(0, 0, 0, 0)
		return
	end

	local scale = (WorldMapFrame and WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1
	if scale <= 0 then scale = 1 end
	local invScale = 1 / scale
	local baseWidth = max(2, ((db.nav and db.nav.routeLineWidth) or 4) * invScale)
	local pinSize = max(12, min(26, 20 * invScale))
	local dotSize = max(4, min(10, 7 * invScale))
	local chevArm = max(4, 5.5 * invScale)
	local chevThick = max(1.3, 1.8 * invScale)

	-- 1. Gathering TSP Closed-Loop Route & Node Markers
	local rpState = ns.RoutePlanner and ns.RoutePlanner.GetState()
	local fcState = ns.FocusCompiler and ns.FocusCompiler.GetState()
	local profDef = fcState and fcState.profDef
	local isGatherActive = profDef and profDef.category == "gathering"
	local isStationaryFishing = isGatherActive and profDef.key == "fishing" and not (db.nav and db.nav.fishingPatrolMode)

	if isGatherActive and rpState and rpState.mapID == mapID then
		if db.nav.showWorldMapNodes and rpState.allZoneNodes then
			local maxDots = min(#rpState.allZoneNodes, 180)
			for i = 1, maxDots do
				local n = rpState.allZoneNodes[i]
				usedDots = usedDots + 1
				local dot = acquireDot(usedDots)
				dot:SetSize(dotSize, dotSize)
				dot:ClearAllPoints()
				dot:SetPoint("CENTER", overlay, "TOPLEFT", n.x / 100 * w, -n.y / 100 * h)
				if n.color == "orange" then
					dot:SetVertexColor(0.98, 0.56, 0.20, 0.55)
				elseif n.color == "yellow" then
					dot:SetVertexColor(0.95, 0.85, 0.30, 0.50)
				else
					dot:SetVertexColor(0.35, 0.82, 0.45, 0.45)
				end
				dot:Show()
			end
		end

		local nodes = rpState.nodes or {}
		-- Only draw closed-loop polygon & numbered patrol pins when NOT in stationary fishing mode (D-05)
		if not isStationaryFishing then
			if db.nav.showWorldMapRoute and #nodes >= 2 then
				for i = 1, #nodes do
					local a = nodes[i]
					local b = nodes[(i % #nodes) + 1]
					local x1, y1 = a.x / 100 * w, a.y / 100 * h
					local x2, y2 = b.x / 100 * w, b.y / 100 * h
					usedLines = usedLines + 1
					local isNextLeg = (i == rpState.currentIdx)
					local col = isNextLeg and T.Colors.navRoute or T.Colors.gatherRoute
					local outCol = isNextLeg and T.Colors.navOutline or T.Colors.gatherOutline
					drawSegment(usedLines, x1, y1, x2, y2, isNextLeg and (baseWidth * 1.15) or (baseWidth * 0.82), col, outCol)
					if usedChevrons < 60 and drawChevron(usedChevrons + 1, x1, y1, x2, y2, chevArm, chevThick, outCol) then
						usedChevrons = usedChevrons + 1
					end
				end
			end

			if db.nav.showWorldMapNodes then
				for i, node in ipairs(nodes) do
					usedPins = usedPins + 1
					local pin = acquirePin(usedPins)
					local isCurrent = (i == rpState.currentIdx)
					local onCD = ns.RoutePlanner.IsNodeOnCooldown(node)
					local sz = isCurrent and (pinSize * 1.34) or pinSize
					pin:SetSize(sz, sz)
					pin:ClearAllPoints()
					pin:SetPoint("CENTER", overlay, "TOPLEFT", node.x / 100 * w, -node.y / 100 * h)
					pin._icon:SetTexture(node.icon or profDef.icon)
					pin._num:SetText(tostring(i))
					pin._gatherIdx = i
					pin._tipTitle = string.format("#%d %s", i, node.name or "采集点")
					pin._tipBody = string.format("坐标：(%.1f, %.1f) · 需要技能 %d%s",
						node.x, node.y, node.skill or 1, onCD and "（已巡冷却中）" or "")

					if isCurrent then
						pin._ring:SetVertexColor(T.Unpack(T.Colors.navRoute))
						pin:SetAlpha(1.0)
						if pulseRing then
							pulseRing:ClearAllPoints()
							pulseRing:SetPoint("CENTER", pin, "CENTER", 0, 0)
							pulseRing:SetSize(sz * 1.75, sz * 1.75)
							pulseRing:Show()
						end
					elseif onCD then
						pin._ring:SetVertexColor(0.42, 0.37, 0.33, 0.70)
						pin:SetAlpha(0.42)
					else
						pin._ring:SetVertexColor(T.Unpack(T.Colors.gatherRoute))
						pin:SetAlpha(0.92)
					end
					pin:Show()
				end
			end

			if legendBar and not legendDismissed then
				local zName = C.GetMapName(mapID)
				local vis = ns.RoutePlanner.GetVisitedCount()
				legendBar._text:SetText(string.format("匠途闭环 · %s（%d 节点，已巡 %d）· 左键设目标 / 右键跳过", zName, #nodes, vis))
				legendBar:Show()
			end
		end
	end

	-- 2. Active Navigation Path (Quenched Jade #42D4C4 road polyline -> zero clash with other addons!)
	local wp = ns.FocusCompiler and ns.FocusCompiler.GetActiveWaypoint()
	if db.nav.showWorldMapRoute and wp and wp.mapID then
		local navState = ns.NavBridge and ns.NavBridge.GetState()
		if navState and navState.continent and navState.points and #navState.points >= 2 then
			local prevX, prevY = nil, nil
			local stepStride = (#navState.points > 120) and 2 or 1
			for i = 1, #navState.points, stepStride do
				local pt = navState.points[i]
				local mx, my = C.WorldToMap(navState.continent, pt.x, pt.y, mapID)
				if mx and my and mx >= -5 and mx <= 105 and my >= -5 and my <= 105 then
					local cx, cy = mx / 100 * w, my / 100 * h
					if prevX and prevY then
						local distPx = sqrt((cx - prevX)^2 + (cy - prevY)^2)
						if distPx >= 3 or i == #navState.points then
							usedLines = usedLines + 1
							drawSegment(usedLines, prevX, prevY, cx, cy, baseWidth, T.Colors.navRoute, T.Colors.navOutline)
							prevX, prevY = cx, cy
						end
					else
						prevX, prevY = cx, cy
					end
				else
					prevX, prevY = nil, nil
				end
			end
			local lastPt = navState.points[#navState.points]
			local lmx, lmy = C.WorldToMap(navState.continent, lastPt.x, lastPt.y, mapID)
			if prevX and prevY and lmx and lmy then
				local lcx, lcy = lmx / 100 * w, lmy / 100 * h
				if sqrt((lcx - prevX)^2 + (lcy - prevY)^2) >= 1 then
					usedLines = usedLines + 1
					drawSegment(usedLines, prevX, prevY, lcx, lcy, baseWidth, T.Colors.navRoute, T.Colors.navOutline)
				end
			end
		end

		if wp.mapID == mapID and not wp.isGather then
			usedPins = usedPins + 1
			local pin = acquirePin(usedPins)
			local sz = pinSize * 1.45
			pin:SetSize(sz, sz)
			pin:ClearAllPoints()
			pin:SetPoint("CENTER", overlay, "TOPLEFT", wp.x / 100 * w, -wp.y / 100 * h)
			local iconTex = (wp.kind == "ah" and "Interface\\Icons\\INV_Misc_Coin_02")
				or (wp.kind == "vendor" and "Interface\\Icons\\INV_Misc_Bag_10")
				or (wp.kind == "flight" and "Interface\\Icons\\Ability_Mount_Gryphon_01")
				or (profDef and profDef.icon)
				or "Interface\\Icons\\INV_Misc_Map_01"
			pin._icon:SetTexture(iconTex)
			pin._num:SetText("")
			pin._gatherIdx = nil
			pin._ring:SetVertexColor(T.Unpack(T.Colors.navRoute))
			pin:SetAlpha(1.0)
			pin._tipTitle = wp.title or "匠途目标"
			pin._tipBody = string.format("%s (%.1f, %.1f)", wp.subtitle or "", wp.x, wp.y)
			pin:Show()

			if pulseRing then
				pulseRing:ClearAllPoints()
				pulseRing:SetPoint("CENTER", pin, "CENTER", 0, 0)
				pulseRing:SetSize(sz * 1.8, sz * 1.8)
				pulseRing:Show()
			end
		end
	end

	hideUnused(usedLines, usedChevrons, usedDots, usedPins)
end

local function attachToWorldMap()
	if overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local T = ns.Theme

	overlay = CreateFrame("Frame", "CraftForgeMapOverlay", canvas)
	overlay:SetAllPoints(canvas)
	overlay:SetFrameLevel((canvas:GetFrameLevel() or 10) + 12)

	pulseRing = overlay:CreateTexture(nil, "OVERLAY")
	pulseRing:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	pulseRing:SetVertexColor(T.Unpack(T.Colors.navRoute, 0.36))
	pulseRing:Hide()

	-- Compact WorldMap Legend Pill at TOP center below map title bar (D-07)
	legendBar = CreateFrame("Frame", "CraftForgeMapLegend", WorldMapFrame)
	legendBar:SetSize(410, 24)
	legendBar:SetPoint("TOP", WorldMapFrame, "TOP", 0, -30)
	legendBar:SetFrameStrata("HIGH")
	T.StylePanel(legendBar, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amber })
	legendBar._text = T.CreateFontString(legendBar, 11, T.Colors.amberBright, "LEFT")
	legendBar._text:SetPoint("LEFT", legendBar, "LEFT", 10, 0)
	legendBar._text:SetPoint("RIGHT", legendBar, "RIGHT", -28, 0)
	legendBar._text:SetWordWrap(false)
	local closeL = T.CreateIconButton(legendBar, 18, "close", T.Colors.textSub, "本次会话隐藏图例")
	closeL:SetPoint("RIGHT", legendBar, "RIGHT", -4, 0)
	closeL:SetScript("OnClick", function()
		legendDismissed = true
		legendBar:Hide()
	end)
	legendBar:Hide()

	overlay:SetScript("OnUpdate", function(_, elapsed)
		if not WorldMapFrame:IsShown() then
			if legendBar then legendBar:Hide() end
			return
		end
		local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
		local w = canvas:GetWidth() or 0
		local h = canvas:GetHeight() or 0
		local curScale = (WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1

		if pulseRing and pulseRing:IsShown() then
			pulseT = pulseT + (elapsed or 0.016) * 3.2
			pulseRing:SetAlpha(0.18 + 0.22 * (0.5 + 0.5 * math.sin(pulseT)))
		end

		if mapID ~= lastMapID or w ~= lastW or h ~= lastH or math.abs(curScale - lastScale) > 0.001 or renderVersion ~= lastVersion then
			lastMapID, lastW, lastH, lastScale, lastVersion = mapID, w, h, curScale, renderVersion
			pcall(render, mapID, w, h)
		end
	end)
end

ns.On("ADDON_READY", attachToWorldMap)
ns.On("NAV_CHANGED", bumpVersion)
ns.On("PATH_COMPUTED", bumpVersion)
ns.On("GATHER_ROUTE_UPDATED", bumpVersion)
ns.On("FOCUS_UPDATED", bumpVersion)

function MapOverlay.OpenZoneMap(uiMapID)
	if ns.Compat.InCombat() then
		ns.Print("战斗中无法打开世界地图。")
		return
	end
	if type(ToggleWorldMap) == "function" and WorldMapFrame and not WorldMapFrame:IsShown() then
		pcall(ToggleWorldMap)
	end
	if WorldMapFrame and WorldMapFrame.SetMapID and uiMapID then
		pcall(WorldMapFrame.SetMapID, WorldMapFrame, uiMapID)
		bumpVersion()
	end
end
