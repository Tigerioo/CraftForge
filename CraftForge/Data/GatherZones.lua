-- CraftForge Data/GatherZones.lua
-- Skill-tiered zone progression (1-300) for Mining, Herbalism, Skinning, and Fishing,
-- including curated hunting/fishing loops for Skinning & Fishing where nodes aren't fixed objects.

local _, ns = ...

local GatherZones = {}
ns.GatherZones = GatherZones

-- Each bracket:
--   from, to: skill range
--   targetNodes: human-readable summary of target herbs/ores/beasts/fish
--   zones: ordered list of { mapID, faction ("Both"|"Alliance"|"Horde"), note, loop = optional { {x,y,label}, ... } }

GatherZones.Brackets = {
	-------------------------------------------------------------------------
	-- 采矿 Mining (1-300)
	-------------------------------------------------------------------------
	mining = {
		{
			from = 1, to = 65,
			targetNodes = "铜矿（建议熔炼铜锭同步涨点至 65）",
			zones = {
				{ mapID = 1426, faction = "Alliance", note = "丹莫罗外围山脚铜矿极其密集，安全无精英" },
				{ mapID = 1429, faction = "Alliance", note = "艾尔文森林矿洞与北侧山脊铜矿丰富" },
				{ mapID = 1411, faction = "Horde",    note = "杜隆塔尔峡谷与山壁环绕铜矿极多" },
				{ mapID = 1412, faction = "Horde",    note = "莫高雷环形山脉一圈铜矿刷新快" },
				{ mapID = 1439, faction = "Alliance", note = "黑海岸沿山壁南北环线" },
				{ mapID = 2521, faction = "Both",     note = "泽弗拉斯岛（无限服新手区铜矿/琥珀）" },
			},
		},
		{
			from = 65, to = 125,
			targetNodes = "锡矿、银矿（75+，可熔炼青铜锭冲至 100）",
			zones = {
				{ mapID = 1433, faction = "Alliance", note = "赤脊山环湖与北侧山崖锡矿密集" },
				{ mapID = 1436, faction = "Alliance", note = "西部荒野海岸崖壁与矿洞" },
				{ mapID = 1413, faction = "Horde",    note = "贫瘠之地中部与南部山地锡矿+银矿多" },
				{ mapID = 1424, faction = "Both",     note = "希尔斯布莱德丘陵北侧矿洞与山脉" },
				{ mapID = 1441, faction = "Both",     note = "千针石林峭壁锡矿集中" },
				{ mapID = 1437, faction = "Alliance", note = "湿地四周山壁锡矿/铁矿过渡区" },
			},
		},
		{
			from = 125, to = 175,
			targetNodes = "铁矿石、金矿（155+，熔炼铁锭至 160）",
			zones = {
				{ mapID = 1417, faction = "Both",     note = "阿拉希高地环形山壁，铁矿全图最密！" },
				{ mapID = 1441, faction = "Both",     note = "千针石林闪光平原外圈与北山壁" },
				{ mapID = 1443, faction = "Both",     note = "凄凉之地外围山谷竞争少" },
				{ mapID = 1434, faction = "Both",     note = "荆棘谷中北部山脊铁矿丰富" },
				{ mapID = 1418, faction = "Both",     note = "荒芜之地东侧与北侧山脉" },
			},
		},
		{
			from = 175, to = 245,
			targetNodes = "秘银矿脉、真银矿脉（230+）",
			zones = {
				{ mapID = 1418, faction = "Both",     note = "荒芜之地大环线：秘银+铁矿最经典冲级图！" },
				{ mapID = 1425, faction = "Both",     note = "辛特兰山脉环线，秘银与真银极多" },
				{ mapID = 1446, faction = "Both",     note = "塔纳利斯沙漠外圈山脚，视野开阔好跑环" },
				{ mapID = 1427, faction = "Both",     note = "灼热峡谷环绕熔渣之池，秘银+黑铁矿" },
				{ mapID = 1444, faction = "Both",     note = "菲拉斯南北山谷与洞穴" },
			},
		},
		{
			from = 245, to = 275,
			targetNodes = "瑟银矿脉（245+）、真银矿脉",
			zones = {
				{ mapID = 1449, faction = "Both",     note = "安戈洛环形山外圈一圈瑟银矿最密！" },
				{ mapID = 1419, faction = "Both",     note = "诅咒之地四周山崖，瑟银刷新快" },
				{ mapID = 1448, faction = "Both",     note = "费伍德森林沿主路两侧山体" },
				{ mapID = 1428, faction = "Both",     note = "燃烧平原南北两圈瑟银丰富" },
			},
		},
		{
			from = 275, to = 300,
			targetNodes = "富瑟银矿（275+）、瑟银矿脉",
			zones = {
				{ mapID = 1423, faction = "Both",     note = "东瘟疫之地大环线，富瑟银矿全图最高密度！" },
				{ mapID = 1452, faction = "Both",     note = "冬泉谷南/北双环线，顺带出奥术水晶" },
				{ mapID = 1449, faction = "Both",     note = "安戈洛环形山外圈+火羽山（富瑟银密集）" },
				{ mapID = 1447, faction = "Both",     note = "艾萨拉外围山崖竞争较少" },
				{ mapID = 1451, faction = "Both",     note = "希利苏斯虫巢外围富瑟银" },
			},
		},
	},

	-------------------------------------------------------------------------
	-- 草药学 Herbalism (1-300)
	-------------------------------------------------------------------------
	herbalism = {
		{
			from = 1, to = 50,
			targetNodes = "宁神花、银叶草、地根草（15+）",
			zones = {
				{ mapID = 1429, faction = "Alliance", note = "艾尔文森林树林与小径宁神花/银叶草极多" },
				{ mapID = 1438, faction = "Alliance", note = "泰达希尔环路轻松采到 50" },
				{ mapID = 1420, faction = "Horde",    note = "提瑞斯法林地全图密集，路线平缓" },
				{ mapID = 1412, faction = "Horde",    note = "莫高雷草原开阔，视野极佳" },
				{ mapID = 1411, faction = "Horde",    note = "杜隆塔尔河岸与山脚草药环线" },
				{ mapID = 2521, faction = "Both",     note = "泽弗拉斯岛（无限服新手区草药）" },
			},
		},
		{
			from = 50, to = 100,
			targetNodes = "魔皇草（50+）、石南草（70+）、荆棘藻（85+）",
			zones = {
				{ mapID = 1424, faction = "Both",     note = "希尔斯布莱德丘陵：魔皇草+石南草+跌打草黄金环！" },
				{ mapID = 1413, faction = "Horde",    note = "贫瘠之地中部草原魔皇草/石南草极密" },
				{ mapID = 1439, faction = "Alliance", note = "黑海岸南北海岸线（含水下荆棘藻）" },
				{ mapID = 1436, faction = "Alliance", note = "西部荒野农场环线魔皇草与石南草多" },
				{ mapID = 1433, faction = "Alliance", note = "赤脊山沿湖与道路周边" },
			},
		},
		{
			from = 100, to = 170,
			targetNodes = "跌打草、野钢花（115+）、皇血草（125+）、活根草（150+）",
			zones = {
				{ mapID = 1424, faction = "Both",     note = "希尔斯布莱德丘陵沿河+山麓全覆盖 100-170" },
				{ mapID = 1437, faction = "Alliance", note = "湿地河岸与沼泽，活根草/皇血草密集" },
				{ mapID = 1440, faction = "Both",     note = "灰谷河岸与森林，野钢花/皇血草/活根草齐全" },
				{ mapID = 1434, faction = "Both",     note = "荆棘谷北部河谷，草药密度全图顶尖" },
				{ mapID = 1417, faction = "Both",     note = "阿拉希高地野钢花与枯叶草多" },
			},
		},
		{
			from = 170, to = 230,
			targetNodes = "金棘草（170+）、卡德加的胡须（185+）、火焰花（205+）、紫莲花（210+）",
			zones = {
				{ mapID = 1434, faction = "Both",     note = "荆棘谷中南部：金棘草+卡德加的胡须极度密集！" },
				{ mapID = 1435, faction = "Both",     note = "悲伤沼泽：枯叶草+金棘草+卡德加+盲目草一站式冲级" },
				{ mapID = 1425, faction = "Both",     note = "辛特兰：紫莲花+太阳草+金棘草" },
				{ mapID = 1444, faction = "Both",     note = "菲拉斯森林与遗迹" },
				{ mapID = 1446, faction = "Both",     note = "塔纳利斯沙漠刷火焰花与紫莲花" },
			},
		},
		{
			from = 230, to = 270,
			targetNodes = "太阳草（230+）、盲目草（235+）、格罗姆之血（250+）、黄金参（260+）",
			zones = {
				{ mapID = 1435, faction = "Both",     note = "悲伤沼泽盲目草全图最高密度，1小时冲 265！" },
				{ mapID = 1448, faction = "Both",     note = "费伍德森林：格罗姆之血+黄金参+梦叶草" },
				{ mapID = 1425, faction = "Both",     note = "辛特兰太阳草+黄金参" },
				{ mapID = 1447, faction = "Both",     note = "艾萨拉：太阳草+黄金参+梦叶草，风景好竞争少" },
				{ mapID = 1449, faction = "Both",     note = "安戈洛环形山：太阳草+黄金参+梦叶草" },
			},
		},
		{
			from = 270, to = 300,
			targetNodes = "梦叶草（270+）、山鼠草（280+）、瘟疫花（285+）、冰盖草（290+）",
			zones = {
				{ mapID = 1423, faction = "Both",     note = "东瘟疫之地：梦叶草+瘟疫花+山鼠草冲满 300 首选！" },
				{ mapID = 1449, faction = "Both",     note = "安戈洛环形山大环线：梦叶草+山鼠草极密集" },
				{ mapID = 1452, faction = "Both",     note = "冬泉谷：冰盖草+山鼠草高价值路线" },
				{ mapID = 1422, faction = "Both",     note = "西瘟疫之地瘟疫花与梦叶草" },
				{ mapID = 1448, faction = "Both",     note = "费伍德森林北段梦叶草与瘟疫花" },
			},
		},
	},

	-------------------------------------------------------------------------
	-- 剥皮 Skinning (1-300) - Curated high-density beast hunting loops
	-------------------------------------------------------------------------
	skinning = {
		{
			from = 1, to = 75,
			targetNodes = "轻皮、破损的皮革（5-12级野兽：狼/野猪/熊）",
			zones = {
				{
					mapID = 1429, faction = "Alliance",
					note = "艾尔文森林：闪金镇周边野猪与灰狼密集循环",
					loop = {
						{ x = 44.5, y = 63.0, label = "闪金镇北野猪林" },
						{ x = 52.0, y = 66.0, label = "水晶湖西岸狼群" },
						{ x = 62.0, y = 64.0, label = "阿祖拉北侧幼熊" },
						{ x = 68.5, y = 73.0, label = "东谷伐木场西" },
						{ x = 56.0, y = 78.0, label = "布莱克威尔南瓜田南" },
						{ x = 42.0, y = 76.0, label = "法戈第矿洞东狼群" },
						{ x = 35.0, y = 68.0, label = "石碑湖西岸野猪" },
					},
				},
				{
					mapID = 1411, faction = "Horde",
					note = "杜隆塔尔：剃刀岭外野猪与蝎子环线",
					loop = {
						{ x = 50.5, y = 44.0, label = "剃刀岭西野猪群" },
						{ x = 45.0, y = 52.0, label = "枯水谷口蝎子" },
						{ x = 48.0, y = 62.0, label = "森金村北迅猛龙" },
						{ x = 54.0, y = 65.0, label = "海滨迅猛龙群" },
						{ x = 56.5, y = 52.0, label = "回音群岛北岸" },
						{ x = 53.5, y = 39.0, label = "奥格门外野猪" },
					},
				},
				{
					mapID = 1412, faction = "Horde",
					note = "莫高雷：血蹄村四周陆行鸟与草原狼",
					loop = {
						{ x = 48.0, y = 56.0, label = "血蹄村北陆行鸟" },
						{ x = 55.0, y = 52.0, label = "东草原狼群" },
						{ x = 58.0, y = 62.0, label = "东南美洲狮" },
						{ x = 48.0, y = 68.0, label = "南侧野猪群" },
						{ x = 40.0, y = 62.0, label = "西草原科多兽" },
					},
				},
			},
		},
		{
			from = 75, to = 150,
			targetNodes = "中皮、轻皮（15-26级野兽：陆行鸟/豹/狼/迅猛龙）",
			zones = {
				{
					mapID = 1437, faction = "Alliance",
					note = "湿地：鳄鱼、迅猛龙与恐龙环线，刷新快",
					loop = {
						{ x = 22.0, y = 52.0, label = "米奈希尔港东鳄鱼滩" },
						{ x = 32.0, y = 46.0, label = "湿地中部迅猛龙群" },
						{ x = 45.0, y = 44.0, label = "恐龙平原北" },
						{ x = 52.0, y = 58.0, label = "莫什奥格西侧豹群" },
						{ x = 38.0, y = 65.0, label = "南部沼泽鳄鱼" },
						{ x = 25.0, y = 62.0, label = "西南沼泽狼群" },
					},
				},
				{
					mapID = 1413, faction = "Horde",
					note = "贫瘠之地：十字路口外狮子、斑马与迅猛龙环",
					loop = {
						{ x = 48.0, y = 48.0, label = "十字路口西斑马群" },
						{ x = 45.0, y = 56.0, label = "陶拉祖北迅猛龙" },
						{ x = 52.0, y = 62.0, label = "南部平原狮子群" },
						{ x = 58.0, y = 52.0, label = "迅猛龙巢穴外圈" },
						{ x = 56.0, y = 38.0, label = "棘齿城西陆行鸟" },
					},
				},
				{
					mapID = 1424, faction = "Both",
					note = "希尔斯布莱德丘陵：雪人洞与山区狮群",
					loop = {
						{ x = 46.0, y = 32.0, label = "雪人洞外围" },
						{ x = 54.0, y = 36.0, label = "塔伦米尔南山地狮" },
						{ x = 60.0, y = 45.0, label = "东侧蜘蛛与灰熊" },
						{ x = 48.0, y = 52.0, label = "南海镇北狼群" },
						{ x = 38.0, y = 44.0, label = "希尔斯布莱德农场西" },
					},
				},
			},
		},
		{
			from = 150, to = 225,
			targetNodes = "重皮、厚皮（30-42级野兽：猛虎/黑豹/迅猛龙/猩猩）",
			zones = {
				{
					mapID = 1434, faction = "Both",
					note = "荆棘谷：奈辛瓦里营地周边虎豹迅猛龙全游最密！",
					loop = {
						{ x = 34.0, y = 14.0, label = "奈辛瓦里东虎群" },
						{ x = 42.0, y = 18.0, label = "北河岸黑豹" },
						{ x = 45.0, y = 26.0, label = "库尔森西迅猛龙" },
						{ x = 34.0, y = 32.0, label = "格罗姆高北虎群" },
						{ x = 28.0, y = 22.0, label = "西北河谷迅猛龙" },
						{ x = 30.0, y = 14.0, label = "幼豹林" },
					},
				},
				{
					mapID = 1417, faction = "Both",
					note = "阿拉希高地：高地迅猛龙与平原陆行鸟大环线",
					loop = {
						{ x = 48.0, y = 42.0, label = "高地迅猛龙群北" },
						{ x = 58.0, y = 50.0, label = "枯木东侧陆行鸟" },
						{ x = 54.0, y = 66.0, label = "南部迅猛龙平原" },
						{ x = 38.0, y = 62.0, label = "西南蜘蛛与野兽" },
						{ x = 36.0, y = 46.0, label = "避难谷地东" },
					},
				},
			},
		},
		{
			from = 225, to = 300,
			targetNodes = "厚皮、硬甲皮（45-58级野兽：雪人/魔暴龙/猩猩/冬泉豹）",
			zones = {
				{
					mapID = 1449, faction = "Both",
					note = "安戈洛环形山：大猩猩、迅猛龙与翼手龙无缝刷剥至 300！",
					loop = {
						{ x = 62.0, y = 26.0, label = "蘑菇石大猩猩群" },
						{ x = 68.0, y = 44.0, label = "东侧迅猛龙群" },
						{ x = 64.0, y = 68.0, label = "东南剑龙平原" },
						{ x = 44.0, y = 72.0, label = "火羽山南侧翼手龙" },
						{ x = 32.0, y = 52.0, label = "西部沼泽野兽" },
						{ x = 38.0, y = 24.0, label = "拉卡利油沼北迅猛龙" },
					},
				},
				{
					mapID = 1452, faction = "Both",
					note = "冬泉谷：雪人与冬泉霜刃豹，高产硬甲皮",
					loop = {
						{ x = 64.0, y = 42.0, label = "永望镇东雪人区" },
						{ x = 66.0, y = 56.0, label = "冰蓟岭雪人洞" },
						{ x = 56.0, y = 62.0, label = "冬泉南豹群" },
						{ x = 46.0, y = 46.0, label = "霜刀石南野兽" },
						{ x = 52.0, y = 28.0, label = "北部冬泉豹与奇美拉" },
					},
				},
				{
					mapID = 1444, faction = "Both",
					note = "菲拉斯：恐怖之岛与雪人洞（适合 225-265 过渡）",
					loop = {
						{ x = 52.0, y = 56.0, label = "雪人洞外" },
						{ x = 62.0, y = 50.0, label = "林地狼群" },
						{ x = 68.0, y = 44.0, label = "莫沙彻西侧熊群" },
						{ x = 58.0, y = 38.0, label = "双塔山南野兽" },
					},
				},
			},
		},
	},

	-------------------------------------------------------------------------
	-- 钓鱼 Fishing (1-300)
	-------------------------------------------------------------------------
	fishing = {
		{
			from = 1, to = 75,
			targetNodes = "任意新手/主城水域（1-75 不跑鱼，原地连钓）",
			zones = {
				{
					mapID = 1453, faction = "Alliance",
					note = "暴风城运河：紧邻钓鱼训练师，1-75 最快！",
					loop = {
						{ x = 54.5, y = 69.5, label = "暴风城贸易区运河" },
						{ x = 48.0, y = 63.0, label = "教堂广场南运河" },
						{ x = 64.0, y = 56.0, label = "旧城区运河" },
					},
				},
				{
					mapID = 1454, faction = "Horde",
					note = "奥格瑞玛荣誉谷水池：紧邻训练师鲁玛克",
					loop = {
						{ x = 69.5, y = 29.8, label = "荣誉谷水池（训练师旁）" },
						{ x = 66.0, y = 36.0, label = "荣誉谷南岸" },
					},
				},
				{
					mapID = 1429, faction = "Alliance",
					note = "艾尔文森林水晶湖",
					loop = {
						{ x = 53.0, y = 66.0, label = "水晶湖北岸" },
						{ x = 54.5, y = 70.5, label = "水晶湖南岸" },
					},
				},
			},
		},
		{
			from = 75, to = 150,
			targetNodes = "黑口鱼群、火鳞鳝鱼群、变异鱼群（挂+50鱼饵防跑鱼）",
			zones = {
				{
					mapID = 1437, faction = "Alliance",
					note = "湿地海岸线：黑口鱼群与火鳞鳝鱼群丰富",
					loop = {
						{ x = 14.0, y = 42.0, label = "米奈希尔北海岸" },
						{ x = 12.0, y = 58.0, label = "湿地西海岸" },
						{ x = 18.0, y = 70.0, label = "西南海湾鱼群" },
					},
				},
				{
					mapID = 1413, faction = "Horde",
					note = "贫瘠之地：甜水绿洲（变异鱼）+ 棘齿城海岸",
					loop = {
						{ x = 55.0, y = 42.5, label = "甜水绿洲（变异鱼）" },
						{ x = 48.5, y = 39.5, label = "遗忘之池" },
						{ x = 63.5, y = 38.5, label = "棘齿城码头" },
					},
				},
				{
					mapID = 1424, faction = "Both",
					note = "希尔斯布莱德南海岸（顺带钓黑口鱼赚钱）",
					loop = {
						{ x = 49.0, y = 60.0, label = "南海镇码头" },
						{ x = 38.0, y = 65.0, label = "西部海岸线" },
						{ x = 58.0, y = 64.0, label = "东部海滩" },
					},
				},
			},
		},
		{
			from = 150, to = 225,
			targetNodes = "大鼠尾鱼群、火鳞鳝鱼群（125+ 在藏宝海湾买《中级钓鱼教材》）",
			zones = {
				{
					mapID = 1434, faction = "Both",
					note = "荆棘谷海岸线：顺路在藏宝海湾买中级教材，鱼群极多！",
					loop = {
						{ x = 25.5, y = 75.0, label = "藏宝海湾码头" },
						{ x = 23.0, y = 56.0, label = "格罗姆高南海岸" },
						{ x = 29.0, y = 44.0, label = "中段沙滩鱼群" },
						{ x = 27.0, y = 28.0, label = "格罗姆高北海岸" },
					},
				},
				{
					mapID = 1445, faction = "Both",
					note = "尘泥沼泽海岸：225 级顺路找纳特·帕格接大师钓鱼任务",
					loop = {
						{ x = 58.5, y = 60.0, label = "帕格的渔点" },
						{ x = 65.0, y = 56.0, label = "塞拉摩南岸" },
						{ x = 62.0, y = 40.0, label = "北部海滩" },
					},
				},
			},
		},
		{
			from = 225, to = 300,
			targetNodes = "石鳞鳗群、冬鱿鱼、阳鳞鲑鱼（225+ 尘泥沼泽纳特·帕格大师任务）",
			zones = {
				{
					mapID = 1446, faction = "Both",
					note = "塔纳利斯热砂港海岸：石鳞鳗与冬鱿鱼高收益冲 300！",
					loop = {
						{ x = 67.5, y = 23.5, label = "热砂港码头" },
						{ x = 68.0, y = 38.0, label = "落帆海湾北" },
						{ x = 70.0, y = 52.0, label = "失落之湾海岸" },
						{ x = 64.0, y = 62.0, label = "南部海滩鱼群" },
					},
				},
				{
					mapID = 1447, faction = "Both",
					note = "艾萨拉风暴海湾：水元素之水与石鳞鳗群极富",
					loop = {
						{ x = 52.0, y = 54.0, label = "风暴海湾西" },
						{ x = 62.0, y = 48.0, label = "艾萨拉中部海湾" },
						{ x = 74.0, y = 44.0, label = "东部礁石海岸" },
						{ x = 66.0, y = 64.0, label = "南岸礁石群" },
					},
				},
				{
					mapID = 1444, faction = "Both",
					note = "菲拉斯羽月要塞海岸（联盟首选）",
					loop = {
						{ x = 30.0, y = 42.0, label = "羽月要塞北岸" },
						{ x = 32.0, y = 50.0, label = "羽月要塞南岸" },
						{ x = 44.0, y = 46.0, label = "被遗忘的海岸" },
					},
				},
			},
		},
	},
}

-- Find recommended bracket & filtered zones for (profKey, currentSkill, playerFaction)
function GatherZones.GetBracket(profKey, skill)
	local list = GatherZones.Brackets[profKey]
	if not list then return nil end
	skill = skill or 1
	for _, b in ipairs(list) do
		if skill < b.to then
			return b
		end
	end
	return list[#list]
end

function GatherZones.GetRecommendedZones(profKey, skill, playerFaction)
	local bracket = GatherZones.GetBracket(profKey, skill)
	if not bracket then return {}, nil end
	playerFaction = playerFaction or "Alliance"
	local primary, secondary = {}, {}
	for _, z in ipairs(bracket.zones) do
		if z.faction == playerFaction or z.faction == "Both" then
			primary[#primary + 1] = z
		else
			secondary[#secondary + 1] = z
		end
	end
	for _, z in ipairs(secondary) do
		primary[#primary + 1] = z
	end
	return primary, bracket
end
