-- CraftForge UI/MinimapButton.lua
-- Clean circular draggable minimap launcher wired to FocusWindow & FocusCompiler.

local _, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local button
local cos, sin, rad, deg, atan2 = math.cos, math.sin, math.rad, math.deg, math.atan2

local function updatePosition()
	if not (button and Minimap) then return end
	local db = ns.GetDB()
	local angle = rad(db.ui.minimapAngle or 215)
	local radius = ((Minimap:GetWidth() or 140) * 0.5) + 8
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", cos(angle) * radius, sin(angle) * radius)
end

local function createButton()
	if button or not (Minimap and type(CreateFrame) == "function") then return end
	local db = ns.GetDB()
	local T = ns.Theme

	button = CreateFrame("Button", "CraftForgeMinimapButton", Minimap)
	button:SetSize(30, 30)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")

	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(button)
	bg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	bg:SetVertexColor(0.09, 0.078, 0.071, 0.96)

	local ring = button:CreateTexture(nil, "BORDER")
	ring:SetAllPoints(button)
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetTexCoord(0.05, 0.60, 0.05, 0.60)
	ring:SetVertexColor(T.Unpack(T.Colors.amber))

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 5, -5)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -5, 5)
	icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local dragging = false
	button:SetScript("OnDragStart", function() dragging = true end)
	button:SetScript("OnDragStop", function() dragging = false end)
	button:SetScript("OnUpdate", function()
		if not dragging then return end
		local mx, my = Minimap:GetCenter()
		local cx, cy = GetCursorPosition()
		local scale = Minimap:GetEffectiveScale() or 1
		db.ui.minimapAngle = deg(atan2(cy / scale - my, cx / scale - mx))
		updatePosition()
	end)

	button:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then
			ns.FocusCompiler.NavigateToAuctioneer()
		elseif IsShiftKeyDown and IsShiftKeyDown() then
			db.ui.arrowShown = not db.ui.arrowShown
			ns.Fire("NAV_CHANGED")
			ns.Print("方向箭头已" .. (db.ui.arrowShown and "开启" or "关闭"))
		else
			ns.FocusWindow.Toggle()
		end
	end)

	button:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("CraftForge 匠途工坊 v" .. tostring(ns.Version or "2.3.0"), 0.95, 0.67, 0.38)
		local st = ns.FocusCompiler and ns.FocusCompiler.GetState()
		if st and st.profDef then
			GameTooltip:AddLine(string.format("当前：%s (%d/%d)", st.profDef.name, st.skill or 0, st.maxCap or 300), 0.96, 0.94, 0.91)
			if st.focus then
				GameTooltip:AddLine("聚焦：" .. (st.focus.title or ""), 0.72, 0.67, 0.63, true)
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("左键：打开 / 隐藏主指引仪", 0.35, 0.79, 0.56)
		GameTooltip:AddLine("右键：带我去最近拍卖师", 0.88, 0.56, 0.27)
		GameTooltip:AddLine("Shift+左键：开关方向箭头", 0.26, 0.83, 0.77)
		GameTooltip:Show()
	end)

	button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

	updatePosition()
	if db.ui.minimapHidden then button:Hide() end
end

ns.On("ADDON_READY", createButton)
