-- CraftForge Data/Zones.lua
-- WoW: Forever (1.60.1) zone catalog with level ranges, adjacency graph,
-- verified Auctioneers, Trade Goods vendors, and Alliance/Horde Flight Masters.

local _, ns = ...

local Zones = {}
ns.Zones = Zones

-- Continent IDs: 0 = Eastern Kingdoms, 1 = Kalimdor, 2991 = Zephras Isle
Zones.ByID = {
	[947]  = { name = "艾泽拉斯", cont = -1 },
	[1414] = { name = "卡利姆多", cont = 1 },
	[1415] = { name = "东部王国", cont = 0 },

	-- Capital Cities
	[1453] = { name = "暴风城",   cont = 0, city = true, faction = "Alliance", minLv = 1, maxLv = 60, neighbors = { 1429, 1455 } },
	[1455] = { name = "铁炉堡",   cont = 0, city = true, faction = "Alliance", minLv = 1, maxLv = 60, neighbors = { 1426, 1453 } },
	[1457] = { name = "达纳苏斯", cont = 1, city = true, faction = "Alliance", minLv = 1, maxLv = 60, neighbors = { 1438 } },
	[1454] = { name = "奥格瑞玛", cont = 1, city = true, faction = "Horde",    minLv = 1, maxLv = 60, neighbors = { 1411, 1413, 1440 } },
	[1456] = { name = "雷霆崖",   cont = 1, city = true, faction = "Horde",    minLv = 1, maxLv = 60, neighbors = { 1412 } },
	[1458] = { name = "幽暗城",   cont = 0, city = true, faction = "Horde",    minLv = 1, maxLv = 60, neighbors = { 1420 } },

	-- Eastern Kingdoms
	[1429] = { name = "艾尔文森林",     cont = 0, faction = "Alliance", minLv = 1,  maxLv = 12, neighbors = { 1453, 1436, 1431, 1433 } },
	[1426] = { name = "丹莫罗",         cont = 0, faction = "Alliance", minLv = 1,  maxLv = 12, neighbors = { 1455, 1432 } },
	[1420] = { name = "提瑞斯法林地",   cont = 0, faction = "Horde",    minLv = 1,  maxLv = 12, neighbors = { 1458, 1421, 1422 } },
	[1436] = { name = "西部荒野",       cont = 0, faction = "Alliance", minLv = 10, maxLv = 20, neighbors = { 1429, 1431 } },
	[1432] = { name = "洛克莫丹",       cont = 0, faction = "Alliance", minLv = 10, maxLv = 20, neighbors = { 1426, 1437, 1418 } },
	[1421] = { name = "银松森林",       cont = 0, faction = "Horde",    minLv = 10, maxLv = 20, neighbors = { 1420, 1424 } },
	[1433] = { name = "赤脊山",         cont = 0, faction = "Alliance", minLv = 15, maxLv = 25, neighbors = { 1429, 1431, 1428, 2548 } },
	[1431] = { name = "暮色森林",       cont = 0, faction = "Alliance", minLv = 18, maxLv = 30, neighbors = { 1429, 1436, 1433, 1434, 1430 } },
	[1437] = { name = "湿地",           cont = 0, faction = "Alliance", minLv = 20, maxLv = 30, neighbors = { 1432, 1417 } },
	[1424] = { name = "希尔斯布莱德丘陵", cont = 0, minLv = 20, maxLv = 30, neighbors = { 1421, 1416, 1417, 1425 } },
	[1416] = { name = "奥特兰克山脉",   cont = 0, minLv = 30, maxLv = 40, neighbors = { 1424, 1422 } },
	[1417] = { name = "阿拉希高地",     cont = 0, minLv = 30, maxLv = 40, neighbors = { 1424, 1437, 1425 } },
	[1434] = { name = "荆棘谷",         cont = 0, minLv = 30, maxLv = 45, neighbors = { 1431 } },
	[1418] = { name = "荒芜之地",       cont = 0, minLv = 35, maxLv = 45, neighbors = { 1432, 1427, 2548 } },
	[1435] = { name = "悲伤沼泽",       cont = 0, minLv = 35, maxLv = 45, neighbors = { 1430, 1419, 2548 } },
	[1425] = { name = "辛特兰",         cont = 0, minLv = 40, maxLv = 50, neighbors = { 1424, 1417 } },
	[1427] = { name = "灼热峡谷",       cont = 0, minLv = 43, maxLv = 50, neighbors = { 1418, 1428 } },
	[1419] = { name = "诅咒之地",       cont = 0, minLv = 45, maxLv = 55, neighbors = { 1435 } },
	[1428] = { name = "燃烧平原",       cont = 0, minLv = 50, maxLv = 58, neighbors = { 1433, 1427 } },
	[1422] = { name = "西瘟疫之地",     cont = 0, minLv = 51, maxLv = 58, neighbors = { 1420, 1416, 1423 } },
	[1423] = { name = "东瘟疫之地",     cont = 0, minLv = 53, maxLv = 60, neighbors = { 1422 } },
	[1430] = { name = "逆风小径",       cont = 0, minLv = 55, maxLv = 60, neighbors = { 1431, 1435 } },

	-- Kalimdor
	[1411] = { name = "杜隆塔尔",       cont = 1, faction = "Horde",    minLv = 1,  maxLv = 12, neighbors = { 1454, 1413 } },
	[1412] = { name = "莫高雷",         cont = 1, faction = "Horde",    minLv = 1,  maxLv = 12, neighbors = { 1456, 1413 } },
	[1438] = { name = "泰达希尔",       cont = 1, faction = "Alliance", minLv = 1,  maxLv = 12, neighbors = { 1457, 1439 } },
	[1439] = { name = "黑海岸",         cont = 1, faction = "Alliance", minLv = 10, maxLv = 20, neighbors = { 1438, 1440, 1448 } },
	[1413] = { name = "贫瘠之地",       cont = 1, faction = "Horde",    minLv = 10, maxLv = 25, neighbors = { 1411, 1412, 1440, 1442, 1445, 1441 } },
	[1442] = { name = "石爪山脉",       cont = 1, minLv = 15, maxLv = 27, neighbors = { 1413, 1440, 1443 } },
	[1440] = { name = "灰谷",           cont = 1, minLv = 18, maxLv = 30, neighbors = { 1439, 1413, 1442, 1448, 1447 } },
	[1441] = { name = "千针石林",       cont = 1, minLv = 25, maxLv = 35, neighbors = { 1413, 1444, 1446 } },
	[1443] = { name = "凄凉之地",       cont = 1, minLv = 30, maxLv = 40, neighbors = { 1442, 1444 } },
	[1445] = { name = "尘泥沼泽",       cont = 1, minLv = 35, maxLv = 45, neighbors = { 1413 } },
	[1444] = { name = "菲拉斯",         cont = 1, minLv = 40, maxLv = 50, neighbors = { 1443, 1441 } },
	[1446] = { name = "塔纳利斯",       cont = 1, minLv = 40, maxLv = 50, neighbors = { 1441, 1449 } },
	[1447] = { name = "艾萨拉",         cont = 1, minLv = 45, maxLv = 55, neighbors = { 1440 } },
	[1448] = { name = "费伍德森林",     cont = 1, minLv = 48, maxLv = 55, neighbors = { 1440, 1439, 1450, 1452 } },
	[1449] = { name = "安戈洛环形山",   cont = 1, minLv = 48, maxLv = 55, neighbors = { 1446, 1451 } },
	[1450] = { name = "月光林地",       cont = 1, minLv = 1,  maxLv = 60, neighbors = { 1448, 1452 } },
	[1451] = { name = "希利苏斯",       cont = 1, minLv = 55, maxLv = 60, neighbors = { 1449 } },
	[1452] = { name = "冬泉谷",         cont = 1, minLv = 53, maxLv = 60, neighbors = { 1448, 1450 } },

	-- WoW: Forever Custom Zones
	[2482] = { name = "海加尔山",   cont = 1,    minLv = 55, maxLv = 60, neighbors = { 1452, 1448 } },
	[2521] = { name = "泽弗拉斯岛", cont = 2991, minLv = 1,  maxLv = 15, neighbors = {} },
	[2524] = { name = "暗矛群岛",   cont = 1, faction = "Horde", minLv = 1, maxLv = 12, neighbors = { 1411 } },
	[2548] = { name = "河谷林地",   cont = 0,    minLv = 25, maxLv = 38, neighbors = { 1433, 1418, 1435 } },
	[2652] = { name = "辛德拉",     cont = 1,    minLv = 45, maxLv = 58, neighbors = { 1444 } },
	[2665] = { name = "泽弗拉斯岛", cont = 2991, minLv = 1,  maxLv = 15, neighbors = {} },
}

-- Verified Forever 1.60.1 Auctioneer coordinates (Stormwind 1453 uses Harbor live frame)
Zones.Auctioneers = {
	{ mapID = 1453, x = 61.2, y = 71.0, faction = "Alliance", city = "暴风城", npc = "拍卖师贾克森（贸易区）" },
	{ mapID = 1455, x = 24.0, y = 72.5, faction = "Alliance", city = "铁炉堡", npc = "拍卖师巴克勒（平民区）" },
	{ mapID = 1457, x = 56.8, y = 53.8, faction = "Alliance", city = "达纳苏斯", npc = "拍卖师希尔瓦拉斯（工匠平台）" },
	{ mapID = 1454, x = 55.6, y = 63.5, faction = "Horde",    city = "奥格瑞玛", npc = "拍卖师瓦巴格（力量谷）" },
	{ mapID = 1456, x = 40.4, y = 51.8, faction = "Horde",    city = "雷霆崖", npc = "拍卖师斯塔姆皮（下层高岗）" },
	{ mapID = 1458, x = 60.5, y = 41.8, faction = "Horde",    city = "幽暗城", npc = "拍卖师特里克特（贸易区）" },
	{ mapID = 1434, x = 27.8, y = 77.1, faction = "Neutral",  city = "藏宝海湾", npc = "拍卖师克雷斯基（中立拍卖行）" },
	{ mapID = 1446, x = 52.0, y = 27.9, faction = "Neutral",  city = "加基森", npc = "中立拍卖师（加基森）" },
	{ mapID = 1452, x = 61.5, y = 37.2, faction = "Neutral",  city = "永望镇", npc = "拍卖师格里兹林（中立拍卖行）" },
	{ mapID = 2521, x = 57.9, y = 77.1, faction = "Neutral",  city = "泽弗拉斯岛", npc = "拍卖师泽蕾娜" },
}

-- Trade goods & general profession supply vendors in major cities
Zones.SupplyVendors = {
	{ mapID = 1453, x = 63.2, y = 69.5, faction = "Alliance", city = "暴风城", npc = "贸易区材料商（瓶/线/香料）" },
	{ mapID = 1453, x = 55.2, y = 85.4, faction = "Alliance", city = "暴风城", npc = "法师区炼金/裁缝材料商" },
	{ mapID = 1453, x = 64.0, y = 37.2, faction = "Alliance", city = "暴风城", npc = "矮人区锻造/工程材料商" },
	{ mapID = 1455, x = 50.8, y = 43.2, faction = "Alliance", city = "铁炉堡", npc = "大锻炉材料商" },
	{ mapID = 1455, x = 67.6, y = 54.0, faction = "Alliance", city = "铁炉堡", npc = "铁炉堡炼金/裁缝材料商" },
	{ mapID = 1457, x = 55.6, y = 24.5, faction = "Alliance", city = "达纳苏斯", npc = "工匠平台材料商" },
	{ mapID = 1454, x = 56.5, y = 34.2, faction = "Horde",    city = "奥格瑞玛", npc = "暗巷区材料商" },
	{ mapID = 1454, x = 80.5, y = 22.8, faction = "Horde",    city = "奥格瑞玛", npc = "荣誉谷锻造/工程材料商" },
	{ mapID = 1456, x = 46.2, y = 35.0, faction = "Horde",    city = "雷霆崖", npc = "中层高岗材料商" },
	{ mapID = 1458, x = 50.5, y = 73.5, faction = "Horde",    city = "幽暗城", npc = "炼金房/贸易区材料商" },
	{ mapID = 1434, x = 28.2, y = 76.4, faction = "Neutral",  city = "藏宝海湾", npc = "藏宝海湾综合材料商" },
	{ mapID = 2521, x = 57.5, y = 76.2, faction = "Neutral",  city = "泽弗拉斯岛", npc = "泽弗拉斯岛材料商" },
}

-- Capital City Flight Masters & Target Zone Flight Point Names
Zones.CityFlightMasters = {
	[1453] = { faction = "Alliance", x = 66.3, y = 62.7, npc = "暴风城飞行管理员（贸易区南）" },
	[1455] = { faction = "Alliance", x = 55.9, y = 47.9, npc = "铁炉堡飞行管理员（大锻炉）" },
	[1457] = { faction = "Alliance", x = 36.4, y = 45.6, npc = "鲁瑟兰村/达纳苏斯飞行点" },
	[1454] = { faction = "Horde",    x = 45.3, y = 63.8, npc = "奥格瑞玛飞行管理员（荣誉谷塔顶）" },
	[1456] = { faction = "Horde",    x = 46.8, y = 50.0, npc = "雷霆崖飞行管理员（中心高塔）" },
	[1458] = { faction = "Horde",    x = 63.1, y = 48.3, npc = "幽暗城飞行管理员（贸易区）" },
}

-- Friendly flight destination label per zone (for clear JourneyPlanner instructions)
Zones.FlightPointNames = {
	Alliance = {
		[1436] = "哨兵岭",
		[1433] = "湖畔镇",
		[1431] = "夜色镇",
		[1432] = "塞尔萨玛",
		[1437] = "米奈希尔港",
		[1424] = "南海镇",
		[1417] = "避难谷地",
		[1425] = "鹰巢山",
		[1434] = "藏宝海湾",
		[1427] = "瑟银哨塔",
		[1428] = "摩根的岗哨",
		[1419] = "守望堡",
		[1422] = "冰风岗",
		[1423] = "圣光之愿礼拜堂",
		[1439] = "奥伯丁",
		[1440] = "阿斯特兰纳",
		[1442] = "石爪峰",
		[1443] = "尼耶尔前哨站",
		[1445] = "塞拉摩岛",
		[1444] = "羽月要塞",
		[1446] = "加基森",
		[1447] = "塔伦迪斯营地",
		[1448] = "刺枝林地",
		[1449] = "马绍尔营地",
		[1451] = "塞纳里奥要塞",
		[1452] = "永望镇",
	},
	Horde = {
		[1421] = "瑟伯切尔",
		[1424] = "塔伦米尔",
		[1417] = "落锤镇",
		[1425] = "恶齿村",
		[1418] = "卡加斯",
		[1435] = "斯通纳德",
		[1434] = "格罗姆高/藏宝海湾",
		[1427] = "瑟银哨塔",
		[1428] = "烈焰峰",
		[1423] = "圣光之愿礼拜堂",
		[1413] = "十字路口",
		[1440] = "碎木岗哨",
		[1442] = "烈日石居",
		[1441] = "乱风岗",
		[1443] = "葬影村",
		[1445] = "蕨墙村",
		[1444] = "莫沙彻营地",
		[1446] = "加基森",
		[1447] = "瓦罗莫克",
		[1448] = "血毒岗哨",
		[1449] = "马绍尔营地",
		[1451] = "塞纳里奥要塞",
		[1452] = "永望镇",
	},
}

function Zones.Get(uiMapID) return Zones.ByID[uiMapID] end
function Zones.GetName(uiMapID) local z = Zones.ByID[uiMapID]; return z and z.name or nil end
function Zones.GetContinent(uiMapID) local z = Zones.ByID[uiMapID]; return z and z.cont or nil end
function Zones.IsCity(uiMapID) local z = Zones.ByID[uiMapID]; return z and z.city == true or false end

function Zones.MatchesFaction(entryFaction, playerFaction)
	if not entryFaction or entryFaction == "Neutral" or entryFaction == "Both" then return true end
	return entryFaction == playerFaction
end

-- BFS hop distance between two zones on the same continent (0 = same zone, 1 = adjacent, nil = unreachable)
function Zones.HopDistance(fromMapID, toMapID)
	if not (fromMapID and toMapID) then return nil end
	if fromMapID == toMapID then return 0 end
	local fz, tz = Zones.ByID[fromMapID], Zones.ByID[toMapID]
	if not (fz and tz and fz.cont == tz.cont) then return nil end

	local queue = { { id = fromMapID, d = 0 } }
	local seen = { [fromMapID] = true }
	local head = 1
	while head <= #queue do
		local cur = queue[head]
		head = head + 1
		local info = Zones.ByID[cur.id]
		for _, nb in ipairs(info and info.neighbors or {}) do
			if nb == toMapID then return cur.d + 1 end
			if not seen[nb] and Zones.ByID[nb] and Zones.ByID[nb].cont == fz.cont then
				seen[nb] = true
				queue[#queue + 1] = { id = nb, d = cur.d + 1 }
			end
		end
	end
	return nil
end

function Zones.FindNearestAuctioneer(playerMapID, px, py, playerFaction)
	playerFaction = playerFaction or "Alliance"
	local pCont = playerMapID and Zones.GetContinent(playerMapID) or nil
	local best, bestScore = nil, math.huge
	for _, ah in ipairs(Zones.Auctioneers) do
		if Zones.MatchesFaction(ah.faction, playerFaction) then
			local score
			if playerMapID and ah.mapID == playerMapID then
				local dx, dy = ah.x - (px or 50), ah.y - (py or 50)
				score = math.sqrt(dx * dx + dy * dy)
			elseif pCont and Zones.GetContinent(ah.mapID) == pCont then
				score = 500 + (ah.faction == playerFaction and 0 or 200)
			else
				score = 2000 + (ah.faction == playerFaction and 0 or 500)
			end
			if score < bestScore then bestScore, best = score, ah end
		end
	end
	return best
end

function Zones.FindNearestVendor(playerMapID, px, py, playerFaction)
	playerFaction = playerFaction or "Alliance"
	local pCont = playerMapID and Zones.GetContinent(playerMapID) or nil
	local best, bestScore = nil, math.huge
	for _, v in ipairs(Zones.SupplyVendors) do
		if Zones.MatchesFaction(v.faction, playerFaction) then
			local score
			if playerMapID and v.mapID == playerMapID then
				local dx, dy = v.x - (px or 50), v.y - (py or 50)
				score = math.sqrt(dx * dx + dy * dy)
			elseif pCont and Zones.GetContinent(v.mapID) == pCont then
				score = 500 + (v.faction == playerFaction and 0 or 200)
			else
				score = 2000 + (v.faction == playerFaction and 0 or 500)
			end
			if score < bestScore then bestScore, best = score, v end
		end
	end
	return best
end
