#!/usr/bin/env luajit
-- build_candidates_db.lua
-- Generates CraftForge/Data/CandidateRecipes.lua from WoW: Forever 1.60.1
-- ground-truth databases (DungeonsForeverProf + Polestar_zhCN) for CraftForge V3.0
-- Dynamic Minimum-Cost DP Leveling Optimizer.

local DF_BASE = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/DungeonsForeverProf/Core/Data/"
local POLESTAR_NAMES = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/Polestar_zhCN/Names.lua"
local OUT_PATH = "/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/Data/CandidateRecipes.lua"

_G.DF_NS = { IsForever = true }
assert(loadfile(DF_BASE .. "Data_ProfLeveling.lua"))()
assert(loadfile(DF_BASE .. "Data_ProfRecipes.lua"))()
assert(loadfile(DF_BASE .. "Data_ProfItemNames.lua"))()
assert(loadfile(DF_BASE .. "Data_ProfLearningSources.lua"))()
local DF = _G.DF_NS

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

-- Known Classic/Forever vendor prices (copper per 1 unit)
local VENDOR_PRICES = {
	[159]   = 5,    -- 清凉的泉水
	[1179]  = 25,   -- 冰镇牛奶
	[2320]  = 10,   -- 粗线
	[2321]  = 100,  -- 细线
	[2324]  = 25,   -- 漂白液
	[2325]  = 1000, -- 黑色染料
	[2593]  = 25,   -- 达纳苏斯奶酪
	[2604]  = 50,   -- 红色染料
	[2605]  = 100,  -- 绿色染料
	[2678]  = 10,   -- 甜香料
	[2692]  = 40,   -- 辣椒
	[2723]  = 25,   -- 瓶装达拉然黑葡萄酒
	[2880]  = 100,  -- 弱效助熔剂
	[3371]  = 4,    -- 空瓶
	[3372]  = 40,   -- 铅瓶
	[3466]  = 2000, -- 强效助熔剂
	[3713]  = 160,  -- 舒心草
	[3857]  = 500,  -- 煤块
	[4289]  = 50,   -- 盐
	[4291]  = 500,  -- 丝线
	[4340]  = 350,  -- 灰色染料
	[4341]  = 500,  -- 黄色染料
	[4342]  = 2500, -- 紫色染料
	[4400]  = 200,  -- 沉重的木料
	[4470]  = 38,   -- 普通木柴
	[6217]  = 124,  -- 铜棒
	[6260]  = 50,   -- 蓝色染料
	[6261]  = 1000, -- 橙色染料
	[6530]  = 100,  -- 夜色虫
	[8343]  = 2000, -- 粗丝线
	[8925]  = 5000, -- 水晶瓶
	[8932]  = 400,  -- 奥特兰克冷酪
	[10290] = 2500, -- 粉红染料
	[10647] = 2000, -- 墨水
	[10648] = 1250, -- 空白的羊皮纸
	[14341] = 5000, -- 符文线
	[17034] = 2000, -- 枫树种子
	[17035] = 2000, -- 荆棘种子
}

local PROFS = {
	{ psKey = "alchemy",        dfKey = "alchemy" },
	{ psKey = "blacksmithing",  dfKey = "blacksmithing" },
	{ psKey = "enchanting",     dfKey = "enchanting" },
	{ psKey = "engineering",    dfKey = "engineering" },
	{ psKey = "leatherworking", dfKey = "leatherworking" },
	{ psKey = "tailoring",      dfKey = "tailoring" },
	{ psKey = "cooking",        dfKey = "cooking" },
	{ psKey = "firstaid",       dfKey = "first-aid" },
}

local allItems = {}
local vendorSet = {}
for iid in pairs(VENDOR_PRICES) do
	vendorSet[iid] = true
	allItems[iid] = true
end

local pools = {}
local totalRecipes = 0

for _, p in ipairs(PROFS) do
	DF.EnsureProfRecipes(p.dfKey)
	local lv = assert(DF.ProfLeveling[p.dfKey])
	local pr = assert(DF.ProfRecipes[p.dfKey])

	for _, iid in ipairs(lv.sold or {}) do
		vendorSet[iid] = true
		allItems[iid] = true
	end

	local baseSet = {}
	for _, st in ipairs(lv.steps or {}) do
		baseSet[st[3]] = true
	end

	local seen = {}
	local outPool = {}

	local function tryAdd(sid, name, req, yel, grn, grey, regs, outItem, outQty, isRod)
		if not (sid and name and req and yel and grey and regs and #regs > 0) then return end
		if seen[sid] then return end
		if DF.ProfRecipeNIP and DF.ProfRecipeNIP[sid] then return end
		if not isRod and (req >= 300 or grey <= req) then return end

		-- Ensure every reagent has a known zhCN item name
		for _, rg in ipairs(regs) do
			if not getItemName(rg[1]) then return end
		end

		local raw = DF.ProfLearningSources.Get(p.dfKey, sid)
		local mat = raw and DF.ProfLearningSources.Materialize(raw)
		local isTrainer, isVendorFormula, trainCost = false, false, 0
		local hasRepOrSpec = false

		if mat and mat.routes then
			for _, rt in ipairs(mat.routes) do
				-- Filter out specialization-locked or reputation-locked recipes unless in baseline
				if rt.conditions then
					for _, c in ipairs(rt.conditions) do
						if c.kind == "reputation" or c.kind == "ability" then
							hasRepOrSpec = true
						end
					end
				end
				if rt.kind == "trainer" then
					isTrainer = true
					trainCost = math.max(trainCost, rt.trainingCost or 0)
				elseif rt.kind == "item" and rt.acquisition and rt.acquisition.vendors and #rt.acquisition.vendors > 0 then
					-- Only treat unlimited stock vendor formulas as easy cooking choices
					for _, v in ipairs(rt.acquisition.vendors) do
						if v.unlimited then isVendorFormula = true end
					end
				end
			end
		end

		local isBase = baseSet[sid] == true
		if hasRepOrSpec and not isBase then return end

		local keep = isTrainer or isBase or (p.psKey == "cooking" and isVendorFormula and #regs <= 2)
		if not keep then return end

		seen[sid] = true
		for _, rg in ipairs(regs) do allItems[rg[1]] = true end
		if outItem and getItemName(outItem) then allItems[outItem] = true end

		outPool[#outPool + 1] = {
			spellID = sid,
			name = name,
			req = req,
			yellow = yel,
			green = grn or math.floor((yel + grey) / 2),
			grey = grey,
			reagents = regs,
			outItem = outItem,
			outQty = outQty or 1,
			isTrainer = isTrainer,
			isBase = isBase,
			isVendorFormula = isVendorFormula,
			trainCost = trainCost,
		}
	end

	if p.dfKey == "enchanting" then
		for _, e in ipairs(pr.enchants or {}) do
			local sid = e[14]
			local name = (e[3] and e[2]) and ("附魔" .. e[3] .. " - " .. e[2]) or nil
			tryAdd(sid, name, e[5], e[6], e[7], e[8], e[9], nil, 1, false)
		end
		-- Also ensure baseline enchanting steps (including rinfo overrides) match exact Forever rinfo
		for _, st in ipairs(lv.steps or {}) do
			local sid = st[3]
			local ri = lv.rinfo and lv.rinfo[sid]
			if ri and not ri.makes then
				-- Update or add from rinfo so yellow/green/grey/reagents match baseline 100%
				for _, rec in ipairs(outPool) do
					if rec.spellID == sid then
						rec.req = ri.learn or rec.req
						rec.yellow = ri.yellow or rec.yellow
						rec.green = ri.green or rec.green
						rec.grey = ri.grey or rec.grey
						rec.reagents = ri.mats or rec.reagents
						rec.isBase = true
					end
				end
			end
		end
	else
		for _, r in ipairs(pr.rows or {}) do
			local sid, outItem, outQty = r[1], r[2], r[3]
			local name = outItem and getItemName(outItem) or nil
			tryAdd(sid, name, r[7], r[8], r[9], r[10], r[12], outItem, outQty, false)
		end
	end

	table.sort(outPool, function(a, b)
		if a.req ~= b.req then return a.req < b.req end
		return a.spellID < b.spellID
	end)
	pools[p.psKey] = outPool
	totalRecipes = totalRecipes + #outPool
end

local sortedItems = {}
for iid in pairs(allItems) do
	if getItemName(iid) then sortedItems[#sortedItems + 1] = iid end
end
table.sort(sortedItems)

local out = {}
local function w(s) out[#out + 1] = s end

w("-- CraftForge Data/CandidateRecipes.lua")
w("-- AUTO-GENERATED by tools/build_candidates_db.lua from WoW: Forever 1.60.1")
w("-- Clean trainer-taught & verified candidate recipes for V3.0 Dynamic DP CostOptimizer.")
w("")
w("local _, ns = ...")
w("")
w("local Candidates = {}")
w("ns.CandidateRecipes = Candidates")
w("")
w("-- Known Classic/Forever vendor unit prices (copper)")
w("Candidates.VendorPrices = {")
local vpIds = {}
for iid in pairs(VENDOR_PRICES) do vpIds[#vpIds + 1] = iid end
table.sort(vpIds)
for _, iid in ipairs(vpIds) do
	w(string.format("\t[%-6d] = %d,", iid, VENDOR_PRICES[iid]))
end
w("}")
w("")
w("-- Extended zhCN item catalog covering all candidate recipe reagents & outputs")
w("Candidates.Items = {")
for _, iid in ipairs(sortedItems) do
	local nm = getItemName(iid)
	if vendorSet[iid] then
		w(string.format("\t[%-6d] = { name = %s, vendor = true },", iid, luaStr(nm)))
	else
		w(string.format("\t[%-6d] = { name = %s },", iid, luaStr(nm)))
	end
end
w("}")
w("")
w("-- Candidate recipe pools per crafting/secondary profession")
w("Candidates.Pools = {")
for _, p in ipairs(PROFS) do
	w("\t" .. p.psKey .. " = {")
	for _, r in ipairs(pools[p.psKey]) do
		local regStrs = {}
		for _, rg in ipairs(r.reagents) do
			regStrs[#regStrs + 1] = string.format("{%d,%d}", rg[1], rg[2])
		end
		local extra = {}
		if r.outItem then extra[#extra + 1] = string.format("outItem=%d,outQty=%d", r.outItem, r.outQty or 1) end
		if r.trainCost and r.trainCost > 0 then extra[#extra + 1] = "trainCost=" .. tostring(r.trainCost) end
		if r.isBase then extra[#extra + 1] = "isBase=true" end
		if r.isTrainer then extra[#extra + 1] = "isTrainer=true" end
		if r.isVendorFormula then extra[#extra + 1] = "isVendorFormula=true" end
		local extraStr = (#extra > 0) and ("," .. table.concat(extra, ",")) or ""
		w(string.format("\t\t{spellID=%d,name=%s,req=%d,yellow=%d,green=%d,grey=%d,reagents={%s}%s},",
			r.spellID, luaStr(r.name), r.req, r.yellow, r.green, r.grey, table.concat(regStrs, ","), extraStr))
	end
	w("\t},")
end
w("}")
w("")
w("function Candidates.GetPool(profKey)")
w("\treturn Candidates.Pools[profKey]")
w("end")
w("")
w("function Candidates.GetVendorPrice(itemID)")
w("\treturn Candidates.VendorPrices[itemID]")
w("end")
w("")
w("function Candidates.GetItemMeta(itemID)")
w("\treturn Candidates.Items[itemID]")
w("end")
w("")

local fh = assert(io.open(OUT_PATH, "w"))
fh:write(table.concat(out, "\n"))
fh:close()

print(string.format("SUCCESS: Generated %s (%d candidate recipes, %d catalog items, %d vendor prices)",
	OUT_PATH, totalRecipes, #sortedItems, #vpIds))
for _, p in ipairs(PROFS) do
	print(string.format("  %-15s %d candidates", p.psKey, #pools[p.psKey]))
end
