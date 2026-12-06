-- CraftForge Core/Compat.lua
-- WoW: Forever (1.60.1 / Interface 16001) safe client API wrappers.
-- Guards against retail-style combat secret values (issecretvalue), provides tracking detection,
-- minimap projection helpers, trainer & crafting frame helpers, and sound cues.

local _, ns = ...

local Compat = {}
ns.Compat = Compat

local type, tonumber, tostring, pcall, pairs, ipairs = type, tonumber, tostring, pcall, pairs, ipairs
local floor, abs, sqrt = math.floor, math.abs, math.sqrt

---------------------------------------------------------------------------
-- Secret Value & Safety Guards
---------------------------------------------------------------------------

local function isSecret(v)
	return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end
Compat.IsSecret = isSecret

local function readable(v)
	if isSecret(v) then return nil end
	return v
end
Compat.Readable = readable

local function finite(v)
	return type(v) == "number" and not isSecret(v) and v == v and v > -math.huge and v < math.huge
end
Compat.Finite = finite

function Compat.InCombat()
	if InCombatLockdown and InCombatLockdown() then return true end
	local c = readable(UnitAffectingCombat and UnitAffectingCombat("player"))
	return c and true or false
end

function Compat.Now()
	if GetServerTime then
		local ok, t = pcall(GetServerTime)
		if ok and finite(t) then return t end
	end
	if time then return time() end
	return 0
end

function Compat.GetTime()
	if GetTime then
		local ok, t = pcall(GetTime)
		if ok and finite(t) then return t end
	end
	return os.clock and os.clock() or 0
end

function Compat.PlayCue(soundKit)
	local db = ns.GetDB and ns.GetDB()
	if db and db.ui and db.ui.soundCues == false then return end
	if PlaySound then
		pcall(PlaySound, soundKit or 8959)
	end
end

---------------------------------------------------------------------------
-- Player Identity & Status
---------------------------------------------------------------------------

function Compat.GetPlayerGUID()
	if not UnitGUID then return nil end
	local ok, g = pcall(UnitGUID, "player")
	if ok and type(g) == "string" and not isSecret(g) and g ~= "" then return g end
	return nil
end

function Compat.GetPlayerName()
	if not UnitName then return "冒险者" end
	local ok, name = pcall(UnitName, "player")
	if ok and type(name) == "string" and not isSecret(name) and name ~= "" then return name end
	return "冒险者"
end

function Compat.GetPlayerFaction()
	if not UnitFactionGroup then return "Alliance" end
	local ok, fac = pcall(UnitFactionGroup, "player")
	fac = ok and readable(fac) or nil
	if fac == "Alliance" or fac == "Horde" then return fac end
	return "Alliance"
end

function Compat.GetPlayerLevel()
	if not UnitLevel then return 1 end
	local ok, lv = pcall(UnitLevel, "player")
	if ok and finite(lv) and lv >= 1 then return floor(lv) end
	return 1
end

function Compat.GetPlayerFacing()
	if not GetPlayerFacing then return nil end
	local ok, f = pcall(GetPlayerFacing)
	if ok and finite(f) then return f end
	return nil
end

function Compat.IsIndoors()
	if not IsIndoors then return false end
	local ok, v = pcall(IsIndoors)
	v = ok and readable(v) or false
	return v and true or false
end

function Compat.IsInInstance()
	if not IsInInstance then return false end
	local ok, inside, kind = pcall(IsInInstance)
	if ok and inside then return true, kind end
	return false
end

function Compat.IsDeadOrGhost()
	if not UnitIsDeadOrGhost then return false end
	local ok, dead = pcall(UnitIsDeadOrGhost, "player")
	dead = ok and readable(dead) or false
	return dead and true or false
end

function Compat.GetMoney()
	if not GetMoney then return 0 end
	local ok, m = pcall(GetMoney)
	return (ok and finite(m)) and m or 0
end

---------------------------------------------------------------------------
-- Minimap Tracking Detection & 1-Click Enable (Find Herbs 2383 / Find Minerals 2580)
---------------------------------------------------------------------------

local TRACKING_SPELLS = {
	herbalism = { spellID = 2383, profName = "草药学", trackName = "寻找草药", enName = "Find Herbs",    icon = 133939, iconHint = "Flower_02" },
	mining    = { spellID = 2580, profName = "采矿",   trackName = "寻找矿物", enName = "Find Minerals", icon = 136025, iconHint = "Earthquake" },
}
Compat.TrackingSpecs = TRACKING_SPELLS

local function hasTrackingAura(spellID)
	if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
		local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
		if ok and readable(aura) ~= nil then return true end
	end
	if AuraUtil and AuraUtil.FindAuraByName then
		for _, meta in pairs(TRACKING_SPELLS) do
			if meta.spellID == spellID then
				local ok, name = pcall(AuraUtil.FindAuraByName, meta.trackName, "player", "HELPFUL")
				if ok and readable(name) ~= nil then return true end
				break
			end
		end
	end
	return false
end

local function matchesTrackingTexture(tex, meta)
	tex = readable(tex)
	if tex == nil then return false end
	if tex == meta.icon then return true end
	if type(tex) == "string" and meta.iconHint and tex:find(meta.iconHint, 1, true) then
		return true
	end
	return false
end

local function knowsTrackingSpell(spellID)
	if C_Spell and C_Spell.IsSpellKnown then
		local ok, v = pcall(C_Spell.IsSpellKnown, spellID)
		if ok and readable(v) == true then return true end
	end
	if IsPlayerSpell then
		local ok, v = pcall(IsPlayerSpell, spellID)
		if ok and readable(v) == true then return true end
	end
	if IsSpellKnown then
		local ok, v = pcall(IsSpellKnown, spellID)
		if ok and readable(v) == true then return true end
	end
	return false
end

-- Returns: active (bool), trackingIndex (number|nil), known (bool), meta (table|nil)
function Compat.GetGatherTrackingState(profKey, learnedHint)
	local meta = TRACKING_SPELLS[profKey]
	if not meta then return true, nil, true, nil end
	local spellID = meta.spellID
	local active, idx, known = false, nil, false

	local M = C_Minimap
	if M and M.GetNumTrackingTypes and M.GetTrackingInfo then
		local okN, n = pcall(M.GetNumTrackingTypes)
		n = okN and readable(n) or 0
		for i = 1, (finite(n) and n or 0) do
			local okI, info = pcall(M.GetTrackingInfo, i)
			if okI and type(info) == "table" then
				local sid = readable(info.spellID)
				local nm = readable(info.name)
				local tex = readable(info.texture)
				if sid == spellID or nm == meta.trackName or nm == meta.enName or matchesTrackingTexture(tex, meta) then
					idx = i
					known = true
					if readable(info.active) == true then active = true end
					break
				end
			end
		end
	end

	-- Fallback 1: check player aura/buff (in case client/server exposes Find Herbs/Minerals as a buff)
	if not active and hasTrackingAura(spellID) then
		active = true
		known = true
	end

	-- Fallback 2: legacy Classic GetTrackingTexture()
	if not active and type(GetTrackingTexture) == "function" then
		local okT, tex = pcall(GetTrackingTexture)
		if okT and matchesTrackingTexture(tex, meta) then
			active = true
			known = true
		end
	end

	-- Fallback 3: player knows spell or learned the gathering profession
	if not known and (learnedHint or knowsTrackingSpell(spellID)) then
		known = true
	end

	return active, idx, known, meta
end

function Compat.EnableGatherTracking(profKey)
	local active, idx = Compat.GetGatherTrackingState(profKey, true)
	if active then return true end
	if idx and C_Minimap and C_Minimap.SetTracking then
		local ok = pcall(C_Minimap.SetTracking, idx, true)
		if ok then
			Compat.PlayCue(8959)
			ns.Fire("STATE_DIRTY", "tracking_enabled")
			return true
		end
	end
	return false
end

-- Compute which learned gathering professions currently lack Find Herbs / Find Minerals tracking.
-- Handles single gatherers (always warn when off) AND dual gatherers (warn both if neither is on;
-- if one is already on while idle, do not loop-nag on Classic single-track servers; if actively
-- navigating the OTHER gathering profession, remind to switch!).
function Compat.GetMissingGatherTrackings(learnedProfs, activeProf, navActive)
	if type(learnedProfs) ~= "table" then return {} end
	local hasHerb = learnedProfs.herbalism ~= nil
	local hasMine = learnedProfs.mining ~= nil
	if not hasHerb and not hasMine then return {} end

	local herbOn, herbIdx, herbKnown, herbMeta = false, nil, false, TRACKING_SPELLS.herbalism
	local mineOn, mineIdx, mineKnown, mineMeta = false, nil, false, TRACKING_SPELLS.mining
	if hasHerb then
		herbOn, herbIdx, herbKnown, herbMeta = Compat.GetGatherTrackingState("herbalism", true)
	end
	if hasMine then
		mineOn, mineIdx, mineKnown, mineMeta = Compat.GetGatherTrackingState("mining", true)
	end

	local function makeEntry(key, idx, meta, switching)
		return {
			key = key,
			profName = meta.profName,
			trackName = meta.trackName,
			spellID = meta.spellID,
			icon = meta.icon,
			trackingIndex = idx,
			switching = switching and true or false,
		}
	end

	local out = {}
	if hasHerb and hasMine then
		-- Dual gatherer
		if not herbOn and not mineOn then
			-- Neither active: put activeProf first for convenience
			if activeProf == "mining" then
				if mineKnown then out[#out + 1] = makeEntry("mining", mineIdx, mineMeta, false) end
				if herbKnown then out[#out + 1] = makeEntry("herbalism", herbIdx, herbMeta, false) end
			else
				if herbKnown then out[#out + 1] = makeEntry("herbalism", herbIdx, herbMeta, false) end
				if mineKnown then out[#out + 1] = makeEntry("mining", mineIdx, mineMeta, false) end
			end
		elseif navActive then
			-- One is on, but player is actively gathering the OTHER profession -> remind to switch!
			if activeProf == "herbalism" and herbKnown and not herbOn then
				out[#out + 1] = makeEntry("herbalism", herbIdx, herbMeta, true)
			elseif activeProf == "mining" and mineKnown and not mineOn then
				out[#out + 1] = makeEntry("mining", mineIdx, mineMeta, true)
			end
		end
	else
		-- Single gatherer: remind whenever their tracking buff is off
		if hasHerb and herbKnown and not herbOn then
			out[#out + 1] = makeEntry("herbalism", herbIdx, herbMeta, false)
		end
		if hasMine and mineKnown and not mineOn then
			out[#out + 1] = makeEntry("mining", mineIdx, mineMeta, false)
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Minimap Radius & Rotation Helpers (Forever 1.60.1 verified)
---------------------------------------------------------------------------

local OUTDOOR_DIAM = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR_DIAM  = { [0] = 300, 240, 180, 120, 80, 50 }

function Compat.GetMinimapRadiusYards()
	local zoom = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
	local diam = (Compat.IsIndoors() and INDOOR_DIAM or OUTDOOR_DIAM)[zoom] or OUTDOOR_DIAM[0]
	return diam * 0.5
end

function Compat.IsMinimapRotating()
	if not GetCVar or GetCVar("rotateMinimap") ~= "1" then return false end
	if C_Minimap and C_Minimap.IsRotateMinimapIgnored and C_Minimap.IsRotateMinimapIgnored() then
		return false
	end
	return true
end

---------------------------------------------------------------------------
-- Map & World Coordinate Conversions
---------------------------------------------------------------------------

local scratchVec
local function makeVec(x, y)
	if not scratchVec then
		scratchVec = (type(CreateVector2D) == "function") and CreateVector2D(0, 0) or {}
	end
	scratchVec.x = x
	scratchVec.y = y
	return scratchVec
end

local function readXY(v)
	if not v or isSecret(v) then return nil, nil end
	if type(v.GetXY) == "function" then
		local ok, x, y = pcall(v.GetXY, v)
		if ok then return readable(x), readable(y) end
		return nil, nil
	end
	return readable(v.x), readable(v.y)
end

function Compat.GetPlayerMapPosition()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
	local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
	mapID = okM and readable(mapID) or nil
	if not finite(mapID) then return nil end
	local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
	if not okP or not pos or isSecret(pos) then return mapID, nil, nil end
	local x, y = readXY(pos)
	if not (finite(x) and finite(y)) or (x == 0 and y == 0) then
		return mapID, nil, nil
	end
	return mapID, x * 100, y * 100
end

function Compat.GetMapName(uiMapID)
	if ns.Zones and ns.Zones.GetName then
		local zh = ns.Zones.GetName(uiMapID)
		if zh then return zh end
	end
	if C_Map and C_Map.GetMapInfo and uiMapID then
		local ok, info = pcall(C_Map.GetMapInfo, uiMapID)
		if ok and info and type(info.name) == "string" and info.name ~= "" then
			return info.name
		end
	end
	return "地图 " .. tostring(uiMapID or "?")
end

function Compat.MapToWorld(uiMapID, xPct, yPct)
	if not (finite(uiMapID) and finite(xPct) and finite(yPct)) then return nil end
	if not (C_Map and C_Map.GetWorldPosFromMapPos) then return nil end
	local ok, contID, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, makeVec(xPct / 100, yPct / 100))
	if not ok or not contID or not pos then return nil end
	local wx, wy = readXY(pos)
	if not (finite(contID) and finite(wx) and finite(wy)) then return nil end
	return contID, wx, wy
end

local boundsCache = {}
local function getMapBounds(uiMapID)
	local b = boundsCache[uiMapID]
	if b ~= nil then return b or nil end
	b = false
	local c1, top, left = Compat.MapToWorld(uiMapID, 0, 0)
	local c2, bottom, right = Compat.MapToWorld(uiMapID, 100, 100)
	if c1 and c1 == c2 and top ~= bottom and left ~= right then
		b = { c = c1, top = top, bottom = bottom, left = left, right = right }
	end
	boundsCache[uiMapID] = b
	return b or nil
end

function Compat.WorldToMap(continentID, wx, wy, uiMapID)
	if not (finite(continentID) and finite(wx) and finite(wy) and finite(uiMapID)) then return nil end
	if C_Map and C_Map.GetMapPosFromWorldPos then
		local ok, map, pos = pcall(C_Map.GetMapPosFromWorldPos, continentID, makeVec(wx, wy), uiMapID)
		if ok and map == uiMapID and pos then
			local x, y = readXY(pos)
			if finite(x) and finite(y) then
				return x * 100, y * 100
			end
		end
	end
	local b = getMapBounds(uiMapID)
	if not b or b.c ~= continentID then return nil end
	return (wy - b.left) / (b.right - b.left) * 100, (wx - b.top) / (b.bottom - b.top) * 100
end

function Compat.GetPlayerWorldPosition()
	if UnitPosition then
		local ok, wx, wy, wz, inst = pcall(UnitPosition, "player")
		if ok and finite(wx) and finite(wy) and finite(inst) then
			return inst, wx, wy, finite(wz) and wz or nil
		end
	end
	local mapID, x, y = Compat.GetPlayerMapPosition()
	if mapID and x and y then
		return Compat.MapToWorld(mapID, x, y)
	end
	return nil
end

function Compat.WorldDistance(c1, wx1, wy1, c2, wx2, wy2)
	if not (c1 and c2 and c1 == c2 and finite(wx1) and finite(wy1) and finite(wx2) and finite(wy2)) then
		return nil
	end
	local dx, dy = wx2 - wx1, wy2 - wy1
	return sqrt(dx * dx + dy * dy)
end

function Compat.GetMapSizeYards(uiMapID)
	local b = getMapBounds(uiMapID)
	if b then
		return abs(b.right - b.left), abs(b.bottom - b.top)
	end
	return 3000, 2000
end

---------------------------------------------------------------------------
-- Professions, Recipes & Trainer Helpers
---------------------------------------------------------------------------

local SKILL_LINE_BY_KEY = {
	alchemy = 171, blacksmithing = 164, enchanting = 333, engineering = 202,
	leatherworking = 165, tailoring = 197, mining = 186, herbalism = 182,
	skinning = 393, cooking = 185, firstaid = 129, fishing = 356,
}

local KEY_BY_SKILL_LINE = {}
for k, id in pairs(SKILL_LINE_BY_KEY) do KEY_BY_SKILL_LINE[id] = k end
Compat.SKILL_LINE_BY_KEY = SKILL_LINE_BY_KEY
Compat.KEY_BY_SKILL_LINE = KEY_BY_SKILL_LINE

function Compat.GetPlayerProfessions()
	local result = {}
	if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
		local ok, p1, p2, p3, p4, p5, p6 = pcall(GetProfessions)
		if ok then
			local slots = { p1, p2, p3, p4, p5, p6 }
			for i = 1, 6 do
				local idx = readable(slots[i])
				if finite(idx) and idx > 0 then
					local okI, name, icon, rank, maxRank, _, _, skillID, modifier = pcall(GetProfessionInfo, idx)
					skillID = okI and readable(skillID) or nil
					local key = skillID and KEY_BY_SKILL_LINE[skillID]
					if key then
						result[key] = {
							key = key, skillID = skillID,
							name = readable(name) or key,
							icon = readable(icon),
							rank = finite(rank) and rank or 0,
							maxRank = finite(maxRank) and maxRank or 75,
							modifier = finite(modifier) and modifier or 0,
						}
					end
				end
			end
		end
	end
	if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
		for key, skillID in pairs(SKILL_LINE_BY_KEY) do
			if not result[key] then
				local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, skillID)
				if ok and type(info) == "table" and not info.isHeader then
					local r = tonumber(readable(info.rank)) or 0
					local m = tonumber(readable(info.maxRank)) or 0
					if r > 0 or m > 0 then
						result[key] = {
							key = key, skillID = skillID,
							name = readable(info.name) or key,
							rank = r, maxRank = m, modifier = 0,
						}
					end
				end
			end
		end
	end
	return result
end

function Compat.IsRecipeKnown(spellID)
	if not finite(spellID) then return false end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
		if ok and type(info) == "table" and info.learned then return true end
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
		if ok and known then return true end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, spellID)
		if ok and known then return true end
	end
	if IsSpellKnown then
		local ok, known = pcall(IsSpellKnown, spellID)
		if ok and known then return true end
	end
	return false
end

function Compat.OpenProfession(profKey)
	if Compat.InCombat() then
		ns.Print("战斗中无法打开专业窗口。")
		return false
	end
	local skillID = SKILL_LINE_BY_KEY[profKey]
	if skillID and C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
		local ok = pcall(C_TradeSkillUI.OpenTradeSkill, skillID)
		if ok then return true end
	end
	local def = ns.Professions and ns.Professions.Get(profKey)
	if def and def.name and CastSpellByName then
		local ok = pcall(CastSpellByName, def.name)
		if ok then return true end
	end
	if def and def.spellID and CastSpellByID then
		local ok = pcall(CastSpellByID, def.spellID)
		if ok then return true end
	end
	return false
end

-- Verified Forever 1.60.1 ProfessionsFrame + TradeSkillUI protocol (fixes D-09!):
-- Passes recipeInfo table to ProfessionsFrame.CraftingPage:SelectRecipe(info) and auto-fills repeat count!
function Compat.SelectRecipe(spellID, desiredCount)
	if not finite(spellID) then return false end
	local CUI = C_TradeSkillUI
	local selected = false

	-- 1. Modern Forever ProfessionsFrame.CraftingPage path
	local pf = _G.ProfessionsFrame
	local cp = pf and pf.CraftingPage
	if pf and pf.IsShown and pf:IsShown() and cp then
		if cp.IsShown and not cp:IsShown() and _G.EventRegistry and _G.EventRegistry.TriggerEvent then
			pcall(_G.EventRegistry.TriggerEvent, _G.EventRegistry, "Professions.ShowSelectedCraftingPage")
		end
		-- Clear search filter so recipe is selectable
		local search = cp.RecipeList and cp.RecipeList.SearchBox
		if search and search.GetText and search.SetText and search:GetText() ~= "" then
			pcall(search.SetText, search, "")
		end
		if cp.SelectRecipe and CUI and CUI.GetRecipeInfo then
			local ok, info = pcall(CUI.GetRecipeInfo, spellID)
			if ok and type(info) == "table" then
				local okS = pcall(cp.SelectRecipe, cp, info)
				if okS then selected = true end
			end
		end
		-- Auto-fill craft quantity box (clamped to max craftable in bags)
		if desiredCount and desiredCount > 0 then
			local function fillCount()
				local box = cp.CreateMultipleInputBox
				if not (box and box.SetValue) then return end
				local cnt = math.max(1, math.floor(desiredCount))
				if box.GetMaxValue then
					local okM, maxV = pcall(box.GetMaxValue, box)
					maxV = okM and tonumber(maxV) or nil
					if maxV and maxV > 0 then cnt = math.min(cnt, maxV) end
				end
				pcall(box.SetValue, box, cnt)
			end
			fillCount()
			if ns.After then ns.After(0.12, fillCount) end
		end
		if selected then return true end
	end

	-- 2. Classic TradeSkillUI fallback
	if CUI and CUI.SetSelectedRecipe then
		local ok = pcall(CUI.SetSelectedRecipe, spellID)
		if ok then
			selected = true
			if desiredCount and desiredCount > 0 and CUI.SetRecipeRepeatCount then
				pcall(CUI.SetRecipeRepeatCount, spellID, math.max(1, math.floor(desiredCount)))
			end
		end
	end
	return selected
end

-- Hardware-click 1-click recipe craft (selects recipe, fills exact count, and starts crafting!)
function Compat.CraftRecipe(spellID, desiredCount)
	if not finite(spellID) then return false end
	if Compat.InCombat() then
		ns.Print("战斗中无法制作物品。")
		return false
	end
	local cnt = math.max(1, math.floor(tonumber(desiredCount) or 1))
	Compat.SelectRecipe(spellID, cnt)

	local CUI = C_TradeSkillUI
	if CUI and CUI.CraftRecipe then
		-- Clamp to real numAvailable when client exposes it
		if CUI.GetRecipeInfo then
			local okI, info = pcall(CUI.GetRecipeInfo, spellID)
			if okI and type(info) == "table" and finite(info.numAvailable) and info.numAvailable > 0 then
				cnt = math.min(cnt, info.numAvailable)
			end
		end
		local ok = pcall(CUI.CraftRecipe, spellID, cnt)
		if ok then return true end
	end
	-- Fallback: click Blizzard's ProfessionsFrame CreateAll / Create button if available
	local pf = _G.ProfessionsFrame
	local cp = pf and pf.CraftingPage
	if cp and cp.CreateButton and cp.CreateButton.Click and cp.CreateButton:IsEnabled() then
		local ok = pcall(cp.CreateButton.Click, cp.CreateButton)
		if ok then return true end
	end
	return false
end

-- Check whether player has a Fishing Pole equipped (itemClass=2 Weapon, subClass=20 Fishing Poles)
function Compat.HasFishingPoleEquipped()
	local link = GetInventoryItemLink and GetInventoryItemLink("player", 16)
	if not link or isSecret(link) then return nil end -- unknown
	if C_Item and C_Item.GetItemInfoInstant then
		local ok, _, _, _, _, _, classID, subClassID = pcall(C_Item.GetItemInfoInstant, link)
		if ok and classID == 2 and subClassID == 20 then return true end
	end
	if type(link) == "string" and (link:find("鱼竿", 1, true) or link:find("Fishing Pole", 1, true)) then
		return true
	end
	return false
end

function Compat.GetTrainerServices()
	local out = {}
	if not (GetNumTrainerServices and GetTrainerServiceInfo) then return out end
	local okN, n = pcall(GetNumTrainerServices)
	n = (okN and finite(n)) and n or 0
	for i = 1, n do
		local okI, name, subText, serviceType = pcall(GetTrainerServiceInfo, i)
		if okI and type(name) == "string" and serviceType ~= "header" then
			local cost = 0
			if GetTrainerServiceCost then
				local okC, c = pcall(GetTrainerServiceCost, i)
				if okC and finite(c) then cost = c end
			end
			out[#out + 1] = {
				index = i,
				name = name,
				subText = subText,
				status = serviceType, -- "available" | "unavailable" | "used"
				cost = cost,
			}
		end
	end
	return out
end

function Compat.BuyTrainerService(index)
	if BuyTrainerService and finite(index) then
		return pcall(BuyTrainerService, index)
	end
	return false
end

---------------------------------------------------------------------------
-- Items, Bags & Bank Cache
---------------------------------------------------------------------------

function Compat.GetItemName(itemID, fallback)
	if not finite(itemID) then return fallback or "?" end
	if C_Item and C_Item.GetItemNameByID then
		local ok, name = pcall(C_Item.GetItemNameByID, itemID)
		if ok and type(name) == "string" and not isSecret(name) and name ~= "" then
			return name
		end
	end
	if GetItemInfo then
		local ok, name = pcall(GetItemInfo, itemID)
		if ok and type(name) == "string" and not isSecret(name) and name ~= "" then
			return name
		end
	end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemID)
	end
	return fallback or ("物品 #" .. tostring(itemID))
end

function Compat.GetItemIcon(itemID)
	if not finite(itemID) then return 134400 end
	if C_Item and C_Item.GetItemIconByID then
		local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
		if ok and (finite(icon) or type(icon) == "string") then return icon end
	end
	if GetItemIcon then
		local ok, icon = pcall(GetItemIcon, itemID)
		if ok and (finite(icon) or type(icon) == "string") then return icon end
	end
	return 134400
end

function Compat.GetItemCounts(itemID, includeBank)
	if not finite(itemID) then return 0, 0 end
	local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
	if fn then
		local okB, inBags = pcall(fn, itemID, false)
		local bagN = (okB and finite(inBags)) and inBags or 0
		if includeBank then
			local okT, total = pcall(fn, itemID, true)
			local totalN = (okT and finite(total)) and total or bagN
			local _, charDB = ns.GetDB()
			local cachedBank = charDB and charDB.bankCache and charDB.bankCache[itemID] or 0
			if totalN == bagN and cachedBank > 0 then
				totalN = bagN + cachedBank
			end
			return bagN, totalN
		end
		return bagN, bagN
	end
	return 0, 0
end

function Compat.SnapshotBank()
	local C = C_Container
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return end
	local _, charDB = ns.GetDB()
	local cache = {}
	local bankBags = { -1, 5, 6, 7, 8, 9, 10, 11 }
	for _, bag in ipairs(bankBags) do
		local ok, slots = pcall(C.GetContainerNumSlots, bag)
		if ok and finite(slots) and slots > 0 then
			for slot = 1, slots do
				local okI, info = pcall(C.GetContainerItemInfo, bag, slot)
				if okI and type(info) == "table" and finite(info.itemID) then
					local cnt = finite(info.stackCount) and info.stackCount or 1
					cache[info.itemID] = (cache[info.itemID] or 0) + cnt
				end
			end
		end
	end
	charDB.bankCache = cache
end

---------------------------------------------------------------------------
-- Formatting & Merchant
---------------------------------------------------------------------------

function Compat.FormatMoney(copper)
	if not finite(copper) or copper <= 0 then return "|cff8896B8未知|r" end
	copper = floor(copper + 0.5)
	local g = floor(copper / 10000)
	local s = floor((copper % 10000) / 100)
	local c = copper % 100
	if g > 0 then
		return string.format("|cffFFD100%dg|r |cffD0D8E8%02ds|r", g, s)
	elseif s > 0 then
		return string.format("|cffD0D8E8%ds|r |cffD99660%02dc|r", s, c)
	else
		return string.format("|cffD99660%dc|r", c)
	end
end

function Compat.FormatYards(yards)
	if not finite(yards) then return "--" end
	if yards >= 1000 then
		return string.format("%.1f 公里", yards / 1000)
	end
	return string.format("%d 码", floor(yards + 0.5))
end

function Compat.GetMerchantItemCount()
	if GetMerchantNumItems then
		local ok, n = pcall(GetMerchantNumItems)
		return (ok and finite(n)) and n or 0
	end
	return 0
end

function Compat.GetMerchantItem(index)
	local id = GetMerchantItemID and GetMerchantItemID(index)
	if not finite(id) then return nil end
	local name, price, perStack, numAvail
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
		if ok and type(info) == "table" then
			name, price, perStack, numAvail = info.name, info.price, info.stackCount, info.numAvailable
		end
	elseif GetMerchantItemInfo then
		local n, _, p, s, a = GetMerchantItemInfo(index)
		name, price, perStack, numAvail = n, p, s, a
	end
	local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or 20
	return {
		index = index, itemID = id, name = name,
		price = tonumber(price) or 0,
		perStack = math.max(1, tonumber(perStack) or 1),
		numAvailable = tonumber(numAvail) or -1,
		maxStack = math.max(1, tonumber(maxStack) or 20),
	}
end

function Compat.BuyMerchantItem(index, quantity)
	if not (BuyMerchantItem and finite(index) and finite(quantity) and quantity > 0) then
		return false
	end
	local info = Compat.GetMerchantItem(index)
	if not info then return false end
	local remain = quantity
	while remain > 0 do
		local batch = math.min(remain, info.maxStack)
		pcall(BuyMerchantItem, index, batch)
		remain = remain - batch
	end
	return true
end
