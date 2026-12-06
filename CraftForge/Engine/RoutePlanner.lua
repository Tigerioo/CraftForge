-- CraftForge Engine/RoutePlanner.lua
-- V2 Gathering Loop Planner:
--   * Integrates ZoneScorer (distance + character level safety + effective node density)
--   * Underwater node filtering (avoids detouring into deep ocean for Stranglekelp unless enabled)
--   * Nearest-Neighbor + 2-opt TSP loop optimization
--   * Arrival + gathering spellcast auto-advance & cooldown tracking

local _, ns = ...

local RoutePlanner = {}
ns.RoutePlanner = RoutePlanner

local sqrt, max, min, ipairs = math.sqrt, math.max, math.min, ipairs
local tsort = table.sort

local state = {
	profKey = nil,
	mapID = nil,
	skill = 1,
	bracketFrom = 1,
	includeUnderwater = false,
	nodes = {},
	allZoneNodes = {},
	currentIdx = 1,
	totalDist = 0,
	zoneNote = "",
	targetNodesDesc = "",
	scoredZones = {},
	selectedZoneMeta = nil,
}

local function dist2D(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return sqrt(dx * dx + dy * dy)
end

local function selectTourNodes(candidates, maxN)
	if #candidates <= maxN then
		local out = {}
		for i = 1, #candidates do out[i] = candidates[i] end
		return out
	end

	local sorted = {}
	for i = 1, #candidates do sorted[i] = candidates[i] end
	tsort(sorted, function(a, b)
		if (a.weight or 1) ~= (b.weight or 1) then return (a.weight or 1) > (b.weight or 1) end
		if a.x ~= b.x then return a.x < b.x end
		return a.y < b.y
	end)

	local selected = {}
	local minSep = 5.5
	while #selected < maxN and minSep >= 1.5 do
		local sep2 = minSep * minSep
		for i = 1, #sorted do
			local cand = sorted[i]
			if not cand._picked then
				local ok = true
				for j = 1, #selected do
					local dx, dy = cand.x - selected[j].x, cand.y - selected[j].y
					if dx * dx + dy * dy < sep2 then ok = false; break end
				end
				if ok then
					cand._picked = true
					selected[#selected + 1] = cand
					if #selected >= maxN then break end
				end
			end
		end
		minSep = minSep - 1.2
	end
	for i = 1, #sorted do sorted[i]._picked = nil end
	return selected
end

function RoutePlanner.SolveTSP(points, startX, startY)
	local n = #points
	if n <= 2 then
		local out = {}
		for i = 1, n do out[i] = points[i] end
		local d = (n == 2) and (dist2D(out[1], out[2]) * 2) or 0
		return out, d
	end

	local startIdx = 1
	if startX and startY then
		local bestD = math.huge
		for i = 1, n do
			local dx, dy = points[i].x - startX, points[i].y - startY
			local d2 = dx * dx + dy * dy
			if d2 < bestD then bestD, startIdx = d2, i end
		end
	end

	local used = {}
	local tour = { points[startIdx] }
	used[startIdx] = true

	for _ = 2, n do
		local last = tour[#tour]
		local bestJ, bestD = nil, math.huge
		for j = 1, n do
			if not used[j] then
				local d = dist2D(last, points[j])
				if d < bestD then bestD, bestJ = d, j end
			end
		end
		used[bestJ] = true
		tour[#tour + 1] = points[bestJ]
	end

	local improved = true
	local passes = 0
	while improved and passes < 35 do
		improved = false
		passes = passes + 1
		for i = 1, n - 1 do
			local a, b = tour[i], tour[i + 1]
			local dab = dist2D(a, b)
			for j = i + 2, n do
				local c = tour[j]
				local d = tour[(j % n) + 1]
				if not (i == 1 and j == n) then
					local curLen = dab + dist2D(c, d)
					local newLen = dist2D(a, c) + dist2D(b, d)
					if newLen + 0.001 < curLen then
						local l, r = i + 1, j
						while l < r do
							tour[l], tour[r] = tour[r], tour[l]
							l, r = l + 1, r - 1
						end
						b = tour[i + 1]
						dab = dist2D(a, b)
						improved = true
					end
				end
			end
		end
	end

	local total = 0
	for i = 1, n do total = total + dist2D(tour[i], tour[(i % n) + 1]) end
	return tour, total
end

local function getVisitedTable(profKey, mapID)
	local _, charDB = ns.GetDB()
	local key = tostring(profKey) .. ":" .. tostring(mapID)
	charDB.gatherVisited[key] = charDB.gatherVisited[key] or {}
	return charDB.gatherVisited[key]
end

local function nodeKey(node)
	return string.format("%.1f_%.1f", node.x, node.y)
end

function RoutePlanner.IsNodeOnCooldown(node)
	if not (node and state.profKey and state.mapID) then return false end
	local vis = getVisitedTable(state.profKey, state.mapID)
	local exp = vis[nodeKey(node)]
	local now = ns.Compat and ns.Compat.Now and ns.Compat.Now() or 0
	return (exp and exp > now) and true or false
end

function RoutePlanner.GetVisitedCount()
	local cnt = 0
	for i = 1, #state.nodes do
		if RoutePlanner.IsNodeOnCooldown(state.nodes[i]) then cnt = cnt + 1 end
	end
	return cnt
end

function RoutePlanner.Build(profKey, skill, mapIDOverride, silent)
	skill = skill or 1
	local db = ns.GetDB()
	local C = ns.Compat
	local pMap, px, py = C.GetPlayerMapPosition()
	local includeUW = db.nav and db.nav.includeUnderwater == true or false

	local scoredZones, bracket = ns.ZoneScorer.RankZones(profKey, skill, {
		playerMapID = pMap,
		includeUnderwater = includeUW,
	})
	state.scoredZones = scoredZones or {}
	state.targetNodesDesc = bracket and bracket.targetNodes or ""

	local chosenMapID = mapIDOverride
	local chosenMeta = nil
	if chosenMapID then
		for _, z in ipairs(scoredZones) do
			if z.mapID == chosenMapID then chosenMeta = z; break end
		end
	end
	if not chosenMapID and scoredZones[1] then
		chosenMapID = scoredZones[1].mapID
		chosenMeta = scoredZones[1]
	end

	state.profKey = profKey
	state.skill = skill
	state.bracketFrom = bracket and bracket.from or 1
	state.includeUnderwater = includeUW
	state.mapID = chosenMapID
	state.selectedZoneMeta = chosenMeta
	state.zoneNote = chosenMeta and chosenMeta.note or ""
	state.nodes = {}
	state.allZoneNodes = {}
	state.currentIdx = 1
	state.totalDist = 0

	if not chosenMapID then return state end

	if chosenMeta and chosenMeta.loop and #chosenMeta.loop > 0 and (profKey == "skinning" or profKey == "fishing") then
		local candidates = {}
		for _, pt in ipairs(chosenMeta.loop) do
			candidates[#candidates + 1] = {
				x = pt.x, y = pt.y,
				name = pt.label or (profKey == "skinning" and "剥皮狩猎点" or "钓鱼水域"),
				icon = profKey == "skinning" and 134366 or 136245,
				color = "orange", weight = 3,
				skill = bracket and bracket.from or 1, curated = true,
			}
		end
		if profKey == "fishing" and ns.GatherNodes then
			state.allZoneNodes = ns.GatherNodes.GetForZone("fishing", chosenMapID, skill, true, true)
		else
			state.allZoneNodes = candidates
		end
		state.nodes = candidates
		local total = 0
		for i = 1, #candidates do total = total + dist2D(candidates[i], candidates[(i % #candidates) + 1]) end
		state.totalDist = total
	elseif ns.GatherNodes then
		local raw = ns.GatherNodes.GetForZone(profKey, chosenMapID, skill, false, includeUW)
		if #raw == 0 then raw = ns.GatherNodes.GetForZone(profKey, chosenMapID, skill, true, includeUW) end
		state.allZoneNodes = raw
		local tourInput = selectTourNodes(raw, 28)
		local startX = (pMap == chosenMapID) and px or nil
		local startY = (pMap == chosenMapID) and py or nil
		local tour, total = RoutePlanner.SolveTSP(tourInput, startX, startY)
		state.nodes = tour
		state.totalDist = total
	end

	RoutePlanner.SelectNextUnvisited(1)
	if not silent then
		ns.Fire("GATHER_ROUTE_UPDATED", state)
	end
	return state
end

function RoutePlanner.EnsureBuilt(profKey, skill, mapIDOverride)
	skill = skill or 1
	local db = ns.GetDB()
	local includeUW = db.nav and db.nav.includeUnderwater == true or false
	local bracket = ns.GatherZones.GetBracket(profKey, skill)
	local bFrom = bracket and bracket.from or 1
	local needRebuild = (state.profKey ~= profKey)
		or (#state.nodes == 0)
		or (mapIDOverride and state.mapID ~= mapIDOverride)
		or (state.bracketFrom ~= bFrom)
		or (state.includeUnderwater ~= includeUW)
	if needRebuild then
		return RoutePlanner.Build(profKey, skill, mapIDOverride, true)
	end
	state.skill = skill
	return state
end

function RoutePlanner.SelectNextUnvisited(startFrom)
	local n = #state.nodes
	if n == 0 then state.currentIdx = 1; return nil end
	startFrom = startFrom or state.currentIdx or 1
	for offset = 0, n - 1 do
		local idx = ((startFrom - 1 + offset) % n) + 1
		if not RoutePlanner.IsNodeOnCooldown(state.nodes[idx]) then
			state.currentIdx = idx
			return state.nodes[idx]
		end
	end
	state.currentIdx = ((startFrom - 1) % n) + 1
	return state.nodes[state.currentIdx]
end

function RoutePlanner.GetCurrentNode() return state.nodes[state.currentIdx] end

function RoutePlanner.MarkCurrentVisited()
	local node = state.nodes[state.currentIdx]
	if not node then return end
	local db = ns.GetDB()
	local now = ns.Compat.Now()
	local cd = (db.nav and db.nav.nodeCooldownSec) or 240
	local vis = getVisitedTable(state.profKey, state.mapID)
	vis[nodeKey(node)] = now + cd

	local nextStart = (state.currentIdx % max(1, #state.nodes)) + 1
	RoutePlanner.SelectNextUnvisited(nextStart)
	ns.Compat.PlayCue(8959)
	ns.Fire("GATHER_ROUTE_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

function RoutePlanner.SkipCurrentNode()
	if #state.nodes == 0 then return end
	state.currentIdx = (state.currentIdx % #state.nodes) + 1
	ns.Fire("GATHER_ROUTE_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

function RoutePlanner.ClearVisited()
	if not (state.profKey and state.mapID) then return end
	local _, charDB = ns.GetDB()
	charDB.gatherVisited[tostring(state.profKey) .. ":" .. tostring(state.mapID)] = {}
	state.currentIdx = 1
	ns.Fire("GATHER_ROUTE_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

function RoutePlanner.SelectZone(mapID)
	local _, charDB = ns.GetDB()
	charDB.activeGatherZone = mapID
	if ns.FocusCompiler and ns.FocusCompiler.StartNav then
		ns.FocusCompiler.StartNav(true)
	end
	if state.profKey then
		RoutePlanner.Build(state.profKey, state.skill, mapID)
	end
end

function RoutePlanner.GetState() return state end

local lastAdaptAt = 0

local function nodeDistYards(C, mapID, px, py, node)
	if C.MapToWorld and C.WorldDistance then
		local c1, wx1, wy1 = C.MapToWorld(mapID, px, py)
		local c2, wx2, wy2 = C.MapToWorld(mapID, node.x, node.y)
		local d = C.WorldDistance(c1, wx1, wy1, c2, wx2, wy2)
		if d then return d end
	end
	local wY, hY = C.GetMapSizeYards(mapID)
	return sqrt(((node.x - px) / 100 * wY) ^ 2 + ((node.y - py) / 100 * hY) ^ 2)
end

function RoutePlanner.CheckArrival(playerMapID, px, py)
	if not (state.mapID and playerMapID == state.mapID and px and py) then return false end
	local db = ns.GetDB()
	-- Stationary fishing mode (D-05): stay at water edge, never auto-loop away!
	if state.profKey == "fishing" and not (db.nav and db.nav.fishingPatrolMode) then
		return false
	end
	local node = RoutePlanner.GetCurrentNode()
	if not node then return false end

	local thresholdYards = (db.nav and db.nav.gatherArrivalYards) or 20
	local C = ns.Compat
	local curDist = nodeDistYards(C, state.mapID, px, py, node)
	if curDist <= thresholdYards then
		RoutePlanner.MarkCurrentVisited()
		return true
	end

	-- Smart GPS Off-Loop Auto-Adaptation:
	--   1. If player wandered right onto another unvisited node (<= 26 yd), mark it & advance from there!
	--   2. If player detoured far off current target (> 160 yd) and another unvisited node is > 90 yd closer,
	--      smoothly re-lock currentIdx to the closer unvisited node (8s hysteresis).
	local n = #state.nodes
	if n >= 3 then
		local bestIdx, bestDist = nil, math.huge
		for i = 1, n do
			if i ~= state.currentIdx and not RoutePlanner.IsNodeOnCooldown(state.nodes[i]) then
				local d = nodeDistYards(C, state.mapID, px, py, state.nodes[i])
				if d < bestDist then
					bestDist, bestIdx = d, i
				end
			end
		end
		if bestIdx and bestDist <= max(24, thresholdYards + 4) then
			-- Passed right over another unvisited node: mark visited and continue smoothly from it!
			local vis = getVisitedTable(state.profKey, state.mapID)
			vis[nodeKey(state.nodes[bestIdx])] = C.Now() + ((db.nav and db.nav.nodeCooldownSec) or 240)
			RoutePlanner.SelectNextUnvisited((bestIdx % n) + 1)
			C.PlayCue(8959)
			ns.Fire("GATHER_ROUTE_UPDATED", state)
			ns.Fire("NAV_CHANGED")
			return true
		elseif bestIdx and curDist > 160 and (bestDist + 90 < curDist) then
			local now = C.GetTime and C.GetTime() or 0
			if (now - lastAdaptAt) >= 8 then
				lastAdaptAt = now
				state.currentIdx = bestIdx
				ns.Fire("GATHER_ROUTE_UPDATED", state)
				ns.Fire("NAV_CHANGED")
				return true
			end
		end
	end
	return false
end

local GATHER_CAST_SPELLS = {
	[2366] = true, [2368] = true, [3570] = true, [11993] = true,
	[2575] = true, [2576] = true, [3564] = true, [10248] = true,
	[8613] = true, [8617] = true, [8618] = true, [10768] = true,
}

function RoutePlanner.OnGatherCast(spellID)
	if not (GATHER_CAST_SPELLS[spellID] and state.mapID and #state.nodes > 0) then return end
	local C = ns.Compat
	local pMap, px, py = C.GetPlayerMapPosition()
	if pMap ~= state.mapID or not (px and py) then return end

	local bestIdx, bestDist = nil, math.huge
	local c1, wx1, wy1 = C.MapToWorld(pMap, px, py)
	for i, node in ipairs(state.nodes) do
		local d
		if c1 and wx1 and wy1 then
			local c2, wx2, wy2 = C.MapToWorld(state.mapID, node.x, node.y)
			d = C.WorldDistance(c1, wx1, wy1, c2, wx2, wy2)
		end
		if not d then
			local wY, hY = C.GetMapSizeYards(state.mapID)
			d = sqrt(((node.x - px) / 100 * wY)^2 + ((node.y - py) / 100 * hY)^2)
		end
		if d and d < bestDist then bestDist, bestIdx = d, i end
	end

	if bestIdx and bestDist <= 42 then
		local db = ns.GetDB()
		local vis = getVisitedTable(state.profKey, state.mapID)
		vis[nodeKey(state.nodes[bestIdx])] = C.Now() + ((db.nav and db.nav.nodeCooldownSec) or 240)
		if bestIdx == state.currentIdx then
			RoutePlanner.SelectNextUnvisited((state.currentIdx % #state.nodes) + 1)
		end
		ns.Fire("GATHER_ROUTE_UPDATED", state)
		ns.Fire("NAV_CHANGED")
	end
end

ns.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if ns.Compat.Readable(unit) == "player" then
		RoutePlanner.OnGatherCast(ns.Compat.Readable(spellID))
	end
end)
