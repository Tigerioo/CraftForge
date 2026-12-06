-- CraftForge Nav/NavBridge.lua
-- Hybrid route pathfinding: leverages Polestar_NavEngine (real road/city walking paths
-- on Eastern Kingdoms, Kalimdor & Zephras Isle) when available, with clean standalone fallback.

local _, ns = ...

local NavBridge = {}
ns.NavBridge = NavBridge

local sqrt, max, min, abs = math.sqrt, math.max, math.min, math.abs

local state = {
	target = nil,        -- { mapID, x, y, title, subtitle, isGather }
	continent = nil,
	points = {},         -- array of world points { { x = wx, y = wy }, ... }
	isRoadPath = false,  -- true if computed by Polestar_NavEngine
	yards = nil,
	activeJob = nil,
	lastKey = nil,
	lastQueryAt = 0,
	lastStartX = nil,
	lastStartY = nil,
}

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

local function targetKey(wp)
	if not wp then return nil end
	return string.format("%d:%.2f:%.2f", wp.mapID or 0, wp.x or 0, wp.y or 0)
end

-- Distance from point (px, py) to polyline state.points
local function distanceToPath(px, py, pts)
	if not pts or #pts == 0 then return math.huge end
	local best = math.huge
	for i = 1, #pts do
		local dx = pts[i].x - px
		local dy = pts[i].y - py
		local d = sqrt(dx * dx + dy * dy)
		if d < best then best = d end
	end
	return best
end

-- Request/update path from player's live position to current active waypoint
function NavBridge.Update(force)
	local wp = ns.StepEngine and ns.StepEngine.GetActiveWaypoint and ns.StepEngine.GetActiveWaypoint()
	state.target = wp
	if not wp or not wp.mapID or not wp.x or not wp.y then
		cancelJob()
		state.points = {}
		state.isRoadPath = false
		state.yards = nil
		state.lastKey = nil
		return state
	end

	local C = ns.Compat
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	local tc, twx, twy = C.MapToWorld(wp.mapID, wp.x, wp.y)
	if not (pc and tc and pwx and pwy and twx and twy) then
		state.points = {}
		state.isRoadPath = false
		state.yards = nil
		return state
	end

	-- Cross-continent target: cannot walk directly
	if pc ~= tc then
		cancelJob()
		state.continent = tc
		state.points = {}
		state.isRoadPath = false
		state.yards = nil
		state.lastKey = targetKey(wp)
		return state
	end

	state.continent = pc
	local key = targetKey(wp)
	local now = C.GetTime()
	local directYards = C.WorldDistance(pc, pwx, pwy, tc, twx, twy)

	-- Decide whether to re-run pathfinder
	local needRecompute = force
		or (key ~= state.lastKey)
		or (#state.points == 0)
		or (state.isRoadPath and distanceToPath(pwx, pwy, state.points) > 42 and (now - state.lastQueryAt) > 2.5)
		or (not state.isRoadPath and state.lastStartX and sqrt((pwx - state.lastStartX)^2 + (pwy - state.lastStartY)^2) > 25 and (now - state.lastQueryAt) > 2.0)

	if not needRecompute then
		return state
	end

	state.lastKey = key
	state.lastQueryAt = now
	state.lastStartX = pwx
	state.lastStartY = pwy

	-- Immediate fallback straight line while async road path calculates (or if Polestar_Nav isn't installed)
	if #state.points == 0 or not state.isRoadPath or key ~= state.lastKey then
		state.points = {
			{ x = pwx, y = pwy },
			{ x = twx, y = twy },
		}
		state.isRoadPath = false
		state.yards = directYards
	end

	-- Use Polestar_NavEngine when available and distance > 20 yd
	if directYards and directYards > 20 and NavBridge.HasPolestarNav(pc) then
		cancelJob()
		local eng = _G.Polestar_NavEngine
		local reqKey = key
		local ok, job = pcall(eng.Find, pc, { x = pwx, y = pwy }, { x = twx, y = twy }, function(pts, _cost, doneJob)
			if state.lastKey ~= reqKey then return end
			state.activeJob = nil
			if type(pts) == "table" and #pts >= 2 then
				state.points = pts
				state.isRoadPath = true
				state.yards = (doneJob and doneJob.yards) or directYards
				ns.Fire("PATH_COMPUTED", state)
			end
		end)
		if ok and job then
			state.activeJob = job
		end
	end

	return state
end

-- Returns the lookahead world point (aimX, aimY) along the active path, plus total remaining yards
function NavBridge.GetAimPoint(pwx, pwy)
	local pts = state.points
	if not (pts and #pts >= 2 and pwx and pwy) then return nil, nil, nil end

	-- Find nearest vertex on path to player
	local nearestIdx = 1
	local nearestDist = math.huge
	for i = 1, #pts do
		local dx = pts[i].x - pwx
		local dy = pts[i].y - pwy
		local d = sqrt(dx * dx + dy * dy)
		if d < nearestDist then
			nearestDist = d
			nearestIdx = i
		end
	end

	-- Walk forward along path to pick a smooth lookahead point (~32 yards ahead)
	local lookahead = 32
	local accum = 0
	local aim = pts[#pts]
	for i = nearestIdx, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local seg = sqrt((b.x - a.x)^2 + (b.y - a.y)^2)
		if accum + seg >= lookahead then
			local frac = (seg > 0.001) and ((lookahead - accum) / seg) or 1
			aim = {
				x = a.x + (b.x - a.x) * frac,
				y = a.y + (b.y - a.y) * frac,
			}
			break
		end
		accum = accum + seg
	end

	-- Compute remaining distance along path from player -> nearestIdx -> end
	local remYards = nearestDist
	for i = nearestIdx, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		remYards = remYards + sqrt((b.x - a.x)^2 + (b.y - a.y)^2)
	end

	return aim.x, aim.y, remYards
end

function NavBridge.GetState()
	return state
end

ns.On("NAV_CHANGED", function()
	NavBridge.Update(true)
end)
