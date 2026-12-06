-- CraftForge Engine/MaterialCalc.lua
-- Dynamic material calculator: supports single-profession AND multi-profession combined shopping,
-- deducts self-produced intermediates and bag/bank stock, splits Vendor vs AH lists, estimates cost.

local _, ns = ...

local MaterialCalc = {}
ns.MaterialCalc = MaterialCalc

local ceil, max, min, ipairs, pairs = math.ceil, math.max, math.min, ipairs, pairs
local tsort = table.sort

local function hasOwnedTool(step, countFn)
	if not (step and step.toolItem and countFn) then return false end
	local _, total = countFn(step.toolItem, true)
	if (total or 0) > 0 then return true end
	for _, supID in ipairs(step.supersededBy or {}) do
		local _, st = countFn(supID, true)
		if (st or 0) > 0 then return true end
	end
	return false
end

function MaterialCalc.IsStepCompleted(step, currentSkill, countFn)
	if not step then return true end
	currentSkill = currentSkill or 0
	if step.toolItem then
		if hasOwnedTool(step, countFn) then return true end
		return currentSkill > step.to
	end
	return currentSkill >= step.to
end

function MaterialCalc.EstimateStepCrafts(step, currentSkill, targetSkill, bufferMult, countFn)
	if not step then return 0 end
	currentSkill = currentSkill or 0
	targetSkill = targetSkill or 300
	bufferMult = bufferMult or 1.15

	-- Mandatory 1-off tool steps (e.g. Enchanting Rods where from == to)
	if step.toolItem or step.from == step.to then
		if currentSkill > step.to or targetSkill < step.from then return 0 end
		if hasOwnedTool(step, countFn) then return 0 end
		return max(1, step.est or 1)
	end

	local startSkill = max(currentSkill, step.from)
	local endSkill = min(targetSkill, step.to)
	if endSkill <= startSkill then return 0 end

	local fullSpan = max(1, step.to - step.from)
	local remSpan = endSkill - startSkill
	local baseEst = step.est or fullSpan
	local ratio = remSpan / fullSpan

	local extra = 1.0
	if step.estWeighted then
		-- Forever DB est already includes expected yellow/green trials; apply user safety buffer once
		if step.yellow and endSkill > step.yellow then
			extra = bufferMult
		end
	else
		if step.yellow and endSkill > step.yellow then extra = bufferMult end
		if step.green and endSkill > step.green then extra = max(extra, bufferMult * 1.15) end
	end

	return max(1, ceil(baseEst * ratio * extra))
end

function MaterialCalc.GetScopeTarget(currentSkill, currentCap, scope)
	if scope == "all" then return 300 end
	currentSkill = currentSkill or 0
	if currentSkill < 75 then return 75 end
	if currentSkill < 150 then return 150 end
	if currentSkill < 225 then return 225 end
	return 300
end

local function finalizeReport(byItem, report)
	for _, entry in pairs(byItem) do
		entry.missing = max(0, entry.needed - entry.haveTotal)
		if entry.unitPrice and entry.unitPrice > 0 then
			entry.estCost = entry.unitPrice * entry.needed
			entry.missingCost = entry.unitPrice * entry.missing
		end
		report.all[#report.all + 1] = entry
		if entry.vendor then
			report.vendor[#report.vendor + 1] = entry
			if entry.missing > 0 then
				report.missingVendor[#report.missingVendor + 1] = entry
				report.totalMissingCount = report.totalMissingCount + 1
			end
			if entry.missingCost then
				report.missingVendorCopper = (report.missingVendorCopper or 0) + entry.missingCost
			end
		else
			report.ah[#report.ah + 1] = entry
			if entry.missing > 0 then
				report.missingAH[#report.missingAH + 1] = entry
				report.totalMissingCount = report.totalMissingCount + 1
			end
			if entry.estCost then report.totalEstCopper = report.totalEstCopper + entry.estCost end
			if entry.missingCost then report.missingEstCopper = report.missingEstCopper + entry.missingCost end
		end
	end

	local function byOrder(a, b) return a.order < b.order end
	tsort(report.all, byOrder)
	tsort(report.ah, byOrder)
	tsort(report.vendor, byOrder)
	tsort(report.missingAH, byOrder)
	tsort(report.missingVendor, byOrder)
	return report
end

function MaterialCalc.Calculate(profKey, currentSkill, targetSkill, opts)
	opts = opts or {}
	local db = ns.GetDB and ns.GetDB() or { mats = {}, prices = {} }
	local includeBank = opts.includeBank
	if includeBank == nil then includeBank = db.mats and db.mats.includeBank ~= false end
	local bufferMult = opts.bufferMultiplier or (db.mats and db.mats.bufferMultiplier) or 1.15
	local countFn = opts.countFn or (ns.Compat and ns.Compat.GetItemCounts)

	local plan = opts.planOverride or (ns.LevelingGuides and ns.LevelingGuides.GetPlan(profKey))
	local report = {
		profKey = profKey,
		combined = false,
		currentSkill = currentSkill or 0,
		targetSkill = targetSkill or 300,
		all = {}, ah = {}, vendor = {}, missingAH = {}, missingVendor = {},
		totalEstCopper = 0, missingEstCopper = 0, missingVendorCopper = 0, totalMissingCount = 0,
		stepDetails = {},
	}
	if not plan then return report end

	local byItem, order, producedPool = {}, 0, {}

	for idx, step in ipairs(plan) do
		local crafts = MaterialCalc.EstimateStepCrafts(step, report.currentSkill, report.targetSkill, bufferMult, countFn)
		if crafts > 0 then
			local stepMissing = {}
			local stepReady = true

			for _, r in ipairs(step.reagents or {}) do
				local itemID, qtyPer = r[1], r[2]
				local grossNeed = crafts * qtyPer

				local fromProduced = 0
				if producedPool[itemID] and producedPool[itemID] > 0 then
					fromProduced = min(grossNeed, producedPool[itemID])
					producedPool[itemID] = producedPool[itemID] - fromProduced
				end
				local netNeed = grossNeed - fromProduced

				local bagCnt, totalCnt = 0, 0
				if countFn then bagCnt, totalCnt = countFn(itemID, includeBank) end
				if totalCnt < grossNeed then
					stepReady = false
					stepMissing[#stepMissing + 1] = {
						itemID = itemID, need = grossNeed, have = totalCnt, missing = grossNeed - totalCnt,
					}
				end

				if netNeed > 0 then
					local entry = byItem[itemID]
					if not entry then
						order = order + 1
						local meta = ns.LevelingGuides.GetItemMeta(itemID)
						local fallbackName = meta and meta.name or ("物品 #" .. tostring(itemID))
						local name = (ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(itemID, fallbackName)) or fallbackName
						local icon = (ns.Compat and ns.Compat.GetItemIcon and ns.Compat.GetItemIcon(itemID)) or 134400
						local unitPrice, priceSource
						if ns.PriceEngine and ns.PriceEngine.GetUnitPrice then
							unitPrice, priceSource = ns.PriceEngine.GetUnitPrice(itemID)
						else
							local priceRec = db.prices and db.prices[itemID]
							unitPrice = priceRec and priceRec.price or nil
						end
						entry = {
							itemID = itemID, name = name, icon = icon,
							vendor = meta and meta.vendor == true or false,
							needed = 0, haveBags = bagCnt, haveTotal = totalCnt, missing = 0,
							unitPrice = unitPrice, priceSource = priceSource,
							order = order, usedFor = {}, profNames = {},
						}
						byItem[itemID] = entry
					end
					entry.needed = entry.needed + netNeed
					entry.usedFor[#entry.usedFor + 1] = step.name
				end
			end

			if step.produces then
				local pItem, pQty = step.produces[1], step.produces[2] or 1
				producedPool[pItem] = (producedPool[pItem] or 0) + (crafts * pQty)
			end

			report.stepDetails[idx] = { crafts = crafts, ready = stepReady, missingMats = stepMissing }
		end
	end

	return finalizeReport(byItem, report)
end

-- Combine shopping list across multiple learned crafting/secondary professions in one city trip!
function MaterialCalc.CalculateCombined(learnedProfs, scope, opts)
	opts = opts or {}
	local db = ns.GetDB and ns.GetDB() or { mats = {}, prices = {} }
	local report = {
		profKey = "combined",
		combined = true,
		profKeys = {},
		all = {}, ah = {}, vendor = {}, missingAH = {}, missingVendor = {},
		totalEstCopper = 0, missingEstCopper = 0, missingVendorCopper = 0, totalMissingCount = 0,
	}
	local byItem, order = {}, 0

	for _, key in ipairs(ns.Professions.Order) do
		local info = learnedProfs and learnedProfs[key]
		local def = ns.Professions.Get(key)
		if info and def and def.category ~= "gathering" and info.rank < 300 then
			local target = MaterialCalc.GetScopeTarget(info.rank, info.maxRank, scope)
			local subOpts = opts
			if ns.CostOptimizer and ns.CostOptimizer.Solve then
				local optRes = ns.CostOptimizer.Solve(key, info.rank, target)
				if optRes and optRes.plan then
					subOpts = { includeBank = opts.includeBank, bufferMultiplier = opts.bufferMultiplier, countFn = opts.countFn, planOverride = optRes.plan }
				end
			end
			local sub = MaterialCalc.Calculate(key, info.rank, target, subOpts)
			if #sub.all > 0 then
				report.profKeys[#report.profKeys + 1] = key
				for _, item in ipairs(sub.all) do
					local merged = byItem[item.itemID]
					if not merged then
						order = order + 1
						merged = {
							itemID = item.itemID, name = item.name, icon = item.icon,
							vendor = item.vendor, needed = 0,
							haveBags = item.haveBags, haveTotal = item.haveTotal, missing = 0,
							unitPrice = item.unitPrice, order = order,
							usedFor = {}, profNames = {},
						}
						byItem[item.itemID] = merged
					end
					merged.needed = merged.needed + item.needed
					merged.profNames[#merged.profNames + 1] = def.short or def.name
					for _, u in ipairs(item.usedFor or {}) do
						merged.usedFor[#merged.usedFor + 1] = u
					end
				end
			end
		end
	end

	return finalizeReport(byItem, report)
end
