#!/usr/bin/env luajit
-- build_guides_db.lua
-- Generates CraftForge/Data/LevelingGuides.lua directly from WoW: Forever 1.60.1
-- ground-truth databases (DungeonsForeverProf + Polestar_zhCN) so that every
-- spellID, skill bracket (req/yellow/green/grey), reagent list, vendor flag,
-- intermediate output, and localized zhCN name is 100% accurate to Forever 1.60.1.

local DF_BASE = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/DungeonsForeverProf/Core/Data/"
local POLESTAR_NAMES = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/Polestar_zhCN/Names.lua"
local OUT_PATH = "/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/Data/LevelingGuides.lua"

-- Load DungeonsForeverProf data into isolated DF_NS
_G.DF_NS = {}
assert(loadfile(DF_BASE .. "Data_ProfLeveling.lua"))()
assert(loadfile(DF_BASE .. "Data_ProfRecipes.lua"))()
assert(loadfile(DF_BASE .. "Data_ProfItemNames.lua"))()
local DF = _G.DF_NS

-- Load Polestar_zhCN item names as authoritative fallback
local pItemNames = {}
_G.Polestar = {
	Names = {
		AddChunk = function(loc, kind, _, _, text)
			if loc ~= "zhCN" or kind ~= "item" then return end
			for line in text:gmatch("[^\r\n]+") do
				local id, name = line:match("^(%d+)\t(.+)$")
				if id and name then
					pItemNames[tonumber(id)] = name:gsub("%%(%x%x)", function(h)
						return string.char(tonumber(h, 16))
					end)
				end
			end
		end,
	},
}
assert(loadfile(POLESTAR_NAMES))()

local function getItemName(itemID)
	return DF.ProfItemNames[itemID] or pItemNames[itemID]
end

local function luaStr(s)
	return string.format("%q", s)
end

-- Enchanting rod progression (ordered low -> high so owning a higher rod satisfies earlier rods)
local ROD_PROGRESSION = {
	[6218]  = { 6339, 11130, 11145, 16207 }, -- Runed Copper Rod
	[6339]  = { 11130, 11145, 16207 },       -- Runed Silver Rod
	[11130] = { 11145, 16207 },              -- Runed Golden Rod
	[11145] = { 16207 },                     -- Runed Truesilver Rod
}

-- Profession mapping: CraftForge key -> DF key & display label
local PROFS = {
	{ psKey = "alchemy",        dfKey = "alchemy",        label = "1. 炼金术 Alchemy (1-300)" },
	{ psKey = "blacksmithing",  dfKey = "blacksmithing",  label = "2. 锻造 Blacksmithing (1-300)" },
	{ psKey = "enchanting",     dfKey = "enchanting",     label = "3. 附魔 Enchanting (1-300)" },
	{ psKey = "engineering",    dfKey = "engineering",    label = "4. 工程学 Engineering (1-300)" },
	{ psKey = "leatherworking", dfKey = "leatherworking", label = "5. 制皮 Leatherworking (1-300)" },
	{ psKey = "tailoring",      dfKey = "tailoring",      label = "6. 裁缝 Tailoring (1-300)" },
	{ psKey = "cooking",        dfKey = "cooking",        label = "7. 烹饪 Cooking (1-300)" },
	{ psKey = "firstaid",       dfKey = "first-aid",      label = "8. 急救 First Aid (1-300)" },
}

-- Extra helpful tips for milestone / special steps
local SPECIAL_TIPS = {
	["enchanting:7421"]  = "必备附魔工具，需先在附魔材料商购买铜棒并在背包中留存。",
	["enchanting:7795"]  = "制作符文银棒解锁 100+ 附魔，留存背包不要卖掉。",
	["enchanting:13628"] = "制作符文金棒解锁 150+ 附魔，留存背包不要卖掉。",
	["enchanting:13702"] = "制作符文真银棒解锁 200+ 附魔，留存背包不要卖掉。",
	["enchanting:20017"] = "公式可在达纳苏斯/幽暗城限量附魔商或拍卖行获取，附魔盾牌冲至满级。",
	["cooking:7753"]     = "《美味长颌泥鲷》等鱼类食谱可在钓鱼/烹饪商人低价购得。",
	["cooking:20916"]    = "175+ 阶段记得先学中级烹饪（上限 225），秘银冠鳟配方可在主城或荆棘谷商人买到。",
	["cooking:18241"]    = "225 点后前往塔纳利斯加基森完成大师级烹饪任务（解锁 300 上限）。",
	["firstaid:1244431"] = "无限服急救特色配方：使用草药与空瓶即可顺带冲级，75 点前找急救训练师进阶中级（150）。",
	["firstaid:1259342"] = "125 点后购买《中级急救教材》进阶至 225（联盟：阿拉希激流堡；部落：尘泥蕨墙村）。",
	["firstaid:10840"]   = "225 点后前往完成大师级急救任务（联盟：塞拉摩；部落：落锤镇）解锁 300 上限。",
}

-- Collect global vendor set & all referenced item IDs
local vendorSet = {}
local allItems = {}
local builtPlans = {}

for _, p in ipairs(PROFS) do
	local lv = assert(DF.ProfLeveling[p.dfKey], "Missing ProfLeveling for " .. p.dfKey)
	DF.EnsureProfRecipes(p.dfKey)
	local pr = assert(DF.ProfRecipes[p.dfKey], "Missing ProfRecipes for " .. p.dfKey)

	for _, iid in ipairs(lv.sold or {}) do
		vendorSet[iid] = true
		allItems[iid] = true
	end

	local byRow, byEnch = {}, {}
	for _, r in ipairs(pr.rows or {}) do byRow[r[1]] = r end
	for _, e in ipairs(pr.enchants or {}) do
		if e[14] then byEnch[e[14]] = e end
	end

	-- Pass 1: extract raw step records and track all reagent itemIDs used in this profession
	local usedAsReagent = {}
	local steps = {}
	for i, st in ipairs(lv.steps) do
		local fromS, toS, sid, est = st[1], st[2], st[3], st[4]
		local r = byRow[sid]
		local e = byEnch[sid]
		local ri = lv.rinfo and lv.rinfo[sid]

		local name, req, yel, grn, grey, regs, outItem, outQty
		if r then
			outItem = r[2]
			outQty = r[3] or 1
			req = r[7]
			yel = r[8]
			grn = r[9]
			grey = r[10]
			regs = r[12]
			name = getItemName(outItem)
		elseif ri then
			outItem = ri.makes
			outQty = 1
			req = ri.learn
			yel = ri.yellow
			grn = ri.green
			grey = ri.grey
			regs = ri.mats
			if outItem then
				name = getItemName(outItem)
			elseif e then
				name = "附魔" .. e[3] .. " - " .. e[2]
			end
		end

		assert(name, string.format("Missing zhCN name for %s sid=%d", p.psKey, sid))
		assert(regs and #regs > 0, string.format("Missing reagents for %s sid=%d", p.psKey, sid))
		assert(req <= fromS, string.format("req(%d) > from(%d) for %s sid=%d", req, fromS, p.psKey, sid))
		assert(grey >= toS, string.format("grey(%d) < to(%d) for %s sid=%d", grey, toS, p.psKey, sid))

		for _, rg in ipairs(regs) do
			allItems[rg[1]] = true
			usedAsReagent[rg[1]] = math.max(usedAsReagent[rg[1]] or 0, i)
		end
		if outItem then
			allItems[outItem] = true
		end

		steps[i] = {
			from = fromS,
			to = toS,
			spellID = sid,
			name = name,
			est = est,
			req = req,
			yellow = yel,
			green = grn,
			grey = grey,
			reagents = regs,
			outItem = outItem,
			outQty = outQty,
		}
	end

	-- Pass 2: annotate produces (only if reused by a LATER step) & toolItem (for Enchanting rods) & tips
	for i, s in ipairs(steps) do
		if s.outItem and usedAsReagent[s.outItem] and usedAsReagent[s.outItem] > i then
			s.produces = { s.outItem, s.outQty or 1 }
		end
		if s.from == s.to and s.outItem and ROD_PROGRESSION[s.outItem] then
			s.toolItem = s.outItem
			s.supersededBy = ROD_PROGRESSION[s.outItem]
		end

		local tipKey = p.psKey .. ":" .. tostring(s.spellID)
		if SPECIAL_TIPS[tipKey] then
			s.tip = SPECIAL_TIPS[tipKey]
		elseif s.produces then
			s.tip = string.format("成品【%s】留存用于后续步骤，不要出售！", getItemName(s.outItem) or s.name)
		elseif s.to == 75 then
			s.tip = "达到 75 点前记得找训练师进阶中级（上限 150）。"
		elseif s.to == 150 then
			s.tip = "达到 150 点前记得找训练师进阶高级（上限 225）。"
		elseif s.to == 225 then
			s.tip = "达到 225 点前记得找大师训练师解锁 300 上限。"
		end
	end

	builtPlans[p.psKey] = steps
end

-- Ensure all rod items (including Runed Arcanite Rod 16207) are in item catalog
for rodID, sups in pairs(ROD_PROGRESSION) do
	allItems[rodID] = true
	for _, sID in ipairs(sups) do allItems[sID] = true end
end

-- Sort item IDs deterministically
local sortedItems = {}
for iid in pairs(allItems) do sortedItems[#sortedItems + 1] = iid end
table.sort(sortedItems)

-- Generate Lua file
local out = {}
local function w(s) out[#out + 1] = s end

w("-- CraftForge Data/LevelingGuides.lua")
w("-- AUTO-GENERATED by tools/build_guides_db.lua from WoW: Forever 1.60.1")
w("-- ground-truth databases (DungeonsForeverProf + Polestar_zhCN).")
w("-- Verified: 100% Forever spellIDs, req/yellow/green/grey skill brackets,")
w("-- exact reagent quantities, vendor flags, and zhCN localized names.")
w("")
w("local _, ns = ...")
w("")
w("local Guides = {}")
w("ns.LevelingGuides = Guides")
w("")
w("-- Localized item fallback catalog + vendor flag (true = bought from trade goods / profession vendor)")
w("Guides.Items = {")
for _, iid in ipairs(sortedItems) do
	local nm = assert(getItemName(iid), "Missing zhCN name for item " .. tostring(iid))
	if vendorSet[iid] then
		w(string.format("\t[%-6d] = { name = %s, vendor = true },", iid, luaStr(nm)))
	else
		w(string.format("\t[%-6d] = { name = %s },", iid, luaStr(nm)))
	end
end
w("}")
w("")
w("-- Each recipe step:")
w("--   from, to: target skill bracket (from == to with toolItem = mandatory 1-off tool like Enchanting Rod)")
w("--   spellID: exact WoW: Forever 1.60.1 crafting spellID")
w("--   name: zhCN recipe / crafted item name")
w("--   est: Forever baseline expected craft count (estWeighted = true)")
w("--   req, yellow, green, grey: exact Forever 1.60.1 skill thresholds")
w("--   reagents: { { itemID, qtyPerCraft }, ... }")
w("--   produces: optional { itemID, qtyPerCraft } for intermediates reused in later steps")
w("--   toolItem / supersededBy: optional required tool itemID & higher-tier equivalents")
w("--   tip: optional guidance note")
w("")
w("Guides.Plans = {")

local totalSteps = 0
for _, p in ipairs(PROFS) do
	w("\t-------------------------------------------------------------------------")
	w("\t-- " .. p.label)
	w("\t-------------------------------------------------------------------------")
	w("\t" .. p.psKey .. " = {")
	for _, s in ipairs(builtPlans[p.psKey]) do
		totalSteps = totalSteps + 1
		local regParts = {}
		for _, rg in ipairs(s.reagents) do
			regParts[#regParts + 1] = string.format("{ %d, %d }", rg[1], rg[2])
		end
		local extraParts = {}
		if s.produces then
			extraParts[#extraParts + 1] = string.format("produces = { %d, %d }", s.produces[1], s.produces[2])
		end
		if s.toolItem then
			extraParts[#extraParts + 1] = string.format("toolItem = %d", s.toolItem)
			if s.supersededBy then
				extraParts[#extraParts + 1] = "supersededBy = { " .. table.concat(s.supersededBy, ", ") .. " }"
			end
		end
		if s.tip then
			extraParts[#extraParts + 1] = "tip = " .. luaStr(s.tip)
		end

		w(string.format("\t\t{ from = %d, to = %d, spellID = %d, name = %s, est = %d, estWeighted = true,",
			s.from, s.to, s.spellID, luaStr(s.name), s.est))
		w(string.format("\t\t  req = %d, yellow = %d, green = %d, grey = %d,",
			s.req, s.yellow, s.green, s.grey))
		if #extraParts > 0 then
			w(string.format("\t\t  reagents = { %s },", table.concat(regParts, ", ")))
			w(string.format("\t\t  %s },", table.concat(extraParts, ", ")))
		else
			w(string.format("\t\t  reagents = { %s } },", table.concat(regParts, ", ")))
		end
	end
	w("\t},")
end

w("}")
w("")
w("function Guides.GetPlan(profKey)")
w("\treturn Guides.Plans[profKey]")
w("end")
w("")
w("function Guides.GetItemMeta(itemID)")
w("\tlocal m = Guides.Items[itemID]")
w("\tif m then return m end")
w("\treturn ns.CandidateRecipes and ns.CandidateRecipes.GetItemMeta(itemID) or nil")
w("end")
w("")
w("function Guides.IsVendorItem(itemID)")
w("\tlocal m = Guides.GetItemMeta(itemID)")
w("\treturn m and m.vendor == true or false")
w("end")
w("")

local fh = assert(io.open(OUT_PATH, "w"))
fh:write(table.concat(out, "\n"))
fh:close()

print(string.format("SUCCESS: Generated %s (%d professions, %d steps, %d catalog items)",
	OUT_PATH, #PROFS, totalSteps, #sortedItems))
