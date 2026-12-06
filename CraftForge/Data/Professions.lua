-- CraftForge Data/Professions.lua
-- Complete metadata and Alliance/Horde trainers (1-300) for all 12 WoW: Forever professions.

local _, ns = ...

local Professions = {}
ns.Professions = Professions

-- Standard Vanilla / Forever profession rank caps
Professions.Tiers = {
	{ rank = 1, name = "初级（学徒）", cap = 75,  reqSkill = 0,   reqLevel = 1  },
	{ rank = 2, name = "中级（技工）", cap = 150, reqSkill = 50,  reqLevel = 10 },
	{ rank = 3, name = "高级（专家）", cap = 225, reqSkill = 125, reqLevel = 20 },
	{ rank = 4, name = "大师级（工匠）", cap = 300, reqSkill = 200, reqLevel = 35 },
}

-- Ordered display list of all 12 professions
Professions.Order = {
	"alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring",
	"mining", "herbalism", "skinning",
	"cooking", "firstaid", "fishing",
}

-- Profession definitions & trainer rosters (maxCap = max skill cap this trainer can teach)
Professions.List = {
	alchemy = {
		key = "alchemy", skillID = 171, spellID = 2259,
		name = "炼金术", short = "炼金", category = "crafting",
		icon = "Interface\\Icons\\Trade_Alchemy",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 55.5, y = 85.6, name = "泰兰希尔", loc = "暴风城 · 法师区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1453, x = 55.6, y = 85.9, name = "莉莉希亚·夜风", loc = "暴风城 · 法师区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1455, x = 66.5, y = 55.2, name = "塔利·布雷高德", loc = "铁炉堡 · 工匠区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1457, x = 54.9, y = 24.0, name = "安尼希尔", loc = "达纳苏斯 · 工匠平台" },
			{ faction = "Alliance", maxCap = 300, mapID = 1444, x = 32.7, y = 43.8, name = "凯兰娜·风语", loc = "菲拉斯 · 羽月要塞" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 56.8, y = 33.0, name = "耶尔玛克", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 225, mapID = 1458, x = 47.7, y = 73.1, name = "赫伯特·哈尔希医生", loc = "幽暗城 · 炼金房" },
			{ faction = "Horde",    maxCap = 225, mapID = 1456, x = 46.6, y = 33.2, name = "本娜·冰蹄", loc = "雷霆崖 · 中层高岗" },
			{ faction = "Horde",    maxCap = 300, mapID = 1435, x = 48.4, y = 55.7, name = "罗格瓦尔", loc = "悲伤沼泽 · 斯通纳德" },
		},
	},
	blacksmithing = {
		key = "blacksmithing", skillID = 164, spellID = 2018,
		name = "锻造", short = "锻造", category = "crafting",
		icon = "Interface\\Icons\\Trade_BlackSmithing",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 63.5, y = 37.0, name = "塞鲁姆·深炉", loc = "暴风城 · 矮人区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1455, x = 51.8, y = 42.6, name = "本古斯·深炉", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 81.5, y = 23.2, name = "萨鲁·钢怒", loc = "奥格瑞玛 · 荣誉谷" },
			{ faction = "Horde",    maxCap = 225, mapID = 1454, x = 80.2, y = 23.5, name = "奥克鲁什", loc = "奥格瑞玛 · 荣誉谷" },
			{ faction = "Horde",    maxCap = 225, mapID = 1456, x = 39.4, y = 55.6, name = "卡恩·石蹄", loc = "雷霆崖 · 下层高岗" },
			{ faction = "Horde",    maxCap = 225, mapID = 1458, x = 61.5, y = 29.8, name = "詹姆斯·范·布朗特", loc = "幽暗城 · 军事区" },
			{ faction = "Neutral",  maxCap = 300, mapID = 1434, x = 28.2, y = 75.4, name = "布里克·基克拉夫", loc = "荆棘谷 · 藏宝海湾" },
		},
	},
	enchanting = {
		key = "enchanting", skillID = 333, spellID = 7411,
		name = "附魔", short = "附魔", category = "crafting",
		icon = "Interface\\Icons\\Trade_Engraving",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 52.8, y = 74.2, name = "卢坎·考迪尔", loc = "暴风城 · 法师区" },
			{ faction = "Alliance", maxCap = 150, mapID = 1455, x = 60.2, y = 45.2, name = "吉姆布斯·莱特", loc = "铁炉堡 · 秘法区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1429, x = 64.9, y = 70.7, name = "基塔·费温德", loc = "艾尔文森林 · 阿祖拉之塔" },
			{ faction = "Alliance", maxCap = 225, mapID = 1457, x = 60.8, y = 14.5, name = "塔拉丹", loc = "达纳苏斯 · 工匠平台" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 53.8, y = 38.4, name = "戈丹", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 150, mapID = 1458, x = 61.7, y = 61.0, name = "拉维尼娅·克罗", loc = "幽暗城 · 魔法区" },
			{ faction = "Horde",    maxCap = 225, mapID = 1442, x = 49.2, y = 57.2, name = "哈加尔", loc = "石爪山脉 · 烈日石居" },
			{ faction = "Neutral",  maxCap = 300, mapID = 1418, x = 42.6, y = 13.0, name = "安诺拉（奥达曼副本内）", loc = "荒芜之地 · 奥达曼副本内（正门入口 42.6, 13.0）" },
		},
	},
	engineering = {
		key = "engineering", skillID = 202, spellID = 4036,
		name = "工程学", short = "工程", category = "crafting",
		icon = "Interface\\Icons\\Trade_Engineering",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 61.8, y = 32.0, name = "利廉姆·斯帕克", loc = "暴风城 · 矮人区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1455, x = 68.8, y = 44.0, name = "宾斯匹德", loc = "铁炉堡 · 工匠区" },
			{ faction = "Horde",    maxCap = 225, mapID = 1454, x = 75.8, y = 25.0, name = "罗克西克", loc = "奥格瑞玛 · 荣誉谷" },
			{ faction = "Horde",    maxCap = 150, mapID = 1458, x = 76.2, y = 74.0, name = "格拉汉姆·范·塔伦", loc = "幽暗城 · 盗贼区" },
			{ faction = "Neutral",  maxCap = 300, mapID = 1446, x = 52.4, y = 27.2, name = "巴兹克·置钳", loc = "塔纳利斯 · 加基森" },
		},
	},
	leatherworking = {
		key = "leatherworking", skillID = 165, spellID = 2108,
		name = "制皮", short = "制皮", category = "crafting",
		icon = "Interface\\Icons\\Trade_LeatherWorking",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 71.8, y = 62.6, name = "西蒙·坦纳尔", loc = "暴风城 · 旧城区" },
			{ faction = "Alliance", maxCap = 225, mapID = 1455, x = 40.6, y = 33.4, name = "芬比斯·深须", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Alliance", maxCap = 225, mapID = 1457, x = 64.4, y = 21.8, name = "泰罗尼斯", loc = "达纳苏斯 · 工匠平台" },
			{ faction = "Alliance", maxCap = 300, mapID = 1425, x = 13.4, y = 43.4, name = "德拉克·石拳", loc = "辛特兰 · 鹰巢山" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 63.2, y = 44.6, name = "卡罗尔", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 225, mapID = 1456, x = 41.8, y = 42.6, name = "尤纳", loc = "雷霆崖 · 中层高岗" },
			{ faction = "Horde",    maxCap = 225, mapID = 1458, x = 70.4, y = 58.6, name = "阿瑟·摩尔", loc = "幽暗城 · 盗贼区" },
			{ faction = "Horde",    maxCap = 300, mapID = 1444, x = 74.5, y = 42.8, name = "哈拉玛", loc = "菲拉斯 · 莫沙彻营地" },
		},
	},
	tailoring = {
		key = "tailoring", skillID = 197, spellID = 3908,
		name = "裁缝", short = "裁缝", category = "crafting",
		icon = "Interface\\Icons\\Trade_Tailoring",
		trainers = {
			{ faction = "Alliance", maxCap = 225, mapID = 1453, x = 53.0, y = 81.4, name = "乔吉奥·波利罗", loc = "暴风城 · 法师区" },
			{ faction = "Alliance", maxCap = 150, mapID = 1455, x = 44.2, y = 29.0, name = "吉米·雷克", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Alliance", maxCap = 225, mapID = 1457, x = 61.2, y = 23.0, name = "梅尔娜", loc = "达纳苏斯 · 工匠平台" },
			{ faction = "Alliance", maxCap = 300, mapID = 1445, x = 66.2, y = 51.8, name = "提莫斯·沃森特", loc = "尘泥沼泽 · 塞拉摩" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 63.6, y = 50.0, name = "玛加尔", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 225, mapID = 1458, x = 71.0, y = 29.2, name = "约瑟夫·格雷戈里", loc = "幽暗城 · 魔法区" },
			{ faction = "Horde",    maxCap = 300, mapID = 1424, x = 63.6, y = 20.8, name = "达瑞尔·斯塔克", loc = "希尔斯布莱德 · 塔伦米尔" },
		},
	},
	mining = {
		key = "mining", skillID = 186, spellID = 2575,
		name = "采矿", short = "采矿", category = "gathering",
		icon = "Interface\\Icons\\Trade_Mining",
		trainers = {
			{ faction = "Alliance", maxCap = 300, mapID = 1453, x = 59.8, y = 37.6, name = "吉尔曼·石手", loc = "暴风城 · 矮人区" },
			{ faction = "Alliance", maxCap = 300, mapID = 1455, x = 50.4, y = 26.2, name = "吉奥·铜须", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Horde",    maxCap = 300, mapID = 1454, x = 73.0, y = 26.8, name = "玛卡鲁", loc = "奥格瑞玛 · 荣誉谷" },
			{ faction = "Horde",    maxCap = 300, mapID = 1456, x = 34.4, y = 57.8, name = "布雷克·石蹄", loc = "雷霆崖 · 下层高岗" },
			{ faction = "Horde",    maxCap = 300, mapID = 1458, x = 56.2, y = 37.6, name = "布罗姆·基利安", loc = "幽暗城 · 军事区" },
		},
	},
	herbalism = {
		key = "herbalism", skillID = 182, spellID = 2366,
		name = "草药学", short = "采药", category = "gathering",
		icon = "Interface\\Icons\\Trade_Herbalism",
		trainers = {
			{ faction = "Alliance", maxCap = 300, mapID = 1453, x = 54.4, y = 84.2, name = "塔尼莎·布莱特", loc = "暴风城 · 法师区" },
			{ faction = "Alliance", maxCap = 300, mapID = 1455, x = 55.6, y = 59.0, name = "雷娜·石枝", loc = "铁炉堡 · 神秘区" },
			{ faction = "Alliance", maxCap = 300, mapID = 1457, x = 48.0, y = 68.0, name = "菲罗迪恩·唤月", loc = "达纳苏斯 · 神庙花园" },
			{ faction = "Horde",    maxCap = 300, mapID = 1454, x = 55.6, y = 39.6, name = "加迪", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 300, mapID = 1456, x = 49.8, y = 40.4, name = "科米·晨风", loc = "雷霆崖 · 中层高岗" },
			{ faction = "Horde",    maxCap = 300, mapID = 1458, x = 54.2, y = 49.6, name = "玛莎·奥尔顿", loc = "幽暗城 · 炼金房" },
		},
	},
	skinning = {
		key = "skinning", skillID = 393, spellID = 8613,
		name = "剥皮", short = "剥皮", category = "gathering",
		icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
		trainers = {
			{ faction = "Alliance", maxCap = 300, mapID = 1453, x = 72.2, y = 62.2, name = "玛丽斯·格兰杰", loc = "暴风城 · 旧城区" },
			{ faction = "Alliance", maxCap = 300, mapID = 1455, x = 40.0, y = 32.6, name = "巴尔萨斯·裂石", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Alliance", maxCap = 300, mapID = 1457, x = 64.4, y = 21.0, name = "艾拉德瑞尔", loc = "达纳苏斯 · 工匠平台" },
			{ faction = "Horde",    maxCap = 300, mapID = 1454, x = 63.4, y = 45.2, name = "苏尔德", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 300, mapID = 1456, x = 44.4, y = 43.2, name = "摩尔·硬角", loc = "雷霆崖 · 中层高岗" },
			{ faction = "Horde",    maxCap = 300, mapID = 1458, x = 70.4, y = 59.2, name = "基里安·哈根", loc = "幽暗城 · 盗贼区" },
		},
	},
	cooking = {
		key = "cooking", skillID = 185, spellID = 2550,
		name = "烹饪", short = "烹饪", category = "secondary",
		icon = "Interface\\Icons\\INV_Misc_Food_15",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 77.6, y = 53.2, name = "斯蒂芬·雷巴克", loc = "暴风城 · 旧城区" },
			{ faction = "Alliance", maxCap = 150, mapID = 1455, x = 60.0, y = 36.8, name = "达瑞尔·瑞克努索", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Alliance", maxCap = 225, mapID = 1440, x = 49.6, y = 67.0, name = "珊德拉（购中级烹饪教材）", loc = "灰谷 · 银风避难所（购买《中级烹饪教材》）" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 57.5, y = 53.6, name = "扎姆加", loc = "奥格瑞玛 · 暗巷" },
			{ faction = "Horde",    maxCap = 150, mapID = 1458, x = 62.2, y = 44.6, name = "尤妮斯·布尔奇", loc = "幽暗城 · 贸易区" },
			{ faction = "Horde",    maxCap = 225, mapID = 1443, x = 26.2, y = 69.8, name = "乌兰（购中级烹饪教材）", loc = "凄凉之地 · 葬影村（购买《中级烹饪教材》）" },
			{ faction = "Neutral",  maxCap = 300, mapID = 1446, x = 52.6, y = 28.0, name = "迪尔格·奎克里弗（大师烹饪任务）", loc = "塔纳利斯 · 加基森（35级+ 225技能任务）" },
		},
	},
	firstaid = {
		key = "firstaid", skillID = 129, spellID = 3273,
		name = "急救", short = "急救", category = "secondary",
		icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 52.2, y = 45.4, name = "珊娜·费勒", loc = "暴风城 · 教堂广场" },
			{ faction = "Alliance", maxCap = 150, mapID = 1455, x = 54.8, y = 58.6, name = "尼莎·火石", loc = "铁炉堡 · 大锻炉" },
			{ faction = "Alliance", maxCap = 225, mapID = 1417, x = 27.0, y = 58.8, name = "德尼布·沃克（购《中级急救教材》）", loc = "阿拉希高地 · 激流堡" },
			{ faction = "Alliance", maxCap = 300, mapID = 1445, x = 67.8, y = 49.0, name = "古斯塔夫·范沃森医生（大师急救任务）", loc = "尘泥沼泽 · 塞拉摩" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 34.2, y = 84.4, name = "阿诺克", loc = "奥格瑞玛 · 精神谷" },
			{ faction = "Horde",    maxCap = 150, mapID = 1458, x = 73.4, y = 55.6, name = "玛丽·埃德拉斯", loc = "幽暗城 · 盗贼区" },
			{ faction = "Horde",    maxCap = 225, mapID = 1445, x = 36.6, y = 30.8, name = "巴莱·洛克维（购《中级急救教材》）", loc = "尘泥沼泽 · 蕨墙村" },
			{ faction = "Horde",    maxCap = 300, mapID = 1417, x = 73.4, y = 36.8, name = "格里高利·维克托医生（大师急救任务）", loc = "阿拉希高地 · 落锤镇" },
		},
	},
	fishing = {
		key = "fishing", skillID = 356, spellID = 7620,
		name = "钓鱼", short = "钓鱼", category = "gathering",
		icon = "Interface\\Icons\\Trade_Fishing",
		trainers = {
			{ faction = "Alliance", maxCap = 150, mapID = 1453, x = 54.8, y = 69.6, name = "阿诺德·利兰", loc = "暴风城 · 运河边" },
			{ faction = "Alliance", maxCap = 150, mapID = 1455, x = 48.2, y = 6.8,  name = "格瑞诺尔·石印", loc = "铁炉堡 · 荒弃洞穴" },
			{ faction = "Horde",    maxCap = 150, mapID = 1454, x = 69.8, y = 29.6, name = "鲁玛克", loc = "奥格瑞玛 · 荣誉谷" },
			{ faction = "Horde",    maxCap = 150, mapID = 1458, x = 81.2, y = 31.0, name = "阿曼德·克伦威尔", loc = "幽暗城 · 魔法区" },
			{ faction = "Neutral",  maxCap = 225, mapID = 1434, x = 27.6, y = 77.0, name = "老人海明威（购《中级钓鱼教材》）", loc = "荆棘谷 · 藏宝海湾" },
			{ faction = "Neutral",  maxCap = 300, mapID = 1445, x = 58.6, y = 60.2, name = "纳特·帕格（大师钓鱼任务）", loc = "尘泥沼泽 · 帕格的渔点" },
		},
	},
}

function Professions.Get(key)
	return Professions.List[key]
end

-- Get next tier info needed for current skill cap
function Professions.GetNextTier(currentCap)
	currentCap = currentCap or 0
	for _, tier in ipairs(Professions.Tiers) do
		if tier.cap > currentCap then
			return tier
		end
	end
	return nil
end

-- Exact character level required to unlock `cap` (75/150/225/300) for a given profession
function Professions.GetTierReqLevel(profKey, cap)
	local def = Professions.List[profKey]
	if not def or not cap or cap <= 75 then return 1 end
	-- Secondary professions (cooking/firstaid) & fishing have no level gate at 150/225; Artisan 300 quests require Lv 35
	if def.category == "secondary" or profKey == "fishing" then
		return (cap >= 300) and 35 or 1
	end
	if cap >= 300 then return 35 end
	if cap >= 225 then return 20 end
	if cap >= 150 then return 10 end
	return 1
end

-- Classic / Forever 1-60 character level -> reference profession skill target
-- Milestones: Lv10 -> 75, Lv20 -> 150, Lv30 -> 200, Lv35 -> 225, Lv55+ -> 300
function Professions.GetReferenceSkillForLevel(level)
	level = math.floor(level or 1)
	if level < 8 then return 0 end
	if level <= 10 then
		return math.min(75, math.floor((level - 4) * 12.5))
	elseif level <= 20 then
		return math.floor(75 + (level - 10) * 7.5)
	elseif level <= 35 then
		return math.floor(150 + (level - 20) * 5)
	elseif level < 55 then
		return math.min(300, math.floor(225 + (level - 35) * 3.75))
	end
	return 300
end

-- Returns list of learned professions currently lagging behind character level reference pace
-- or stuck at their current tier cap when character level already qualifies for the next tier.
function Professions.GetLaggingProfessions(learnedProfs, playerLevel, includeSecondary, minDeficit)
	local out = {}
	if not learnedProfs then return out end
	playerLevel = math.floor(playerLevel or 1)
	local refSkill = Professions.GetReferenceSkillForLevel(playerLevel)
	if refSkill <= 0 then return out end
	minDeficit = minDeficit or 25

	for _, key in ipairs(Professions.Order) do
		local info = learnedProfs[key]
		local def = Professions.List[key]
		if info and def and (info.rank or 0) < 300 then
			local isSecondary = (def.category == "secondary" or key == "fishing")
			if includeSecondary or not isSecondary then
				local rank = info.rank or 0
				local maxCap = info.maxRank or 75
				local nextTier = Professions.GetNextTier(maxCap)
				local canUpgradeCap = false
				if nextTier and rank >= maxCap then
					local reqLv = Professions.GetTierReqLevel(key, nextTier.cap)
					if playerLevel >= reqLv then canUpgradeCap = true end
				end
				-- Respect character's max learnable cap at current level so reference never exceeds achievable cap
				local maxLearnableCap = 75
				for _, t in ipairs(Professions.Tiers) do
					if playerLevel >= Professions.GetTierReqLevel(key, t.cap) then
						maxLearnableCap = t.cap
					end
				end
				local effectiveRef = math.min(refSkill, maxLearnableCap)
				local deficit = effectiveRef - rank
				if canUpgradeCap or deficit >= minDeficit then
					out[#out + 1] = {
						key = key,
						name = def.name,
						icon = def.icon,
						rank = rank,
						maxCap = maxCap,
						refSkill = effectiveRef,
						deficit = math.max(0, deficit),
						capStuck = canUpgradeCap,
						nextCap = nextTier and nextTier.cap or 300,
					}
				end
			end
		end
	end
	return out
end

-- Find best trainer for a profession capable of teaching `neededCap` (75/150/225/300)
function Professions.FindTrainer(profKey, neededCap, playerFaction, playerMapID)
	local def = Professions.List[profKey]
	if not def or not def.trainers then return nil end
	playerFaction = playerFaction or "Alliance"
	neededCap = neededCap or 75
	local pCont = playerMapID and ns.Zones and ns.Zones.GetContinent(playerMapID) or nil

	local best, bestScore = nil, math.huge
	for _, tr in ipairs(def.trainers) do
		local facOk = (tr.faction == playerFaction or tr.faction == "Neutral")
		if facOk and tr.maxCap >= neededCap then
			local score = 0
			if playerMapID and tr.mapID == playerMapID then
				score = 10
			elseif pCont and ns.Zones and ns.Zones.GetContinent(tr.mapID) == pCont then
				score = 100
			else
				score = 500
			end
			-- Prefer lowest sufficient trainer (usually in capital city) unless 300 needed
			score = score + (tr.maxCap - neededCap) * 0.2
			if score < bestScore then
				bestScore = score
				best = tr
			end
		end
	end
	return best
end
