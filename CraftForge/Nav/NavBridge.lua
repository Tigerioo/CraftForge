-- CraftForge Nav/NavBridge.lua
-- Polestar-grade hybrid road pathfinding & live auto-rerouting engine:
--   * Faction-aware Polestar_NavEngine.Find ({ profile = faction, style = "balanced" })
--   * Path.Sight line-of-sight smoothing (eliminates 90-degree ADT grid zig-zags)
--   * Exact orthogonal segment projection with hysteresis & late-path Catch-Up
--   * Corner-aware corridor lookahead + open-ground Path.Sight diagonal rejoin
--   * Automatic STRAY off-route detection & live rerouting (combat-safe)
--   * Async road-following lookahead cache for upcoming gathering loop legs
--   * Independent 0.25s heartbeat while navActive=true (works even when arrow is hidden)

local _, ns = ...

local NavBridge = {}
ns.NavBridge = NavBridge

local sqrt, max, min, abs, floor = math.sqrt, math.max, math.min, math.abs, math.floor

-- Tuned navigation constants (in yards / seconds)
local STRAY_YARDS = 34        -- off-path threshold before attempting sight rejoin or reroute
local HARD_STRAY_YARDS = 62   -- always reroute beyond this distance
local REROUTE_COOLDOWN = 1.6  -- min seconds between automatic off-route queries
local FALLBACK_RETRY = 2.2    -- retry interval if on straight fallback
local PROJ_WINDOW = 80        -- forward yards along path considered for live projection
local PROJ_HYST = 4           -- yards a later segment must beat current to take over
local LOOKAHEAD_RADIUS = 36   -- max straight yards from player for corridor aim
local LOOKAHEAD_AHEAD = 48    -- max path yards ahead of projection for corridor aim
local CORNER_COS = math.cos(math.rad(58)) -- turns sharper than 58 deg stop corridor lookahead
local SMOOTH_SPAN = 140       -- max yards a single Sight shortcut may span
local SMOOTH_BUDGET = 42      -- max Sight calls per path smoothing pass
local SIGHT_JOIN_MAX = 95     -- max yards ahead for diagonal open-ground Sight rejoin

local state = {
	target = nil,        -- { mapID, x, y, title, subtitle, isGather }
	continent = nil,
	points = {},         -- array of world points { { x = wx, y = wy, z = wz }, ... }
	cumDist = {},        -- cumulative path distance at each vertex (cumDist[1] = 0)
	totalLength = 0,
	isRoadPath = false,  -- true if computed by Polestar_NavEngine
	yards = nil,
	activeJob = nil,
	lastKey = nil,
	lastQueryAt = 0,
	lastStartX = nil,
	lastStartY = nil,
	-- Live player projection along `points`
	progress = {
		valid = false,
		segIdx = 1,
		segT = 0,
		projX = 0,
		projY = 0,
		along = 0,
		remYards = 0,
		offYards = 0,
		sighted = false,
	},
}

-- Async road-path cache for upcoming gathering loop legs: [cacheKey] = { pts = ..., continent = c }
local gatherLegCache = {}
local gatherLegQueue = {}
local gatherLegJob = nil
local gatherLegQueuedKeys = {}
local MAX_GATHER_LEG_CACHE = 48
local gatherLegOrder = {}

function NavBridge.HasPolestarNav(continentID)
	local db = ns.GetDB and ns.GetDB()
	if db and db.nav and db.nav.usePolestarNav == false then return false end
	local eng = _G.Polestar_NavEngine
	if type(eng) ~= "table" or type(eng.Find) ~= "function" then return false end
	if continentID and type(eng.Available) == "function" then
		local ok, avail = pcall(eng.Available, continentID)
		return ok and avail and true or false
	end
	return true
end

local function cancelJob()
	if state.activeJob then
		local eng = _G.Polestar_NavEngine
		if eng and type(eng.Cancel) == "function" then
			pcall(eng.Cancel, state.activeJob)
		end
		state.activeJob = nil
	end
end

local function cancelGatherLegJob()
	if gatherLegJob then
		local eng = _G.Polestar_NavEngine
		if eng and type(eng.Cancel) == "function" then
			pcall(eng.Cancel, gatherLegJob)
		end
		gatherLegJob = nil
	end
	gatherLegQueue = {}
	gatherLegQueuedKeys = {}
end

local function targetKey(wp)
	if not wp then return nil end
	return string.format("%d:%.2f:%.2f", wp.mapID or 0, wp.x or 0, wp.y or 0)
end

local function buildCumDist(pts)
	local cum = { 0 }
	local total = 0
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		total = total + sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
		cum[i] = total
	end
	return cum, total
end

-- Safe Polestar_NavEngine.Sight check (returns true only when walking grid confirms clear ground)
local function hasClearSight(continent, x1, y1, z1, x2, y2, z2, profile)
	local eng = _G.Polestar_NavEngine
	if not (eng and type(eng.Sight) == "function" and continent) then return nil end
	local ok, clear = pcall(eng.Sight, continent, x1, y1, z1, x2, y2, z2, profile, true)
	if ok and clear == true then return true end
	if ok and clear == false then return false end
	return nil
end

-- Smooth a grid-returned road path by removing redundant step zig-zags verified via Path.Sight
function NavBridge.SmoothPath(continent, pts, profile)
	if type(pts) ~= "table" or #pts <= 2 then return pts end
	local eng = _G.Polestar_NavEngine
	if not (eng and type(eng.Sight) == "function") then return pts end

	local out = { pts[1] }
	local n = #pts
	local cur = 1
	local reads = 0

	while cur < n do
		local a = pts[cur]
		-- Always keep very short tail directly
		if cur + 1 >= n or reads >= SMOOTH_BUDGET then
			for k = cur + 1, n do out[#out + 1] = pts[k] end
			break
		end

		-- Find furthest candidate within SMOOTH_SPAN yards along the path
		local farIdx = cur + 1
		local span = 0
		for j = cur + 1, n do
			local p0, p1 = pts[j - 1], pts[j]
			span = span + sqrt((p1.x - p0.x) ^ 2 + (p1.y - p0.y) ^ 2)
			if span > SMOOTH_SPAN then break end
			-- Never skip across a sharp floor/height change (> 5 yd vertical step)
			if a.z and p1.z and abs(p1.z - a.z) > 5 then break end
			farIdx = j
		end

		local jumped = cur + 1
		if farIdx > cur + 1 then
			local j = farIdx
			while j > cur + 1 and reads < SMOOTH_BUDGET do
				local b = pts[j]
				reads = reads + 1
				if hasClearSight(continent, a.x, a.y, a.z, b.x, b.y, b.z, profile) == true then
					jumped = j
					break
				end
				-- Step inward by a third to keep sight probes fast (<= ~6 probes per corner)
				local nextJ = cur + floor((j - cur) * 0.65)
				if nextJ >= j then nextJ = j - 1 end
				j = nextJ
			end
		end

		out[#out + 1] = pts[jumped]
		cur = jumped
	end

	return out
end

-- Exact orthogonal projection of (px, py) onto segment (ax,ay)->(bx,by)
-- Returns: projX, projY, t (0..1), distYards, segLen
local function projectPointOnSegment(px, py, ax, ay, bx, by)
	local vx, vy = bx - ax, by - ay
	local len2 = vx * vx + vy * vy
	if len2 < 1e-6 then
		local dx, dy = px - ax, py - ay
		return ax, ay, 0, sqrt(dx * dx + dy * dy), 0
	end
	local t = ((px - ax) * vx + (py - ay) * vy) / len2
	if t < 0 then t = 0 elseif t > 1 then t = 1 end
	local projX = ax + vx * t
	local projY = ay + vy * t
	local dx, dy = px - projX, py - projY
	return projX, projY, t, sqrt(dx * dx + dy * dy), sqrt(len2)
end

-- Project player position onto polyline `pts` (exported for tests).
-- When `curSegIdx` is passed, prefers segments within PROJ_WINDOW ahead with PROJ_HYST hysteresis;
-- pass `fullScan = true` on fresh/late paths (Catch-Up).
function NavBridge.ProjectToPath(px, py, pts, cumDist, curSegIdx, fullScan)
	local n = pts and #pts or 0
	if n < 2 or not (px and py) then return nil end
	local cum = cumDist
	local totalLen
	if not cum or #cum ~= n then
		cum, totalLen = buildCumDist(pts)
	else
		totalLen = cum[n] or 0
	end

	local startSeg = 1
	local endSeg = n - 1
	local curDist = math.huge

	if not fullScan and curSegIdx and curSegIdx >= 1 and curSegIdx <= n - 1 then
		-- Evaluate current segment first
		local ca, cb = pts[curSegIdx], pts[curSegIdx + 1]
		local _, _, _, d0 = projectPointOnSegment(px, py, ca.x, ca.y, cb.x, cb.y)
		curDist = d0
		startSeg = max(1, curSegIdx - 1)
		local baseAlong = cum[curSegIdx] or 0
		endSeg = curSegIdx
		for i = curSegIdx + 1, n - 1 do
			if (cum[i] or 0) - baseAlong > PROJ_WINDOW then break end
			endSeg = i
		end
	end

	local bestSeg, bestT, bestPX, bestPY, bestDist, bestSegLen = 1, 0, pts[1].x, pts[1].y, math.huge, 0
	for i = startSeg, endSeg do
		local a, b = pts[i], pts[i + 1]
		local qx, qy, t, d, slen = projectPointOnSegment(px, py, a.x, a.y, b.x, b.y)
		-- Apply hysteresis when jumping ahead past curSegIdx (prevents hairpin flip-flop)
		local effectiveD = d
		if not fullScan and curSegIdx and i > curSegIdx and curDist < math.huge then
			effectiveD = d + PROJ_HYST
		end
		if effectiveD < bestDist then
			bestDist = effectiveD
			bestSeg, bestT, bestPX, bestPY, bestSegLen = i, t, qx, qy, slen
		end
	end

	-- Recompute true perpendicular distance for winning segment
	local wa, wb = pts[bestSeg], pts[bestSeg + 1]
	local qx, qy, t, trueDist, slen = projectPointOnSegment(px, py, wa.x, wa.y, wb.x, wb.y)
	local along = (cum[bestSeg] or 0) + slen * t
	local rem = max(0, totalLen - along)

	return {
		valid = true,
		segIdx = bestSeg,
		segT = t,
		projX = qx,
		projY = qy,
		along = along,
		remYards = rem,
		offYards = trueDist,
		sighted = false,
	}
end

-- Check if a point ahead along the road is directly reachable in open ground via Path.Sight
local function findSightAimAhead(continent, pwx, pwy, pts, cum, proj, profile)
	if not (continent and pts and #pts >= 2 and proj and proj.valid) then return nil end
	local eng = _G.Polestar_NavEngine
	if not (eng and type(eng.Sight) == "function") then return nil end

	local startIdx = min(#pts, proj.segIdx + 1)
	local farIdx = startIdx
	for i = startIdx, #pts do
		if (cum[i] or 0) - proj.along > SIGHT_JOIN_MAX then break end
		farIdx = i
	end

	local j = farIdx
	local probes = 0
	while j >= startIdx and probes < 6 do
		local pt = pts[j]
		probes = probes + 1
		if hasClearSight(continent, pwx, pwy, nil, pt.x, pt.y, pt.z, profile) == true then
			return pt.x, pt.y, max(0, (cum[#pts] or 0) - (cum[j] or 0)) + sqrt((pt.x - pwx) ^ 2 + (pt.y - pwy) ^ 2)
		end
		local nextJ = startIdx + floor((j - startIdx) * 0.6)
		if nextJ >= j then nextJ = j - 1 end
		j = nextJ
	end
	return nil
end

local function refreshProgress(pwx, pwy, fullScan)
	if not (pwx and pwy and state.points and #state.points >= 2) then
		state.progress.valid = false
		return nil
	end
	local curIdx = state.progress.valid and state.progress.segIdx or nil
	local proj = NavBridge.ProjectToPath(pwx, pwy, state.points, state.cumDist, curIdx, fullScan)
	if proj then
		-- If fullScan wasn't used and player is far from local window, do a full scan once
		if not fullScan and proj.offYards > STRAY_YARDS then
			local wide = NavBridge.ProjectToPath(pwx, pwy, state.points, state.cumDist, nil, true)
			if wide and wide.offYards + 6 < proj.offYards then
				proj = wide
			end
		end
		state.progress = proj
	end
	return proj
end

---------------------------------------------------------------------------
-- Async Road Lookahead Cache for Upcoming Gathering Loop Legs
---------------------------------------------------------------------------

local function gatherLegKey(continent, ax, ay, bx, by)
	return string.format("%d:%.0f,%.0f>%.0f,%.0f", continent or 0, ax or 0, ay or 0, bx or 0, by or 0)
end

function NavBridge.GetGatherLegPath(continent, ax, ay, bx, by)
	local rec = gatherLegCache[gatherLegKey(continent, ax, ay, bx, by)]
	return rec and rec.pts or nil
end

local function storeGatherLeg(key, continent, pts)
	if not gatherLegCache[key] then
		gatherLegOrder[#gatherLegOrder + 1] = key
		if #gatherLegOrder > MAX_GATHER_LEG_CACHE then
			local oldest = table.remove(gatherLegOrder, 1)
			if oldest then gatherLegCache[oldest] = nil end
		end
	end
	gatherLegCache[key] = { continent = continent, pts = pts }
end

local pumpGatherLegs
pumpGatherLegs = function()
	if gatherLegJob or state.activeJob or #gatherLegQueue == 0 then return end
	local C = ns.Compat
	if C and C.InCombat and C.InCombat() then return end
	local req = table.remove(gatherLegQueue, 1)
	if not req then return end
	gatherLegQueuedKeys[req.key] = nil
	if gatherLegCache[req.key] then
		pumpGatherLegs()
		return
	end
	if not NavBridge.HasPolestarNav(req.continent) then return end

	local eng = _G.Polestar_NavEngine
	local faction = C and C.GetPlayerFaction and C.GetPlayerFaction() or "Alliance"
	local ok, job = pcall(eng.Find, req.continent, { x = req.ax, y = req.ay }, { x = req.bx, y = req.by }, function(pts)
		gatherLegJob = nil
		if type(pts) == "table" and #pts >= 2 then
			local smoothed = NavBridge.SmoothPath(req.continent, pts, faction)
			storeGatherLeg(req.key, req.continent, smoothed)
			ns.Fire("PATH_COMPUTED", state)
		end
		if ns.After then ns.After(0.05, pumpGatherLegs) else pumpGatherLegs() end
	end, { profile = faction, style = "balanced" })
	if ok and job then
		gatherLegJob = job
	end
end

function NavBridge.PrefetchGatherLegs()
	local db = ns.GetDB and ns.GetDB()
	if not (db and db.nav and db.nav.showWorldMapRoute and db.nav.usePolestarNav ~= false) then return end
	if not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then return end
	local fc = ns.FocusCompiler.GetState and ns.FocusCompiler.GetState()
	local rp = ns.RoutePlanner and ns.RoutePlanner.GetState and ns.RoutePlanner.GetState()
	if not (fc and fc.profDef and fc.profDef.category == "gathering" and rp and rp.mapID and rp.nodes and #rp.nodes >= 2) then
		return
	end
	if fc.profDef.key == "fishing" and not db.nav.fishingPatrolMode then return end

	local C = ns.Compat
	local n = #rp.nodes
	local cur = rp.currentIdx or 1
	local lookCount = min(4, n)
	for step = 0, lookCount - 1 do
		local i1 = ((cur + step - 1) % n) + 1
		local i2 = (i1 % n) + 1
		local a, b = rp.nodes[i1], rp.nodes[i2]
		local c1, ax, ay = C.MapToWorld(rp.mapID, a.x, a.y)
		local c2, bx, by = C.MapToWorld(rp.mapID, b.x, b.y)
		if c1 and c2 and c1 == c2 and ax and ay and bx and by and NavBridge.HasPolestarNav(c1) then
			local key = gatherLegKey(c1, ax, ay, bx, by)
			if not gatherLegCache[key] and not gatherLegQueuedKeys[key] then
				gatherLegQueuedKeys[key] = true
				gatherLegQueue[#gatherLegQueue + 1] = { key = key, continent = c1, ax = ax, ay = ay, bx = bx, by = by }
			end
		end
	end
	pumpGatherLegs()
end

---------------------------------------------------------------------------
-- Main Live Path Computation & Smart Auto-Rerouting
---------------------------------------------------------------------------

function NavBridge.Update(force)
	local wp = ns.FocusCompiler and ns.FocusCompiler.GetActiveWaypoint and ns.FocusCompiler.GetActiveWaypoint()
	state.target = wp
	if not wp or not wp.mapID or not wp.x or not wp.y then
		cancelJob()
		cancelGatherLegJob()
		state.points = {}
		state.cumDist = {}
		state.totalLength = 0
		state.isRoadPath = false
		state.yards = nil
		state.lastKey = nil
		state.progress.valid = false
		return state
	end

	local C = ns.Compat
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	local tc, twx, twy = C.MapToWorld(wp.mapID, wp.x, wp.y)
	if not (pc and tc and pwx and pwy and twx and twy) then
		state.points = {}
		state.cumDist = {}
		state.totalLength = 0
		state.isRoadPath = false
		state.yards = nil
		state.progress.valid = false
		return state
	end

	-- Cross-continent target: cannot walk directly
	if pc ~= tc then
		cancelJob()
		state.continent = tc
		state.points = {}
		state.cumDist = {}
		state.totalLength = 0
		state.isRoadPath = false
		state.yards = nil
		state.lastKey = targetKey(wp)
		state.progress.valid = false
		return state
	end

	state.continent = pc
	local key = targetKey(wp)
	local keyChanged = (key ~= state.lastKey)
	local now = C.GetTime()
	local directYards = C.WorldDistance(pc, pwx, pwy, tc, twx, twy)
	local faction = C.GetPlayerFaction and C.GetPlayerFaction() or "Alliance"
	local inCombat = C.InCombat and C.InCombat() or false

	-- Always keep live orthogonal projection updated against existing path!
	local proj = nil
	if not keyChanged and #state.points >= 2 then
		proj = refreshProgress(pwx, pwy, false)
	end

	-- Decide whether to (re)query Polestar_NavEngine
	local needRecompute = force or keyChanged or (#state.points < 2)
	if not needRecompute and not inCombat then
		if state.isRoadPath and proj and proj.valid then
			if proj.offYards > HARD_STRAY_YARDS and (now - state.lastQueryAt) >= REROUTE_COOLDOWN then
				needRecompute = true
			elseif proj.offYards > STRAY_YARDS and (now - state.lastQueryAt) >= REROUTE_COOLDOWN then
				-- Only reroute if player does NOT have clear open-ground sight back onto road ahead
				local sx = findSightAimAhead(pc, pwx, pwy, state.points, state.cumDist, proj, faction)
				if not sx then
					needRecompute = true
				else
					proj.sighted = true
				end
			end
		elseif not state.isRoadPath and state.lastStartX then
			local moved = sqrt((pwx - state.lastStartX) ^ 2 + (pwy - state.lastStartY) ^ 2)
			if moved > 20 and (now - state.lastQueryAt) >= FALLBACK_RETRY then
				needRecompute = true
			end
		end
	end

	-- Keep straight fallback's start synced with moving player when no road path exists
	if not needRecompute and not state.isRoadPath and #state.points == 2 then
		state.points[1].x, state.points[1].y = pwx, pwy
		state.cumDist, state.totalLength = buildCumDist(state.points)
		state.yards = state.totalLength
		refreshProgress(pwx, pwy, true)
		return state
	end

	if not needRecompute then
		return state
	end

	state.lastKey = key
	state.lastQueryAt = now
	state.lastStartX = pwx
	state.lastStartY = pwy

	-- Immediate fallback straight line while async road path calculates (or if Polestar_Nav isn't installed)
	if keyChanged or #state.points < 2 or not state.isRoadPath then
		state.points = {
			{ x = pwx, y = pwy },
			{ x = twx, y = twy },
		}
		state.cumDist, state.totalLength = buildCumDist(state.points)
		state.isRoadPath = false
		state.yards = directYards
		refreshProgress(pwx, pwy, true)
	end

	-- Query Polestar_NavEngine with faction profile when available and distance > 18 yd
	if directYards and directYards > 18 and not inCombat and NavBridge.HasPolestarNav(pc) then
		cancelJob()
		local eng = _G.Polestar_NavEngine
		local reqKey = key
		local ok, job = pcall(eng.Find, pc, { x = pwx, y = pwy }, { x = twx, y = twy }, function(pts, _cost, doneJob)
			if state.lastKey ~= reqKey then return end
			state.activeJob = nil
			if type(pts) == "table" and #pts >= 2 then
				local smoothed = NavBridge.SmoothPath(pc, pts, faction)
				state.points = smoothed
				state.cumDist, state.totalLength = buildCumDist(smoothed)
				state.isRoadPath = true
				state.yards = (doneJob and doneJob.yards) or state.totalLength
				-- Follow.Catch: immediately snap progress to where player walked while search ran!
				local cNow, xNow, yNow = C.GetPlayerWorldPosition()
				if cNow == pc and xNow and yNow then
					refreshProgress(xNow, yNow, true)
				end
				ns.Fire("PATH_COMPUTED", state)
			end
			-- Once primary path finishes, kick off lookahead gathering road legs
			if wp.isGather then NavBridge.PrefetchGatherLegs() end
		end, { profile = faction, style = "balanced" })
		if ok and job then
			state.activeJob = job
		end
	elseif wp.isGather then
		NavBridge.PrefetchGatherLegs()
	end

	return state
end

-- Returns smooth corner-aware lookahead aim point (aimX, aimY) and remaining path yards
function NavBridge.GetAimPoint(pwx, pwy)
	local pts = state.points
	local n = pts and #pts or 0
	if n < 2 or not (pwx and pwy) then return nil, nil, nil end

	local proj = refreshProgress(pwx, pwy, false)
	if not (proj and proj.valid) then
		local last = pts[n]
		return last.x, last.y, sqrt((last.x - pwx) ^ 2 + (last.y - pwy) ^ 2)
	end

	-- If player is walking beside the path in open ground, try diagonal Path.Sight aim ahead
	if state.isRoadPath and proj.offYards > 14 and proj.offYards <= HARD_STRAY_YARDS then
		local faction = ns.Compat and ns.Compat.GetPlayerFaction and ns.Compat.GetPlayerFaction() or "Alliance"
		local sx, sy, sRem = findSightAimAhead(state.continent, pwx, pwy, pts, state.cumDist, proj, faction)
		if sx and sy then
			proj.sighted = true
			return sx, sy, sRem
		end
	end

	-- Walk forward from orthogonal projection (projX, projY) up to LOOKAHEAD_RADIUS / LOOKAHEAD_AHEAD,
	-- stopping cleanly before real street corners (> 58 deg turn) so arrow never cuts through walls!
	local px0, py0 = proj.projX, proj.projY
	local aimX, aimY = pts[n].x, pts[n].y
	local alongAccum = 0
	local prevDirX, prevDirY = nil, nil

	-- Start from projection along current segment toward pts[segIdx + 1]
	local ax, ay = px0, py0
	for i = proj.segIdx + 1, n do
		local bx, by = pts[i].x, pts[i].y
		local vx, vy = bx - ax, by - ay
		local seg = sqrt(vx * vx + vy * vy)
		if seg > 0.2 then
			local ux, uy = vx / seg, vy / seg
			-- Check real corner turn angle against previous segment direction
			if prevDirX and (prevDirX * ux + prevDirY * uy) < CORNER_COS and alongAccum >= 8 then
				aimX, aimY = ax, ay
				break
			end
			prevDirX, prevDirY = ux, uy

			-- Check path distance budget (LOOKAHEAD_AHEAD) & Euclidean radius budget (LOOKAHEAD_RADIUS)
			local distToB = sqrt((bx - pwx) ^ 2 + (by - pwy) ^ 2)
			if alongAccum + seg >= LOOKAHEAD_AHEAD or distToB >= LOOKAHEAD_RADIUS then
				local step = min(seg, max(0, LOOKAHEAD_AHEAD - alongAccum))
				local cx, cy = ax + ux * step, ay + uy * step
				-- Clamp inside LOOKAHEAD_RADIUS from player if further
				local dPlayer = sqrt((cx - pwx) ^ 2 + (cy - pwy) ^ 2)
				if dPlayer > LOOKAHEAD_RADIUS and seg > 0.5 then
					local ratio = max(0.15, (LOOKAHEAD_RADIUS - sqrt((ax - pwx) ^ 2 + (ay - pwy) ^ 2)) / seg)
					ratio = min(1, max(0, ratio))
					cx, cy = ax + vx * ratio, ay + vy * ratio
				end
				aimX, aimY = cx, cy
				break
			end
			alongAccum = alongAccum + seg
			ax, ay = bx, by
			aimX, aimY = bx, by
		end
	end

	return aimX, aimY, proj.remYards + proj.offYards
end

function NavBridge.GetState()
	return state
end

---------------------------------------------------------------------------
-- Independent 0.25s Live Navigation Heartbeat (works even if Arrow is hidden!)
---------------------------------------------------------------------------

local driverFrame
local driverAccum = 0
local function ensureDriver()
	if driverFrame or type(CreateFrame) ~= "function" then return end
	driverFrame = CreateFrame("Frame")
	driverFrame:SetScript("OnUpdate", function(_, elapsed)
		driverAccum = driverAccum + (elapsed or 0.016)
		if driverAccum < 0.25 then return end
		driverAccum = 0
		if not (ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive()) then return end
		local C = ns.Compat
		if C and C.IsInInstance and C.IsInInstance() then return end
		NavBridge.Update(false)
		-- Also drive gathering arrival & off-loop GPS adaptation even if arrow is hidden
		local wp = state.target
		if wp and wp.isGather and ns.RoutePlanner and C and C.GetPlayerMapPosition then
			local pMap, px, py = C.GetPlayerMapPosition()
			if pMap and px and py then
				ns.RoutePlanner.CheckArrival(pMap, px, py)
			end
		end
	end)
end

ns.On("ADDON_READY", ensureDriver)
ns.On("NAV_CHANGED", function()
	NavBridge.Update(true)
	NavBridge.PrefetchGatherLegs()
end)
ns.On("GATHER_ROUTE_UPDATED", function()
	NavBridge.PrefetchGatherLegs()
end)
