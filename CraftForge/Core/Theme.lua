-- CraftForge Core/Theme.lua
-- Original Obsidian Forge Design System (黑曜工坊风):
--   * Warm obsidian & charcoal-clay surfaces (#171412 / #221D19)
--   * Forged amber-copper primary accents (#E08E45 / #F2AA61) + quenched jade nav (#42D4C4)
--   * Signature 3px left vertical forge glow bar + 1px warm inner top bevel
--   * Zero-Tofu pooled vector glyphs (D-03 leak-free) & custom 4px smooth scroll (D-02)

local _, ns = ...

local Theme = {}
ns.Theme = Theme

local WHITE = "Interface\\Buttons\\WHITE8x8"
Theme.WHITE = WHITE

local max, min, floor = math.max, math.min, math.floor

Theme.Colors = {
	-- Surfaces (Warm Obsidian & Charcoal Clay)
	bg            = { 0.090, 0.078, 0.071, 0.95 }, -- #171412 Obsidian base
	bgHeader      = { 0.063, 0.051, 0.047, 0.98 }, -- #100D0C Forged charcoal header
	bgCard        = { 0.133, 0.114, 0.098, 0.96 }, -- #221D19 Clay-charcoal focus card
	bgSubCard     = { 0.102, 0.086, 0.075, 0.92 }, -- #1A1613 Sub-row surface
	bgInset       = { 0.055, 0.047, 0.043, 0.94 }, -- #0E0C0B Recessed track/slot
	bgHover       = { 0.200, 0.165, 0.137, 0.88 }, -- #332A23 Warm hover
	bgActive      = { 0.255, 0.165, 0.095, 0.52 }, -- Warm amber-tinted active state
	bgRibbon      = { 0.165, 0.114, 0.075, 0.97 }, -- #2A1D13 Docked shopping ribbon surface
	bgButton      = { 0.125, 0.106, 0.092, 0.82 }, -- Ghost button charcoal fill

	-- Forge Amber Copper Primary Accents
	amber         = { 0.878, 0.557, 0.271, 1.00 }, -- #E08E45 Primary Forge Amber
	amberBright   = { 0.949, 0.667, 0.380, 1.00 }, -- #F2AA61 Hover Amber
	amberMuted    = { 0.620, 0.384, 0.173, 0.85 }, -- #9E622C Muted Copper
	amberPress    = { 0.710, 0.396, 0.133, 1.00 }, -- #B56522 Pressed Copper
	amberSoft     = { 0.878, 0.557, 0.271, 0.18 }, -- Soft amber badge fill

	-- Semantic aliases so every subsystem uses Obsidian Forge tokens consistently
	gold          = { 0.878, 0.557, 0.271, 1.00 },
	goldBright    = { 0.949, 0.667, 0.380, 1.00 },
	goldMuted     = { 0.620, 0.384, 0.173, 0.85 },

	-- Distinct Map Route Palette (Jade Nav + Forge Amber Gathering Loop)
	navRoute      = { 0.259, 0.831, 0.769, 0.96 }, -- #42D4C4 Quenched Jade road route
	navOutline    = { 0.035, 0.145, 0.140, 0.90 }, -- #092524 Deep teal route outline
	goldRoute     = { 0.259, 0.831, 0.769, 0.96 }, -- Alias -> Jade nav route
	goldOutline   = { 0.035, 0.145, 0.140, 0.90 }, -- Alias -> Deep teal outline
	gatherRoute   = { 0.941, 0.616, 0.275, 0.94 }, -- #F09D46 Forge Amber gathering loop
	gatherOutline = { 0.150, 0.080, 0.025, 0.88 }, -- #261406 Deep bronze loop outline

	-- Hairline Borders & Dividers
	border        = { 0.541, 0.463, 0.384, 0.32 }, -- Warm bronze-grey border
	borderAccent  = { 0.878, 0.557, 0.271, 0.62 }, -- Forge amber frame border
	borderGold    = { 0.878, 0.557, 0.271, 0.62 }, -- Alias -> borderAccent
	topSheen      = { 0.949, 0.667, 0.380, 0.24 }, -- 1px warm inner top bevel
	divider       = { 0.580, 0.490, 0.410, 0.22 },

	-- Typography (Warm Parchment White & Taupe)
	text          = { 0.961, 0.937, 0.910, 1.00 }, -- #F5EFE8
	textSub       = { 0.722, 0.671, 0.627, 1.00 }, -- #B8ABA0
	textDim       = { 0.490, 0.439, 0.400, 1.00 }, -- #7D7066
	textDark      = { 0.102, 0.067, 0.035, 1.00 }, -- #1A1109 CTA button dark ink

	-- Status Colors
	green         = { 0.345, 0.788, 0.561, 1.00 }, -- #58C98F Quenched Emerald
	greenBg       = { 0.100, 0.230, 0.165, 0.55 },
	orange        = { 0.949, 0.714, 0.325, 1.00 }, -- #F2B653 Forge Warn
	red           = { 0.910, 0.388, 0.365, 1.00 }, -- #E8635D Ember Red
	redBg         = { 0.260, 0.100, 0.100, 0.55 },
	jade          = { 0.259, 0.831, 0.769, 1.00 }, -- #42D4C4 Quenched Jade
	blue          = { 0.259, 0.831, 0.769, 1.00 }, -- Alias -> Jade
	teal          = { 0.259, 0.831, 0.769, 1.00 },
}

Theme.Hex = {
	amber  = "|cffE08E45",
	gold   = "|cffE08E45",
	jade   = "|cff42D4C4",
	white  = "|cffF5EFE8",
	sub    = "|cffB8ABA0",
	dim    = "|cff7D7066",
	green  = "|cff58C98F",
	orange = "|cffF2B653",
	red    = "|cffE8635D",
	blue   = "|cff42D4C4",
	teal   = "|cff42D4C4",
	endc   = "|r",
}

local function unpackColor(c, alphaOverride)
	return c[1], c[2], c[3], alphaOverride or c[4] or 1
end
Theme.Unpack = unpackColor

---------------------------------------------------------------------------
-- Panel, Left Forge Accent Stripe, Divider & Typography Primitives
---------------------------------------------------------------------------

function Theme.StylePanel(frame, bgColor, borderColor, opts)
	bgColor = bgColor or Theme.Colors.bg
	borderColor = borderColor or Theme.Colors.border

	if not frame._cfBg then
		local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		bg:SetAllPoints(frame)
		bg:SetTexture(WHITE)
		frame._cfBg = bg
		frame._psBg = bg -- internal alias
	end
	frame._cfBg:SetVertexColor(unpackColor(bgColor))

	if not frame._cfBorders then
		local borders = {}
		local edges = {
			{ "TOPLEFT", "TOPRIGHT", 0, 0, nil, 1 },
			{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, nil, 1 },
			{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, nil },
			{ "TOPRIGHT", "BOTTOMRIGHT", 0, 0, 1, nil },
		}
		for i = 1, 4 do
			local e = edges[i]
			local tex = frame:CreateTexture(nil, "BORDER", nil, 2)
			tex:SetTexture(WHITE)
			tex:SetPoint(e[1], frame, e[1], e[3], e[4])
			tex:SetPoint(e[2], frame, e[2], e[3], e[4])
			if e[5] then tex:SetWidth(e[5]) end
			if e[6] then tex:SetHeight(e[6]) end
			borders[i] = tex
		end
		frame._cfBorders = borders
	end
	for i = 1, 4 do
		frame._cfBorders[i]:SetVertexColor(unpackColor(borderColor))
	end

	-- Optional subtle 1px inner top warm highlight sheen
	if opts and opts.topSheen then
		if not frame._cfTopSheen then
			local sh = frame:CreateTexture(nil, "BORDER", nil, 3)
			sh:SetTexture(WHITE)
			sh:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
			sh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
			sh:SetHeight(1)
			frame._cfTopSheen = sh
		end
		frame._cfTopSheen:SetVertexColor(unpackColor(Theme.Colors.topSheen))
		frame._cfTopSheen:Show()
	end

	-- Optional signature 3px left vertical forge glow stripe
	if opts and opts.accentBar then
		Theme.AddLeftAccentBar(frame, opts.accentColor or Theme.Colors.amber)
	end
end

function Theme.AddLeftAccentBar(frame, color, insetY)
	insetY = insetY or 1
	if not frame._cfAccentBar then
		local bar = frame:CreateTexture(nil, "OVERLAY", nil, 2)
		bar:SetTexture(WHITE)
		bar:SetWidth(3)
		bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -insetY)
		bar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, insetY)
		frame._cfAccentBar = bar
	end
	frame._cfAccentBar:SetVertexColor(unpackColor(color or Theme.Colors.amber))
	frame._cfAccentBar:Show()
	return frame._cfAccentBar
end

function Theme.CreateDivider(parent, width)
	local line = parent:CreateTexture(nil, "ARTWORK")
	line:SetTexture(WHITE)
	line:SetHeight(1)
	if width then line:SetWidth(width) end
	line:SetVertexColor(unpackColor(Theme.Colors.divider))
	return line
end

function Theme.CreateFontString(parent, size, color, justifyH)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	if fs.SetFont and STANDARD_TEXT_FONT then
		fs:SetFont(STANDARD_TEXT_FONT, size or 12, "")
	end
	local c = color or Theme.Colors.text
	fs:SetTextColor(unpackColor(c))
	if justifyH then fs:SetJustifyH(justifyH) end
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.78)
	return fs
end

---------------------------------------------------------------------------
-- Zero-Tofu Pure Vector / Line Glyphs (pooled & leak-free: D-03)
-- Kinds: "close", "minus", "plus", "check", "chevron_right", "chevron_left",
--        "chevron_down", "chevron_up", "dot", "lock", "unlock"
---------------------------------------------------------------------------

local function acquireStroke(holder, idx, x1, y1, x2, y2, thickness, color)
	local ln = holder._pool[idx]
	if not ln then
		ln = holder:CreateLine(nil, "OVERLAY")
		ln:SetTexture(WHITE)
		holder._pool[idx] = ln
	end
	ln:SetStartPoint("CENTER", holder, x1, y1)
	ln:SetEndPoint("CENTER", holder, x2, y2)
	ln:SetThickness(thickness or 1.6)
	ln:SetVertexColor(unpackColor(color or Theme.Colors.textSub))
	ln:Show()
	return ln
end

function Theme.CreateGlyph(parent, kind, size, color)
	size = size or 12
	color = color or Theme.Colors.textSub
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	holder._pool = {}
	holder._used = 0
	holder._kind = nil
	holder._color = color
	local r = size * 0.34

	local function draw(k, col)
		local c = col or holder._color
		local n = 0
		local function line(x1, y1, x2, y2, thick)
			n = n + 1
			acquireStroke(holder, n, x1, y1, x2, y2, thick, c)
		end

		if k == "close" then
			line(-r, -r, r, r, 1.7)
			line(-r, r, r, -r, 1.7)
		elseif k == "minus" then
			line(-r, 0, r, 0, 1.8)
		elseif k == "plus" then
			line(-r, 0, r, 0, 1.8)
			line(0, -r, 0, r, 1.8)
		elseif k == "check" then
			line(-r, 0, -r * 0.25, -r * 0.85, 1.9)
			line(-r * 0.25, -r * 0.85, r, r * 0.85, 1.9)
		elseif k == "chevron_right" then
			line(-r * 0.45, r * 0.85, r * 0.45, 0, 1.7)
			line(r * 0.45, 0, -r * 0.45, -r * 0.85, 1.7)
		elseif k == "chevron_left" then
			line(r * 0.45, r * 0.85, -r * 0.45, 0, 1.7)
			line(-r * 0.45, 0, r * 0.45, -r * 0.85, 1.7)
		elseif k == "chevron_down" then
			line(-r * 0.85, r * 0.35, 0, -r * 0.45, 1.7)
			line(0, -r * 0.45, r * 0.85, r * 0.35, 1.7)
		elseif k == "chevron_up" then
			line(-r * 0.85, -r * 0.35, 0, r * 0.45, 1.7)
			line(0, r * 0.45, r * 0.85, -r * 0.35, 1.7)
		elseif k == "lock" then
			line(-r * 0.85, -r * 0.9, r * 0.85, -r * 0.9, 1.6)
			line(-r * 0.85, 0, r * 0.85, 0, 1.6)
			line(-r * 0.85, -r * 0.9, -r * 0.85, 0, 1.6)
			line(r * 0.85, -r * 0.9, r * 0.85, 0, 1.6)
			line(-r * 0.48, 0, -r * 0.48, r * 0.75, 1.5)
			line(r * 0.48, 0, r * 0.48, r * 0.75, 1.5)
			line(-r * 0.48, r * 0.75, r * 0.48, r * 0.75, 1.5)
		elseif k == "unlock" then
			line(-r * 0.85, -r * 0.9, r * 0.85, -r * 0.9, 1.6)
			line(-r * 0.85, 0, r * 0.85, 0, 1.6)
			line(-r * 0.85, -r * 0.9, -r * 0.85, 0, 1.6)
			line(r * 0.85, -r * 0.9, r * 0.85, 0, 1.6)
			line(-r * 0.48, 0, -r * 0.48, r * 0.80, 1.5)
			line(-r * 0.48, r * 0.80, r * 0.35, r * 0.80, 1.5)
		else
			line(-r * 0.4, 0, r * 0.4, 0, size * 0.4)
		end

		for i = n + 1, #holder._pool do
			holder._pool[i]:Hide()
		end
		holder._used = n
		holder._kind = k
		holder._color = c
	end

	draw(kind, color)
	function holder:SetKind(newKind)
		if newKind == self._kind then return end
		draw(newKind, self._color)
	end
	function holder:SetColor(newColor)
		self._color = newColor
		for i = 1, self._used do
			self._pool[i]:SetVertexColor(unpackColor(newColor))
		end
	end
	return holder
end

-- Clean icon-only header/toolbar button (uses vector glyph, zero tofu!)
function Theme.CreateIconButton(parent, size, glyphKind, color, tipText)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size or 22, size or 22)

	Theme.StylePanel(btn, { 0.13, 0.11, 0.095, 0.42 }, Theme.Colors.border)
	local bg = btn._cfBg
	btn._bg = bg

	local glyph = Theme.CreateGlyph(btn, glyphKind, floor((size or 22) * 0.54), color or Theme.Colors.textSub)
	glyph:SetPoint("CENTER", btn, "CENTER", 0, 0)
	btn._glyph = glyph
	btn._tip = tipText

	btn:SetScript("OnEnter", function(self)
		self._bg:SetVertexColor(unpackColor(Theme.Colors.bgHover))
		if self._tip and GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self._tip, unpackColor(Theme.Colors.amberBright))
			GameTooltip:Show()
		end
	end)
	btn:SetScript("OnLeave", function(self)
		self._bg:SetVertexColor(0.13, 0.11, 0.095, 0.42)
		if GameTooltip then GameTooltip:Hide() end
	end)

	function btn:SetGlyph(k, c)
		self._glyph:SetKind(k)
		if c then self._glyph:SetColor(c) end
	end
	function btn:SetTip(t) self._tip = t end

	return btn
end

---------------------------------------------------------------------------
-- Buttons, Tags, Artisan Square Emblem & Progress Bar
---------------------------------------------------------------------------

function Theme.CreatePrimaryButton(parent, width, height, text)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 136, height or 28)

	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(btn)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(unpackColor(Theme.Colors.amber))
	btn._bg = bg

	local topEdge = btn:CreateTexture(nil, "BORDER")
	topEdge:SetTexture(WHITE)
	topEdge:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
	topEdge:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
	topEdge:SetHeight(1)
	topEdge:SetVertexColor(1.00, 0.85, 0.65, 0.60)

	local bottomEdge = btn:CreateTexture(nil, "BORDER")
	bottomEdge:SetTexture(WHITE)
	bottomEdge:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
	bottomEdge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
	bottomEdge:SetHeight(1)
	bottomEdge:SetVertexColor(0.42, 0.22, 0.06, 0.72)

	local label = Theme.CreateFontString(btn, 12, Theme.Colors.textDark, "CENTER")
	label:SetAllPoints(btn)
	label:SetShadowOffset(0, 0)
	label:SetText(text or "")
	btn._label = label

	local TONES = {
		amber = { base = Theme.Colors.amber, hover = Theme.Colors.amberBright, press = Theme.Colors.amberPress },
		green = { base = { 0.310, 0.760, 0.520, 1.0 }, hover = { 0.400, 0.850, 0.610, 1.0 }, press = { 0.220, 0.600, 0.400, 1.0 } },
		jade  = { base = { 0.220, 0.760, 0.700, 1.0 }, hover = { 0.300, 0.860, 0.800, 1.0 }, press = { 0.160, 0.600, 0.550, 1.0 } },
	}
	btn._tone = TONES.amber

	btn:SetScript("OnEnter", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(self._tone.hover))
	end)
	btn:SetScript("OnLeave", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(self._tone.base))
	end)
	btn:SetScript("OnMouseDown", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(self._tone.press))
	end)
	btn:SetScript("OnMouseUp", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(self._tone.hover))
	end)

	function btn:SetTone(toneName)
		self._tone = TONES[toneName] or TONES.amber
		if not self._disabled then
			self._bg:SetVertexColor(unpackColor(self._tone.base))
		end
	end
	function btn:SetLabel(t) self._label:SetText(t or "") end
	function btn:SetDisabled(disabled)
		self._disabled = disabled and true or false
		if self._disabled then
			self._bg:SetVertexColor(0.22, 0.19, 0.17, 0.78)
			self._label:SetTextColor(0.55, 0.50, 0.46, 1)
		else
			self._bg:SetVertexColor(unpackColor(self._tone.base))
			self._label:SetTextColor(unpackColor(Theme.Colors.textDark))
		end
	end

	return btn
end

function Theme.CreateGhostButton(parent, width, height, text, textColor, bordered)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 84, height or 24)

	local baseAlpha = bordered and 0.80 or 0.0
	btn._baseAlpha = baseAlpha

	if bordered then
		Theme.StylePanel(btn, Theme.Colors.bgButton, Theme.Colors.border)
		btn._bg = btn._cfBg
	else
		local bg = btn:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(btn)
		bg:SetTexture(WHITE)
		bg:SetVertexColor(0.125, 0.106, 0.092, 0.0)
		btn._bg = bg
	end

	local label = Theme.CreateFontString(btn, 12, textColor or Theme.Colors.text, "CENTER")
	label:SetAllPoints(btn)
	label:SetText(text or "")
	btn._label = label

	btn:SetScript("OnEnter", function(self)
		if self._active then return end
		self._bg:SetVertexColor(unpackColor(Theme.Colors.bgHover))
	end)
	btn:SetScript("OnLeave", function(self)
		if self._active then return end
		self._bg:SetVertexColor(0.125, 0.106, 0.092, self._baseAlpha)
	end)

	function btn:SetLabel(t) self._label:SetText(t or "") end
	function btn:SetActive(active)
		self._active = active and true or false
		if self._active then
			self._bg:SetVertexColor(unpackColor(Theme.Colors.bgActive))
			self._label:SetTextColor(unpackColor(Theme.Colors.amberBright))
			if self._cfBorders then
				for i = 1, 4 do self._cfBorders[i]:SetVertexColor(unpackColor(Theme.Colors.borderAccent)) end
			end
		else
			self._bg:SetVertexColor(0.125, 0.106, 0.092, self._baseAlpha)
			self._label:SetTextColor(unpackColor(textColor or Theme.Colors.text))
			if self._cfBorders then
				for i = 1, 4 do self._cfBorders[i]:SetVertexColor(unpackColor(Theme.Colors.border)) end
			end
		end
	end
	return btn
end

-- Pill badge (e.g. "首选推荐", "距你最近", "安全", "高危")
function Theme.CreateBadge(parent, text, bgColor, textColor)
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(16)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(unpackColor(bgColor or { 0.255, 0.165, 0.095, 0.88 }))
	f._bg = bg

	local lbl = Theme.CreateFontString(f, 10, textColor or Theme.Colors.amberBright, "CENTER")
	lbl:SetPoint("LEFT", f, "LEFT", 5, 0)
	lbl:SetPoint("RIGHT", f, "RIGHT", -5, 0)
	lbl:SetText(text or "")
	f._lbl = lbl

	function f:SetBadge(t, bgc, tc)
		self._lbl:SetText(t or "")
		if bgc then self._bg:SetVertexColor(unpackColor(bgc)) end
		if tc then self._lbl:SetTextColor(unpackColor(tc)) end
		local tw = self._lbl.GetStringWidth and self._lbl:GetStringWidth() or (#(t or "") * 6)
		self:SetWidth(max(30, tw + 12))
	end
	f:SetBadge(text, bgColor, textColor)
	return f
end

-- Crisp square artisan tag icon (replaces circular badge)
function Theme.CreateSquareBadge(parent, size, iconTexture)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size or 26, size or 26)
	Theme.StylePanel(holder, Theme.Colors.bgInset, Theme.Colors.borderAccent)

	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -2, 2)
	icon:SetTexture(iconTexture or "Interface\\Icons\\INV_Misc_Coin_02")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	holder._icon = icon

	function holder:SetIcon(tex)
		self._icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_Coin_02")
	end

	return holder
end

function Theme.CreateProgressBar(parent, width, height)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetSize(width or 200, height or 6)
	Theme.StylePanel(bar, Theme.Colors.bgInset, Theme.Colors.border)

	local fill = bar:CreateTexture(nil, "ARTWORK")
	fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 1)
	fill:SetWidth(1)
	fill:SetTexture(WHITE)
	fill:SetVertexColor(unpackColor(Theme.Colors.amber))
	bar._fill = fill

	function bar:SetProgress(frac, color)
		frac = max(0, min(1, frac or 0))
		local innerW = max(1, (self:GetWidth() or width or 200) - 2)
		local w = max(1, innerW * frac)
		self._fill:SetWidth(w)
		if frac <= 0.001 then self._fill:Hide() else self._fill:Show() end
		if color then self._fill:SetVertexColor(unpackColor(color)) end
	end

	return bar
end

---------------------------------------------------------------------------
-- Custom 4px Thin Smooth Scroll Container (D-02: ClipsChildren + UpdateScrollChildRect)
---------------------------------------------------------------------------

function Theme.CreateSmoothScroll(parent)
	local scroll = CreateFrame("ScrollFrame", nil, parent)
	scroll:EnableMouseWheel(true)
	if scroll.SetClipsChildren then scroll:SetClipsChildren(true) end

	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(280, 1)
	scroll:SetScrollChild(child)

	local track = CreateFrame("Frame", nil, scroll)
	track:SetWidth(4)
	track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, -2)
	track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, 2)

	local trackBg = track:CreateTexture(nil, "BACKGROUND")
	trackBg:SetAllPoints(track)
	trackBg:SetTexture(WHITE)
	trackBg:SetVertexColor(0.36, 0.30, 0.25, 0.25)

	local thumb = track:CreateTexture(nil, "ARTWORK")
	thumb:SetWidth(4)
	thumb:SetTexture(WHITE)
	thumb:SetVertexColor(unpackColor(Theme.Colors.amberMuted, 0.85))

	local scrollOffset = 0
	local contentHeight = 1

	local function updateThumb()
		local w = scroll:GetWidth() or 0
		if w > 12 then child:SetWidth(w - 8) end
		if scroll.UpdateScrollChildRect then pcall(scroll.UpdateScrollChildRect, scroll) end

		local viewH = scroll:GetHeight() or 0
		if viewH < 10 then viewH = 220 end
		local maxScroll = max(0, contentHeight - viewH)
		if scrollOffset > maxScroll then scrollOffset = maxScroll end
		if scrollOffset < 0 then scrollOffset = 0 end
		scroll:SetVerticalScroll(scrollOffset)

		if maxScroll <= 2 then
			track:Hide()
			return
		end
		track:Show()
		local trackH = max(20, (track:GetHeight() or viewH) - 4)
		local thumbH = max(24, floor(trackH * (viewH / contentHeight)))
		local travel = max(1, trackH - thumbH)
		local topOff = floor((scrollOffset / maxScroll) * travel)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOP", track, "TOP", 0, -topOff)
		thumb:SetHeight(thumbH)
	end

	scroll:SetScript("OnMouseWheel", function(_, delta)
		local viewH = scroll:GetHeight() or 220
		if viewH < 10 then viewH = 220 end
		local maxScroll = max(0, contentHeight - viewH)
		scrollOffset = max(0, min(maxScroll, scrollOffset - (delta * 38)))
		updateThumb()
	end)

	scroll:SetScript("OnSizeChanged", function()
		updateThumb()
	end)
	scroll:SetScript("OnShow", function()
		updateThumb()
		if ns.After then ns.After(0, updateThumb) end
	end)

	function scroll:SetContentHeight(h, resetScroll)
		contentHeight = max(1, h or 1)
		child:SetHeight(contentHeight)
		if resetScroll then scrollOffset = 0 end
		updateThumb()
		if ns.After then ns.After(0, updateThumb) end
	end

	function scroll:GetContent() return child end
	function scroll:GetMaxScroll()
		local viewH = scroll:GetHeight() or 220
		if viewH < 10 then viewH = 220 end
		return max(0, contentHeight - viewH)
	end

	return scroll, child
end
