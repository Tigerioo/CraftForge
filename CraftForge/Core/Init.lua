-- CraftForge Core/Init.lua
-- Addon namespace, SavedVariables (v2 migration + GUID-keyed for Forever 1.60.1), event bus, slash commands.

local ADDON_NAME, ns = ...

local CraftForge = {}
ns.AddonName = ADDON_NAME
ns.Version = "0.1.0"
ns.CraftForge = CraftForge
_G.CraftForge = CraftForge

local type, pairs, ipairs, pcall, tostring = type, pairs, ipairs, pcall, tostring
local tremove = table.remove

---------------------------------------------------------------------------
-- Default Settings (V2)
---------------------------------------------------------------------------

local DEFAULT_ACCOUNT = {
	version = 2,
	ui = {
		shown = true,
		locked = false,
		scale = 1.0,
		alpha = 0.94,
		point = { "TOPRIGHT", "UIParent", "TOPRIGHT", -36, -140 },
		arrowPoint = { "TOP", "UIParent", "TOP", 0, -100 },
		lagPoint = { "TOP", "UIParent", "TOP", 0, -52 },
		arrowShown = true,
		arrowCompact = false,
		arrowScale = 1.0,
		minimapAngle = 215,
		minimapHidden = false,
		drawerTab = "mats", -- "mats" | "gather" | "roadmap" | "settings"
		soundCues = true,
	},
	nav = {
		usePolestarNav = true,
		showWorldMapRoute = true,
		showWorldMapNodes = true,
		showMinimapRadar = true,
		includeUnderwater = false,
		fishingPatrolMode = false, -- false = stationary fishing (default), true = coastal fish-school patrol loop
		arrivalYards = 16,
		gatherArrivalYards = 20,
		nodeCooldownSec = 240,
		routeLineWidth = 4,
	},
	mats = {
		includeBank = true,
		combineProfs = false, -- true = merge all learned crafting/secondary profs in shopping list
		bufferMultiplier = 1.15,
		scope = "stage",      -- "stage" (next tier cap) | "all" (to 300)
		planMode = "dynamic", -- "dynamic" (DP min-cost + bag stock) | "static" (curated Forever baseline)
	},
	prompts = {
		cityAHCard = true,
		cityVendorCard = true,
		lagReminder = true,
		lagIncludeSecondary = false,
		trackingReminder = true,
		autoAdvance = true,
	},
	prices = {},       -- [itemID] = { price = copper, seenAt = timestamp, unlisted = bool }
	vendorPrices = {}, -- [itemID] = copper (observed live from merchants)
}

local DEFAULT_CHAR = {
	activeProf = nil,
	activeGatherZone = nil,
	navActive = false, -- Explicit opt-in: never show arrow/map/radar until player starts leveling!
	gatherVisited = {},
	skippedSteps = {},
	bankCache = {},
	dismissedPrompts = {},
}

local function deepCopy(src)
	if type(src) ~= "table" then return src end
	local out = {}
	for k, v in pairs(src) do
		out[k] = deepCopy(v)
	end
	return out
end

local function mergeDefaults(dst, defaults)
	if type(dst) ~= "table" then dst = {} end
	for k, v in pairs(defaults) do
		if dst[k] == nil then
			dst[k] = deepCopy(v)
		elseif type(v) == "table" and type(dst[k]) == "table" then
			mergeDefaults(dst[k], v)
		end
	end
	return dst
end

---------------------------------------------------------------------------
-- Internal Message Bus
---------------------------------------------------------------------------

local listeners = {}

function ns.On(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return end
	local list = listeners[event]
	if not list then
		list = {}
		listeners[event] = list
	end
	for i = 1, #list do
		if list[i] == fn then return end
	end
	list[#list + 1] = fn
end

function ns.Off(event, fn)
	local list = listeners[event]
	if not list then return end
	for i = #list, 1, -1 do
		if list[i] == fn then tremove(list, i) end
	end
end

function ns.Fire(event, ...)
	local list = listeners[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], ...)
		if not ok and ns.Debug then
			ns.Debug("Event error [" .. tostring(event) .. "]: " .. tostring(err))
		end
	end
end

---------------------------------------------------------------------------
-- Chat Output & Debug
---------------------------------------------------------------------------

local PREFIX = "|cffE08E45[匠途工坊]|r "

function ns.Print(msg)
	if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
		DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
	end
end

ns.debugMode = false
function ns.Debug(msg)
	if ns.debugMode then
		ns.Print("|cffB8ABA0[Debug]|r " .. tostring(msg))
	end
end

---------------------------------------------------------------------------
-- WoW Event Dispatcher
---------------------------------------------------------------------------

local wowHandlers = {}
local eventFrame

if type(CreateFrame) == "function" then
	eventFrame = CreateFrame("Frame")
	eventFrame:SetScript("OnEvent", function(_, event, ...)
		local list = wowHandlers[event]
		if not list then return end
		for i = 1, #list do
			local ok, err = pcall(list[i], event, ...)
			if not ok then
				ns.Debug("WoW event error [" .. tostring(event) .. "]: " .. tostring(err))
			end
		end
	end)
end

function ns.RegisterEvent(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return end
	local list = wowHandlers[event]
	if not list then
		list = {}
		wowHandlers[event] = list
		if eventFrame then
			pcall(eventFrame.RegisterEvent, eventFrame, event)
		end
	end
	list[#list + 1] = fn
end

-- Offline unit-test hook to dispatch WoW events synchronously when eventFrame is absent
function ns._testFireWoWEvent(event, ...)
	local list = wowHandlers[event]
	if not list then return end
	for i = 1, #list do
		list[i](event, ...)
	end
end

function ns.After(delay, fn)
	if type(fn) ~= "function" then return end
	if C_Timer and C_Timer.After then
		C_Timer.After(delay or 0, fn)
	else
		fn()
	end
end

---------------------------------------------------------------------------
-- SavedVariables Initialization & V1->V2 Migration
---------------------------------------------------------------------------

function ns.GetCharKey()
	local C = ns.Compat
	if C and C.GetPlayerGUID then
		local guid = C.GetPlayerGUID()
		if guid then return guid end
	end
	local name = C and C.GetPlayerName and C.GetPlayerName() or "Unknown"
	return "Char:" .. name
end

function ns.InitDB()
	if type(CraftForgeDB) ~= "table" then
		CraftForgeDB = {}
	end
	mergeDefaults(CraftForgeDB, DEFAULT_ACCOUNT)
	CraftForgeDB.version = 2
	if type(CraftForgeDB.chars) ~= "table" then
		CraftForgeDB.chars = {}
	end
	local key = ns.GetCharKey()
	CraftForgeDB.chars[key] = mergeDefaults(CraftForgeDB.chars[key], DEFAULT_CHAR)
	ns.db = CraftForgeDB
	ns.charDB = CraftForgeDB.chars[key]
end

function ns.GetDB()
	if not ns.db then ns.InitDB() end
	return ns.db, ns.charDB
end

---------------------------------------------------------------------------
-- Addon Compartment & Slash Commands
---------------------------------------------------------------------------

function CraftForge_OnAddonCompartmentClick()
	if ns.FocusWindow and ns.FocusWindow.Toggle then
		ns.FocusWindow.Toggle()
	end
end

local function handleSlash(msg)
	local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	if cmd == "" or cmd == "show" or cmd == "toggle" then
		if ns.FocusWindow and ns.FocusWindow.Toggle then ns.FocusWindow.Toggle() end
	elseif cmd == "arrow" then
		local db = ns.GetDB()
		db.ui.arrowShown = not db.ui.arrowShown
		if db.ui.arrowShown and ns.FocusCompiler and not ns.FocusCompiler.IsNavActive() then
			ns.FocusCompiler.StartNav(true)
		else
			ns.Fire("NAV_CHANGED")
		end
		ns.Print("方向箭头已" .. (db.ui.arrowShown and "开启" or "关闭"))
	elseif cmd == "nav" then
		if ns.FocusCompiler then ns.FocusCompiler.ToggleNav() end
	elseif cmd == "start" then
		if ns.FocusCompiler then ns.FocusCompiler.StartNav() end
	elseif cmd == "stop" then
		if ns.FocusCompiler then ns.FocusCompiler.StopNav() end
	elseif cmd == "mats" or cmd == "buy" then
		if ns.DrawerPanel then ns.DrawerPanel.Open("mats") end
	elseif cmd == "gather" or cmd == "route" then
		if ns.DrawerPanel then ns.DrawerPanel.Open("gather") end
	elseif cmd == "roadmap" or cmd == "steps" then
		if ns.DrawerPanel then ns.DrawerPanel.Open("roadmap") end
	elseif cmd == "settings" or cmd == "config" then
		if ns.DrawerPanel then ns.DrawerPanel.Open("settings") end
	elseif cmd == "ah" then
		if ns.FocusCompiler and ns.FocusCompiler.NavigateToAuctioneer then
			ns.FocusCompiler.NavigateToAuctioneer()
		end
	elseif cmd == "scan" then
		if ns.AuctionHelper and ns.AuctionHelper.IsAHOpen() then
			local st = ns.FocusCompiler and ns.FocusCompiler.GetState()
			if st and st.profDef and st.profDef.category ~= "gathering" and ns.PriceEngine then
				local db = ns.GetDB()
				local target = ns.MaterialCalc.GetScopeTarget(st.skill or 1, st.maxCap or 75, db.mats.scope)
				ns.PriceEngine.StartBulkScan(st.activeProf, st.skill or 1, target)
			else
				ns.Print("请先切换到制造/辅助专业后再扫描材料物价。")
			end
		else
			ns.Print("拍卖行未打开，已为你导航至最近拍卖师。")
			if ns.FocusCompiler and ns.FocusCompiler.NavigateToAuctioneer then
				ns.FocusCompiler.NavigateToAuctioneer()
			end
		end
	elseif cmd == "mode" then
		local db = ns.GetDB()
		db.mats.planMode = (db.mats.planMode == "static") and "dynamic" or "static"
		ns.Print("冲级规划模式已切换为：" .. ((db.mats.planMode == "dynamic") and "智能最省金（动态DP+存货优先）" or "经典固定路线"))
		if ns.FocusCompiler then ns.FocusCompiler.Rebuild("mode_toggle") end
	elseif cmd == "track" then
		local C = ns.Compat
		local st = ns.FocusCompiler and ns.FocusCompiler.GetState()
		local learned = (st and st.learnedProfs) or (C and C.GetPlayerProfessions and C.GetPlayerProfessions()) or {}
		local navOn = ns.FocusCompiler and ns.FocusCompiler.IsNavActive and ns.FocusCompiler.IsNavActive() or false
		local missing = C and C.GetMissingGatherTrackings and C.GetMissingGatherTrackings(learned, st and st.activeProf, navOn) or {}
		if #missing == 0 then
			if learned.herbalism or learned.mining then
				ns.Print("采集追踪 Buff 已正常开启。")
			else
				ns.Print("当前角色未学习草药学或采矿。")
			end
		else
			local m = missing[1]
			if C.EnableGatherTracking(m.key) then
				ns.Print("已一键开启【" .. m.trackName .. "】追踪。")
			else
				ns.Print("未开启【" .. m.trackName .. "】，请在小地图放大镜菜单中勾选。")
			end
		end
		if ns.ActionCard and ns.ActionCard.EvaluateLag then
			ns.After(0.15, ns.ActionCard.EvaluateLag)
		end
	elseif cmd == "reset" then
		local db, charDB = ns.GetDB()
		charDB.skippedSteps = {}
		charDB.gatherVisited = {}
		charDB.dismissedPrompts = {}
		charDB.activeGatherZone = nil
		charDB.navActive = false
		db.prompts.cityAHCard = true
		db.prompts.cityVendorCard = true
		db.prompts.lagReminder = true
		db.prompts.trackingReminder = true
		db.ui.point = deepCopy(DEFAULT_ACCOUNT.ui.point)
		db.ui.arrowPoint = deepCopy(DEFAULT_ACCOUNT.ui.arrowPoint)
		db.ui.lagPoint = deepCopy(DEFAULT_ACCOUNT.ui.lagPoint)
		if ns.FocusWindow and ns.FocusWindow.ResetPosition then ns.FocusWindow.ResetPosition() end
		if ns.Arrow and ns.Arrow.ResetPosition then ns.Arrow.ResetPosition() end
		if ns.ActionCard and ns.ActionCard.ResetLagPosition then ns.ActionCard.ResetLagPosition() end
		ns.Fire("STATE_DIRTY", "reset")
		ns.Print("已重置窗口位置、跳过记录、主城提醒与采集冷却。")
	elseif cmd == "debug" then
		ns.debugMode = not ns.debugMode
		ns.Print("调试日志：" .. (ns.debugMode and "开启" or "关闭"))
	elseif cmd == "prof" and rest ~= "" then
		if ns.FocusCompiler and ns.FocusCompiler.SetActiveProfession then
			if ns.FocusCompiler.SetActiveProfession(rest:lower()) then
				ns.Print("已切换专业：" .. rest)
			else
				ns.Print("未识别专业标识：" .. rest)
			end
		end
	else
		ns.Print("命令：/cf（开关指引仪）、/cf start（开启冲级导航）、/cf stop（停止全部导航）、/cf track（检查/一键开启采药采矿追踪）、/cf mats（材料抽屉）、/cf gather（选区路线）、/cf roadmap（全步总览）、/cf scan（扫描AH物价）、/cf mode（切智能省金/固定路线）、/cf settings（设置）、/cf ah（带我去拍卖师）、/cf arrow（开关箭头）、/cf prof <专业>（切换专业）、/cf reset（重置）")
	end
end

if _G.SlashCmdList then
	_G.SLASH_CRAFTFORGE1 = "/craftforge"
	_G.SLASH_CRAFTFORGE2 = "/cf"
	_G.SlashCmdList["CRAFTFORGE"] = handleSlash
end

ns.RegisterEvent("PLAYER_LOGIN", function()
	ns.InitDB()
	ns.Fire("ADDON_READY")
	ns.After(0.8, function()
		ns.Fire("STATE_DIRTY", "login")
	end)
end)

CraftForge.ns = ns
CraftForge.Version = ns.Version
