-- CraftForge Nav/MapOverlay.lua
-- Original Obsidian Forge WorldMapFrame canvas overlay (Polestar-grade live road rendering):
--   * Quenched Jade (#42D4C4) real road navigation routes starting live from player position
--   * Walked-tail fade behind player + smooth round bend joints + evenly spaced directional chevrons
--   * Dashed straight-line fallback while awaiting road resolution (unmistakable vs real road)
--   * Forge Amber (#F09D46) road-snapped gathering loop + clickable numbered pins
--   * 4 Hz live movement refresh while WorldMapFrame is open (zero cost when map is closed)
--   * Top-centered dismissible obsidian legend pill (D-07)

local _, ns = ...

local MapOverlay = {}
ns.MapOverlay = MapOverlay

local ipairs, max, min, sqrt, abs = ipairs, math.max, math.min, math.sqrt, math.abs

local overlay
local linePool = {}
local jointPool = {}
local chevronPool = {}
local pinPool = {}
local dotPool = {}
local pulseRing, legendBar
local pulseT = 0
local moveCheckAccum = 0
local lastPlayerX, lastPlayerY = nil, nil
local lastMapID, lastW, lastH, lastScale, lastVersion = nil, 0, 0, 0, 0
local renderVersion = 1
local legendDismissed = false

local JOINT_COS = 0.96 -- ~16 deg turn gets a smooth round corner disc
local MAX_LINES = 640
local MAX_JOINTS = 260
local MAX_CHEVRONS = 48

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

local function acquireJoint(index)
	local pair = jointPool[index]
	if not pair then
		local outline = overlay:CreateTexture(nil, "ARTWORK", nil, -1)
		outline:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		local core = overlay:CreateTexture(nil, "ARTWORK", nil, 1)
		core:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		pair = { core = core, outline = outline }
		jointPool[index] = pair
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

local function hideUnused(usedLines, usedJoints, usedChevrons, usedDots, usedPins)
	for i = usedLines + 1, #linePool do
		linePool[i].line:Hide()
		linePool[i].outline:Hide()
	end
	for i = usedJoints + 1, #jointPool do
		jointPool[i].core:Hide()
		jointPool[i].outline:Hide()
	end
	for i = usedChevrons + 1, #chevronPool do
		chevronPool[i].a:Hide()
		chevronPool[i].b:Hide()
	end
	for i = usedDots + 1, #dotPool do dotPool[i]:Hide() end
	for i = usedPins + 1, #pinPool do pinPool[i]:Hide() end
end

local function drawSegment(counters, x1, y1, x2, y2, width, color, outlineColor, alphaMul)
	if counters.lines >= MAX_LINES then return end
	counters.lines = counters.lines + 1
	local aMul = alphaMul or 1
	local pair = acquireLine(counters.lines)
	local ol, ln = pair.outline, pair.line
	ol:SetStartPoint("TOPLEFT", overlay, x1, -y1)
	ol:SetEndPoint("TOPLEFT", overlay, x2, -y2)
	ol:SetThickness(width + 2.4)
	ol:SetVertexColor(outlineColor[1], outlineColor[2], outlineColor[3], (outlineColor[4] or 0.85) * aMul)
	ol:Show()

	ln:SetStartPoint("TOPLEFT", overlay, x1, -y1)
	ln:SetEndPoint("TOPLEFT", overlay, x2, -y2)
	ln:SetThickness(width)
	ln:SetVertexColor(color[1], color[2], color[3], (color[4] or 0.95) * aMul)
	ln:Show()
end

local function drawJoint(counters, x, y, width, color, outlineColor, alphaMul)
	if counters.joints >= MAX_JOINTS then return end
	counters.joints = counters.joints + 1
	local aMul = alphaMul or 1
	local pair = acquireJoint(counters.joints)
	local oSz = width + 2.4
	pair.outline:SetSize(oSz, oSz)
	pair.outline:ClearAllPoints()
	pair.outline:SetPoint("CENTER", overlay, "TOPLEFT", x, -y)
	pair.outline:SetVertexColor(outlineColor[1], outlineColor[2], outlineColor[3], (outlineColor[4] or 0.85) * aMul)
	pair.outline:Show()

	pair.core:SetSize(width, width)
	pair.core:ClearAllPoints()
	pair.core:SetPoint("CENTER", overlay, "TOPLEFT", x, -y)
	pair.core:SetVertexColor(color[1], color[2], color[3], (color[4] or 0.95) * aMul)
	pair.core:Show()
end

local function drawChevronAt(counters, mx, my, ux, uy, armLen, thickness, color, alphaMul)
	if counters.chevrons >= MAX_CHEVRONS then return end
	counters.chevrons = counters.chevrons + 1
	local aMul = alphaMul or 0.92
	local px, py = -uy, ux
	local bx = mx - ux * armLen
	local by = my - uy * armLen
	local ch = acquireChevron(counters.chevrons)
	ch.a:SetStartPoint("TOPLEFT", overlay, bx + px * armLen * 0.72, -(by + py * armLen * 0.72))
	ch.a:SetEndPoint("TOPLEFT", overlay, mx, -my)
	ch.a:SetThickness(thickness)
	ch.a:SetVertexColor(color[1], color[2], color[3], aMul)
	ch.a:Show()

	ch.b:SetStartPoint("TOPLEFT", overlay, bx - px * armLen * 0.72, -(by - py * armLen * 0.72))
	ch.b:SetEndPoint("TOPLEFT", overlay, mx, -my)
	ch.b:SetThickness(thickness)
	ch.b:SetVertexColor(color[1], color[2], color[3], aMul)
	ch.b:Show()
end

-- Draw dashed straight fallback line (visually distinct from resolved real road lines)
local function drawDashedSegment(counters, x1, y1, x2, y2, width, color, outlineColor, dashLen, gapLen, alphaMul)
	local dx, dy = x2 - x1, y2 - y1
	local len = sqrt(dx * dx + dy * dy)
	if len < 2 then return end
	local ux, uy = dx / len, dy / len
	local step = dashLen + gapLen
	local d = 0
	while d < len and counters.lines < MAX_LINES do
		local dEnd = min(len, d + dashLen)
		drawSegment(counters, x1 + ux * d, y1 + uy * d, x1 + ux * dEnd, y1 + uy * dEnd, width, color, outlineColor, alphaMul)
		d = d + step
	end
end

-- Project a list of world points onto screen coords (filtered by minPx simplification)
local function projectWorldList(C, continent, pts, fromIdx, toIdx, mapID, w, h, minPx)
	local out = {}
	local lastX, lastY = nil, nil
	for i = fromIdx, toIdx do
		local pt = pts[i]
		local mx, my = C.WorldToMap(continent, pt.x, pt.y, mapID)
		if mx and my and mx >= -8 and mx <= 108 and my >= -8 and my <= 108 then
			local cx, cy = mx / 100 * w, my / 100 * h
			if not lastX or i == toIdx or sqrt((cx - lastX) ^ 2 + (cy - lastY) ^ 2) >= minPx then
				out[#out + 1] = { x = cx, y = cy }
				lastX, lastY = cx, cy
			end
		end
	end
	return out
end

-- Draw a clean outlined screen polyline with smooth round corner joints & spaced directional chevrons
local function drawStyledPolyline(counters, screenPts, width, color, outlineColor, alphaMul, chevSpacing, chevArm, chevThick, chevColor)
	local n = #screenPts
	if n < 2 then return end
	local prevUX, prevUY = nil, nil
	local chevAccum = chevSpacing and (chevSpacing * 0.45) or 0

	for i = 1, n - 1 do
		local a, b = screenPts[i], screenPts[i + 1]
		local dx, dy = b.x - a.x, b.y - a.y
		local len = sqrt(dx * dx + dy * dy)
		if len >= 1 then
			local ux, uy = dx / len, dy / len
			-- Smooth round joint on sharp turns (> ~16 deg)
			if prevUX and (prevUX * ux + prevUY * uy) < JOINT_COS then
				drawJoint(counters, a.x, a.y, width, color, outlineColor, alphaMul)
			end
			drawSegment(counters, a.x, a.y, b.x, b.y, width, color, outlineColor, alphaMul)

			if chevSpacing and chevSpacing > 0 then
				local cursor = chevSpacing - chevAccum
				while cursor <= len - chevArm * 1.4 do
					drawChevronAt(counters, a.x + ux * cursor, a.y + uy * cursor, ux, uy, chevArm, chevThick, chevColor or outlineColor, 0.90 * (alphaMul or 1))
					cursor = cursor + chevSpacing
				end
				chevAccum = (chevAccum + len) % chevSpacing
			end
			prevUX, prevUY = ux, uy
		end
	end
end

-- Draw fading walked tail behind player's live projection (going backward up to tailMaxPx screen px)
local function drawWalkedTail(counters, screenTail, width, color, outlineColor, tailMaxPx)
	local n = #screenTail
	if n < 2 or tailMaxPx <= 1 then return end
	local walkedPx = 0
	for i = n, 2, -1 do
		local b, a = screenTail[i], screenTail[i - 1]
		local dx, dy = a.x - b.x, a.y - b.y
		local len = sqrt(dx * dx + dy * dy)
		if len >= 1 then
			if walkedPx >= tailMaxPx then break end
			local take = min(len, tailMaxPx - walkedPx)
			local frac = take / len
			local ex, ey = b.x + dx * frac, b.y + dy * frac
			local midRatio = (walkedPx + take * 0.5) / tailMaxPx
			local alpha = 0.36 * (1 - midRatio)
			if alpha > 0.04 then
				drawSegment(counters, ex, ey, b.x, b.y, width * 0.88, color, outlineColor, alpha)
			end
			walkedPx = walkedPx + take
		end
	end
end

local function render(mapID, w, h)
	local db = ns.GetDB()
	local T = ns.Theme
	local C = ns.Compat
	local counters = { lines = 0, joints = 0, chevrons = 0, dots = 0, pins = 0 }
	if pulseRing then pulseRing:Hide() end
	if legendBar then legendBar:Hide() end

	if not (mapID and w > 10 and h > 10) then
		hideUnused(0, 0, 0, 0, 0)
		return
	end

	-- Explicit opt-in guard: hide ALL map routes, loops, pins, and legend when player has not started leveling nav!
	if not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then
		hideUnused(0, 0, 0, 0, 0)
		return
	end

	local scale = (WorldMapFrame and WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1
	if scale <= 0 then scale = 1 end
	local invScale = 1 / scale
	local baseWidth = max(2, ((db.nav and db.nav.routeLineWidth) or 4) * invScale)
	local pinSize = max(12, min(26, 20 * invScale))
	local dotSize = max(4, min(10, 7 * invScale))
	local chevArm = max(3.6, 5.2 * invScale)
	local chevThick = max(1.3, 1.7 * invScale)
	local chevSpacing = max(54, 88 * invScale)
	local minSegPx = max(3.5, 5.5 * invScale)

	-- 1. Gathering TSP Closed-Loop Route (road-snapped upcoming legs + muted overview loop) & Node Markers
	local rpState = ns.RoutePlanner and ns.RoutePlanner.GetState()
	local fcState = ns.FocusCompiler and ns.FocusCompiler.GetState()
	local profDef = fcState and fcState.profDef
	local isGatherActive = profDef and profDef.category == "gathering"
	local isStationaryFishing = isGatherActive and profDef.key == "fishing" and not (db.nav and db.nav.fishingPatrolMode)
	local navState = ns.NavBridge and ns.NavBridge.GetState()

	if isGatherActive and rpState and rpState.mapID == mapID then
		if db.nav.showWorldMapNodes and rpState.allZoneNodes then
			local maxDots = min(#rpState.allZoneNodes, 180)
			for i = 1, maxDots do
				local n = rpState.allZoneNodes[i]
				counters.dots = counters.dots + 1
				local dot = acquireDot(counters.dots)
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
		-- Only draw closed-loop & numbered patrol pins when NOT in stationary fishing mode (D-05)
		if not isStationaryFishing then
			if db.nav.showWorldMapRoute and #nodes >= 2 then
				local nNodes = #nodes
				local curIdx = rpState.currentIdx or 1
				for i = 1, nNodes do
					local a = nodes[i]
					local b = nodes[(i % nNodes) + 1]
					-- Determine how many legs ahead of currentIdx this leg sits (0 = cur -> cur+1)
					local offset = (i - curIdx) % nNodes
					local isNearUpcoming = (offset <= 3)
					local roadPts = nil
					local c1, ax, ay = C.MapToWorld(mapID, a.x, a.y)
					local c2, bx, by = C.MapToWorld(mapID, b.x, b.y)
					if c1 and c2 and c1 == c2 and ns.NavBridge and ns.NavBridge.GetGatherLegPath then
						roadPts = ns.NavBridge.GetGatherLegPath(c1, ax, ay, bx, by)
					end

					if roadPts and #roadPts >= 2 then
						local sPts = projectWorldList(C, c1, roadPts, 1, #roadPts, mapID, w, h, minSegPx)
						local alpha = isNearUpcoming and 0.90 or 0.52
						local lw = isNearUpcoming and (baseWidth * 0.90) or (baseWidth * 0.72)
						drawStyledPolyline(counters, sPts, lw, T.Colors.gatherRoute, T.Colors.gatherOutline, alpha,
							isNearUpcoming and chevSpacing or nil, chevArm, chevThick, T.Colors.gatherOutline)
					else
						local x1, y1 = a.x / 100 * w, a.y / 100 * h
						local x2, y2 = b.x / 100 * w, b.y / 100 * h
						local alpha = isNearUpcoming and 0.62 or 0.38
						drawDashedSegment(counters, x1, y1, x2, y2, baseWidth * 0.68, T.Colors.gatherRoute, T.Colors.gatherOutline,
							7 * invScale, 5 * invScale, alpha)
					end
				end
			end

			if db.nav.showWorldMapNodes then
				for i, node in ipairs(nodes) do
					counters.pins = counters.pins + 1
					local pin = acquirePin(counters.pins)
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
				local roadTag = (navState and navState.isRoadPath) and " · 实时路网" or ""
				legendBar._text:SetText(string.format("匠途闭环 · %s（%d 点，已巡 %d%s）· 左键设目标/右键跳过", zName, #nodes, vis, roadTag))
				legendBar:Show()
			end
		end
	end

	-- 2. Active Navigation Path (Quenched Jade #42D4C4 live road line + walked-tail fade!)
	local wp = ns.FocusCompiler and ns.FocusCompiler.GetActiveWaypoint()
	if db.nav.showWorldMapRoute and wp and wp.mapID then
		if navState and navState.continent and navState.points and #navState.points >= 2 then
			local pts = navState.points
			local prog = navState.progress
			local pc, pwx, pwy = C.GetPlayerWorldPosition()

			if navState.isRoadPath then
				local segIdx = (prog and prog.valid and prog.segIdx) or 1
				local projX = (prog and prog.valid and prog.projX) or pts[1].x
				local projY = (prog and prog.valid and prog.projY) or pts[1].y

				-- 2a. Walked-tail fade behind player's live projection
				if prog and prog.valid and prog.along and prog.along > 4 then
					local tailWorld = {}
					for i = 1, segIdx do tailWorld[#tailWorld + 1] = pts[i] end
					tailWorld[#tailWorld + 1] = { x = projX, y = projY }
					local sTail = projectWorldList(C, navState.continent, tailWorld, 1, #tailWorld, mapID, w, h, minSegPx)
					drawWalkedTail(counters, sTail, baseWidth, T.Colors.navRoute, T.Colors.navOutline, 92 * invScale)
				end

				-- 2b. Live route ahead: start cleanly from player (within 60 yd) -> projection -> goal!
				local aheadWorld = {}
				if pc == navState.continent and pwx and pwy and (not prog or not prog.valid or prog.offYards <= 60) then
					aheadWorld[#aheadWorld + 1] = { x = pwx, y = pwy }
				end
				aheadWorld[#aheadWorld + 1] = { x = projX, y = projY }
				for i = segIdx + 1, #pts do
					aheadWorld[#aheadWorld + 1] = pts[i]
				end
				local sAhead = projectWorldList(C, navState.continent, aheadWorld, 1, #aheadWorld, mapID, w, h, minSegPx)
				drawStyledPolyline(counters, sAhead, baseWidth, T.Colors.navRoute, T.Colors.navOutline, 1.0,
					chevSpacing, chevArm, chevThick, T.Colors.navOutline)
			else
				-- Unresolved straight bearing fallback -> dashed jade line (visually distinct from road)
				local sStraight = projectWorldList(C, navState.continent, pts, 1, #pts, mapID, w, h, 2)
				if #sStraight >= 2 then
					drawDashedSegment(counters, sStraight[1].x, sStraight[1].y, sStraight[#sStraight].x, sStraight[#sStraight].y,
						baseWidth * 0.88, T.Colors.navRoute, T.Colors.navOutline, 8 * invScale, 5 * invScale, 0.58)
				end
			end
		end

		if wp.mapID == mapID and not wp.isGather then
			counters.pins = counters.pins + 1
			local pin = acquirePin(counters.pins)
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

	hideUnused(counters.lines, counters.joints, counters.chevrons, counters.dots, counters.pins)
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
	legendBar:SetSize(436, 24)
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
		local dt = elapsed or 0.016
		if pulseRing and pulseRing:IsShown() then
			pulseT = pulseT + dt * 3.2
			pulseRing:SetAlpha(0.18 + 0.22 * (0.5 + 0.5 * math.sin(pulseT)))
		end

		-- 4 Hz live movement check while WorldMap is open so road line trims & reroutes smoothly!
		moveCheckAccum = moveCheckAccum + dt
		if moveCheckAccum >= 0.25 then
			moveCheckAccum = 0
			if ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive() then
				local _, pwx, pwy = ns.Compat.GetPlayerWorldPosition()
				if pwx and pwy then
					if not lastPlayerX or sqrt((pwx - lastPlayerX) ^ 2 + (pwy - lastPlayerY) ^ 2) >= 4 then
						lastPlayerX, lastPlayerY = pwx, pwy
						bumpVersion()
					end
				end
			end
		end

		local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
		local w = canvas:GetWidth() or 0
		local h = canvas:GetHeight() or 0
		local curScale = (WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1

		if mapID ~= lastMapID or w ~= lastW or h ~= lastH or abs(curScale - lastScale) > 0.001 or renderVersion ~= lastVersion then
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
