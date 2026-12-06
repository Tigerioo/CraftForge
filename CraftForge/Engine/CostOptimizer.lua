-- CraftForge Engine/CostOptimizer.lua
-- V3.0 Dynamic Minimum-Cost DP Leveling Optimizer:
--   * Stage A: Zero-Cost Bag/Bank Inventory Consumption (automatically uses existing stock first!)
--   * Stage B: Shortest-Path Dynamic Programming over Forever 1.60.1 candidate recipe pool
--              using exact Classic yellow/green/grey skill-up probability & live AH/Vendor prices
--   * Stage C: Mandatory Enchanting Rod preservation + transparent savings vs baseline + Gold Budget analysis

local _, ns = ...

local CostOptimizer = {}
ns.CostOptimizer = CostOptimizer

local ipairs, pairs, max, min, ceil, floor = ipairs, pairs, math.max, math.min, math.ceil, math.floor
local HUGE = 1e15

local SWITCH_PENALTY_COPPER = 800   -- 8s anti-churn penalty to prevent hopping every 1-2 skill points
local UNPRICED_FALLBACK = 15000     -- 1g50s conservative fallback when an item has no AH price
local OUT_OF_STOCK_PENALTY = 500000 -- 50g penalty to avoid items currently unlisted on AH

-- Linked gathering professions for low-budget fallback recommendations
CostOptimizer.LinkedGather = {
	alchemy        = "herbalism",
	blacksmithing  = "mining",
	engineering    = "mining",
	leatherworking = "skinning",
	cooking        = "fishing",
}

---------------------------------------------------------------------------
-- Classic / Forever Expected Skill-Up Probability
---------------------------------------------------------------------------

function CostOptimizer.SkillUpChance(recipe, skill)
	if not recipe or skill < recipe.req or skill >= recipe.grey then
		return 0
	end
	if skill < recipe.yellow then
		return 1.0
	end
	local span = max(1, recipe.grey - recipe.yellow)
	return max(0.15, (recipe.grey - skill) / span)
end

function CostOptimizer.ExpectedCrafts(recipe, fromSkill, toSkill)
	if not recipe or toSkill <= fromSkill then return 0 end
	local sum = 0
	for s = fromSkill, toSkill - 1 do
		local p = CostOptimizer.SkillUpChance(recipe, s)
		if p <= 0 then return math.huge end
		sum = sum + (1.0 / p)
	end
	return max(1, ceil(sum))
end

---------------------------------------------------------------------------
-- Effective Reagent Cost (Market + 1-Pass Craftable Intermediates)
---------------------------------------------------------------------------

local function buildEffectivePrices(pool, priceFn)
	local unitPrice = {}
	local isPriced = {}
	local isOutOfStock = {}

	local function resolveRaw(itemID)
		if unitPrice[itemID] ~= nil then return unitPrice[itemID] end
		local p, src = priceFn(itemID)
		if p and p > 0 then
			unitPrice[itemID] = p
			isPriced[itemID] = true
			return p
		end
		if ns.PriceEngine and ns.PriceEngine.IsOutOfStock and ns.PriceEngine.IsOutOfStock(itemID) then
			unitPrice[itemID] = OUT_OF_STOCK_PENALTY
			isOutOfStock[itemID] = true
			return OUT_OF_STOCK_PENALTY
		end
		unitPrice[itemID] = UNPRICED_FALLBACK
		isPriced[itemID] = false
		return UNPRICED_FALLBACK
	end

	-- Pass 1: resolve all direct reagents
	for _, r in ipairs(pool) do
		for _, rg in ipairs(r.reagents or {}) do
			resolveRaw(rg[1])
		end
		if r.outItem then resolveRaw(r.outItem) end
	end

	-- Pass 2: if an intermediate outItem can be crafted cheaper from priced raw mats, reflect its craft value
	for _, r in ipairs(pool) do
		if r.outItem and r.reagents and #r.reagents > 0 then
			local allKnown, sum = true, 0
			for _, rg in ipairs(r.reagents) do
				if not isPriced[rg[1]] then allKnown = false; break end
				sum = sum + unitPrice[rg[1]] * rg[2]
			end
			if allKnown then
				local perOut = max(1, floor(sum / max(1, r.outQty or 1)))
				if not isPriced[r.outItem] or perOut < unitPrice[r.outItem] then
					unitPrice[r.outItem] = perOut
					isPriced[r.outItem] = true
				end
			end
		end
	end

	return unitPrice, isPriced, isOutOfStock
end

-- Evaluate total copper cost of a plan (list of steps) given current stock & prices
local function evaluatePlanCost(plan, startSkill, targetSkill, unitPrice, initStock, bufferMult)
	local stock = {}
	for k, v in pairs(initStock) do stock[k] = v end
	local produced = {}
	local totalCost = 0

	for _, step in ipairs(plan or {}) do
		local crafts = 0
		if step.toolItem or step.from == step.to then
			if startSkill <= step.to and targetSkill >= step.from and (stock[step.toolItem] or 0) == 0 then
				crafts = step.est or 1
			end
		elseif step.to > startSkill and step.from < targetSkill then
			local a = max(startSkill, step.from)
			local b = min(targetSkill, step.to)
			crafts = CostOptimizer.ExpectedCrafts(step, a, b)
			if crafts == math.huge then
				crafts = ns.MaterialCalc.EstimateStepCrafts(step, startSkill, targetSkill, bufferMult)
			end
		end

		if crafts > 0 then
			for _, rg in ipairs(step.reagents or {}) do
				local iid, need = rg[1], crafts * rg[2]
				if produced[iid] and produced[iid] > 0 then
					local useP = min(need, produced[iid])
					produced[iid] = produced[iid] - useP
					need = need - useP
				end
				if need > 0 and stock[iid] and stock[iid] > 0 then
					local useS = min(need, stock[iid])
					stock[iid] = stock[iid] - useS
					need = need - useS
				end
				if need > 0 then
					totalCost = totalCost + need * (unitPrice[iid] or UNPRICED_FALLBACK)
				end
			end
			if step.produces then
				produced[step.produces[1]] = (produced[step.produces[1]] or 0) + crafts * (step.produces[2] or 1)
			elseif step.outItem then
				produced[step.outItem] = (produced[step.outItem] or 0) + crafts * (step.outQty or 1)
			end
		end
	end

	return floor(totalCost)
end

-- Build a clean step object compatible with LevelingGuides / MaterialCalc / FocusCompiler
local function makeStep(recipe, fromS, toS, crafts, opts)
	opts = opts or {}
	local tip = opts.tip
	if opts.usesInventory and not tip then
		tip = "优先消耗背包/银行已有存货，本次制作零额外金币开销！"
	elseif recipe.isVendorFormula and not tip then
		tip = "该食谱/配方可在主城或对应区域商人处低价购买。"
	end
	return {
		from = fromS,
		to = toS,
		spellID = recipe.spellID,
		name = recipe.name,
		est = crafts,
		estWeighted = true,
		req = recipe.req,
		yellow = recipe.yellow,
		green = recipe.green,
		grey = recipe.grey,
		reagents = recipe.reagents,
		outItem = recipe.outItem,
		outQty = recipe.outQty,
		produces = opts.produces,
		usesInventory = opts.usesInventory == true,
		dynamicPicked = true,
		tip = tip,
	}
end

-- Split a step across tier cap boundaries (75 / 150 / 225) so trainer prompts trigger cleanly
local function appendSplitAtCaps(dst, recipe, fromS, toS, opts)
	local caps = { 75, 150, 225 }
	local cur = fromS
	for _, cap in ipairs(caps) do
		if cur < cap and toS > cap then
			local crafts = CostOptimizer.ExpectedCrafts(recipe, cur, cap)
			dst[#dst + 1] = makeStep(recipe, cur, cap, crafts, opts)
			cur = cap
		end
	end
	if cur < toS then
		local crafts = CostOptimizer.ExpectedCrafts(recipe, cur, toS)
		dst[#dst + 1] = makeStep(recipe, cur, toS, crafts, opts)
	end
end

-- Annotate produces = { outItem, outQty } whenever a step's output is used as a reagent in a later step
local function annotateProduces(steps)
	local lastReagentUse = {}
	for i, st in ipairs(steps) do
		for _, rg in ipairs(st.reagents or {}) do
			lastReagentUse[rg[1]] = i
		end
	end
	for i, st in ipairs(steps) do
		if st.outItem and lastReagentUse[st.outItem] and lastReagentUse[st.outItem] > i then
			st.produces = { st.outItem, st.outQty or 1 }
		end
	end
end

-- Preserve mandatory Enchanting Rods from baseline plan at their required skill thresholds
local function mergeMandatoryTools(profKey, dynSteps, basePlan)
	if profKey ~= "enchanting" or not basePlan then return dynSteps end
	local rods = {}
	for _, st in ipairs(basePlan) do
		if st.toolItem then rods[#rods + 1] = st end
	end
	if #rods == 0 then return dynSteps end

	local out = {}
	local rodInserted = {}
	for _, st in ipairs(dynSteps) do
		for idx, rod in ipairs(rods) do
			if not rodInserted[idx] and rod.from <= st.from then
				rodInserted[idx] = true
				out[#out + 1] = rod
			end
		end
		out[#out + 1] = st
	end
	for idx, rod in ipairs(rods) do
		if not rodInserted[idx] then
			-- Only include rod if within dynamic plan's end skill
			local lastTo = dynSteps[#dynSteps] and dynSteps[#dynSteps].to or 300
			if rod.from <= lastTo then
				out[#out + 1] = rod
			end
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Master Solver: Returns optimized plan + savings & coverage telemetry
---------------------------------------------------------------------------

function CostOptimizer.Solve(profKey, currentSkill, targetSkill, opts)
	opts = opts or {}
	local db = ns.GetDB and ns.GetDB() or { mats = {} }
	local mode = opts.mode or (db.mats and db.mats.planMode) or "dynamic"
	local includeBank = opts.includeBank
	if includeBank == nil then includeBank = db.mats and db.mats.includeBank ~= false end
	local bufferMult = opts.bufferMultiplier or (db.mats and db.mats.bufferMultiplier) or 1.15
	local priceFn = opts.priceFn or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local countFn = opts.countFn or (ns.Compat and ns.Compat.GetItemCounts) or function() return 0, 0 end
	local knownFn = opts.knownFn or (ns.Compat and ns.Compat.IsRecipeKnown) or function() return false end

	local basePlan = ns.LevelingGuides and ns.LevelingGuides.GetPlan(profKey)
	local pool = ns.CandidateRecipes and ns.CandidateRecipes.GetPool(profKey)

	local startSkill = max(1, floor(currentSkill or 1))
	targetSkill = min(300, max(startSkill, floor(targetSkill or 300)))

	local result = {
		profKey = profKey,
		requestedMode = mode,
		activeMode = "static", -- "dynamic" | "static" | "fallback_baseline"
		plan = basePlan or {},
		dynamicCost = 0,
		baselineCost = 0,
		savedCopper = 0,
		usedInventory = false,
		pricedCount = 0,
		totalReagents = 0,
		coverage = 0,
		needsScan = false,
	}

	if not basePlan or not pool or #pool == 0 or startSkill >= targetSkill then
		return result
	end

	-- Snapshot player inventory across all reagents in this stage
	local initStock = {}
	local stageReagents = {}
	local pricedReagents, totalReagents = 0, 0

	local unitPrice, isPriced, isOutOfStock = buildEffectivePrices(pool, priceFn)

	for _, r in ipairs(pool) do
		if r.req <= targetSkill and r.grey > startSkill then
			for _, rg in ipairs(r.reagents or {}) do
				local iid = rg[1]
				if initStock[iid] == nil then
					local _, tot = countFn(iid, includeBank)
					initStock[iid] = tot or 0
				end
				if not stageReagents[iid] then
					stageReagents[iid] = true
					local isVend = ns.LevelingGuides.IsVendorItem(iid)
					if not isVend then
						totalReagents = totalReagents + 1
						if isPriced[iid] then pricedReagents = pricedReagents + 1 end
					end
				end
			end
		end
	end
	-- Also include baseline reagents in stock snapshot
	for _, st in ipairs(basePlan) do
		for _, rg in ipairs(st.reagents or {}) do
			local iid = rg[1]
			if initStock[iid] == nil then
				local _, tot = countFn(iid, includeBank)
				initStock[iid] = tot or 0
			end
			if unitPrice[iid] == nil then
				local p = priceFn(iid)
				unitPrice[iid] = (p and p > 0) and p or UNPRICED_FALLBACK
			end
		end
		if st.toolItem and initStock[st.toolItem] == nil then
			local _, tot = countFn(st.toolItem, true)
			initStock[st.toolItem] = tot or 0
		end
	end

	result.pricedCount = pricedReagents
	result.totalReagents = totalReagents
	result.coverage = (totalReagents > 0) and (pricedReagents / totalReagents) or 1.0
	result.baselineCost = evaluatePlanCost(basePlan, startSkill, targetSkill, unitPrice, initStock, bufferMult)

	if mode == "static" then
		result.dynamicCost = result.baselineCost
		return result
	end

	-- Stage A: Zero-Cost Bag/Bank Inventory Consumption Pass
	-- Prioritize recipes the player can craft RIGHT NOW using existing non-vendor materials in bags/bank!
	local workStock = {}
	for k, v in pairs(initStock) do workStock[k] = v end

	local invSteps = {}
	local curSkill = startSkill
	local usedInventory = false
	local guard = 0

	while curSkill < targetSkill and guard < 18 do
		guard = guard + 1
		local bestR, bestCrafts, bestGain, bestScore = nil, 0, 0, -1

		for _, r in ipairs(pool) do
			if r.req <= curSkill and curSkill < r.grey and not (r.yellow and curSkill >= r.green and (r.grey - curSkill) <= 2) then
				-- Compute how many times craftable with free non-vendor stock (vendor mats like vials/thread are cheap & ok to buy!)
				local maxFree = math.huge
				local hasNonVendorFree = false
				local nonVendorAllCovered = true
				for _, rg in ipairs(r.reagents) do
					local iid, qty = rg[1], max(1, rg[2])
					local isVend = ns.LevelingGuides.IsVendorItem(iid)
					local have = workStock[iid] or 0
					if not isVend then
						local can = floor(have / qty)
						if can <= 0 then
							nonVendorAllCovered = false
							break
						end
						hasNonVendorFree = true
						if can < maxFree then maxFree = can end
					end
				end

				if nonVendorAllCovered and hasNonVendorFree and maxFree >= 1 and maxFree < math.huge then
					-- Simulate expected skill points gained from up to maxFree crafts
					local simSkill = curSkill
					local craftsUsed = 0
					local rem = maxFree
					while simSkill < targetSkill and simSkill < r.grey and rem > 0 do
						local p = CostOptimizer.SkillUpChance(r, simSkill)
						local needFor1 = ceil(1.0 / max(0.15, p))
						if rem >= needFor1 then
							rem = rem - needFor1
							craftsUsed = craftsUsed + needFor1
							simSkill = simSkill + 1
						else
							break
						end
					end

					local gain = simSkill - curSkill
					if gain >= 1 and craftsUsed >= 1 then
						-- Prefer recipes giving higher skill gain per vendor cost, favoring known & orange
						local vendorPerCraft = 0
						for _, rg in ipairs(r.reagents) do
							if ns.LevelingGuides.IsVendorItem(rg[1]) then
								vendorPerCraft = vendorPerCraft + (unitPrice[rg[1]] or 50) * rg[2]
							end
						end
						local knownBonus = knownFn(r.spellID) and 1.25 or 1.0
						local orangeBonus = (curSkill < r.yellow) and 1.20 or 1.0
						local score = (gain * 1000 * knownBonus * orangeBonus) / (1 + vendorPerCraft * 0.02)
						if score > bestScore then
							bestScore = score
							bestR = r
							bestCrafts = craftsUsed
							bestGain = gain
						end
					end
				end
			end
		end

		if not bestR then break end

		-- Consume free non-vendor stock & advance curSkill
		for _, rg in ipairs(bestR.reagents) do
			local iid, qty = rg[1], rg[2]
			if not ns.LevelingGuides.IsVendorItem(iid) then
				workStock[iid] = max(0, (workStock[iid] or 0) - bestCrafts * qty)
			end
		end
		if bestR.outItem then
			workStock[bestR.outItem] = (workStock[bestR.outItem] or 0) + bestCrafts * (bestR.outQty or 1)
		end

		appendSplitAtCaps(invSteps, bestR, curSkill, curSkill + bestGain, { usesInventory = true })
		curSkill = curSkill + bestGain
		usedInventory = true
	end

	-- If price coverage is too low AND no inventory savings occurred, safely fall back to verified Forever baseline
	if not usedInventory and result.coverage < 0.25 then
		result.activeMode = "fallback_baseline"
		result.needsScan = true
		result.dynamicCost = result.baselineCost
		return result
	end

	-- Stage B: Shortest-Path Dynamic Programming from curSkill -> targetSkill
	local dpSteps = {}
	if curSkill < targetSkill then
		local dp = {}
		local prev = {}
		for s = curSkill, targetSkill do dp[s] = HUGE end
		dp[curSkill] = 0

		-- Precompute per-craft market cost for each recipe in pool
		local rCraftCost = {}
		local rTrainAdd = {}
		for idx, r in ipairs(pool) do
			local cost = 0
			local hasUnpriced = false
			local hasOOS = false
			for _, rg in ipairs(r.reagents) do
				local iid, qty = rg[1], rg[2]
				cost = cost + (unitPrice[iid] or UNPRICED_FALLBACK) * qty
				if not isPriced[iid] and not ns.LevelingGuides.IsVendorItem(iid) then
					hasUnpriced = true
				end
				if isOutOfStock[iid] then hasOOS = true end
			end
			-- Soft penalty for unpriced non-baseline recipes so priced cheap options win reliably
			if hasUnpriced and not r.isBase then
				cost = cost + 40000
			end
			if hasOOS then
				cost = cost + OUT_OF_STOCK_PENALTY
			end
			rCraftCost[idx] = max(1, cost)
			rTrainAdd[idx] = knownFn(r.spellID) and 0 or (r.trainCost or 0)
		end

		for s = curSkill, targetSkill - 1 do
			local baseCost = dp[s]
			if baseCost < HUGE then
				for idx, r in ipairs(pool) do
					if r.req <= s and s < r.grey then
						local perCraft = rCraftCost[idx]
						local fixedOpen = SWITCH_PENALTY_COPPER + rTrainAdd[idx]
						local cumCrafts = 0
						local maxEnd = min(targetSkill, r.grey)

						for s2 = s + 1, maxEnd do
							local p = CostOptimizer.SkillUpChance(r, s2 - 1)
							if p <= 0 then break end
							cumCrafts = cumCrafts + (1.0 / p)
							local candCost = baseCost + fixedOpen + (cumCrafts * perCraft)
							if candCost < dp[s2] then
								dp[s2] = candCost
								prev[s2] = { fromS = s, recipe = r, crafts = max(1, ceil(cumCrafts)) }
							end
						end
					end
				end
			end
		end

		if dp[targetSkill] >= HUGE then
			-- Unreachable edge case: safe fallback to baseline
			result.activeMode = "fallback_baseline"
			result.needsScan = (result.coverage < 0.5)
			result.dynamicCost = result.baselineCost
			return result
		end

		-- Backtrack optimal DP stretches
		local rev = {}
		local node = targetSkill
		while node > curSkill do
			local tr = prev[node]
			if not tr then break end
			rev[#rev + 1] = { fromS = tr.fromS, toS = node, recipe = tr.recipe }
			node = tr.fromS
		end
		for i = #rev, 1, -1 do
			local seg = rev[i]
			appendSplitAtCaps(dpSteps, seg.recipe, seg.fromS, seg.toS, { usesInventory = false })
		end
	end

	-- Combine Stage A (free inventory steps) + Stage B (optimal AH DP steps)
	local combined = {}
	for _, st in ipairs(invSteps) do combined[#combined + 1] = st end
	for _, st in ipairs(dpSteps) do
		-- Merge with previous step if identical spellID and same inventory flag & not crossing cap
		local last = combined[#combined]
		if last and last.spellID == st.spellID and last.usesInventory == st.usesInventory
			and last.to == st.from and last.to ~= 75 and last.to ~= 150 and last.to ~= 225 then
			last.to = st.to
			last.est = CostOptimizer.ExpectedCrafts(last, last.from, last.to)
		else
			combined[#combined + 1] = st
		end
	end

	-- Append remaining baseline steps AFTER targetSkill (so Roadmap still shows full 1-300 journey!)
	if targetSkill < 300 then
		for _, bst in ipairs(basePlan) do
			if bst.to > targetSkill then
				if bst.from < targetSkill then
					local copy = {}
					for k, v in pairs(bst) do copy[k] = v end
					copy.from = targetSkill
					combined[#combined + 1] = copy
				else
					combined[#combined + 1] = bst
				end
			end
		end
	end

	-- Prepend completed baseline steps BEFORE startSkill so Roadmap keeps 1-startSkill checkmarks intact
	local fullPlan = {}
	for _, bst in ipairs(basePlan) do
		if bst.to <= startSkill and not bst.toolItem then
			fullPlan[#fullPlan + 1] = bst
		end
	end
	for _, st in ipairs(combined) do fullPlan[#fullPlan + 1] = st end

	fullPlan = mergeMandatoryTools(profKey, fullPlan, basePlan)
	annotateProduces(fullPlan)

	local dynCost = evaluatePlanCost(fullPlan, startSkill, targetSkill, unitPrice, initStock, bufferMult)
	result.dynamicCost = dynCost
	result.usedInventory = usedInventory

	-- Only switch off baseline if DP actually saves money OR consumes existing bag/bank stock!
	if usedInventory or dynCost < result.baselineCost then
		result.activeMode = "dynamic"
		result.plan = fullPlan
		result.savedCopper = max(0, result.baselineCost - dynCost)
	else
		result.activeMode = "fallback_baseline"
		result.plan = basePlan
		result.dynamicCost = result.baselineCost
		result.savedCopper = 0
		result.needsScan = (result.coverage < 0.5)
	end

	return result
end

---------------------------------------------------------------------------
-- Gold Budget & Wallet Analysis (User Req #4 & #5)
---------------------------------------------------------------------------

function CostOptimizer.AnalyzeBudget(profKey, plan, matReport, currentSkill, targetSkill, playerMoney)
	playerMoney = playerMoney or (ns.Compat and ns.Compat.GetMoney and ns.Compat.GetMoney()) or 0
	local ahCost = (matReport and matReport.missingEstCopper) or 0
	local vendorCost = (matReport and matReport.missingVendorCopper) or 0
	local totalNeed = ahCost + vendorCost

	local status = "ok"
	local shortfall = 0
	local affordableSkill = targetSkill

	if playerMoney > 0 and totalNeed > 0 then
		if totalNeed > playerMoney then
			status = "short"
			shortfall = totalNeed - playerMoney
			-- Compute how far current wallet CAN afford cleanly
			affordableSkill = currentSkill
			local remBudget = playerMoney
			for _, step in ipairs(plan or {}) do
				if step.to > currentSkill and step.from < targetSkill and not step.toolItem then
					local a = max(currentSkill, step.from)
					local b = min(targetSkill, step.to)
					local crafts = CostOptimizer.ExpectedCrafts(step, a, b)
					if crafts ~= math.huge then
						local stepCost = 0
						for _, rg in ipairs(step.reagents or {}) do
							local p = (ns.PriceEngine and ns.PriceEngine.GetUnitPrice(rg[1])) or 0
							local _, have = ns.Compat.GetItemCounts(rg[1], true)
							local miss = max(0, crafts * rg[2] - (have or 0))
							stepCost = stepCost + miss * p
						end
						if stepCost <= remBudget then
							remBudget = remBudget - stepCost
							affordableSkill = b
						else
							if stepCost > 0 and b > a then
								local frac = remBudget / stepCost
								affordableSkill = a + floor((b - a) * frac)
							end
							break
						end
					end
				end
			end
		elseif totalNeed > playerMoney * 0.8 then
			status = "tight"
		end
	end

	return {
		status = status, -- "ok" | "tight" | "short"
		walletCopper = playerMoney,
		totalRequiredCopper = totalNeed,
		ahRequiredCopper = ahCost,
		vendorRequiredCopper = vendorCost,
		shortfallCopper = shortfall,
		affordableSkill = affordableSkill,
		linkedGather = CostOptimizer.LinkedGather[profKey],
	}
end
