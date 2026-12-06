-- CraftForge Engine/ZoneScorer.lua
-- Real-time gathering zone recommender: scores candidate zones by
-- effective node density, character level safety, hop/continent distance, and faction affinity.

local _, ns = ...

local ZoneScorer = {}
ns.ZoneScorer = ZoneScorer

local ipairs, min, max = ipairs, math.min, math.max
local tsort = table.sort

-- Score and rank recommended zones for (profKey, skill, playerLevel, playerFaction, playerMapID, includeUnderwater)
function ZoneScorer.RankZones(profKey, skill, opts)
	opts = opts or {}
	local C = ns.Compat
	local Zones = ns.Zones
	local skillVal = skill or 1
	local pLevel = opts.playerLevel or (C and C.GetPlayerLevel and C.GetPlayerLevel()) or 60
	local pFaction = opts.playerFaction or (C and C.GetPlayerFaction and C.GetPlayerFaction()) or "Alliance"
	local pMap = opts.playerMapID
	if pMap == nil and C and C.GetPlayerMapPosition then
		pMap = C.GetPlayerMapPosition()
	end
	local includeUnderwater = opts.includeUnderwater
	if includeUnderwater == nil then
		local db = ns.GetDB and ns.GetDB()
		includeUnderwater = db and db.nav and db.nav.includeUnderwater == true or false
	end

	local rawZones, bracket = ns.GatherZones.GetRecommendedZones(profKey, skillVal, pFaction)
	if not rawZones or #rawZones == 0 then
		return {}, bracket
	end

	local pCont = pMap and Zones.GetContinent(pMap) or nil
	local scored = {}

	for idx, z in ipairs(rawZones) do
		local zInfo = Zones.Get(z.mapID) or {}
		local zCont = zInfo.cont
		local minLv = zInfo.minLv or 1
		local maxLv = zInfo.maxLv or 60

		-- 1. Effective node count & quality (orange/yellow weighted higher)
		local nodeCount, qualityScore = 0, 0
		if z.loop and #z.loop > 0 and (profKey == "skinning" or profKey == "fishing") then
			nodeCount = #z.loop
			qualityScore = min(40, nodeCount * 5)
		elseif ns.GatherNodes then
			local nodes = ns.GatherNodes.GetForZone(profKey, z.mapID, skillVal, false, includeUnderwater)
			nodeCount = #nodes
			local weighted = 0
			for i = 1, nodeCount do
				weighted = weighted + (nodes[i].weight or 1)
			end
			qualityScore = min(45, weighted * 0.25)
		end

		-- 2. Distance / proximity score
		local hops = (pMap and Zones.HopDistance(pMap, z.mapID)) or nil
		local distScore = 0
		local distTag = nil
		if pMap and z.mapID == pMap then
			distScore = 55
			distTag = "就在本图"
		elseif hops and hops <= 2 then
			distScore = 36 - (hops - 1) * 8
			distTag = "距你最近"
		elseif pCont ~= nil and zCont ~= nil and pCont == zCont then
			distScore = 14 - min(10, (hops or 4) * 2)
			distTag = "同大陆"
		elseif pCont ~= nil and zCont ~= nil then
			distScore = -16
			distTag = "跨大陆"
		end

		-- 3. Character level safety score
		local safetyScore = 0
		local safetyTag = nil
		local safetyKind = "safe" -- "safe" | "caution" | "danger"
		if pLevel >= minLv - 1 then
			safetyScore = 18
			safetyTag = string.format("%d-%d级安全", minLv, maxLv)
			safetyKind = "safe"
		elseif pLevel >= minLv - 5 then
			safetyScore = 2
			safetyTag = string.format("%d-%d级略高", minLv, maxLv)
			safetyKind = "caution"
		else
			safetyScore = -35
			safetyTag = string.format("高危(%d-%d级)", minLv, maxLv)
			safetyKind = "danger"
		end

		-- 4. Faction affinity
		local facScore = 0
		if z.faction == pFaction then
			facScore = 12
		elseif z.faction == "Both" then
			facScore = 6
		else
			facScore = -25
		end

		-- Small tie-breaker favoring curated primary order
		local orderBonus = max(0, 6 - idx)
		local total = qualityScore + distScore + safetyScore + facScore + orderBonus

		local tags = {}
		if distTag then tags[#tags + 1] = { text = distTag, kind = (distTag == "就在本图" or distTag == "距你最近") and "gold" or "sub" } end
		if safetyTag then tags[#tags + 1] = { text = safetyTag, kind = safetyKind } end

		scored[#scored + 1] = {
			mapID = z.mapID,
			name = Zones.GetName(z.mapID) or ("地图 " .. tostring(z.mapID)),
			faction = z.faction,
			note = z.note or "",
			loop = z.loop,
			minLv = minLv,
			maxLv = maxLv,
			hops = hops,
			sameContinent = (pCont ~= nil and zCont == pCont),
			nodeCount = nodeCount,
			score = total,
			safetyKind = safetyKind,
			tags = tags,
		}
	end

	tsort(scored, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.mapID < b.mapID
	end)

	-- Tag #1 as top recommendation
	if scored[1] then
		table.insert(scored[1].tags, 1, { text = "首选推荐", kind = "recommend" })
	end

	return scored, bracket
end
