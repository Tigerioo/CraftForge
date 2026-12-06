-- CraftForge V2 Automated Verification & Unit Test Suite (LuaJIT / Lua 5.1)
-- Covers all 12 professions, ZoneScorer, JourneyPlanner, FocusCompiler, MaterialCalc (single & combined),
-- RoutePlanner (TSP 2-opt, underwater filtering, cooldown), Arrow math, Minimap projection, AH & Trainer helpers.

local ADDON_ROOT = "/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/"

local passed, failed = 0, 0
local function assertEq(actual, expected, msg)
	if actual == expected then
		passed = passed + 1
	else
		failed = failed + 1
		io.stderr:write(string.format("[FAIL] %s: expected=%s, got=%s\n", tostring(msg), tostring(expected), tostring(actual)))
	end
end

local function assertTrue(cond, msg)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		io.stderr:write(string.format("[FAIL] %s\n", tostring(msg)))
	end
end

local function assertNear(actual, expected, eps, msg)
	if type(actual) == "number" and math.abs(actual - expected) <= (eps or 1e-4) then
		passed = passed + 1
	else
		failed = failed + 1
		io.stderr:write(string.format("[FAIL] %s: expected~=%s, got=%s\n", tostring(msg), tostring(expected), tostring(actual)))
	end
end

---------------------------------------------------------------------------
-- Mock WoW Forever 1.60.1 Environment
---------------------------------------------------------------------------

local mockState = {
	guid = "Player-4372-00012345",
	name = "陌上猛虎",
	faction = "Alliance",
	level = 18,
	mapID = 1453, -- Stormwind City
	px = 45.0,
	py = 52.0,
	profs = {
		{ name = "炼金术", icon = 136240, rank = 66, maxRank = 75,  skillID = 171 },
		{ name = "草药学", icon = 136246, rank = 87, maxRank = 150, skillID = 182 },
		{ name = "采矿",   icon = 136248, rank = 140, maxRank = 225, skillID = 186 },
		{ name = "烹饪",   icon = 133971, rank = 20, maxRank = 75,  skillID = 185 },
	},
	trackingActive = { [2383] = false, [2580] = true }, -- Find Herbs OFF, Find Minerals ON
	bags = { [2447] = 10, [118] = 20, [2450] = 15, [3371] = 30 },
	bank = { [2450] = 25 },
	knownRecipes = { [2330] = true, [2337] = true },
	now = 1700000000,
	merchantItems = {
		{ itemID = 3371, name = "空瓶", price = 50, stackCount = 5, maxStack = 20 },
		{ itemID = 3372, name = "铅瓶", price = 200, stackCount = 5, maxStack = 20 },
	},
	boughtMerchant = {},
	trainerServices = {
		{ name = "中级炼金术（技工）", subText = "", status = "available", cost = 500 },
		{ name = "初级法力药水", subText = "", status = "available", cost = 200 },
		{ name = "无用过渡药水", subText = "", status = "available", cost = 9999 },
	},
	equippedMainHand = "|cffffffff|Hitem:6256::::::::18:::::::|h[鱼竿]|h|r",
	selectedRecipeInfo = nil,
	filledCraftCount = nil,
}

_G.UnitGUID = function() return mockState.guid end
_G.UnitName = function() return mockState.name end
_G.UnitFactionGroup = function() return mockState.faction end
_G.UnitLevel = function() return mockState.level end
_G.GetServerTime = function() return mockState.now end
_G.GetTime = function() return mockState.now - 1700000000 end
_G.InCombatLockdown = function() return mockState.inCombat == true end
_G.UnitAffectingCombat = function() return mockState.inCombat == true end
_G.IsInInstance = function() return mockState.inInstance == true end
_G.IsIndoors = function() return false end
_G.GetPlayerFacing = function() return 0 end
_G.GetMoney = function() return 500000 end
_G.GetProfessions = function()
	local idx = {}
	for i = 1, #mockState.profs do idx[i] = i end
	return unpack(idx)
end
_G.GetProfessionInfo = function(i)
	local p = mockState.profs[i]
	if not p then return nil end
	return p.name, p.icon, p.rank, p.maxRank, 0, 0, p.skillID, 0
end
_G.C_Minimap = {
	GetNumTrackingTypes = function() return 2 end,
	GetTrackingInfo = function(i)
		if i == 1 then return { spellID = 2383, active = mockState.trackingActive[2383] } end
		if i == 2 then return { spellID = 2580, active = mockState.trackingActive[2580] } end
	end,
	SetTracking = function(i, val)
		if i == 1 then mockState.trackingActive[2383] = val end
		if i == 2 then mockState.trackingActive[2580] = val end
	end,
}
_G.C_Item = {
	GetItemCount = function(itemID, includeBank)
		local b = mockState.bags[itemID] or 0
		if includeBank then return b + (mockState.bank[itemID] or 0) end
		return b
	end,
	GetItemIconByID = function() return 134400 end,
}
_G.C_Map = {
	GetBestMapForUnit = function() return mockState.mapID end,
	GetPlayerMapPosition = function() return { x = mockState.px / 100, y = mockState.py / 100 } end,
	GetWorldPosFromMapPos = function(mapID, vec)
		local cont = (mapID == 1454 or mapID == 1411 or mapID == 1413 or mapID == 1439) and 1 or 0
		return cont, { x = (1 - vec.y) * 2000, y = (1 - vec.x) * 3000 }
	end,
	GetMapPosFromWorldPos = function(_, vec, mapID)
		return mapID, { x = 1 - vec.y / 3000, y = 1 - vec.x / 2000 }
	end,
}
_G.C_TradeSkillUI = {
	GetRecipeInfo = function(spellID)
		return { recipeID = spellID, learned = mockState.knownRecipes[spellID] == true }
	end,
}
_G.GetInventoryItemLink = function(_, slot)
	if slot == 16 then return mockState.equippedMainHand end
	return nil
end
_G.ProfessionsFrame = {
	IsShown = function() return true end,
	CraftingPage = {
		IsShown = function() return true end,
		SelectRecipe = function(_, info) mockState.selectedRecipeInfo = info end,
		CreateMultipleInputBox = {
			GetMaxValue = function() return 15 end,
			SetValue = function(_, v) mockState.filledCraftCount = v end,
		},
	},
}
_G.GetMerchantNumItems = function() return #mockState.merchantItems end
_G.GetMerchantItemID = function(i) return mockState.merchantItems[i] and mockState.merchantItems[i].itemID end
_G.C_MerchantFrame = { GetItemInfo = function(i) return mockState.merchantItems[i] end }
_G.GetMerchantItemMaxStack = function(i) return mockState.merchantItems[i] and mockState.merchantItems[i].maxStack or 20 end
_G.BuyMerchantItem = function(i, qty) table.insert(mockState.boughtMerchant, { index = i, qty = qty }) end
_G.GetNumTrainerServices = function() return #mockState.trainerServices end
_G.GetTrainerServiceInfo = function(i)
	local s = mockState.trainerServices[i]
	if not s then return nil end
	return s.name, s.subText, s.status
end
_G.GetTrainerServiceCost = function(i) return mockState.trainerServices[i] and mockState.trainerServices[i].cost or 0 end

-- Load all core + data + engine + nav math modules
local ns = {}
local modules = {
	"Core/Init.lua",
	"Core/Compat.lua",
	"Core/Theme.lua",
	"Data/Zones.lua",
	"Data/Professions.lua",
	"Data/CandidateRecipes.lua",
	"Data/LevelingGuides.lua",
	"Data/GatherZones.lua",
	"Data/GatherNodes.lua",
	"Engine/ZoneScorer.lua",
	"Engine/JourneyPlanner.lua",
	"Engine/PriceEngine.lua",
	"Engine/CostOptimizer.lua",
	"Engine/MaterialCalc.lua",
	"Engine/RoutePlanner.lua",
	"Engine/FocusCompiler.lua",
	"Engine/AuctionHelper.lua",
	"Nav/NavBridge.lua",
	"Nav/Arrow.lua",
	"Nav/MinimapOverlay.lua",
	"UI/Companions.lua",
}

for _, rel in ipairs(modules) do
	local fn, err = loadfile(ADDON_ROOT .. rel)
	assertTrue(fn ~= nil, "Load " .. rel .. (err and (" -> " .. err) or ""))
	if fn then fn("CraftForge", ns) end
end

ns.InitDB()

---------------------------------------------------------------------------
-- 1. All 12 Professions & Data Integrity
---------------------------------------------------------------------------

assertEq(#ns.Professions.Order, 12, "All 12 professions registered")
for _, key in ipairs(ns.Professions.Order) do
	local def = ns.Professions.Get(key)
	assertTrue(def ~= nil and def.skillID ~= nil, "Prof def valid: " .. key)
	assertTrue(ns.Professions.FindTrainer(key, 75, "Alliance", 1453) ~= nil, "Alliance 75 trainer: " .. key)
	assertTrue(ns.Professions.FindTrainer(key, 300, "Horde", 1454) ~= nil, "Horde 300 trainer: " .. key)
	if def.category ~= "gathering" then
		local plan = ns.LevelingGuides.GetPlan(key)
		assertEq(plan[1].from, 1, "Plan starts at 1: " .. key)
		assertEq(plan[#plan].to, 300, "Plan ends at 300: " .. key)
		for idx, st in ipairs(plan) do
			assertTrue(st.req ~= nil and st.req <= st.from,
				string.format("A-01 req<=from (%s #%d sid=%d)", key, idx, st.spellID))
			assertTrue(st.grey ~= nil and st.grey >= st.to,
				string.format("A-01 grey>=to (%s #%d sid=%d)", key, idx, st.spellID))
			for _, r in ipairs(st.reagents) do
				local meta = ns.LevelingGuides.GetItemMeta(r[1])
				assertTrue(meta ~= nil and meta.name ~= nil and meta.name ~= "",
					"Item meta exists with zhCN name: " .. r[1])
			end
			if st.produces then
				assertTrue(ns.LevelingGuides.GetItemMeta(st.produces[1]) ~= nil, "Produces meta exists: " .. st.produces[1])
			end
			if st.toolItem then
				assertTrue(ns.LevelingGuides.GetItemMeta(st.toolItem) ~= nil, "ToolItem meta exists: " .. st.toolItem)
			end
		end
	end
end

-- Underwater filtering test (Darkshore 1439 has Stranglekelp at skill 87)
local darkshoreLand = ns.GatherNodes.GetForZone("herbalism", 1439, 87, false, false)
local darkshoreAll = ns.GatherNodes.GetForZone("herbalism", 1439, 87, false, true)
assertTrue(#darkshoreAll > #darkshoreLand, "Underwater Stranglekelp filtered by default in Darkshore")
for _, n in ipairs(darkshoreLand) do
	assertEq(n.underwater, false, "No underwater node returned when includeUnderwater=false")
end

---------------------------------------------------------------------------
-- 2. ZoneScorer & JourneyPlanner Tests (Real Stormwind Herbalism 87 Scenario!)
---------------------------------------------------------------------------

-- Lv 18 Alliance player in Stormwind (1453) with Herbalism 87/150:
-- Nearby safe Westfall (1436, 2 hops, Lv 10-20) or Redridge (1433, 2 hops, Lv 15-25) MUST beat cross-continent Darkshore (1439)!
local rankedHerbs = ns.ZoneScorer.RankZones("herbalism", 87, { playerLevel = 18, playerFaction = "Alliance", playerMapID = 1453 })
assertTrue(#rankedHerbs >= 3, "ZoneScorer returned ranked herbalism zones")
assertTrue(rankedHerbs[1].mapID == 1436 or rankedHerbs[1].mapID == 1433,
	"Stormwind Lv18 Herbalism 87 prefers nearby Westfall/Redridge first (got " .. rankedHerbs[1].name .. ")")
assertEq(rankedHerbs[1].tags[1].text, "首选推荐", "Top zone receives 首选推荐 badge")

-- JourneyPlanner: Stormwind (1453) -> Westfall (1436) is 2 hops -> overland walk!
local jWalk = ns.JourneyPlanner.Plan(1453, 1436, 45, 50, "西部荒野采集起点", "Alliance")
assertEq(jWalk.mode, "overland", "Stormwind -> Westfall is overland walk")

-- JourneyPlanner: Stormwind (1453) -> Hillsbrad (1424) is 5+ hops -> Flight Master leg in Stormwind!
local jFly = ns.JourneyPlanner.Plan(1453, 1424, 50, 50, "希尔斯布莱德采集起点", "Alliance")
assertEq(jFly.mode, "flight", "Stormwind -> Hillsbrad routes via Stormwind Flight Master")
assertEq(jFly.activeWaypoint.mapID, 1453, "Flight leg points to Stormwind Flight Master")
assertEq(jFly.activeWaypoint.kind, "flight", "Flight leg waypoint kind is flight")

-- JourneyPlanner: Stormwind (1453, EK) -> Darkshore (1439, Kalimdor) -> cross-continent boat!
local jBoat = ns.JourneyPlanner.Plan(1453, 1439, 40, 40, "黑海岸", "Alliance")
assertEq(jBoat.mode, "cross_continent", "EK -> Kalimdor triggers cross-continent transit")

---------------------------------------------------------------------------
-- 3. FocusCompiler End-to-End Gathering Flow (Tracking -> Travel -> Gather Loop)
---------------------------------------------------------------------------

ns.FocusCompiler.SetActiveProfession("herbalism")
local stH1 = ns.FocusCompiler.GetState()
assertEq(stH1.focus.kind, "tracking", "Herbalism with Find Herbs OFF focuses on enabling Find Herbs first")

-- Enable Find Herbs via 1-click primary action
stH1.focus.primaryAction.run()
ns.FocusCompiler.Rebuild("after_track")
local stH2 = ns.FocusCompiler.GetState()
assertEq(stH2.focus.kind, "travel", "Once Find Herbs is ON in Stormwind, focuses on Journey to top scored zone")
assertTrue(stH2.focus.journey ~= nil, "Travel focus includes Journey legs")

-- Move player into the chosen gathering zone -> switches straight to active TSP loop!
local chosenZone = ns.RoutePlanner.GetState().mapID
mockState.mapID = chosenZone
ns.FocusCompiler.Rebuild("entered_zone")
local stH3 = ns.FocusCompiler.GetState()
assertEq(stH3.focus.kind, "gather", "Inside target zone, FocusCompiler switches cleanly to gather loop")

-- Check arrival advances node #1 -> #2 without resetting loop!
local rp = ns.RoutePlanner.GetState()
local firstNode = ns.RoutePlanner.GetCurrentNode()
assertEq(ns.RoutePlanner.CheckArrival(chosenZone, firstNode.x, firstNode.y), true, "CheckArrival succeeds")
assertEq(rp.currentIdx, 2, "Arrival auto-advances to node #2")
assertEq(ns.RoutePlanner.GetVisitedCount(), 1, "Visited count is 1")

---------------------------------------------------------------------------
-- 4. MaterialCalc (Single + Multi-Profession Combined + Intermediate Deduction)
---------------------------------------------------------------------------

-- Self-produced intermediate deduction: Alchemy Blackmouth Oil (6370, step 4 -> step 6)
-- and Tailoring Bolt of Linen Cloth (2996, step 1 -> steps 2-5)
local alchOil = ns.MaterialCalc.Calculate("alchemy", 80, 130, { includeBank = false, countFn = function() return 0, 0 end })
local doubleBoughtOil = false
for _, it in ipairs(alchOil.all) do if it.itemID == 6370 then doubleBoughtOil = true end end
assertEq(doubleBoughtOil, false, "Self-produced Blackmouth Oil (6370) deducted cleanly")

local tailLinen = ns.MaterialCalc.Calculate("tailoring", 1, 55, { includeBank = false, countFn = function() return 0, 0 end })
local doubleBoughtBolt = false
for _, it in ipairs(tailLinen.all) do if it.itemID == 2996 then doubleBoughtBolt = true end end
assertEq(doubleBoughtBolt, false, "Self-produced Bolt of Linen Cloth (2996) deducted cleanly")

local combined = ns.MaterialCalc.CalculateCombined(ns.Compat.GetPlayerProfessions(), "stage")
assertEq(combined.combined, true, "Combined shopping report flagged")
assertTrue(#combined.profKeys >= 2, "Combined report merges Alchemy + Cooking (" .. #combined.profKeys .. " profs)")

-- Sequential AH next missing helper
local nextIt, idx1, totalMissing = ns.AuctionHelper.GetNextMissingItem(combined.missingAH)
assertTrue(nextIt ~= nil and idx1 == 1 and totalMissing >= 1, "AH sequential pipeline finds next missing item")

---------------------------------------------------------------------------
-- 5. Trainer Companion Filtering (Matches ONLY plan-needed recipes/tiers!)
---------------------------------------------------------------------------

mockState.mapID = 1453
ns.FocusCompiler.SetActiveProfession("alchemy")
local matchedTrainer = ns.Companions.MatchTrainerServices()
assertEq(#matchedTrainer, 2, "Trainer filter matches Journeyman Alchemy + Lesser Mana Potion, skips useless recipe")

---------------------------------------------------------------------------
-- 6. TSP 2-opt, Arrow Geometry & Minimap Projection Math
---------------------------------------------------------------------------

local crossed = { { x = 10, y = 10 }, { x = 50, y = 50 }, { x = 10, y = 50 }, { x = 50, y = 10 } }
local tour, totalD = ns.RoutePlanner.SolveTSP(crossed, 10, 10)
assertEq(#tour, 4, "TSP preserves all 4 nodes")
assertNear(totalD, 160.0, 0.1, "2-opt uncrosses square perimeter to 160")

local pi = math.pi
assertNear(ns.Arrow.ComputeRelativeAngle(0, 0, 100, 0, 0), 0, 1e-4, "Arrow North -> 0")
assertNear(ns.Arrow.ComputeRelativeAngle(0, 0, 0, 100, 0), pi / 2, 1e-4, "Arrow West -> +pi/2")
assertNear(ns.Arrow.ComputeRelativeAngle(0, 0, 0, -100, 0), -pi / 2, 1e-4, "Arrow East -> -pi/2")

-- Minimap projection: target 100 yd North (+wx), radius 200 yd, halfPx 70 -> (0, +35), unclipped
local sx, sy, clipped = ns.MinimapOverlay.ProjectWorldPoint(0, 0, 100, 0, 200, 70, nil)
assertNear(sx, 0, 0.1, "Minimap North sx=0")
assertNear(sy, 35, 0.1, "Minimap North sy=+35")
assertEq(clipped, false, "Minimap inside radius not clipped")

-- Target 500 yd East (-wy), radius 200 yd, halfPx 70 -> clipped to edge (+65, 0)
local sx2, sy2, clipped2 = ns.MinimapOverlay.ProjectWorldPoint(0, 0, 0, -500, 200, 70, nil)
assertNear(sx2, 65, 0.1, "Minimap East clipped to edge")
assertNear(sy2, 0, 0.1, "Minimap East sy=0")
assertEq(clipped2, true, "Minimap distant point clipped")

---------------------------------------------------------------------------
-- 7. V2.1 Defect Regression Verification (D-04, D-05, D-06, D-09, D-10!)
---------------------------------------------------------------------------

-- D-04 Ready-First Crafting: Cooking at 20/75 has 10 Chunk of Boar Meat (769) in bags, 0 Longjaw Mud Snapper (6289) for 50-75!
-- MUST focus on crafting Roasted Boar Meat (2540) FIRST instead of blocking on 50-75 AH purchase!
mockState.bags[769] = 10
mockState.bags[6289] = 0
mockState.knownRecipes[2540] = true
ns.FocusCompiler.SetActiveProfession("cooking")
local stCook = ns.FocusCompiler.GetState()
assertEq(stCook.focus.kind, "craft", "D-04: Ready-first puts craftable step 1 ahead of later-stage AH buys")
assertEq(stCook.focus.craftableNow, 10, "D-04: Reports exact bag craftable count (10)")

-- D-05 Dedicated Stationary Fishing Mode (Stormwind Canal, no forced loop!)
mockState.mapID = 1453
mockState.profs[#mockState.profs + 1] = { name = "钓鱼", icon = 136245, rank = 15, maxRank = 75, skillID = 356 }
ns.FocusCompiler.SetActiveProfession("fishing")
local stFish = ns.FocusCompiler.GetState()
assertEq(stFish.focus.kind, "fishing_spot", "D-05: Fishing defaults to dedicated stationary fishing_spot mode")
local fishSpot = ns.RoutePlanner.GetCurrentNode()
assertEq(ns.RoutePlanner.CheckArrival(1453, fishSpot.x, fishSpot.y), false, "D-05: Stationary fishing does not loop away on arrival")
-- Toggle optional patrol mode ON -> switches to coastal patrol gather loop
ns.GetDB().nav.fishingPatrolMode = true
ns.FocusCompiler.Rebuild("test_patrol")
assertEq(ns.FocusCompiler.GetState().focus.kind, "gather", "D-05: Patrol mode toggle switches to coastal fish-school loop")
ns.GetDB().nav.fishingPatrolMode = false

-- D-06 Step Browser (< Prev / Next > + JumpToStep + JumpToLive + Skip/Restore)
ns.FocusCompiler.SetActiveProfession("cooking")
local liveBefore = ns.FocusCompiler.GetState().activeStepIdx
ns.FocusCompiler.NextStep()
assertEq(ns.FocusCompiler.GetState().isBrowsing, true, "D-06: NextStep enters browse mode")
assertEq(ns.FocusCompiler.GetState().activeStepIdx, liveBefore + 1, "D-06: NextStep advances index")
ns.FocusCompiler.PrevStep()
assertEq(ns.FocusCompiler.GetState().isBrowsing, false, "D-06: PrevStep back to live exits browse mode")
ns.FocusCompiler.SkipCurrent()
assertEq(ns.FocusCompiler.GetSkippedCount(), 1, "D-06: SkipCurrent records 1 skipped step")
ns.FocusCompiler.ClearSkips()
assertEq(ns.FocusCompiler.GetSkippedCount(), 0, "D-06: ClearSkips restores skipped steps cleanly")

-- D-09 Forever 16001 ProfessionsFrame SelectRecipe(recipeInfo) + Auto-fill CreateMultipleInputBox
local okSel = ns.Compat.SelectRecipe(2540, 25)
assertEq(okSel, true, "D-09: Compat.SelectRecipe succeeds")
assertTrue(type(mockState.selectedRecipeInfo) == "table" and mockState.selectedRecipeInfo.recipeID == 2540,
	"D-09: SelectRecipe passes recipeInfo table (not bare number)")
assertEq(mockState.filledCraftCount, 15, "D-09: Auto-fills craft quantity clamped to max craftable (15)")

---------------------------------------------------------------------------
-- 8. V2.2 5-Dimension Verification Suite (Accuracy, Reliability, Usability, Rationality)
---------------------------------------------------------------------------

-- A-02: Verify corrected Forever 1.60.1 trainer coordinates
local trHerbDarn = ns.Professions.FindTrainer("herbalism", 300, "Alliance", 1457)
assertEq(trHerbDarn.name, "菲罗迪恩·唤月", "A-02: Darnassus herbalism trainer name matches Forever 1.60.1")
assertNear(trHerbDarn.x, 48.0, 0.2, "A-02: Darnassus herbalism trainer X=48.0")
assertNear(trHerbDarn.y, 68.0, 0.2, "A-02: Darnassus herbalism trainer Y=68.0")
local trCookH = ns.Professions.FindTrainer("cooking", 225, "Horde", 1443)
assertNear(trCookH.y, 69.8, 0.2, "A-02: Desolace cooking trainer Wulan Y=69.8")

-- U-01: Viewing a Gathering profession (Herbalism) in Stormwind with combineProfs=false
-- MUST still surface combinedMatReport from other learned crafting/secondary professions!
mockState.mapID = 1453
ns.GetDB().mats.combineProfs = false
ns.FocusCompiler.SetActiveProfession("herbalism")
local gatherShopRep = ns.FocusCompiler.GetShoppingReport()
assertTrue(gatherShopRep ~= nil and gatherShopRep.combined == true and #gatherShopRep.all > 0,
	"U-01: GetShoppingReport falls back to combinedMatReport when active profession is gathering")

-- Enchanting Rod toolItem lifecycle (1->1 Runed Copper Rod 6218 -> advances once owned or superseded)
local savedProfs = mockState.profs
mockState.profs = { { name = "附魔", icon = 136244, rank = 1, maxRank = 75, skillID = 333 } }
mockState.bags = { [6217] = 1, [247786] = 1 }
mockState.bank = {}
mockState.knownRecipes[7421] = true
ns.FocusCompiler.SetActiveProfession("enchanting")
local stEnch1 = ns.FocusCompiler.GetState()
assertEq(stEnch1.focus.kind, "craft", "Enchanting skill 1 without rod focuses on crafting rod")
assertEq(stEnch1.focus.spellID, 7421, "Enchanting skill 1 focuses on Runed Copper Rod (7421)")
-- Once Runed Copper Rod (6218) enters bags, step 1 marks complete and advances to 7418!
mockState.bags[6218] = 1
ns.FocusCompiler.Rebuild("crafted_rod")
local stEnch2 = ns.FocusCompiler.GetState()
assertTrue(stEnch2.focus.spellID ~= 7421, "Enchanting advances past Runed Copper Rod once rod is in bags")

-- R-01: Maxed 300/300 Gathering (Herbalism & Fishing) & Crafting MUST yield kind == "complete"!
mockState.mapID = 1453
mockState.profs = {
	{ name = "草药学", icon = 136246, rank = 300, maxRank = 300, skillID = 182 },
	{ name = "钓鱼",   icon = 136245, rank = 300, maxRank = 300, skillID = 356 },
	{ name = "炼金术", icon = 136240, rank = 300, maxRank = 300, skillID = 171 },
}
ns.FocusCompiler.SetActiveProfession("herbalism")
assertEq(ns.FocusCompiler.GetState().focus.kind, "complete", "R-01: Maxed 300/300 Herbalism yields complete focus")
ns.FocusCompiler.SetActiveProfession("fishing")
assertEq(ns.FocusCompiler.GetState().focus.kind, "complete", "R-01: Maxed 300/300 Fishing yields complete focus")
ns.FocusCompiler.SetActiveProfession("alchemy")
assertEq(ns.FocusCompiler.GetState().focus.kind, "complete", "R-01: Maxed 300/300 Alchemy yields complete focus")

-- Reliability Stress 1: 0 learned professions
mockState.profs = {}
ns.GetDB()
local _, charDB = ns.GetDB()
charDB.activeProf = nil
ns.FocusCompiler.Rebuild("zero_profs")
assertTrue(ns.FocusCompiler.GetState().focus ~= nil, "Reliability: 0 learned professions still produces preview focus")

-- Reliability Stress 2: Combat lockdown + secret value guard
mockState.profs = savedProfs
mockState.inCombat = true
_G.issecretvalue = function(v) return v == "SECRET_SENTINEL" end
assertEq(ns.Compat.Readable("SECRET_SENTINEL"), nil, "Reliability: Compat.Readable filters secret values")
assertEq(ns.Compat.Readable("SAFE_VAL"), "SAFE_VAL", "Reliability: Compat.Readable passes normal values")
ns.FocusCompiler.Rebuild("combat_stress")
assertTrue(ns.FocusCompiler.GetState().focus ~= nil, "Reliability: Rebuild succeeds cleanly during combat")
mockState.inCombat = false
_G.issecretvalue = nil

-- S-01 Rationality Sweep: ZoneScorer across Alliance & Horde x 4 gathering profs x 4 skill/level brackets
local sweepCases = {
	{ fac = "Alliance", map = 1453, lvl = 12, skill = 25 },
	{ fac = "Alliance", map = 1453, lvl = 18, skill = 87 },
	{ fac = "Alliance", map = 1453, lvl = 35, skill = 180 },
	{ fac = "Alliance", map = 1453, lvl = 58, skill = 275 },
	{ fac = "Horde",    map = 1454, lvl = 12, skill = 25 },
	{ fac = "Horde",    map = 1454, lvl = 18, skill = 87 },
	{ fac = "Horde",    map = 1454, lvl = 35, skill = 180 },
	{ fac = "Horde",    map = 1454, lvl = 58, skill = 275 },
}
for _, pKey in ipairs({ "mining", "herbalism", "skinning", "fishing" }) do
	for _, sc in ipairs(sweepCases) do
		local ranked = ns.ZoneScorer.RankZones(pKey, sc.skill, {
			playerLevel = sc.lvl, playerFaction = sc.fac, playerMapID = sc.map,
		})
		assertTrue(#ranked >= 1, string.format("S-01: %s %s lv%d sk%d has >=1 zone", sc.fac, pKey, sc.lvl, sc.skill))
		if #ranked >= 1 then
			local hasSafe = false
			for _, z in ipairs(ranked) do if z.safetyKind == "safe" then hasSafe = true; break end end
			if hasSafe and sc.lvl <= 20 then
				assertTrue(ranked[1].safetyKind ~= "danger",
					string.format("S-01: low-level %s %s lv%d avoids danger zone when safe exists (got %s)",
						sc.fac, pKey, sc.lvl, ranked[1].name))
			end
		end
	end
end

-- A-01 Live Cross-Audit against Forever 1.60.1 DungeonsForeverProf DB (when present on local machine)
local dfBase = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/DungeonsForeverProf/Core/Data/"
local dfTestFh = io.open(dfBase .. "Data_ProfRecipes.lua", "r")
if dfTestFh then
	dfTestFh:close()
	_G.DF_NS = {}
	assert(loadfile(dfBase .. "Data_ProfLeveling.lua"))()
	assert(loadfile(dfBase .. "Data_ProfRecipes.lua"))()
	local DF = _G.DF_NS
	local dfMap = {
		alchemy = "alchemy", blacksmithing = "blacksmithing", enchanting = "enchanting",
		engineering = "engineering", leatherworking = "leatherworking", tailoring = "tailoring",
		cooking = "cooking", firstaid = "first-aid",
	}
	local diffs = 0
	for psKey, dfKey in pairs(dfMap) do
		DF.EnsureProfRecipes(dfKey)
		local pr = DF.ProfRecipes[dfKey]
		local lv = DF.ProfLeveling[dfKey]
		local byRow = {}
		for _, r in ipairs(pr.rows or {}) do byRow[r[1]] = r end
		for _, st in ipairs(ns.LevelingGuides.GetPlan(psKey)) do
			if DF.ProfRecipeNIP and DF.ProfRecipeNIP[st.spellID] then diffs = diffs + 1 end
			local r = byRow[st.spellID]
			local ri = lv.rinfo and lv.rinfo[st.spellID]
			local dfRegs = (r and r[12]) or (ri and ri.mats)
			if not dfRegs then
				diffs = diffs + 1
			else
				local a, b = {}, {}
				for _, x in ipairs(st.reagents) do a[x[1]] = x[2] end
				for _, x in ipairs(dfRegs) do b[x[1]] = x[2] end
				for k, v in pairs(a) do if b[k] ~= v then diffs = diffs + 1 end end
				for k, v in pairs(b) do if a[k] ~= v then diffs = diffs + 1 end end
			end
		end
	end
	assertEq(diffs, 0, "A-01: Zero reagent/NIP diffs across all 148 recipes vs Forever 1.60.1 client DB")
end

---------------------------------------------------------------------------
-- 9. V3.0 Dynamic DP Optimizer, PriceEngine/AH Scanner, Level Gate & Gold Budget Tests
---------------------------------------------------------------------------

-- V3-1: PriceEngine 5-tier lookup (Vendor > Fresh Scan > Auctionator API)
local vp3371, src3371 = ns.PriceEngine.GetUnitPrice(3371)
assertEq(vp3371, 4, "V3-1: Empty Vial (3371) resolves exact vendor price 4c")
assertEq(src3371, "vendor", "V3-1: Empty Vial source is vendor")

_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return (id == 2840) and 450 or nil end } } }
local ap2840, src2840 = ns.PriceEngine.GetUnitPrice(2840)
assertEq(ap2840, 450, "V3-1: Reads Auctionator live price for Copper Bar (2840)")
assertEq(src2840, "auctionator", "V3-1: Source reports auctionator")
_G.Auctionator = nil

-- V3-2: Dynamic DP CostOptimizer switches to cheaper recipe when baseline material spikes!
local customPrices = {
	[769]  = 50000, -- Chunk of Boar Meat (baseline 1-50) artificially expensive 5g!
	[6289] = 40000, -- Longjaw Mud Snapper (baseline 50-75) expensive 4g!
	[2672] = 80,    -- Stringy Wolf Meat (alternative 1-50) super cheap 80c!
	[2673] = 100,   -- Coyote Meat super cheap!
	[3173] = 120,   -- Bear Meat (alternative 40-80) super cheap!
	[6889] = 90,    -- Small Egg super cheap!
}
local optCookCheap = ns.CostOptimizer.Solve("cooking", 1, 75, {
	mode = "dynamic",
	priceFn = function(id)
		if customPrices[id] then return customPrices[id], "scan" end
		local vp = ns.CandidateRecipes.GetVendorPrice(id)
		if vp then return vp, "vendor" end
		return 15000, "scan"
	end,
	countFn = function() return 0, 0 end,
	knownFn = function() return true end,
})
assertEq(optCookCheap.activeMode, "dynamic", "V3-2: DP activates when live prices make alternative cheaper")
assertTrue(optCookCheap.savedCopper > 100000, "V3-2: DP saves significant gold vs expensive baseline (saved=" .. tostring(optCookCheap.savedCopper) .. ")")
assertTrue(optCookCheap.dynamicCost < optCookCheap.baselineCost, "V3-2: dynamicCost strictly beats baselineCost")

-- V3-3: Zero-Cost Bag/Bank Inventory Consumption (even with ZERO AH prices scanned!)
local optCookStock = ns.CostOptimizer.Solve("cooking", 1, 75, {
	mode = "dynamic",
	priceFn = function(id)
		local vp = ns.CandidateRecipes.GetVendorPrice(id)
		if vp then return vp, "vendor" end
		return nil
	end,
	countFn = function(id)
		if id == 2672 then return 40, 40 end -- 40 Wolf Meat sitting in bags (not in baseline!)
		return 0, 0
	end,
	knownFn = function() return true end,
})
assertEq(optCookStock.activeMode, "dynamic", "V3-3: Inventory consumption activates dynamic mode even without AH scan")
assertEq(optCookStock.usedInventory, true, "V3-3: Flags usedInventory=true")
assertEq(optCookStock.plan[1].usesInventory, true, "V3-3: First step prioritizes consuming existing bag stock")

-- V3-4: Safe Fallback to Verified Forever Baseline when unpriced and empty bags
local optFallback = ns.CostOptimizer.Solve("blacksmithing", 1, 75, {
	mode = "dynamic",
	priceFn = function(id)
		local vp = ns.CandidateRecipes.GetVendorPrice(id)
		if vp then return vp, "vendor" end
		return nil
	end,
	countFn = function() return 0, 0 end,
})
assertEq(optFallback.activeMode, "fallback_baseline", "V3-4: Safely falls back to Forever baseline when unpriced")
assertEq(optFallback.needsScan, true, "V3-4: Marks needsScan=true when unpriced")

-- V3-5: Full 8-profession 1->300 DP validity & cost dominance sweep
for _, pKey in ipairs({ "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }) do
	local res = ns.CostOptimizer.Solve(pKey, 1, 300, {
		mode = "dynamic",
		priceFn = function(id)
			local vp = ns.CandidateRecipes.GetVendorPrice(id)
			if vp then return vp, "vendor" end
			return 500 + (id % 900), "scan"
		end,
		countFn = function() return 0, 0 end,
		knownFn = function() return true end,
	})
	assertTrue(res.dynamicCost <= res.baselineCost, "V3-5: DP never costs more than baseline for " .. pKey)
	assertTrue(#res.plan >= 1, "V3-5: Plan non-empty for " .. pKey)
	for _, st in ipairs(res.plan) do
		if not st.toolItem then
			assertTrue(st.req <= st.from and st.to <= st.grey,
				string.format("V3-5: Valid bracket %s sid=%d req=%d from=%d to=%d grey=%d",
					pKey, st.spellID, st.req or -1, st.from, st.to, st.grey or -1))
		end
	end
end

-- V3-6: Native Throttled AH Bulk Price Scanner lifecycle (with async C_Timer simulation)
local sentQueries, pendingTimers = {}, {}
_G.C_Timer = { After = function(_, fn) pendingTimers[#pendingTimers + 1] = fn end }
_G.AuctionHouseFrame = { IsShown = function() return true end }
_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	MakeItemKey = function(id) return { itemID = id } end,
	SendSearchQuery = function(key)
		sentQueries[#sentQueries + 1] = key.itemID
	end,
}
ns.GetDB().prices = {}
local okScan = ns.PriceEngine.StartBulkScan("cooking", 1, 50)
assertEq(okScan, true, "V3-6: Bulk scan starts cleanly when AH is open")
assertEq(ns.PriceEngine.IsScanning(), true, "V3-6: IsScanning() is true while awaiting server response")
assertEq(#sentQueries, 1, "V3-6: Dispatches first background C_AuctionHouse.SendSearchQuery")
-- Simulate receiving AH result for item #1 -> advances queue cleanly to item #2
ns.PriceEngine.OnAHResult(sentQueries[1], 320)
if pendingTimers[#pendingTimers] then pendingTimers[#pendingTimers]() end
assertEq(#sentQueries, 2, "V3-6: Receiving result advances scanner cleanly to next reagent")
assertEq(ns.PriceEngine.GetScanStatus().priced, 1, "V3-6: Increments priced counter on live AH price")
ns.PriceEngine.CancelBulkScan()
assertEq(ns.PriceEngine.IsScanning(), false, "V3-6: CancelBulkScan stops scan cleanly")
_G.C_Timer = nil
_G.AuctionHouseFrame = nil
_G.C_AuctionHouse = nil

-- V3-7: Character Level Tier Gate (Lv 18 at 150/150 Herbalism & Blacksmithing needs Lv 20 for 225!)
mockState.level = 18
mockState.mapID = 1453
mockState.profs = {
	{ name = "草药学", icon = 136246, rank = 150, maxRank = 150, skillID = 182 },
	{ name = "锻造",   icon = 136241, rank = 150, maxRank = 150, skillID = 164 },
}
ns.FocusCompiler.SetActiveProfession("herbalism")
assertEq(ns.FocusCompiler.GetState().focus.kind, "level_gate", "V3-7: Lv18 Herbalist at 150/150 hits level_gate (requires Lv20)")
ns.FocusCompiler.SetActiveProfession("blacksmithing")
assertEq(ns.FocusCompiler.GetState().focus.kind, "level_gate", "V3-7: Lv18 Blacksmith at 150/150 hits level_gate (requires Lv20)")
assertEq(ns.FocusCompiler.GetState().matReport.targetSkill, 150, "V3-7: Caps shopping target at 150 when under Lv20")
-- Raise to Lv 20 -> unlocks Expert trainer!
mockState.level = 20
ns.FocusCompiler.Rebuild("leveled_20")
assertEq(ns.FocusCompiler.GetState().focus.kind, "train", "V3-7: Reaching Lv20 immediately unlocks Expert trainer step")

-- V3-8: Gold Budget Guard (Low wallet alerts & recommends linked gathering profession!)
mockState.level = 30
mockState.bags = {}
mockState.bank = {}
mockState.profs = {
	{ name = "炼金术", icon = 136240, rank = 1, maxRank = 75, skillID = 171 },
	{ name = "草药学", icon = 136246, rank = 50, maxRank = 75, skillID = 182 },
}
ns.GetDB().prices = {
	[765]  = { price = 2000, seenAt = mockState.now }, -- Silverleaf 20s
	[2447] = { price = 2000, seenAt = mockState.now }, -- Peacebloom 20s
	[785]  = { price = 3000, seenAt = mockState.now }, -- Mageroyal 30s
}
local origGetMoney = _G.GetMoney
_G.GetMoney = function() return 5000 end -- Only 50 silver!
ns.FocusCompiler.SetActiveProfession("alchemy")
local stBudget = ns.FocusCompiler.GetState()
assertTrue(stBudget.budget ~= nil and stBudget.budget.status == "short", "V3-8: Detects low gold wallet (status=short)")
assertTrue(stBudget.budget.affordableSkill < 75, "V3-8: Computes reduced affordableSkill below 75")
assertEq(stBudget.budget.linkedGather, "herbalism", "V3-8: Links Alchemy to Herbalism for zero-gold gathering fallback")
_G.GetMoney = origGetMoney

-- V3-9: Explicit Opt-In Navigation Control (Quiet by default when not leveling!)
ns.FocusCompiler.StopNav(true)
assertEq(ns.FocusCompiler.IsNavActive(), false, "V3-9: Idle mode has IsNavActive()==false")
assertEq(ns.FocusCompiler.GetActiveWaypoint(), nil, "V3-9: Idle mode returns nil waypoint (no uninvited arrow/map)")
ns.FocusCompiler.StartNav(true)
assertEq(ns.FocusCompiler.IsNavActive(), true, "V3-9: StartNav activates navigation session")
assertTrue(ns.FocusCompiler.GetActiveWaypoint() ~= nil, "V3-9: Active session exposes live waypoint")
ns.FocusCompiler.StopNav(true)
assertEq(ns.FocusCompiler.IsNavActive(), false, "V3-9: StopNav immediately stops navigation")
assertEq(ns.FocusCompiler.GetActiveWaypoint(), nil, "V3-9: StopNav immediately clears active waypoint")

-- V3-10: Level-Based Profession Lag Reference Curve & Detector
assertEq(ns.Professions.GetReferenceSkillForLevel(5), 0, "V3-10: Lv5 starter has ref=0 (no nagging)")
assertEq(ns.Professions.GetReferenceSkillForLevel(10), 75, "V3-10: Lv10 ref=75")
assertEq(ns.Professions.GetReferenceSkillForLevel(20), 150, "V3-10: Lv20 ref=150")
assertEq(ns.Professions.GetReferenceSkillForLevel(35), 225, "V3-10: Lv35 ref=225")
assertEq(ns.Professions.GetReferenceSkillForLevel(55), 300, "V3-10: Lv55 ref=300")

local lagSample = {
	herbalism  = { rank = 90, maxRank = 150 },
	enchanting = { rank = 96, maxRank = 150 },
	cooking    = { rank = 10, maxRank = 75  },
}
local lagsPrimary = ns.Professions.GetLaggingProfessions(lagSample, 20, false)
assertEq(#lagsPrimary, 2, "V3-10: Detects Herbalism 90/150 & Enchanting 96/150 lagging at Lv20 (excludes secondary by default)")
local lagsWithSec = ns.Professions.GetLaggingProfessions(lagSample, 20, true)
assertEq(#lagsWithSec, 3, "V3-10: Includes Cooking when includeSecondary=true")

-- Caught up within 25 points -> not flagged; cap-stuck 150/150 at Lv22 -> capStuck=true
local lagCaughtUp = ns.Professions.GetLaggingProfessions({ herbalism = { rank = 140, maxRank = 150 } }, 20, false)
assertEq(#lagCaughtUp, 0, "V3-10: 140/150 at Lv20 within 25-pt buffer is not flagged")
local lagCapStuck = ns.Professions.GetLaggingProfessions({ herbalism = { rank = 150, maxRank = 150 } }, 22, false)
assertEq(#lagCapStuck, 1, "V3-10: 150/150 at Lv22 flagged as cap-stuck")
assertEq(lagCapStuck[1].capStuck, true, "V3-10: capStuck=true when eligible to learn Expert 225")

-- V3-11: Gathering Tracking Buff Detection (Find Herbs 2383 / Find Minerals 2580) & Dual-Gatherer Logic
local origMinimap = _G.C_Minimap
local trackTable = {
	{ spellID = 2383, name = "寻找草药", texture = 133939, active = false },
	{ spellID = 2580, name = "寻找矿物", texture = 136025, active = false },
}
_G.C_Minimap = {
	GetNumTrackingTypes = function() return #trackTable end,
	GetTrackingInfo = function(i) return trackTable[i] end,
	SetTracking = function(i, v) if trackTable[i] then trackTable[i].active = v end end,
}

-- Single Herbalist with Find Herbs OFF -> reminds Find Herbs
local missHerb = ns.Compat.GetMissingGatherTrackings({ herbalism = { rank = 90, maxRank = 150 }, enchanting = { rank = 96, maxRank = 150 } }, "enchanting", false)
assertEq(#missHerb, 1, "V3-11: Single Herbalist with Find Herbs OFF gets 1 tracking reminder even when activeProf is Enchanting")
assertEq(missHerb[1].key, "herbalism", "V3-11: Missing key is herbalism")
assertEq(missHerb[1].trackName, "寻找草药", "V3-11: Missing trackName is 寻找草药")

-- 1-click enable Find Herbs -> immediately clears reminder
assertEq(ns.Compat.EnableGatherTracking("herbalism"), true, "V3-11: EnableGatherTracking toggles C_Minimap.SetTracking cleanly")
assertEq(#ns.Compat.GetMissingGatherTrackings({ herbalism = { rank = 90, maxRank = 150 } }, "herbalism", false), 0, "V3-11: Turning Find Herbs ON clears reminder")

-- Single Miner with Find Minerals OFF -> reminds Find Minerals
local missMine = ns.Compat.GetMissingGatherTrackings({ mining = { rank = 65, maxRank = 75 } }, "mining", false)
assertEq(#missMine, 1, "V3-11: Single Miner with Find Minerals OFF gets 1 reminder")
assertEq(missMine[1].trackName, "寻找矿物", "V3-11: Missing trackName is 寻找矿物")

-- Dual Gatherer (Herbalism + Mining):
-- Case A: Find Herbs ON, Find Minerals OFF, idle -> NO infinite single-track nagging!
local dualIdle = ns.Compat.GetMissingGatherTrackings({ herbalism = { rank = 100, maxRank = 150 }, mining = { rank = 100, maxRank = 150 } }, "herbalism", false)
assertEq(#dualIdle, 0, "V3-11: Dual gatherer with one tracking active while idle does not loop-nag")
-- Case B: Find Herbs ON, Find Minerals OFF, actively navigating Mining -> reminds to switch!
local dualSwitch = ns.Compat.GetMissingGatherTrackings({ herbalism = { rank = 100, maxRank = 150 }, mining = { rank = 100, maxRank = 150 } }, "mining", true)
assertEq(#dualSwitch, 1, "V3-11: Dual gatherer navigating Mining with only Herbs ON gets switch reminder")
assertEq(dualSwitch[1].key, "mining", "V3-11: Switch reminder targets mining")
assertEq(dualSwitch[1].switching, true, "V3-11: Switch flag is true")
-- Case C: NEITHER tracking active -> reminds BOTH!
trackTable[1].active = false
trackTable[2].active = false
local dualNone = ns.Compat.GetMissingGatherTrackings({ herbalism = { rank = 100, maxRank = 150 }, mining = { rank = 100, maxRank = 150 } }, "mining", false)
assertEq(#dualNone, 2, "V3-11: Dual gatherer with neither tracking ON reminds both")
assertEq(dualNone[1].key, "mining", "V3-11: Active gathering profession listed first")

-- Aura fallback detection (when C_Minimap reports inactive but player has Find Herbs aura)
_G.C_UnitAuras = { GetPlayerAuraBySpellID = function(id) return (id == 2383) and { spellId = 2383 } or nil end }
local auraOn = ns.Compat.GetGatherTrackingState("herbalism", true)
assertEq(auraOn, true, "V3-11: C_UnitAuras fallback detects active Find Herbs buff")
_G.C_UnitAuras = nil

-- Non-gatherer -> zero reminders
assertEq(#ns.Compat.GetMissingGatherTrackings({ blacksmithing = { rank = 100, maxRank = 150 }, skinning = { rank = 100, maxRank = 150 } }, "skinning", false), 0, "V3-11: Non-herb/mine professions never trigger tracking reminder")
_G.C_Minimap = origMinimap

-- V3-12: Brainless 1-Button AH Sequential Buy + Real Quantity Auto-Fill + Mail Reconciliation + 1-Click Craft
local ahTimers = {}
_G.C_Timer = { After = function(delay, fn) ahTimers[#ahTimers + 1] = { delay = delay, fn = fn } end }
local ahTestLog = { filledQty = 0, inputNum = 0, started = nil, confirmed = nil, bid = nil, crafted = nil }
local mockAHBuyDisplay = {
	SetQuantitySelected = function(_, q) ahTestLog.filledQty = q end,
	QuantityInput = {
		SetQuantity = function(_, q) ahTestLog.filledQty = q end,
		InputBox = { SetNumber = function(_, q) ahTestLog.inputNum = q end },
	},
	UpdateTotalPrice = function() end,
	UpdateBuyButton = function() end,
}
_G.AuctionHouseFrame = {
	IsShown = function() return true end,
	SelectBrowseResult = function() end,
	TriggerEvent = function() end,
	CommoditiesBuyFrame = { IsShown = function() return true end, BuyDisplay = mockAHBuyDisplay },
}
local mockCommodityRows = {
	[10940] = {
		{ unitPrice = 198, quantity = 50 },  -- 50 * 198 = 9900
		{ unitPrice = 200, quantity = 200 }, -- 51 * 200 = 10200 -> exact total for 101 = 20100!
	},
}
_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	MakeItemKey = function(id) return { itemID = id } end,
	GetItemKeyInfo = function(k) return { isCommodity = (k.itemID == 10940) } end,
	GetNumCommoditySearchResults = function(id) return #(mockCommodityRows[id] or {}) end,
	GetCommoditySearchResultInfo = function(id, idx) return mockCommodityRows[id] and mockCommodityRows[id][idx] end,
	StartCommoditiesPurchase = function(id, qty) ahTestLog.started = { id = id, qty = qty } end,
	ConfirmCommoditiesPurchase = function(id, qty, total) ahTestLog.confirmed = { id = id, qty = qty, total = total } end,
	PlaceBid = function(aid, buyout) ahTestLog.bid = { aid = aid, buyout = buyout } end,
}
local origMoney312 = _G.GetMoney
_G.GetMoney = function() return 500000 end -- 50g
mockState.bags[10940] = 0

-- 1. Tiered orderbook exact total calculation
local bq, tot, stk, fp = ns.AuctionHelper.ComputeTieredCommodityCost(mockCommodityRows[10940], 101)
assertEq(bq, 101, "V3-12: Tiered orderbook buyQty=101")
assertEq(tot, 20100, "V3-12: Exact tiered copper total (50*198 + 51*200 = 20100)")
assertEq(stk, 250, "V3-12: Total AH stock=250")
assertEq(fp, 198, "V3-12: Cheapest unit price=198")

-- 2. Search -> COMMODITY_SEARCH_RESULTS_UPDATED -> Real Quantity Auto-Fill (101!) -> State becomes ready_buy
ns.AuctionHelper.ClearSessionBought()
assertEq(ns.AuctionHelper.SearchItem(10940, 101), true, "V3-12: SearchItem(10940, 101) succeeds")
-- Fire COMMODITY_SEARCH_RESULTS_UPDATED directly via eventFrame
local evDispatch = _G._cfTestFireEvent
-- Simulate commodity results arriving via SearchItem + FillCommodityQuantity + ActOnItem state machine
-- First verify FillCommodityQuantity writes directly to BuyDisplay & QuantityInput.InputBox!
ns.AuctionHelper.FillCommodityQuantity(10940, 101)
assertEq(ahTestLog.filledQty, 101, "V3-12: QuantityInput:SetQuantity filled 101 directly")
assertEq(ahTestLog.inputNum, 101, "V3-12: QuantityInput.InputBox:SetNumber filled 101 directly")

-- Trigger real registered WoW events by checking event handlers via Compat/AuctionHelper
-- Test full Start -> PriceUpdated -> Confirm -> PurchaseSucceeded -> Mail Reconciliation -> Auto-Next
if ns._testFireWoWEvent then
	ns._testFireWoWEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 10940)
	local st1, d1 = ns.AuctionHelper.GetItemBuyState(10940, 101)
	assertEq(st1, "ready_buy", "V3-12: After COMMODITY_SEARCH_RESULTS_UPDATED, state is ready_buy")
	assertEq(d1.totalCopper, 20100, "V3-12: readyListing carries exact tiered total 20100c")

	-- Click 1 -> StartCommoditiesPurchase(10940, 101)
	assertEq(ns.AuctionHelper.ActOnItem(10940, 101), true, "V3-12: Click 1 calls StartCommoditiesPurchase")
	assertEq(ahTestLog.started.id, 10940, "V3-12: StartCommoditiesPurchase itemID=10940")
	assertEq(ahTestLog.started.qty, 101, "V3-12: StartCommoditiesPurchase qty=101")
	assertEq(ns.AuctionHelper.GetItemBuyState(10940, 101), "quoting", "V3-12: State transitions to quoting")

	-- Server returns COMMODITY_PRICE_UPDATED -> State becomes confirm!
	ns._testFireWoWEvent("COMMODITY_PRICE_UPDATED", 199, 20100)
	local st2, d2 = ns.AuctionHelper.GetItemBuyState(10940, 101)
	assertEq(st2, "confirm", "V3-12: COMMODITY_PRICE_UPDATED transitions to confirm")
	assertEq(d2.totalPrice, 20100, "V3-12: Locked server quote totalPrice=20100")

	-- Click 2 -> ConfirmCommoditiesPurchase(10940, 101, 20100)
	assertEq(ns.AuctionHelper.ActOnItem(10940, 101), true, "V3-12: Click 2 calls ConfirmCommoditiesPurchase")
	assertEq(ahTestLog.confirmed.total, 20100, "V3-12: ConfirmCommoditiesPurchase passed locked totalPrice")

	-- Server confirms purchase -> sessionBought marks 101 in mail -> effectiveMissing drops to 0!
	ns._testFireWoWEvent("COMMODITY_PURCHASE_SUCCEEDED")
	local effAfter, inMail = ns.AuctionHelper.GetEffectiveMissing({ itemID = 10940, missing = 101 })
	assertEq(effAfter, 0, "V3-12: Purchased 101 drops effectiveMissing to 0 immediately (no double-buy!)")
	assertEq(inMail, 101, "V3-12: Tracks 101 pending in mailbox")

	-- Player loots 101 from mailbox -> pendingInMail reconciles cleanly to 0!
	mockState.bags[10940] = 101
	assertEq(ns.AuctionHelper.GetPendingInMail(10940), 0, "V3-12: Looting 101 from mailbox reconciles pendingInMail to 0")

	-- Non-commodity 1-click PlaceBid test (e.g. Silver Rod 6338)
	_G.C_AuctionHouse.GetNumItemSearchResults = function() return 1 end
	_G.C_AuctionHouse.GetItemSearchResultInfo = function() return { auctionID = 98765, buyoutAmount = 210, quantity = 1 } end
	ns.AuctionHelper.SearchItem(6338, 1)
	ns._testFireWoWEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 6338 })
	assertEq(ns.AuctionHelper.GetItemBuyState(6338, 1), "ready_buy", "V3-12: Non-commodity item enters ready_buy")
	assertEq(ns.AuctionHelper.ActOnItem(6338, 1), true, "V3-12: 1-click PlaceBid buys non-commodity immediately")
	assertEq(ahTestLog.bid.aid, 98765, "V3-12: PlaceBid used cheapest auctionID 98765")
	assertEq(ns.AuctionHelper.GetPendingInMail(6338), 1, "V3-12: Non-commodity recorded in mailbox after PlaceBid")
	ns.AuctionHelper.ClearSessionBought()
end

-- 3. 1-Click CraftRecipe verification
local origTradeUI = _G.C_TradeSkillUI
_G.C_TradeSkillUI = {
	GetRecipeInfo = function(sid) return { recipeID = sid, numAvailable = 12 } end,
	CraftRecipe = function(sid, n) ahTestLog.crafted = { sid = sid, n = n } end,
}
assertEq(ns.Compat.CraftRecipe(7418, 25), true, "V3-12: Compat.CraftRecipe succeeds")
assertEq(ahTestLog.crafted.sid, 7418, "V3-12: CraftRecipe called with spellID 7418")
assertEq(ahTestLog.crafted.n, 12, "V3-12: CraftRecipe clamped cleanly to numAvailable=12")

_G.C_TradeSkillUI = origTradeUI
_G.GetMoney = origMoney312
_G.AuctionHouseFrame = nil
_G.C_AuctionHouse = nil
_G.C_Timer = nil

-- V3-13: Polestar-Grade Road Pathing, Path.Sight Smoothing, Orthogonal Projection, Auto-Reroute & Minimap Circle Clipping
-- 1. Exact orthogonal segment projection (walking down middle of a 200-yd straight road has 0 yd off-path!)
local roadL = {
	{ x = 0, y = 0 },
	{ x = 200, y = 0 },
	{ x = 200, y = 120 },
}
local pMid = ns.NavBridge.ProjectToPath(100, 3, roadL, nil, 1, false)
assertTrue(pMid ~= nil and pMid.valid, "V3-13: Orthogonal projection valid on long straight road")
assertEq(pMid.segIdx, 1, "V3-13: Projects onto segment 1")
assertTrue(math.abs(pMid.projX - 100) < 0.01 and math.abs(pMid.projY) < 0.01, "V3-13: Exact perpendicular foot at (100, 0)")
assertTrue(math.abs(pMid.offYards - 3) < 0.01, "V3-13: True off-path distance is 3 yd (not 100 yd vertex dist!)")
assertTrue(math.abs(pMid.remYards - 220) < 0.01, "V3-13: Exact remaining road distance is 220 yd")

-- 2. Path.Sight line-of-sight smoothing compacts jagged 90-degree ADT cell zig-zags
local findCalls = 0
local lastFindOpts = nil
_G.Polestar_NavEngine = {
	Available = function() return true end,
	Sight = function(_, x1, y1, _, x2, y2)
		-- Open ground when y <= 10; wall blocks crossing y > 10 diagonally
		return (y1 <= 10 and y2 <= 10)
	end,
	Find = function(cont, from, to, cb, opts)
		findCalls = findCalls + 1
		lastFindOpts = opts
		-- Return jagged 5-point path with 90-deg corner at (100, 0) -> (100, 100)
		local raw = {
			{ x = from.x, y = from.y },
			{ x = from.x + 25, y = from.y + 4 },
			{ x = from.x + 50, y = from.y + 1 },
			{ x = from.x + 75, y = from.y + 3 },
			{ x = from.x + 100, y = from.y },
			{ x = from.x + 100, y = from.y + 100 },
		}
		cb(raw, 200, { yards = 200 })
		return nil
	end,
	Cancel = function() end,
}

local smoothed = ns.NavBridge.SmoothPath(0, {
	{ x = 0, y = 0 }, { x = 25, y = 4 }, { x = 50, y = 1 }, { x = 75, y = 3 }, { x = 100, y = 0 }, { x = 100, y = 100 }
}, "Alliance")
assertTrue(#smoothed == 3, "V3-13: SmoothPath compacts 4 open-ground zig-zag cells down to 3 clean corner points (got " .. #smoothed .. ")")

-- 3. Faction-aware Polestar_NavEngine.Find + Corner-aware Aim + STRAY auto-reroute
local origGetTime313 = _G.GetTime
local simTime = 1000
_G.GetTime = function() return simTime end
mockState.mapID = 1453
mockState.px, mockState.py = 50, 50
ns.FocusCompiler.StartNav(true)
ns.FocusCompiler.NavigateToAuctioneer()
ns.NavBridge.Update(true)
assertTrue(findCalls >= 1, "V3-13: Queries Polestar_NavEngine.Find")
assertEq(lastFindOpts and lastFindOpts.profile, "Alliance", "V3-13: Passes player faction profile to Polestar_NavEngine")
assertEq(ns.NavBridge.GetState().isRoadPath, true, "V3-13: Marks resolved route as real road path")

-- Verify corner-aware GetAimPoint stops at the 90-degree corner instead of cutting through wall
local nsPts = ns.NavBridge.GetState().points
local cornerX, cornerY = nsPts[#nsPts - 1].x, nsPts[#nsPts - 1].y
local aimX, aimY = ns.NavBridge.GetAimPoint(cornerX - 18, cornerY)
assertTrue(math.abs(aimX - cornerX) < 1 and math.abs(aimY - cornerY) < 1, "V3-13: Corner-aware lookahead holds at 90-deg corner instead of cutting wall")

-- Move far off-path (> HARD_STRAY_YARDS) after cooldown -> triggers automatic reroute!
local callsBeforeStray = findCalls
simTime = simTime + 5
mockState.px, mockState.py = 25, 25 -- far away in Stormwind
ns.NavBridge.Update(false)
assertTrue(findCalls > callsBeforeStray, "V3-13: Straying far off road automatically triggers live reroute!")

-- 4. Exact Minimap Circle-Segment Clipper (ray-circle math)
local cx1, cy1, cx2, cy2 = ns.MinimapOverlay.ClipSegmentToCircle(0, 0, 100, 0, 50)
assertTrue(cx1 == 0 and cy1 == 0 and math.abs(cx2 - 50) < 0.01 and math.abs(cy2) < 0.01, "V3-13: ClipSegmentToCircle clips segment cleanly at rim r=50")
local ox1 = ns.MinimapOverlay.ClipSegmentToCircle(60, 60, 90, 90, 50)
assertEq(ox1, nil, "V3-13: ClipSegmentToCircle returns nil for segments completely outside rim")

_G.Polestar_NavEngine = nil
_G.GetTime = origGetTime313
ns.FocusCompiler.StopNav(true)

print(string.format("CraftForge v0.1.0 Unit Tests: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
