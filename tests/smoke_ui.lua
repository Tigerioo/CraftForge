-- CraftForge V2 Full 23-File UI, Drawer, Companions, WorldMap & Minimap Runtime Smoke Test

local ROOT = "/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/"

local function makeRegion()
	local r = { _shown = true, _w = 900, _h = 600, _scripts = {} }
	local mt = {
		__index = function(self, k)
			if type(k) == "string" and k:sub(1, 1) == "_" then return nil end
			if k == "IsShown" then return function() return self._shown end end
			if k == "Show" then return function() self._shown = true end end
			if k == "Hide" then return function() self._shown = false end end
			if k == "SetShown" then return function(_, v) self._shown = v and true or false end end
			if k == "GetWidth" then return function() return self._w end end
			if k == "GetHeight" then return function() return self._h end end
			if k == "GetStringWidth" then return function() return 60 end end
			if k == "GetStringHeight" then return function() return 20 end end
			if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
			if k == "GetFrameLevel" then return function() return 10 end end
			if k == "GetCenter" then return function() return 1100, 400 end end
			if k == "GetEffectiveScale" then return function() return 1 end end
			if k == "GetZoom" then return function() return 2 end end
			if k == "CreateTexture" or k == "CreateFontString" or k == "CreateLine" then
				return function() return makeRegion() end
			end
			if k == "SetScript" then
				return function(_, name, fn) self._scripts[name] = fn end
			end
			return function() end
		end
	}
	return setmetatable(r, mt)
end

local errors = {}
_G.CreateFrame = function(_, name)
	local f = makeRegion()
	if name then _G[name] = f end
	return f
end
_G.UIParent = makeRegion()
_G.Minimap = makeRegion()
_G.WorldMapFrame = makeRegion()
_G.WorldMapFrame.GetCanvas = function() return makeRegion() end
_G.WorldMapFrame.GetMapID = function() return 1453 end
_G.WorldMapFrame.GetCanvasScale = function() return 1 end
_G.AuctionHouseFrame = makeRegion()
_G.AuctionHouseFrame.SelectBrowseResult = function() end
_G.MerchantFrame = makeRegion()
_G.ClassTrainerFrame = makeRegion()
_G.ProfessionsFrame = makeRegion()
_G.GameTooltip = makeRegion()
_G.STANDARD_TEXT_FONT = "Fonts\\ARKai_T.ttf"
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
_G.UnitGUID = function() return "Player-4372-0001" end
_G.UnitName = function() return "陌上猛虎" end
_G.UnitFactionGroup = function() return "Alliance" end
_G.UnitLevel = function() return 22 end
_G.GetServerTime = function() return 1700000000 end
_G.GetTime = function() return 100 end
_G.GetPlayerFacing = function() return 0.5 end
_G.GetMoney = function() return 900000 end
local inInstance = false
_G.IsInInstance = function() return inInstance end
_G.IsIndoors = function() return false end
_G.GetCVar = function() return "0" end
_G.GetProfessions = function() return 1, 2, 3 end
_G.GetProfessionInfo = function(i)
	if i == 1 then return "锻造", 136241, 66, 75, 0, 0, 164, 0 end
	if i == 2 then return "草药学", 136246, 87, 150, 0, 0, 182, 0 end
	if i == 3 then return "烹饪", 133971, 45, 75, 0, 0, 185, 0 end
end
local herbTrackActive = true
_G.C_Minimap = {
	GetNumTrackingTypes = function() return 1 end,
	GetTrackingInfo = function() return { spellID = 2383, name = "寻找草药", texture = 133939, active = herbTrackActive } end,
	SetTracking = function(_, v) herbTrackActive = v and true or false end,
}
local isDead = false
_G.UnitIsDeadOrGhost = function() return isDead end
_G.C_Item = { GetItemCount = function() return 5 end, GetItemIconByID = function() return 134400 end }
_G.C_Map = {
	GetBestMapForUnit = function() return 1453 end,
	GetPlayerMapPosition = function() return { x = 0.5, y = 0.5 } end,
	GetWorldPosFromMapPos = function(_, v) return 0, { x = (1 - v.y) * 2000, y = (1 - v.x) * 3000 } end,
	GetMapPosFromWorldPos = function(_, v, m) return m, { x = 1 - v.y / 3000, y = 1 - v.x / 2000 } end,
}
_G.C_TradeSkillUI = { GetRecipeInfo = function() return { learned = true } end }
_G.C_AuctionHouse = {
	MakeItemKey = function(id) return { itemID = id } end,
	GetItemKeyInfo = function() return { isCommodity = true } end,
	IsThrottledMessageSystemReady = function() return true end,
}
_G.GetMerchantNumItems = function() return 1 end
_G.GetMerchantItemID = function() return 2880 end
_G.C_MerchantFrame = { GetItemInfo = function() return { name = "弱效助熔剂", price = 100, stackCount = 1 } end }
_G.GetNumTrainerServices = function() return 1 end
_G.GetTrainerServiceInfo = function() return "中级锻造", "", "available" end
_G.GetTrainerServiceCost = function() return 500 end

local ns = {}
local tocFiles = {}
for line in io.lines(ROOT .. "CraftForge.toc") do
	line = line:gsub("\r", "")
	if line ~= "" and not line:match("^#") then
		tocFiles[#tocFiles + 1] = line:gsub("\\", "/")
	end
end

for _, rel in ipairs(tocFiles) do
	local fn = assert(loadfile(ROOT .. rel))
	fn("CraftForge", ns)
end

ns.debugMode = true
ns.Debug = function(msg)
	if tostring(msg):find("error") then table.insert(errors, msg) end
end

ns.InitDB()
ns.Fire("ADDON_READY")
ns.FocusCompiler.Rebuild("smoke_init")
ns.ActionCard.Evaluate()
ns.Companions.RefreshAH()
ns.Companions.RefreshMerchant()
ns.Companions.RefreshTrainer()
ns.Companions.RefreshCraft()
ns.Arrow.OnUpdate(0.05)

-- Exercise DrawerPanel all 4 pages (including new Roadmap page - D-06!)
ns.DrawerPanel.Open("mats")
ns.DrawerPanel.Open("gather")
ns.DrawerPanel.Open("roadmap")
ns.DrawerPanel.Open("settings")
ns.DrawerPanel.Close()

-- Verify D-03 zero Line Region leak in CreateGlyph
local g = ns.Theme.CreateGlyph(_G.UIParent, "dot", 12)
for _ = 1, 30 do
	g:SetKind("lock")
	g:SetKind("check")
	g:SetKind("chevron_left")
	g:SetKind("close")
end
assert(#g._pool <= 7, "D-03 FAILED: CreateGlyph leaked lines, pool=" .. #g._pool)

-- Verify D-02 CreateSmoothScroll updates scroll rect & computes maxScroll
local sc = ns.Theme.CreateSmoothScroll(_G.UIParent)
sc:SetContentHeight(900)
assert(sc:GetMaxScroll() > 0, "D-02 FAILED: SmoothScroll maxScroll must be positive for tall content")

-- Exercise Gathering mode + WorldMap Overlay + Zoom scale re-render (D-07) + Minimap Radar Overlay
ns.FocusCompiler.SetActiveProfession("herbalism")
ns.DrawerPanel.Open("gather")
ns.Arrow.OnUpdate(0.4)

_G.WorldMapFrame.GetMapID = function() return ns.RoutePlanner.GetState().mapID or 1436 end
assert(_G.CraftForgeMapOverlay and _G.CraftForgeMapOverlay._scripts.OnUpdate, "MapOverlay attached")
_G.CraftForgeMapOverlay._scripts.OnUpdate(_G.CraftForgeMapOverlay, 0.05)
_G.WorldMapFrame.GetCanvasScale = function() return 2.2 end
_G.CraftForgeMapOverlay._scripts.OnUpdate(_G.CraftForgeMapOverlay, 0.05) -- must re-render cleanly on zoom!

-- Verify D-08: 6 professions simultaneously in top capsule bar
_G.GetProfessions = function() return 1, 2, 3, 4, 5, 6 end
_G.GetProfessionInfo = function(i)
	local defs = {
		{ "锻造", 136241, 66, 75, 164 },
		{ "草药学", 136246, 87, 150, 182 },
		{ "烹饪", 133971, 45, 75, 185 },
		{ "急救", 135966, 90, 150, 129 },
		{ "钓鱼", 136245, 35, 75, 356 },
		{ "炼金术", 136240, 10, 75, 171 },
	}
	local d = defs[i]
	if d then return d[1], d[2], d[3], d[4], 0, 0, d[5], 0 end
end
ns.FocusCompiler.Rebuild("six_profs")
ns.FocusWindow.Refresh()

assert(_G.CraftForgeMinimapOverlay and _G.CraftForgeMinimapOverlay._scripts.OnUpdate, "MinimapOverlay attached")
_G.CraftForgeMinimapOverlay._scripts.OnUpdate(_G.CraftForgeMinimapOverlay, 0.1)

-- Exercise all 12 professions cleanly
for _, key in ipairs(ns.Professions.Order) do
	ns.FocusCompiler.SetActiveProfession(key)
	ns.FocusWindow.Refresh()
end

-- Exercise slash commands (including C-02 /cf roadmap & V3.0 /cf scan, /cf mode)
_G.SlashCmdList["CRAFTFORGE"]("mats")
_G.SlashCmdList["CRAFTFORGE"]("gather")
_G.SlashCmdList["CRAFTFORGE"]("roadmap")
_G.SlashCmdList["CRAFTFORGE"]("mode")
_G.SlashCmdList["CRAFTFORGE"]("mode")
_G.SlashCmdList["CRAFTFORGE"]("scan")
if ns.PriceEngine then ns.PriceEngine.CancelBulkScan() end
_G.SlashCmdList["CRAFTFORGE"]("settings")
_G.SlashCmdList["CRAFTFORGE"]("prof blacksmithing")
_G.SlashCmdList["CRAFTFORGE"]("ah")
_G.SlashCmdList["CRAFTFORGE"]("arrow")
_G.SlashCmdList["CRAFTFORGE"]("reset")

-- Verify R-02: Arrow automatically hides when entering dungeon/raid instance!
ns.GetDB().ui.arrowShown = true
ns.FocusCompiler.NavigateToAuctioneer()
inInstance = false
ns.Arrow.OnUpdate(0.05)
assert(_G.CraftForgeArrowFrame:IsShown() == true, "R-02 setup: Arrow shown outdoors with waypoint")
inInstance = true
ns.Arrow.OnUpdate(0.05)
assert(_G.CraftForgeArrowFrame:IsShown() == false, "R-02 FAILED: Arrow must auto-hide inside instances")
inInstance = false

-- Verify V3.0.1 Explicit Opt-In Navigation Guard + V3.0.2 Subtle Lag Banner!
ns.FocusCompiler.StopNav(true)
ns.Arrow.OnUpdate(0.05)
ns.ActionCard.Evaluate()
ns.ActionCard.EvaluateLag()
assert(_G.CraftForgeArrowFrame:IsShown() == false, "V3.0.1: Arrow MUST stay hidden when navActive=false")
assert(_G.CraftForgeShoppingRibbon:IsShown() == false, "V3.0.1: Shopping ribbon MUST stay hidden when navActive=false")
assert(_G.CraftForgeLagBanner ~= nil and _G.CraftForgeLagBanner:IsShown() == true, "V3.0.2: Subtle Lag Banner shows while idle when primary profs lag behind Lv22")

-- Now explicitly start navigation -> Arrow & Docked Ribbon activate, Lag Banner auto-hides!
ns.FocusCompiler.StartNav(true)
ns.ActionCard.EvaluateLag()
assert(_G.CraftForgeLagBanner:IsShown() == false, "V3.0.2: Lag Banner auto-hides once active leveling nav starts")
assert(ns.Theme.Colors.bg[1] > ns.Theme.Colors.bg[3], "Obsidian Forge bg must be warm charcoal (R > B, zero navy)")
assert(ns.Theme.Colors.navRoute[2] > ns.Theme.Colors.navRoute[1], "Nav route must be Quenched Jade")
assert(ns.Theme.Colors.gatherRoute[1] > ns.Theme.Colors.gatherRoute[3], "Gather route must be Forge Amber")
assert(_G.CraftForgeShoppingRibbon ~= nil, "Docked Shopping Ribbon frame created")
assert(_G.ProfStarActionCard == nil, "Legacy centered ProfStarActionCard removed")
ns.ActionCard.Reanchor()
_G.AuctionHouseFrame:Hide()
ns.FocusCompiler.SetActiveProfession("blacksmithing")
ns.ActionCard.Evaluate()
assert(_G.CraftForgeShoppingRibbon:IsShown() == true, "Docked Shopping Ribbon shows in Stormwind when navActive=true")
_G.AuctionHouseFrame:Show()
ns.ActionCard.Evaluate()
assert(_G.CraftForgeShoppingRibbon:IsShown() == false, "Docked Shopping Ribbon auto-hides when AH is open")

-- Test /cf stop immediately silences everything
_G.SlashCmdList["CRAFTFORGE"]("stop")
ns.Arrow.OnUpdate(0.05)
assert(ns.FocusCompiler.IsNavActive() == false, "V3.0.1: /cf stop deactivates navigation")
assert(_G.CraftForgeArrowFrame:IsShown() == false, "V3.0.1: /cf stop hides arrow immediately")

-- Verify V3.0.3 Gather Tracking Reminder Banner (Find Herbs / Find Minerals)
herbTrackActive = false
ns.FocusCompiler.StartNav(true)
ns.ActionCard.EvaluateLag()
assert(_G.CraftForgeLagBanner:IsShown() == true, "V3.0.3: Banner shows missing Find Herbs tracking even while navActive=true")
assert(#ns.ActionCard.GetBannerEntries() == 1 and ns.ActionCard.GetBannerEntries()[1].kind == "tracking", "V3.0.3: Banner shows tracking entry while navActive=true")

-- While dead/ghost -> hides tracking reminder cleanly
isDead = true
ns.ActionCard.EvaluateLag()
assert(_G.CraftForgeLagBanner:IsShown() == false, "V3.0.3: Tracking reminder hides while player is dead/ghost")
isDead = false
ns.ActionCard.EvaluateLag()
assert(_G.CraftForgeLagBanner:IsShown() == true, "V3.0.3: Tracking reminder reappears on resurrection")

-- /cf track enables Find Herbs and immediately clears the tracking banner
_G.SlashCmdList["CRAFTFORGE"]("track")
ns.ActionCard.EvaluateLag()
assert(herbTrackActive == true, "V3.0.3: /cf track enables Find Herbs")
assert(_G.CraftForgeLagBanner:IsShown() == false, "V3.0.3: Banner hides immediately once Find Herbs is enabled")
ns.FocusCompiler.StopNav(true)

-- Verify V3.1.0 AH Sidebar 1-Button Buy States & CraftBar 1-Click Craft
_G.AuctionHouseFrame:Show()
ns.FocusCompiler.SetActiveProfession("blacksmithing")
ns.Companions.RefreshAH()
assert(_G.CraftForgeAuctionSidebar and _G.CraftForgeAuctionSidebar:IsShown() == true, "V3.1.0: AH Sidebar shows with upgraded 1-button buy hero")
_G.AuctionHouseFrame:Hide()
ns.Companions.RefreshCraft()

-- Verify V3.2.0 Live Road MapOverlay + Continuous Minimap Road Line
_G.Polestar_NavEngine = {
	Available = function() return true end,
	Sight = function() return false end,
	Find = function(_, from, to, cb)
		cb({
			from,
			{ x = (from.x + to.x) * 0.5, y = from.y },
			{ x = (from.x + to.x) * 0.5, y = to.y },
			to,
		}, 120, { yards = 120 })
	end,
	Cancel = function() end,
}
ns.FocusCompiler.StartNav(true)
ns.FocusCompiler.NavigateToAuctioneer()
ns.NavBridge.Update(true)
assert(ns.NavBridge.GetState().isRoadPath == true, "V3.2.0: Smoke test resolves road path")
_G.WorldMapFrame.GetMapID = function() return 1453 end
_G.CraftForgeMapOverlay._scripts.OnUpdate(_G.CraftForgeMapOverlay, 0.30)
_G.CraftForgeMinimapOverlay._scripts.OnUpdate(_G.CraftForgeMinimapOverlay, 0.10)
_G.Polestar_NavEngine = nil
ns.FocusCompiler.StopNav(true)

if #errors > 0 then
	for _, e in ipairs(errors) do io.stderr:write("CAPTURED ERROR: " .. e .. "\n") end
	os.exit(1)
end
print(string.format("CraftForge v0.1.0 Smoke Test: PASSED (%d files, Obsidian Forge UI, Smart Road Nav + Auto-Reroute, 1-Button AH Buy, Opt-In Nav Guard, Tracking Reminder, 12 profs, 0 errors)", #tocFiles))
