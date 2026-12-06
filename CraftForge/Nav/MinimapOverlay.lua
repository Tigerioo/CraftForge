-- CraftForge Nav/MinimapOverlay.lua
-- Live Minimap Continuous Road Line & Gathering Radar (Forever 1.60.1 exact zoom & rotating minimap):
--   * Smooth dark-outlined Quenched Jade (#42D4C4) continuous road polyline clipped cleanly to minimap rim
--   * Exact circle-segment clipping + center player-arrow clearance (PLAYER_CLEARANCE_PX = 10)
--   * Subtle flowing jade pulse dots riding along the road toward your goal
--   * Zero per-frame allocation (fixed pooled Line/Texture caches)

local _, ns = ...

local MinimapOverlay = {}
ns.MinimapOverlay = MinimapOverlay

local sqrt, cos, sin, min, max = math.sqrt, math.cos, math.sin, math.min, math.max

local holder
local linePool = {}
local pulsePool = {}
local nodePool = {}
local tickAccum = 0
local flowPhase = 0

local MAX_LINES = 64
local MAX_PULSE_DOTS = 14
local MAX_NODE_DOTS = 32
local PLAYER_CLEARANCE_PX = 10

-- Pure world->minimap pixel projection (unclipped):
-- World coords: +wx = North, +wy = West.
local function projectUnclipped(pwx, pwy, twx, twy, radiusYards, halfPx, rotateFacing)
	if not (pwx and pwy and twx and twy and radiusYards and radiusYards > 0 and halfPx and halfPx > 0) then
		return nil, nil
	end
	local north = twx - pwx
	local west = twy - pwy
	local rx = -west
	local ry = north
	if rotateFacing then
		local cf, sf = cos(rotateFacing), sin(rotateFacing)
		local nx = rx * cf + ry * sf
		local ny = -rx * sf + ry * cf
		rx, ry = nx, ny
	end
	local scale = halfPx / radiusYards
	return rx * scale, ry * scale
end

-- Exported point projection with rim clamping (used by gathering nodes & unit tests)
function MinimapOverlay.ProjectWorldPoint(pwx, pwy, twx, twy, radiusYards, halfPx, rotateFacing)
	local sx, sy = projectUnclipped(pwx, pwy, twx, twy, radiusYards, halfPx, rotateFacing)
	if not sx then return nil, nil, false end
	local distPx = sqrt(sx * sx + sy * sy)
	local maxR = halfPx - 5
	if distPx > maxR then
		local k = maxR / distPx
		return sx * k, sy * k, true
	end
	return sx, sy, false
end

-- Exact ray-circle segment clipper: clips segment (x1,y1)->(x2,y2) to disk radius `r` centered at (0,0).
-- Returns cx1, cy1, cx2, cy2 or nil if segment lies completely outside the circle.
function MinimapOverlay.ClipSegmentToCircle(x1, y1, x2, y2, r)
	if not (x1 and y1 and x2 and y2 and r and r > 0) then return nil end
	local r2 = r * r
	local dx, dy = x2 - x1, y2 - y1
	local a = dx * dx + dy * dy
	if a < 1e-6 then
		if x1 * x1 + y1 * y1 <= r2 then return x1, y1, x2, y2 end
		return nil
	end
	local b = 2 * (x1 * dx + y1 * dy)
	local c = x1 * x1 + y1 * y1 - r2
	local disc = b * b - 4 * a * c
	if disc < 0 then return nil end
	local s = sqrt(disc)
	local t0 = (-b - s) / (2 * a)
	local t1 = (-b + s) / (2 * a)
	local lo = max(0, t0)
	local hi = min(1, t1)
	if lo >= hi then return nil end
	return x1 + dx * lo, y1 + dy * lo, x1 + dx * hi, y1 + dy * hi
end

-- Trim segment away from center player arrow disk (radius `gapR`) so route never draws over player icon
local function trimOutsideInnerCircle(x1, y1, x2, y2, gapR)
	local g2 = gapR * gapR
	local d1 = x1 * x1 + y1 * y1
	local d2 = x2 * x2 + y2 * y2
	if d1 >= g2 and d2 >= g2 then return x1, y1, x2, y2 end
	if d1 < g2 and d2 < g2 then return nil end
	local dx, dy = x2 - x1, y2 - y1
	local a = dx * dx + dy * dy
	if a < 1e-6 then return nil end
	local b = 2 * (x1 * dx + y1 * dy)
	local c = d1 - g2
	local disc = b * b - 4 * a * c
	if disc < 0 then return x1, y1, x2, y2 end
	local s = sqrt(disc)
	local t0 = (-b - s) / (2 * a)
	local t1 = (-b + s) / (2 * a)
	if d1 < g2 then
		local t = (t1 >= 0 and t1 <= 1) and t1 or t0
		if t >= 0 and t < 1 then return x1 + dx * t, y1 + dy * t, x2, y2 end
	else
		local t = (t0 >= 0 and t0 <= 1) and t0 or t1
		if t > 0 and t <= 1 then return x1, y1, x1 + dx * t, y1 + dy * t end
	end
	return nil
end

local function acquireLine(idx)
	local pair = linePool[idx]
	if not pair then
		local outline = holder:CreateLine(nil, "OVERLAY", nil, 0)
		outline:SetTexture(ns.Theme.WHITE)
		local core = holder:CreateLine(nil, "OVERLAY", nil, 1)
		core:SetTexture(ns.Theme.WHITE)
		pair = { outline = outline, core = core }
		linePool[idx] = pair
	end
	return pair
end

local function acquireDot(pool, idx, sublevel)
	local dot = pool[idx]
	if not dot then
		dot = holder:CreateTexture(nil, "OVERLAY", nil, sublevel or 2)
		dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		pool[idx] = dot
	end
	return dot
end

local function hideLinesFrom(fromIdx)
	for i = fromIdx, #linePool do
		linePool[i].outline:Hide()
		linePool[i].core:Hide()
	end
end

local function hideDotsFrom(pool, fromIdx)
	for i = fromIdx, #pool do
		pool[i]:Hide()
	end
end

local function updateRadar(elapsed)
	if not (holder and Minimap and Minimap:IsShown()) then return end
	local db = ns.GetDB()
	if not (db.nav and db.nav.showMinimapRadar)
		or not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then
		hideLinesFrom(1)
		hideDotsFrom(pulsePool, 1)
		hideDotsFrom(nodePool, 1)
		return
	end

	flowPhase = (flowPhase + (elapsed or 0.05) * 0.65) % 1.0
	tickAccum = tickAccum + (elapsed or 0.05)
	if tickAccum < 0.05 then return end
	tickAccum = 0

	local C = ns.Compat
	local T = ns.Theme
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	if not (pc and pwx and pwy) then
		hideLinesFrom(1)
		hideDotsFrom(pulsePool, 1)
		hideDotsFrom(nodePool, 1)
		return
	end

	local halfPx = (Minimap:GetWidth() or 140) * 0.5
	local maxR = max(16, halfPx - 5)
	local radiusYards = C.GetMinimapRadiusYards()
	local rotateFacing = C.IsMinimapRotating() and C.GetPlayerFacing() or nil

	local usedLines, usedPulse, usedNodes = 0, 0, 0

	-- 1. Continuous Outlined Quenched Jade Road Line along NavBridge active path
	local navState = ns.NavBridge and ns.NavBridge.GetState()
	if navState and navState.continent == pc and navState.points and #navState.points >= 2 then
		local pts = navState.points
		local prog = navState.progress
		local segIdx = (prog and prog.valid and prog.segIdx) or 1
		local projX = (prog and prog.valid and prog.projX) or pts[1].x
		local projY = (prog and prog.valid and prog.projY) or pts[1].y
		local isRoad = navState.isRoadPath == true
		local lineAlpha = isRoad and 0.94 or 0.56
		local coreW = isRoad and 2.6 or 2.0
		local outW = coreW + 2.0

		-- Build screen-space polyline from live player (when near road) -> projection -> ahead
		local prevX, prevY = nil, nil
		local pulseSpacingPx = 18
		local pulseCarry = pulseSpacingPx * (1 - flowPhase)

		local function pushWorldVertex(wx, wy)
			local sx, sy = projectUnclipped(pwx, pwy, wx, wy, radiusYards, halfPx, rotateFacing)
			if not sx then return end
			if prevX then
				local c1x, c1y, c2x, c2y = MinimapOverlay.ClipSegmentToCircle(prevX, prevY, sx, sy, maxR)
				if c1x then
					local t1x, t1y, t2x, t2y = trimOutsideInnerCircle(c1x, c1y, c2x, c2y, PLAYER_CLEARANCE_PX)
					if t1x and usedLines < MAX_LINES then
						local segPx = sqrt((t2x - t1x) ^ 2 + (t2y - t1y) ^ 2)
						if segPx >= 1.5 then
							usedLines = usedLines + 1
							local pair = acquireLine(usedLines)
							pair.outline:SetStartPoint("CENTER", holder, t1x, t1y)
							pair.outline:SetEndPoint("CENTER", holder, t2x, t2y)
							pair.outline:SetThickness(outW)
							pair.outline:SetVertexColor(T.Unpack(T.Colors.navOutline, 0.85 * lineAlpha))
							pair.outline:Show()

							pair.core:SetStartPoint("CENTER", holder, t1x, t1y)
							pair.core:SetEndPoint("CENTER", holder, t2x, t2y)
							pair.core:SetThickness(coreW)
							pair.core:SetVertexColor(T.Unpack(T.Colors.navRoute, lineAlpha))
							pair.core:Show()

							-- Flowing bright highlight dots riding along the road line
							local dist = pulseCarry
							while dist <= segPx and usedPulse < MAX_PULSE_DOTS do
								local frac = dist / segPx
								local px = t1x + (t2x - t1x) * frac
								local py = t1y + (t2y - t1y) * frac
								usedPulse = usedPulse + 1
								local dot = acquireDot(pulsePool, usedPulse, 2)
								dot:SetSize(3.6, 3.6)
								dot:ClearAllPoints()
								dot:SetPoint("CENTER", holder, "CENTER", px, py)
								dot:SetVertexColor(0.84, 1.0, 0.97, 0.92)
								dot:Show()
								dist = dist + pulseSpacingPx
							end
							pulseCarry = dist - segPx
						end
					end
				end
			end
			prevX, prevY = sx, sy
		end

		if not prog or not prog.valid or prog.offYards <= 60 then
			pushWorldVertex(pwx, pwy)
		end
		pushWorldVertex(projX, projY)
		for i = segIdx + 1, #pts do
			pushWorldVertex(pts[i].x, pts[i].y)
			if usedLines >= MAX_LINES then break end
		end
	end

	-- 2. Nearby Gathering Loop Nodes on Minimap Radar
	local rp = ns.RoutePlanner and ns.RoutePlanner.GetState()
	local fc = ns.FocusCompiler and ns.FocusCompiler.GetState()
	local isGather = fc and fc.profDef and fc.profDef.category == "gathering"
	if isGather and rp and rp.mapID and rp.nodes and #rp.nodes > 0 then
		for i, node in ipairs(rp.nodes) do
			if usedNodes >= MAX_NODE_DOTS then break end
			local nc, nwx, nwy = C.MapToWorld(rp.mapID, node.x, node.y)
			if nc == pc and nwx and nwy then
				local sx, sy, clipped = MinimapOverlay.ProjectWorldPoint(pwx, pwy, nwx, nwy, radiusYards, halfPx, rotateFacing)
				local isCur = (i == rp.currentIdx)
				if sx and sy and (not clipped or isCur) then
					local onCD = ns.RoutePlanner.IsNodeOnCooldown(node)
					usedNodes = usedNodes + 1
					local dot = acquireDot(nodePool, usedNodes, isCur and 4 or 3)
					local sz = isCur and 9.5 or 6.5
					dot:SetSize(sz, sz)
					dot:ClearAllPoints()
					dot:SetPoint("CENTER", holder, "CENTER", sx, sy)
					if isCur then
						dot:SetVertexColor(T.Unpack(T.Colors.amberBright, 1.0))
					elseif onCD then
						dot:SetVertexColor(0.46, 0.41, 0.37, 0.45)
					else
						dot:SetVertexColor(T.Unpack(T.Colors.gatherRoute, 0.92))
					end
					dot:Show()
				end
			end
		end
	end

	hideLinesFrom(usedLines + 1)
	hideDotsFrom(pulsePool, usedPulse + 1)
	hideDotsFrom(nodePool, usedNodes + 1)
end

local function attachToMinimap()
	if holder or not (Minimap and type(CreateFrame) == "function") then return end
	holder = CreateFrame("Frame", "CraftForgeMinimapOverlay", Minimap)
	holder:SetAllPoints(Minimap)
	holder:SetFrameLevel((Minimap:GetFrameLevel() or 2) + 5)
	holder:SetScript("OnUpdate", function(_, elapsed)
		updateRadar(elapsed)
	end)
end

ns.On("ADDON_READY", attachToMinimap)
