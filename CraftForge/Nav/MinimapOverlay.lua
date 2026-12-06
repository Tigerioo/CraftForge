-- CraftForge Nav/MinimapOverlay.lua
-- Live Minimap Radar & Flowing Route Trail (Forever 1.60.1 exact zoom radius & rotating minimap support).
-- Renders flowing gold trail dots toward the active waypoint + nearby gathering loop nodes directly on Minimap!

local _, ns = ...

local MinimapOverlay = {}
ns.MinimapOverlay = MinimapOverlay

local sqrt, cos, sin, floor, min, max = math.sqrt, math.cos, math.sin, math.floor, math.min, math.max

local holder
local trailPool = {}
local nodePool = {}
local tickAccum = 0
local flowPhase = 0

local MAX_TRAIL_DOTS = 28
local MAX_NODE_DOTS = 32
local PLAYER_CLEARANCE_PX = 11

-- Pure projection math (exported for unit tests):
-- World coords: +wx = North, +wy = West.
-- Returns screen offset (sx, sy) in pixels from Minimap center, and clipped flag.
function MinimapOverlay.ProjectWorldPoint(pwx, pwy, twx, twy, radiusYards, halfPx, rotateFacing)
	if not (pwx and pwy and twx and twy and radiusYards and radiusYards > 0 and halfPx and halfPx > 0) then
		return nil, nil, false
	end
	local north = twx - pwx
	local west = twy - pwy
	-- Standard non-rotating minimap: +X is East (-west), +Y is North (+north)
	local rx = -west
	local ry = north
	if rotateFacing then
		-- Rotate world vector into player-up frame (facing=0 North, +pi/2 West)
		local cf, sf = cos(rotateFacing), sin(rotateFacing)
		local nx = rx * cf + ry * sf
		local ny = -rx * sf + ry * cf
		rx, ry = nx, ny
	end
	local scale = halfPx / radiusYards
	local sx, sy = rx * scale, ry * scale
	local distPx = sqrt(sx * sx + sy * sy)
	local maxR = halfPx - 5
	if distPx > maxR then
		local k = maxR / distPx
		return sx * k, sy * k, true
	end
	return sx, sy, false
end

local function acquireDot(pool, idx, sublevel)
	local dot = pool[idx]
	if not dot then
		dot = holder:CreateTexture(nil, "OVERLAY", nil, sublevel or 1)
		dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		pool[idx] = dot
	end
	return dot
end

local function hideRange(pool, fromIdx)
	for i = fromIdx, #pool do
		pool[i]:Hide()
	end
end

local function updateRadar(elapsed)
	if not (holder and Minimap and Minimap:IsShown()) then return end
	local db = ns.GetDB()
	if not (db.nav and db.nav.showMinimapRadar)
		or not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then
		hideRange(trailPool, 1)
		hideRange(nodePool, 1)
		return
	end

	flowPhase = (flowPhase + (elapsed or 0.05) * 0.7) % 1.0
	tickAccum = tickAccum + (elapsed or 0.05)
	if tickAccum < 0.05 then return end
	tickAccum = 0

	local C = ns.Compat
	local T = ns.Theme
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	if not (pc and pwx and pwy) then
		hideRange(trailPool, 1)
		hideRange(nodePool, 1)
		return
	end

	local halfPx = (Minimap:GetWidth() or 140) * 0.5
	local radiusYards = C.GetMinimapRadiusYards()
	local rotateFacing = C.IsMinimapRotating() and C.GetPlayerFacing() or nil

	local usedTrail, usedNodes = 0, 0

	-- 1. Flowing Breadcrumb Trail along NavBridge active path
	local navState = ns.NavBridge and ns.NavBridge.GetState()
	if navState and navState.continent == pc and navState.points and #navState.points >= 2 then
		local pts = navState.points
		-- Find nearest vertex to start projecting forward
		local startIdx, bestD = 1, math.huge
		for i = 1, #pts do
			local d = sqrt((pts[i].x - pwx)^2 + (pts[i].y - pwy)^2)
			if d < bestD then bestD, startIdx = d, i end
		end

		local spacingYards = max(14, radiusYards * 0.14)
		local carry = spacingYards * (1 - flowPhase)
		local px0, py0 = pwx, pwy

		for i = startIdx, #pts do
			local ax, ay = px0, py0
			local bx, by = pts[i].x, pts[i].y
			local seg = sqrt((bx - ax)^2 + (by - ay)^2)
			if seg > 0.5 then
				local dist = carry
				while dist <= seg and usedTrail < MAX_TRAIL_DOTS do
					local t = dist / seg
					local wx = ax + (bx - ax) * t
					local wy = ay + (by - ay) * t
					local sx, sy, clipped = MinimapOverlay.ProjectWorldPoint(pwx, pwy, wx, wy, radiusYards, halfPx, rotateFacing)
					if sx and sy and not clipped then
						local dCenter = sqrt(sx * sx + sy * sy)
						if dCenter >= PLAYER_CLEARANCE_PX then
							usedTrail = usedTrail + 1
							local dot = acquireDot(trailPool, usedTrail, 2)
							dot:SetSize(4.5, 4.5)
							dot:ClearAllPoints()
							dot:SetPoint("CENTER", holder, "CENTER", sx, sy)
							dot:SetVertexColor(T.Unpack(T.Colors.navRoute, 0.90))
							dot:Show()
						end
					elseif clipped then
						break
					end
					dist = dist + spacingYards
				end
				carry = dist - seg
			end
			px0, py0 = bx, by
			if usedTrail >= MAX_TRAIL_DOTS then break end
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

	hideRange(trailPool, usedTrail + 1)
	hideRange(nodePool, usedNodes + 1)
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
