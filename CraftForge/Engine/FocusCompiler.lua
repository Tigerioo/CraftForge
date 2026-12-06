-- CraftForge Engine/FocusCompiler.lua
-- V2.1 Single-Focus Step Compiler:
--   * Fixes D-04: Ready-First crafting (never blocks crafting Step 1 just because Step 2 mats aren't bought yet!)
--   * Fixes D-05: Dedicated Stationary Fishing mode (equip pole + lure + fish in place, optional patrol mode)
--   * Fixes D-06: Step browser (< X / N >), JumpToStep, JumpToLive, and RestoreSkipped without /cf reset!
--   * Fixes D-09: Passes exact craft count to Compat.SelectRecipe(spellID, count)

local _, ns = ...

local FocusCompiler = {}
ns.FocusCompiler = FocusCompiler
ns.StepEngine = FocusCompiler

local ipairs, pairs, max, min, floor = ipairs, pairs, math.max, math.min, math.floor

local state = {
	activeProf = nil,
	profDef = nil,
	learnedProfs = {},
	skill = 0,
	maxCap = 0,
	isLearned = false,
	focus = nil,            -- Displayed focus step (live step or user-browsed step)
	liveStepIdx = 1,
	viewStepIdx = nil,      -- nil = following live step; number = browsing step idx
	isBrowsing = false,
	upNext = {},
	allSteps = {},
	steps = {},
	matReport = nil,
	combinedMatReport = nil,
	optResult = nil,
	budget = nil,
	activePlan = nil,
	overrideWaypoint = nil,
}

---------------------------------------------------------------------------
-- Skip & Step Browsing Controls (D-06)
---------------------------------------------------------------------------

local function isSkipped(profKey, stepId)
	local _, charDB = ns.GetDB()
	local t = charDB.skippedSteps and charDB.skippedSteps[profKey]
	return t and t[stepId] == true or false
end

function FocusCompiler.GetSkippedCount(profKey)
	profKey = profKey or state.activeProf
	if not profKey then return 0 end
	local _, charDB = ns.GetDB()
	local t = charDB.skippedSteps and charDB.skippedSteps[profKey]
	if not t then return 0 end
	local n = 0
	for _, v in pairs(t) do if v then n = n + 1 end end
	return n
end

function FocusCompiler.SkipCurrent()
	if state.overrideWaypoint then
		FocusCompiler.ClearOverrideWaypoint()
		return
	end
	local f = state.focus
	if not f then return end
	if f.kind == "gather" and not state.isBrowsing then
		ns.RoutePlanner.SkipCurrentNode()
		return
	end
	if state.activeProf and f.id then
		local _, charDB = ns.GetDB()
		charDB.skippedSteps[state.activeProf] = charDB.skippedSteps[state.activeProf] or {}
		charDB.skippedSteps[state.activeProf][f.id] = true
		state.viewStepIdx = nil
		FocusCompiler.Rebuild("skip")
	end
end

function FocusCompiler.UnskipStep(stepId)
	if not (state.activeProf and stepId) then return end
	local _, charDB = ns.GetDB()
	if charDB.skippedSteps and charDB.skippedSteps[state.activeProf] then
		charDB.skippedSteps[state.activeProf][stepId] = nil
	end
	state.viewStepIdx = nil
	FocusCompiler.Rebuild("unskip")
end

function FocusCompiler.ClearSkips()
	if not state.activeProf then return end
	local _, charDB = ns.GetDB()
	charDB.skippedSteps[state.activeProf] = {}
	state.viewStepIdx = nil
	FocusCompiler.Rebuild("clear_skips")
end

local function applyViewSelection()
	local n = #state.allSteps
	if n == 0 then
		state.focus = nil
		state.activeStep = nil
		state.isBrowsing = false
		return
	end
	local idx = state.viewStepIdx or state.liveStepIdx
	idx = max(1, min(n, idx))
	state.activeStepIdx = idx
	state.isBrowsing = (state.viewStepIdx ~= nil and state.viewStepIdx ~= state.liveStepIdx)
	state.focus = state.allSteps[idx]
	state.activeStep = state.focus

	local upNext = {}
	for i = idx + 1, n do
		if not state.allSteps[i].done and not state.allSteps[i].skipped then
			upNext[#upNext + 1] = state.allSteps[i]
			if #upNext >= 2 then break end
		end
	end
	state.upNext = upNext
end

function FocusCompiler.PrevStep()
	local n = #state.allSteps
	if n <= 1 then return end
	local cur = state.viewStepIdx or state.liveStepIdx
	local nxt = max(1, cur - 1)
	state.viewStepIdx = (nxt == state.liveStepIdx) and nil or nxt
	applyViewSelection()
	ns.Fire("FOCUS_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

function FocusCompiler.NextStep()
	local n = #state.allSteps
	if n <= 1 then return end
	local cur = state.viewStepIdx or state.liveStepIdx
	local nxt = min(n, cur + 1)
	state.viewStepIdx = (nxt == state.liveStepIdx) and nil or nxt
	applyViewSelection()
	ns.Fire("FOCUS_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

function FocusCompiler.JumpToStep(idx)
	local n = #state.allSteps
	if not (idx and idx >= 1 and idx <= n) then return end
	local step = state.allSteps[idx]
	-- If user explicitly clicks a skipped step in Roadmap, restore it cleanly!
	if step and step.skipped then
		FocusCompiler.UnskipStep(step.id)
		return
	end
	state.viewStepIdx = (idx == state.liveStepIdx) and nil or idx
	applyViewSelection()
	ns.Fire("FOCUS_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

function FocusCompiler.JumpToLive()
	state.viewStepIdx = nil
	applyViewSelection()
	ns.Fire("FOCUS_UPDATED", state)
	ns.Fire("NAV_CHANGED")
end

---------------------------------------------------------------------------
-- Active Profession & Waypoint Overrides
---------------------------------------------------------------------------

function FocusCompiler.SetActiveProfession(profKey)
	if not (ns.Professions and ns.Professions.Get(profKey)) then return false end
	local _, charDB = ns.GetDB()
	charDB.activeProf = profKey
	charDB.activeGatherZone = nil
	state.overrideWaypoint = nil
	state.viewStepIdx = nil
	FocusCompiler.Rebuild("switch_prof")
	return true
end

local function pickDefaultProfession(learned)
	local _, charDB = ns.GetDB()
	if charDB.activeProf and ns.Professions.Get(charDB.activeProf) then
		return charDB.activeProf
	end
	for _, key in ipairs(ns.Professions.Order) do
		local def = ns.Professions.Get(key)
		if learned[key] and def.category ~= "secondary" then return key end
	end
	for _, key in ipairs(ns.Professions.Order) do
		if learned[key] then return key end
	end
	return "alchemy"
end

---------------------------------------------------------------------------
-- Explicit Navigation Session Control (Default OFF when not leveling!)
---------------------------------------------------------------------------

function FocusCompiler.IsNavActive()
	local _, charDB = ns.GetDB()
	return (charDB and charDB.navActive == true) or (state.overrideWaypoint ~= nil)
end

function FocusCompiler.StartNav(silent)
	local db, charDB = ns.GetDB()
	charDB.navActive = true
	db.ui.arrowShown = true
	ns.Fire("NAV_CHANGED")
	ns.Fire("FOCUS_UPDATED", state)
	if not silent then
		ns.Print("已开启冲级导航（箭头与地图路线已激活，点箭头右上角 × 或 /cf stop 可随时停止）。")
	end
end

function FocusCompiler.StopNav(silent)
	local _, charDB = ns.GetDB()
	charDB.navActive = false
	state.overrideWaypoint = nil
	ns.Fire("NAV_CHANGED")
	ns.Fire("FOCUS_UPDATED", state)
	if not silent then
		ns.Print("已停止冲级导航，箭头、地图路线与小地图雷达已全部隐藏。")
	end
end

function FocusCompiler.ToggleNav()
	if FocusCompiler.IsNavActive() then
		FocusCompiler.StopNav()
	else
		FocusCompiler.StartNav()
	end
end

function FocusCompiler.SetOverrideWaypoint(wp)
	state.overrideWaypoint = wp
	ns.Fire("NAV_CHANGED")
	ns.Fire("FOCUS_UPDATED", state)
end

function FocusCompiler.ClearOverrideWaypoint()
	if state.overrideWaypoint then
		state.overrideWaypoint = nil
		ns.Fire("NAV_CHANGED")
		ns.Fire("FOCUS_UPDATED", state)
	end
end

function FocusCompiler.NavigateToAuctioneer()
	local C = ns.Compat
	local pMap, px, py = C.GetPlayerMapPosition()
	local ah = ns.Zones.FindNearestAuctioneer(pMap, px, py, C.GetPlayerFaction())
	if not ah then
		ns.Print("未找到附近的拍卖师坐标。")
		return false
	end
	FocusCompiler.SetOverrideWaypoint({
		kind = "ah", mapID = ah.mapID, x = ah.x, y = ah.y,
		title = "前往拍卖行采购材料",
		subtitle = ah.npc .. "（" .. ah.city .. "）",
	})
	ns.Print("已开始导航至：" .. ah.npc .. "（" .. ah.city .. "）")
	return true
end

function FocusCompiler.NavigateToVendor()
	local C = ns.Compat
	local pMap, px, py = C.GetPlayerMapPosition()
	local v = ns.Zones.FindNearestVendor(pMap, px, py, C.GetPlayerFaction())
	if not v then
		ns.Print("未找到附近的材料商人坐标。")
		return false
	end
	FocusCompiler.SetOverrideWaypoint({
		kind = "vendor", mapID = v.mapID, x = v.x, y = v.y,
		title = "前往材料商购买补给",
		subtitle = v.npc .. "（" .. v.city .. "）",
	})
	ns.Print("已开始导航至：" .. v.npc .. "（" .. v.city .. "）")
	return true
end

function FocusCompiler.GetShoppingReport()
	local db = ns.GetDB()
	if db.mats and db.mats.combineProfs and state.combinedMatReport and #state.combinedMatReport.all > 0 then
		return state.combinedMatReport
	end
	if state.matReport then
		return state.matReport
	end
	-- U-01: When viewing a gathering profession, still surface the combined shopping report
	-- for the character's other learned crafting/secondary professions in city cards & AH/Merchant.
	if state.combinedMatReport and #state.combinedMatReport.all > 0 then
		return state.combinedMatReport
	end
	return nil
end

---------------------------------------------------------------------------
-- Helper: Trainer Step & Craftable Count
---------------------------------------------------------------------------

local function makeTrainerStep(profDef, neededCap, tierName, faction, pMap, skill, maxCap)
	local tr = ns.Professions.FindTrainer(profDef.key, neededCap, faction, pMap)
	local journey = tr and ns.JourneyPlanner.Plan(pMap, tr.mapID, tr.x, tr.y, tr.name, faction) or nil
	local wp = (journey and journey.activeWaypoint) or (tr and {
		mapID = tr.mapID, x = tr.x, y = tr.y,
		title = tr.name, subtitle = tr.loc, kind = "train",
	}) or nil

	local subGoals = {}
	if journey then
		for i, leg in ipairs(journey.legs) do
			subGoals[#subGoals + 1] = { text = leg.text, status = (i == 1) and "active" or "todo", rightText = (i == 1) and "当前" or "随后" }
		end
	end
	subGoals[#subGoals + 1] = {
		text = tr and ("找训练师：" .. tr.name .. "（" .. tr.loc .. "）") or "前往对应专业训练师",
		status = "todo",
		rightText = "上限 " .. tostring(neededCap),
	}

	return {
		id = "train_" .. profDef.key .. "_" .. tostring(neededCap),
		kind = "train",
		phaseTag = (maxCap == 0) and "学习专业" or "训练师进阶",
		title = (maxCap == 0) and ("学习" .. profDef.name) or ("进阶" .. tierName .. "（上限 " .. tostring(neededCap) .. "）"),
		summary = tr and (tr.name .. " · " .. tr.loc) or "请前往主城训练师解锁技能上限",
		subGoals = subGoals,
		journey = journey,
		waypoint = wp,
		done = (maxCap >= neededCap),
		primaryAction = {
			label = "地图查看训练师",
			run = function()
				FocusCompiler.ClearOverrideWaypoint()
				FocusCompiler.StartNav(true)
				if tr and tr.mapID and ns.MapOverlay then ns.MapOverlay.OpenZoneMap(tr.mapID) end
			end,
		},
	}
end

-- Character Level Tier Gate step (V3.0: prevents sending a Lv18 player to learn 225 Expert requiring Lv20!)
local function makeLevelGateStep(profDef, nextTier, reqLv, playerLevel)
	return {
		id = "level_gate_" .. profDef.key .. "_" .. tostring(nextTier.cap),
		kind = "level_gate",
		phaseTag = "角色等级门槛",
		title = string.format("需升至 %d 级再进阶%s（上限 %d）", reqLv, nextTier.name, nextTier.cap),
		summary = string.format("当前角色 %d 级，%s 解锁 %d 上限要求 %d 级；已自动暂停下一阶段采购，避免提前占用背包与金币。",
			playerLevel, profDef.name, nextTier.cap, reqLv),
		subGoals = {
			{
				text = string.format("当前角色等级：%d / %d 级（还差 %d 级）", playerLevel, reqLv, max(1, reqLv - playerLevel)),
				status = "warn",
				rightText = "需升级",
			},
			{
				text = string.format("达到 %d 级后自动恢复进阶训练师与后续冲级指引", reqLv),
				status = "todo",
				rightText = "自动解锁",
			},
		},
		done = (playerLevel >= reqLv),
	}
end

-- How many times the player can craft this recipe RIGHT NOW with materials already in bags
local function computeCraftableInBags(recipe)
	if not (recipe and recipe.reagents and #recipe.reagents > 0) then return 0 end
	local maxCrafts = math.huge
	for _, r in ipairs(recipe.reagents) do
		local bagHave = ns.Compat.GetItemCounts(r[1], false)
		local can = floor((bagHave or 0) / max(1, r[2]))
		if can < maxCrafts then maxCrafts = can end
	end
	return (maxCrafts == math.huge) and 0 or maxCrafts
end

---------------------------------------------------------------------------
-- Compile Crafting / Secondary Focus Pipeline (Ready-First: Fixes D-04!)
---------------------------------------------------------------------------

local function compileCrafting(profDef, skill, maxCap, faction, pMap, px, py, db)
	local steps = {}
	local basePlan = ns.LevelingGuides.GetPlan(profDef.key)
	if not basePlan then return steps, nil, nil, nil, nil end

	local playerLevel = (ns.Compat and ns.Compat.GetPlayerLevel and ns.Compat.GetPlayerLevel()) or 60
	local scope = (db.mats and db.mats.scope) or "stage"
	local matTarget = ns.MaterialCalc.GetScopeTarget(skill, maxCap, scope)

	-- V3.0 Character Level Tier Gate: if approaching/at cap and character level is too low for next tier,
	-- cap shopping target at current maxCap so we never ask the player to buy unusable next-tier mats!
	local levelBlockedTier, levelReqNeeded = nil, nil
	if maxCap > 0 and maxCap < 300 and skill >= maxCap - 5 then
		local nt = ns.Professions.GetNextTier(maxCap)
		if nt then
			local reqLv = ns.Professions.GetTierReqLevel(profDef.key, nt.cap)
			if playerLevel < reqLv then
				levelBlockedTier = nt
				levelReqNeeded = reqLv
				matTarget = min(matTarget, maxCap)
			end
		end
	end

	-- V3.0 Dynamic Minimum-Cost DP Optimizer (Bag/Bank 0-cost consumption + live AH/Vendor prices)
	local optResult = ns.CostOptimizer and ns.CostOptimizer.Solve(profDef.key, max(1, skill), matTarget) or nil
	local plan = (optResult and optResult.plan and #optResult.plan > 0) and optResult.plan or basePlan
	local matReport = ns.MaterialCalc.Calculate(profDef.key, skill, matTarget, { planOverride = plan })
	local budget = ns.CostOptimizer and ns.CostOptimizer.AnalyzeBudget(profDef.key, plan, matReport, skill, matTarget) or nil

	-- 1. Learn profession
	if maxCap == 0 then
		steps[#steps + 1] = makeTrainerStep(profDef, 75, "初级（学徒）", faction, pMap, 0, 0)
	end

	-- 2. Rank cap reached or nearly reached (with Character Level Gate check!)
	if maxCap > 0 and maxCap < 300 and skill >= maxCap - 10 then
		local nextTier = ns.Professions.GetNextTier(maxCap)
		if nextTier then
			local reqLv = ns.Professions.GetTierReqLevel(profDef.key, nextTier.cap)
			if playerLevel < reqLv and skill >= maxCap then
				steps[#steps + 1] = makeLevelGateStep(profDef, nextTier, reqLv, playerLevel)
			elseif playerLevel >= reqLv then
				steps[#steps + 1] = makeTrainerStep(profDef, nextTier.cap, nextTier.name, faction, pMap, skill, maxCap)
			end
		end
	end

	-- Determine if the NEXT uncompleted recipe is ALREADY craftable right now with bag materials!
	local firstPendingIdx = nil
	for idx, recipe in ipairs(plan) do
		if not ns.MaterialCalc.IsStepCompleted(recipe, skill, ns.Compat.GetItemCounts) then
			firstPendingIdx = idx
			break
		end
	end
	local nextRecipe = firstPendingIdx and plan[firstPendingIdx] or nil
	local craftableNow = (nextRecipe and maxCap > 0 and skill < maxCap) and computeCraftableInBags(nextRecipe) or 0
	local nextRecipeKnown = nextRecipe and ns.Compat.IsRecipeKnown(nextRecipe.spellID) or false
	local readyToCraftNow = (craftableNow >= 1) and (nextRecipeKnown or maxCap > 0)

	-- Helper to create Vendor & AH purchase steps
	local function appendPurchaseSteps()
		if #matReport.missingVendor > 0 then
			local v = ns.Zones.FindNearestVendor(pMap, px, py, faction)
			local journey = v and ns.JourneyPlanner.Plan(pMap, v.mapID, v.x, v.y, v.npc, faction) or nil
			local subGoals = {}
			for i = 1, min(4, #matReport.missingVendor) do
				local it = matReport.missingVendor[i]
				subGoals[#subGoals + 1] = {
					text = it.name, status = "todo",
					rightText = string.format("缺 %d (%d/%d)", it.missing, it.haveTotal, it.needed),
				}
			end
			if #matReport.missingVendor > 4 then
				subGoals[#subGoals + 1] = { text = string.format("其余 %d 种（打开材料总览查看）", #matReport.missingVendor - 4), status = "todo", rightText = "商人" }
			end
			steps[#steps + 1] = {
				id = "buy_vendor_" .. profDef.key .. "_" .. tostring(matTarget),
				kind = "vendor",
				phaseTag = "采购准备 · 材料商",
				title = string.format("向商人买齐 %d 种材料（冲至 %d）", #matReport.missingVendor, matTarget),
				summary = "材料商直接低价出售，与商人对话时点上方「一键买齐材料」即可。",
				subGoals = subGoals,
				journey = journey,
				waypoint = (journey and journey.activeWaypoint) or (v and {
					mapID = v.mapID, x = v.x, y = v.y, title = v.npc, subtitle = v.city, kind = "vendor",
				}) or nil,
				done = false,
				primaryAction = {
					label = "带我去材料商",
					run = function()
						FocusCompiler.NavigateToVendor()
						if v and v.mapID and ns.MapOverlay then ns.MapOverlay.OpenZoneMap(v.mapID) end
					end,
				},
				secondaryAction = {
					label = "材料总览",
					run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("mats") end end,
				},
			}
		end

		if #matReport.missingAH > 0 then
			local ah = ns.Zones.FindNearestAuctioneer(pMap, px, py, faction)
			local journey = ah and ns.JourneyPlanner.Plan(pMap, ah.mapID, ah.x, ah.y, ah.npc, faction) or nil
			local subGoals = {}
			for i = 1, min(4, #matReport.missingAH) do
				local it = matReport.missingAH[i]
				subGoals[#subGoals + 1] = {
					text = it.name,
					status = (it.haveTotal > 0) and "active" or "todo",
					rightText = string.format("缺 %d (%d/%d)", it.missing, it.haveTotal, it.needed),
				}
			end
			if #matReport.missingAH > 4 then
				subGoals[#subGoals + 1] = { text = string.format("另有 %d 种（点底部材料总览展开）", #matReport.missingAH - 4), status = "todo", rightText = "拍卖行" }
			end
			if budget and budget.status == "short" then
				subGoals[#subGoals + 1] = {
					text = string.format("金币不足：持有 %s / 需 %s（可先冲至 %d 点）",
						ns.Compat.FormatMoney(budget.walletCopper), ns.Compat.FormatMoney(budget.totalRequiredCopper), budget.affordableSkill),
					status = "warn",
					rightText = "预算预警",
				}
			end
			local costStr
			if budget and budget.status == "short" then
				costStr = string.format("当前钱包 %s 不足本阶段预估 %s，建议优先消耗背包存货或切采集自产。",
					ns.Compat.FormatMoney(budget.walletCopper), ns.Compat.FormatMoney(budget.totalRequiredCopper))
			elseif matReport.missingEstCopper and matReport.missingEstCopper > 0 then
				local saveNote = (optResult and optResult.savedCopper and optResult.savedCopper > 0)
					and (" · 智能省金已省 " .. ns.Compat.FormatMoney(optResult.savedCopper)) or ""
				costStr = "预估花费 " .. ns.Compat.FormatMoney(matReport.missingEstCopper) .. saveNote
			else
				costStr = "打开拍卖行后点「扫描本专业物价」解锁最省金路线，或直接连买。"
			end
			local secLabel = "完整材料表"
			local secRun = function() if ns.DrawerPanel then ns.DrawerPanel.Open("mats") end end
			if budget and budget.status == "short" and budget.linkedGather and state.learnedProfs and state.learnedProfs[budget.linkedGather] then
				local gDef = ns.Professions.Get(budget.linkedGather)
				if gDef then
					secLabel = "改去" .. gDef.name .. "自采"
					secRun = function() FocusCompiler.SetActiveProfession(budget.linkedGather) end
				end
			end
			steps[#steps + 1] = {
				id = "buy_ah_" .. profDef.key .. "_" .. tostring(matTarget),
				kind = "ah",
				phaseTag = (budget and budget.status == "short") and "预算预警 · 拍卖行" or "采购准备 · 拍卖行",
				title = string.format("拍卖行采购 %d 种材料（冲至 %d）", #matReport.missingAH, matTarget),
				summary = costStr,
				subGoals = subGoals,
				journey = journey,
				waypoint = (journey and journey.activeWaypoint) or (ah and {
					mapID = ah.mapID, x = ah.x, y = ah.y, title = ah.npc, subtitle = ah.city, kind = "ah",
				}) or nil,
				done = false,
				primaryAction = {
					label = ns.AuctionHelper.IsAHOpen() and "搜索下一缺口" or "带我去拍卖师",
					run = function()
						if ns.AuctionHelper.IsAHOpen() then
							ns.AuctionHelper.SearchNextMissing(matReport.missingAH)
						else
							FocusCompiler.NavigateToAuctioneer()
							if ah and ah.mapID and ns.MapOverlay then ns.MapOverlay.OpenZoneMap(ah.mapID) end
						end
					end,
				},
				secondaryAction = {
					label = secLabel,
					run = secRun,
				},
			}
		end
	end

	-- Helper to build a single recipe crafting step
	local function makeCraftStep(idx, recipe)
		local done = ns.MaterialCalc.IsStepCompleted(recipe, skill, ns.Compat.GetItemCounts)
		local detailInfo = matReport.stepDetails[idx]
		local crafts = detailInfo and detailInfo.crafts or ns.MaterialCalc.EstimateStepCrafts(recipe, skill, recipe.to, nil, ns.Compat.GetItemCounts)
		local isTool = recipe.toolItem ~= nil
		local known = ns.Compat.IsRecipeKnown(recipe.spellID)
		local canNow = computeCraftableInBags(recipe)
		local tr = (not known and maxCap > 0) and ns.Professions.FindTrainer(profDef.key, max(75, maxCap), faction, pMap) or nil

		local subGoals = {}
		if not known and maxCap > 0 then
			subGoals[#subGoals + 1] = {
				text = "先向训练师/商人学习配方：" .. recipe.name,
				status = "warn", rightText = "未学会",
			}
		end
		for _, r in ipairs(recipe.reagents or {}) do
			local m = ns.LevelingGuides.GetItemMeta(r[1])
			local nm = ns.Compat.GetItemName(r[1], m and m.name or ("#" .. r[1]))
			local bagHave, totalHave = ns.Compat.GetItemCounts(r[1], db.mats.includeBank)
			local need = crafts * r[2]
			local status = (bagHave >= need) and "done" or ((totalHave >= need) and "active" or "todo")
			subGoals[#subGoals + 1] = {
				text = nm,
				status = status,
				rightText = (totalHave > bagHave)
					and string.format("包%d/总%d/%d", bagHave, totalHave, need)
					or string.format("%d/%d", bagHave, need),
			}
		end

		local summaryText
		if canNow >= 1 then
			summaryText = isTool
				and string.format("背包材料已齐，立即制作必备工具【%s】，留存背包用于后续附魔。", recipe.name)
				or string.format("背包材料充足，当前可立即制作 %d 次！点击下方按钮自动定位配方并填好数量。", min(crafts, canNow))
		else
			summaryText = recipe.tip or ("打开" .. profDef.name .. "界面连续制作，技能达到 " .. recipe.to .. " 自动进入下一步。")
		end

		local hasMoreMatsToBuy = (#matReport.missingAH > 0 or #matReport.missingVendor > 0)

		return {
			id = string.format("craft_%s_%d_%d", profDef.key, idx, recipe.spellID),
			kind = "craft",
			profKey = profDef.key,
			spellID = recipe.spellID,
			recipeName = recipe.name,
			from = recipe.from,
			to = recipe.to,
			crafts = crafts,
			craftableNow = canNow,
			known = known,
			phaseTag = isTool and "必备工具制作"
				or (recipe.usesInventory and "存货优先 · 0金消化背包"
					or ((canNow >= 1)
						and string.format("立即制作 · 背包可做 %d 次", min(crafts, canNow))
						or string.format("制作冲级 · %d 至 %d", max(skill, recipe.from), recipe.to))),
			title = isTool and string.format("制作必备工具【%s】", recipe.name)
				or string.format("制作【%s】（%d 至 %d）", recipe.name, max(skill, recipe.from), recipe.to),
			summary = summaryText,
			subGoals = subGoals,
			waypoint = (not known and tr) and {
				mapID = tr.mapID, x = tr.x, y = tr.y,
				title = "学习配方：" .. recipe.name, subtitle = tr.name .. " · " .. tr.loc, kind = "train",
			} or nil,
			done = done,
			primaryAction = {
				label = (known or not tr) and "打开专业并定位配方" or "定位训练师学配方",
				run = function()
					if known or not tr then
						ns.Compat.OpenProfession(profDef.key)
						ns.After(0.18, function() ns.Compat.SelectRecipe(recipe.spellID, min(crafts, max(1, canNow))) end)
					else
						FocusCompiler.StartNav(true)
						if ns.MapOverlay then ns.MapOverlay.OpenZoneMap(tr.mapID) end
					end
				end,
			},
			secondaryAction = {
				label = hasMoreMatsToBuy and "补齐其余材料" or "查看材料总览",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("mats") end end,
			},
		}
	end

	-- D-04 READY-FIRST ORDERING:
	-- If current pending recipe is ALREADY craftable in bags, show it FIRST so player is never blocked!
	-- Otherwise, put purchase steps before crafting steps.
	if not readyToCraftNow then
		appendPurchaseSteps()
	end

	local insertedAfterReady = false
	for idx, recipe in ipairs(plan) do
		steps[#steps + 1] = makeCraftStep(idx, recipe)
		if readyToCraftNow and not insertedAfterReady and idx == firstPendingIdx then
			insertedAfterReady = true
			appendPurchaseSteps()
		end
	end

	if levelBlockedTier and levelReqNeeded and skill < maxCap then
		steps[#steps + 1] = makeLevelGateStep(profDef, levelBlockedTier, levelReqNeeded, playerLevel)
	end

	if skill >= 300 then
		steps[#steps + 1] = {
			id = "done_" .. profDef.key,
			kind = "complete",
			phaseTag = "圆满毕业",
			title = profDef.name .. " 已满级 300/300",
			summary = "点击顶部其他专业胶囊，或点 + 号规划新专业。",
			subGoals = {},
			done = true,
		}
	end

	return steps, matReport, optResult, budget, plan
end

---------------------------------------------------------------------------
-- Compile Stationary Fishing Pipeline (Fixes D-05!)
---------------------------------------------------------------------------

local function compileStationaryFishing(profDef, skill, maxCap, faction, pMap)
	local steps = {}
	local _, charDB = ns.GetDB()
	local C = ns.Compat

	local playerLevel = C.GetPlayerLevel()
	if maxCap == 0 then
		steps[#steps + 1] = makeTrainerStep(profDef, 75, "初级（学徒）", faction, pMap, 0, 0)
	elseif maxCap < 300 and skill >= maxCap - 10 then
		local nextTier = ns.Professions.GetNextTier(maxCap)
		if nextTier then
			local reqLv = ns.Professions.GetTierReqLevel(profDef.key, nextTier.cap)
			if playerLevel < reqLv and skill >= maxCap then
				steps[#steps + 1] = makeLevelGateStep(profDef, nextTier, reqLv, playerLevel)
			elseif playerLevel >= reqLv then
				steps[#steps + 1] = makeTrainerStep(profDef, nextTier.cap, nextTier.name, faction, pMap, skill, maxCap)
			end
		end
	end

	local route = ns.RoutePlanner.EnsureBuilt("fishing", max(1, skill), charDB.activeGatherZone)
	local zName = route.mapID and C.GetMapName(route.mapID) or "安全水域"
	local spot = route.nodes and route.nodes[1]
	local bracket = ns.GatherZones.GetBracket("fishing", max(1, skill))
	local targetSkill = bracket and bracket.to or 300

	-- Travel leg if not yet in chosen fishing zone
	if route.mapID and pMap and pMap ~= route.mapID and spot then
		local journey = ns.JourneyPlanner.Plan(pMap, route.mapID, spot.x, spot.y, spot.name or (zName .. " 钓点"), faction)
		local subGoals = {}
		if journey then
			for i, leg in ipairs(journey.legs) do
				subGoals[#subGoals + 1] = { text = leg.text, status = (i == 1) and "active" or "todo", rightText = (i == 1) and "当前" or "随后" }
			end
		end
		subGoals[#subGoals + 1] = { text = "到达水域后原地连钓，无需绕图跑动", status = "todo", rightText = "定点模式" }
		steps[#steps + 1] = {
			id = "travel_fish_" .. tostring(route.mapID),
			kind = "travel",
			phaseTag = string.format("前往钓点 · %d 至 %d", max(1, skill), targetSkill),
			title = "前往【" .. zName .. "】安全水域钓鱼",
			summary = route.zoneNote ~= "" and route.zoneNote or "抵达水域后即可原地连续抛竿升级。",
			subGoals = subGoals,
			journey = journey,
			waypoint = journey and journey.activeWaypoint or nil,
			done = (skill >= 300),
			primaryAction = {
				label = "打开地图看钓点",
				run = function()
					FocusCompiler.StartNav(true)
					if ns.MapOverlay then ns.MapOverlay.OpenZoneMap(route.mapID) end
				end,
			},
			secondaryAction = {
				label = "换水域/鱼群巡逻",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end end,
			},
		}
	end

	-- Stationary fishing step (no forced canal loop!)
	if route.mapID and spot then
		local poleEquipped = C.HasFishingPoleEquipped()
		local subGoals = {
			{
				text = "装备鱼竿" .. ((skill >= 75) and "并挂鱼饵（+50/+75 防跑鱼）" or "（主城钓鱼商可买基础鱼竿）"),
				status = (poleEquipped == true) and "done" or "warn",
				rightText = (poleEquipped == true) and "已装备" or "请检查",
			},
			{
				text = string.format("推荐钓位：%s (%.1f, %.1f)", spot.name or zName, spot.x, spot.y),
				status = "active",
				rightText = "定点连钓",
			},
			{
				text = string.format("当前钓鱼进度（目标 %d 点）", targetSkill),
				status = (skill >= targetSkill) and "done" or "todo",
				rightText = string.format("%d / %d", skill, targetSkill),
			},
		}
		if skill >= 120 and maxCap <= 150 then
			subGoals[#subGoals + 1] = { text = "125 点后去藏宝海湾找老人海明威买《中级钓鱼教材》", status = "warn", rightText = "解锁 225" }
		elseif skill >= 215 and maxCap <= 225 then
			subGoals[#subGoals + 1] = { text = "225 点后去尘泥沼泽找纳特·帕格接大师级钓鱼任务", status = "warn", rightText = "解锁 300" }
		end

		steps[#steps + 1] = {
			id = "fish_spot_" .. tostring(route.mapID) .. "_" .. tostring(targetSkill),
			kind = "fishing_spot",
			profKey = "fishing",
			mapID = route.mapID,
			phaseTag = string.format("原地定点钓鱼 · %s", zName),
			title = string.format("在【%s】原地连钓至 %d 点", spot.name or zName, targetSkill),
			summary = "钓鱼无需绕圈跑点：站在水边装备鱼竿连续抛竿即可；如需沿海岸找鱼群，可在「选区路线」切换鱼群巡逻模式。",
			subGoals = subGoals,
			waypoint = {
				mapID = route.mapID, x = spot.x, y = spot.y,
				title = spot.name or (zName .. " 钓位"),
				subtitle = string.format("%s (%.1f, %.1f) · 定点连钓", zName, spot.x, spot.y),
				isGather = false,
			},
			done = (skill >= 300),
			primaryAction = {
				label = "打开地图看钓位",
				run = function()
					FocusCompiler.StartNav(true)
					if ns.MapOverlay then ns.MapOverlay.OpenZoneMap(route.mapID) end
				end,
			},
			secondaryAction = {
				label = "换水域/鱼群模式",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end end,
			},
		}
	end

	-- Upcoming brackets
	local allBrackets = ns.GatherZones.Brackets.fishing or {}
	for _, b in ipairs(allBrackets) do
		if b.from >= targetSkill then
			local rec = ns.GatherZones.GetRecommendedZones("fishing", b.from, faction)
			local nz = rec[1] and C.GetMapName(rec[1].mapID) or "后续水域"
			steps[#steps + 1] = {
				id = "fish_future_" .. tostring(b.from),
				kind = "gather_preview",
				phaseTag = string.format("后续阶段 %d-%d", b.from, b.to),
				title = string.format("%d 点起转战【%s】", b.from, nz),
				summary = b.targetNodes,
				subGoals = {},
				done = (skill >= b.to),
			}
		end
	end

	-- R-01: Maxed 300/300 completion milestone for Fishing
	if skill >= 300 then
		steps[#steps + 1] = {
			id = "done_fishing",
			kind = "complete",
			phaseTag = "圆满毕业",
			title = profDef.name .. " 已满级 300/300",
			summary = "钓鱼已达成满级！可切换其他专业，或点下方按钮选择高级水域继续钓鱼赚金。",
			subGoals = {},
			done = true,
			primaryAction = {
				label = "选择高级水域钓鱼",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end end,
			},
		}
	end

	return steps, nil
end

---------------------------------------------------------------------------
-- Compile Gathering Loop Pipeline (Mining / Herbalism / Skinning / Patrol Fishing)
---------------------------------------------------------------------------

local function compileGathering(profDef, skill, maxCap, faction, pMap, db)
	if profDef.key == "fishing" and not (db.nav and db.nav.fishingPatrolMode) then
		return compileStationaryFishing(profDef, skill, maxCap, faction, pMap)
	end

	local steps = {}
	local _, charDB = ns.GetDB()
	local C = ns.Compat

	local playerLevel = C.GetPlayerLevel()
	if maxCap == 0 then
		steps[#steps + 1] = makeTrainerStep(profDef, 75, "初级（学徒）", faction, pMap, 0, 0)
	elseif maxCap < 300 and skill >= maxCap - 10 then
		local nextTier = ns.Professions.GetNextTier(maxCap)
		if nextTier then
			local reqLv = ns.Professions.GetTierReqLevel(profDef.key, nextTier.cap)
			if playerLevel < reqLv and skill >= maxCap then
				steps[#steps + 1] = makeLevelGateStep(profDef, nextTier, reqLv, playerLevel)
			elseif playerLevel >= reqLv then
				steps[#steps + 1] = makeTrainerStep(profDef, nextTier.cap, nextTier.name, faction, pMap, skill, maxCap)
			end
		end
	end

	local route = ns.RoutePlanner.EnsureBuilt(profDef.key, max(1, skill), charDB.activeGatherZone)
	local zName = route.mapID and C.GetMapName(route.mapID) or "推荐采集区"
	local curNode = ns.RoutePlanner.GetCurrentNode()
	local bracket = ns.GatherZones.GetBracket(profDef.key, max(1, skill))
	local targetSkill = bracket and bracket.to or 300

	if maxCap > 0 and (profDef.key == "herbalism" or profDef.key == "mining") then
		local trackOn, _, trackKnown = C.GetGatherTrackingState(profDef.key, true)
		if trackKnown and not trackOn then
			local trackName = (profDef.key == "herbalism") and "寻找草药" or "寻找矿物"
			steps[#steps + 1] = {
				id = "track_" .. profDef.key,
				kind = "tracking",
				phaseTag = "出发前检查",
				title = "先开启【" .. trackName .. "】追踪",
				summary = "开启后小地图才会显示刷新中的真实点位，配合匠途闭环雷达效率翻倍。",
				subGoals = { { text = "小地图追踪：" .. trackName, status = "warn", rightText = "未开启" } },
				done = (skill >= 300),
				primaryAction = {
					label = "一键开启" .. trackName,
					run = function()
						if not C.EnableGatherTracking(profDef.key) then
							ns.Print("请在小地图放大镜菜单中勾选【" .. trackName .. "】。")
						end
					end,
				},
			}
		end
	end

	if route.mapID and pMap and pMap ~= route.mapID then
		local journey = ns.JourneyPlanner.Plan(
			pMap, route.mapID,
			curNode and curNode.x or 50, curNode and curNode.y or 50,
			zName .. " 采集起点", faction
		)
		local subGoals = {}
		if journey then
			for i, leg in ipairs(journey.legs) do
				subGoals[#subGoals + 1] = { text = leg.text, status = (i == 1) and "active" or "todo", rightText = (i == 1) and "当前" or "随后" }
			end
		end
		if route.targetNodesDesc ~= "" then
			subGoals[#subGoals + 1] = { text = "目标资源：" .. route.targetNodesDesc, status = "todo", rightText = string.format("至 %d 点", targetSkill) }
		end

		local zMeta = route.selectedZoneMeta
		local safetyWarn = (zMeta and zMeta.safetyKind == "danger")
			and "提示：该图怪物等级高于你当前等级，建议点右侧「换个采集区」改选安全区。"
			or (route.zoneNote ~= "" and route.zoneNote or "进入该地图后自动切入小地图雷达与方向箭头闭环领航。")

		steps[#steps + 1] = {
			id = "travel_gather_" .. profDef.key .. "_" .. tostring(route.mapID),
			kind = "travel",
			phaseTag = string.format("前往采集区 · %d 至 %d", max(1, skill), targetSkill),
			title = "前往【" .. zName .. "】开始采集环线",
			summary = safetyWarn,
			subGoals = subGoals,
			journey = journey,
			waypoint = journey and journey.activeWaypoint or nil,
			done = (skill >= 300),
			primaryAction = {
				label = "打开地图看采集闭环",
				run = function()
					FocusCompiler.StartNav(true)
					if ns.MapOverlay then ns.MapOverlay.OpenZoneMap(route.mapID) end
				end,
			},
			secondaryAction = {
				label = "换个采集区",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end end,
			},
		}
	end

	if route.mapID and curNode then
		local visited = ns.RoutePlanner.GetVisitedCount()
		local totalN = #route.nodes
		local nextIdx = (route.currentIdx % max(1, totalN)) + 1
		local nextNode = route.nodes[nextIdx]

		local subGoals = {
			{ text = string.format("当前目标：%s (%.1f, %.1f)", curNode.name, curNode.x, curNode.y), status = "active", rightText = string.format("#%d/%d", route.currentIdx, totalN) },
		}
		if nextNode and nextNode ~= curNode then
			subGoals[#subGoals + 1] = { text = string.format("下一节点：%s (%.1f, %.1f)", nextNode.name, nextNode.x, nextNode.y), status = "todo", rightText = string.format("#%d", nextIdx) }
		end
		subGoals[#subGoals + 1] = {
			text = string.format("本轮环线进度（%s）", zName),
			status = (visited > 0) and "done" or "todo",
			rightText = string.format("已巡 %d/%d", visited, totalN),
		}

		steps[#steps + 1] = {
			id = "gather_loop_" .. profDef.key .. "_" .. tostring(route.mapID),
			kind = "gather",
			profKey = profDef.key,
			mapID = route.mapID,
			phaseTag = string.format("闭环采集中 · %s", zName),
			title = string.format("采集【%s】（第 %d/%d 点）", curNode.name, route.currentIdx, totalN),
			summary = "跟着方向箭头与小地图雷达点逐点巡航；靠近或采集后自动切到下一节点。",
			subGoals = subGoals,
			waypoint = {
				mapID = route.mapID, x = curNode.x, y = curNode.y,
				title = string.format("[%d/%d] %s", route.currentIdx, totalN, curNode.name),
				subtitle = string.format("%s (%.1f, %.1f)", zName, curNode.x, curNode.y),
				isGather = true,
			},
			done = (skill >= 300),
			primaryAction = {
				label = "打开地图看闭环",
				run = function()
					FocusCompiler.StartNav(true)
					if ns.MapOverlay then ns.MapOverlay.OpenZoneMap(route.mapID) end
				end,
			},
			secondaryAction = {
				label = "换采集区/重算",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end end,
			},
		}
	end

	local allBrackets = ns.GatherZones.Brackets[profDef.key] or {}
	for _, b in ipairs(allBrackets) do
		if b.from >= targetSkill then
			local rec = ns.GatherZones.GetRecommendedZones(profDef.key, b.from, faction)
			local nextZoneName = rec[1] and C.GetMapName(rec[1].mapID) or "后续区域"
			steps[#steps + 1] = {
				id = string.format("gather_future_%s_%d", profDef.key, b.from),
				kind = "gather_preview",
				phaseTag = string.format("后续阶段 %d-%d", b.from, b.to),
				title = string.format("%d 点起转战【%s】", b.from, nextZoneName),
				summary = b.targetNodes,
				subGoals = {},
				done = (skill >= b.to),
			}
		end
	end

	-- R-01: Maxed 300/300 completion milestone for Gathering
	if skill >= 300 then
		steps[#steps + 1] = {
			id = "done_" .. profDef.key,
			kind = "complete",
			phaseTag = "圆满毕业",
			title = profDef.name .. " 已满级 300/300",
			summary = "采集已满级！可切换其他专业继续冲级，或点下方按钮选区继续自由采集刷金。",
			subGoals = {},
			done = true,
			primaryAction = {
				label = "继续自由采集刷金",
				run = function() if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end end,
			},
		}
	end

	return steps, nil
end

---------------------------------------------------------------------------
-- Master Rebuild
---------------------------------------------------------------------------

local isRebuilding = false
function FocusCompiler.Rebuild(reason)
	if isRebuilding then return state end
	isRebuilding = true

	local db = ns.GetDB()
	local C = ns.Compat
	local learned = C.GetPlayerProfessions()
	state.learnedProfs = learned

	local activeKey = pickDefaultProfession(learned)
	state.activeProf = activeKey
	local profDef = ns.Professions.Get(activeKey)
	state.profDef = profDef

	local info = learned[activeKey]
	state.isLearned = info ~= nil
	local prevSkill = state.skill
	state.skill = info and info.rank or 0
	state.maxCap = info and info.maxRank or 0

	-- Auto-return from manual browse if player actually gained a skill point!
	if reason == "SKILL_LINES_CHANGED" and state.skill ~= prevSkill then
		state.viewStepIdx = nil
	end

	local faction = C.GetPlayerFaction()
	local pMap, px, py = C.GetPlayerMapPosition()

	local steps, matReport, optResult, budget, activePlan
	if profDef.category == "gathering" then
		steps, matReport = compileGathering(profDef, state.skill, state.maxCap, faction, pMap, db)
	else
		steps, matReport, optResult, budget, activePlan = compileCrafting(profDef, state.skill, state.maxCap, faction, pMap, px, py, db)
	end

	local scope = (db.mats and db.mats.scope) or "stage"
	state.combinedMatReport = ns.MaterialCalc.CalculateCombined(learned, scope)
	state.matReport = matReport
	state.optResult = optResult
	state.budget = budget
	state.activePlan = activePlan

	local liveIdx = #steps
	for i, s in ipairs(steps) do
		s.skipped = isSkipped(activeKey, s.id)
		if not s.done and not s.skipped then
			liveIdx = i
			break
		end
	end

	state.allSteps = steps
	state.steps = steps
	state.liveStepIdx = liveIdx
	applyViewSelection()

	isRebuilding = false
	ns.Debug("FocusCompiler rebuilt (" .. tostring(reason) .. "): " .. activeKey .. " " .. state.skill .. "/" .. state.maxCap)
	ns.Fire("FOCUS_UPDATED", state)
	ns.Fire("STEPS_UPDATED", state)
	ns.Fire("NAV_CHANGED")
	return state
end

function FocusCompiler.GetActiveWaypoint()
	if state.overrideWaypoint then return state.overrideWaypoint end
	local _, charDB = ns.GetDB()
	if not (charDB and charDB.navActive) then return nil end
	if state.focus and state.focus.waypoint then return state.focus.waypoint end
	return nil
end

function FocusCompiler.GetState() return state end

local dirtyQueued = false
local function scheduleRebuild(reason)
	if dirtyQueued then return end
	dirtyQueued = true
	ns.After(0.22, function()
		dirtyQueued = false
		FocusCompiler.Rebuild(reason)
	end)
end

ns.On("STATE_DIRTY", scheduleRebuild)
ns.On("GATHER_ROUTE_UPDATED", function()
	if state.profDef and state.profDef.category == "gathering" then
		scheduleRebuild("gather_route")
	end
end)

local WATCH_EVENTS = {
	"SKILL_LINES_CHANGED",
	"BAG_UPDATE_DELAYED",
	"ZONE_CHANGED_NEW_AREA",
	"MINIMAP_UPDATE_TRACKING",
	"PLAYER_ALIVE",
	"PLAYER_UNGHOST",
	"PLAYER_LEVEL_UP",
	"PLAYER_MONEY",
	"PLAYER_EQUIPMENT_CHANGED",
	"LEARNED_SPELL_IN_TAB",
	"NEW_RECIPE_LEARNED",
	"TRADE_SKILL_SHOW",
	"TRADE_SKILL_LIST_UPDATE",
	"TRADE_SKILL_DATA_SOURCE_CHANGED",
	"BANKFRAME_OPENED",
	"PLAYERBANKSLOTS_CHANGED",
}

for _, ev in ipairs(WATCH_EVENTS) do
	ns.RegisterEvent(ev, function(event)
		if event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
			ns.Compat.SnapshotBank()
		end
		scheduleRebuild(event)
	end)
end

-- C-01: Refresh item names/icons automatically once uncached items arrive from server on cold login
local itemInfoQueued = false
ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, _, success)
	if not success or itemInfoQueued then return end
	itemInfoQueued = true
	ns.After(0.45, function()
		itemInfoQueued = false
		scheduleRebuild("GET_ITEM_INFO_RECEIVED")
	end)
end)
