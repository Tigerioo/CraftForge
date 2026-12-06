#!/usr/bin/env python3
"""
CraftForge Gathering Node Database Builder.
Builds CraftForge/Data/GatherNodes.lua with clustered, Forever-verified
Herbalism, Mining, and Fishing pool coordinates across Azeroth & Forever zones.

Data attribution (GPL-3.0):
  Spawn coordinates sourced from open WoW Forever / Classic community datasets
  (QuestieDB / pfQuest / GatherMate2_Data / Polestar GatherData).
"""

import math
import os
import re
import sys

ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWYabcdefghijklmnopqrstuvwy+/"
B60 = {ch: i for i, ch in enumerate(ALPHABET)}
STEPS = 3599.0

POLESTAR_GATHER = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/Polestar/Core/GatherData.lua"
OUT_LUA = "/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/Data/GatherNodes.lua"

# Chinese localized names & icons for each node kind
NODE_META = {
    # Herbalism (182)
    "Peacebloom":         ("宁神花", 134210, 1),
    "Silverleaf":         ("银叶草", 134222, 1),
    "Stunted Silverleaf": ("矮化银叶草", 134222, 1),
    "Wilted Peacebloom":  ("枯萎宁神花", 134210, 1),
    "Earthroot":          ("地根草", 134187, 15),
    "Mageroyal":          ("魔皇草", 134194, 50),
    "Briarthorn":         ("石南草", 134185, 70),
    "Stranglekelp":       ("荆棘藻", 134224, 85),
    "Bruiseweed":         ("跌打草", 134186, 100),
    "Wild Steelbloom":    ("野钢花", 134227, 115),
    "Grave Moss":         ("墓地苔", 134190, 120),
    "Kingsblood":         ("皇血草", 134192, 125),
    "Liferoot":           ("活根草", 134193, 150),
    "Fadeleaf":           ("枯叶草", 134188, 160),
    "Goldthorn":          ("金棘草", 134189, 170),
    "Khadgar's Whisker":  ("卡德加的胡须", 134191, 185),
    "Wintersbite":        ("冬刺草", 134228, 195),
    "Firebloom":          ("火焰花", 134197, 205),
    "Purple Lotus":       ("紫莲花", 134216, 210),
    "Arthas' Tears":      ("阿尔萨斯之泪", 134196, 220),
    "Sungrass":           ("太阳草", 134225, 230),
    "Blindweed":          ("盲目草", 134198, 235),
    "Ghost Mushroom":     ("幽灵菇", 134212, 245),
    "Gromsblood":         ("格罗姆之血", 134202, 250),
    "Golden Sansam":      ("黄金参", 134218, 260),
    "Dreamfoil":          ("梦叶草", 134204, 270),
    "Mountain Silversage":("山鼠草", 134214, 280),
    "Plaguebloom":        ("瘟疫花", 134215, 285),
    "Icecap":             ("冰盖草", 134209, 290),
    "Black Lotus":        ("黑莲花", 134203, 300),

    # Mining (186)
    "Copper Vein":              ("铜矿", 134566, 1),
    "Poor Copper Vein":         ("贫瘠铜矿", 134566, 1),
    "Chunk of Amber":           ("琥珀块", 134566, 1),
    "Large Chunk of Amber":     ("大块琥珀", 134566, 1),
    "Tin Vein":                 ("锡矿", 134576, 65),
    "Incendicite Mineral Vein": ("火岩矿脉", 134576, 65),
    "Silver Vein":              ("银矿", 134574, 75),
    "Lesser Bloodstone Deposit":("次级血石矿脉", 134574, 75),
    "Iron Deposit":             ("铁矿石", 134570, 125),
    "Gold Vein":                ("金矿", 134569, 155),
    "Mithril Deposit":          ("秘银矿脉", 134572, 175),
    "Truesilver Deposit":       ("真银矿脉", 134578, 230),
    "Dark Iron Deposit":        ("黑铁矿脉", 134567, 230),
    "Small Thorium Vein":       ("瑟银矿脉", 134575, 245),
    "Rich Thorium Vein":        ("富瑟银矿", 134575, 275),

    # Fishing pools (356)
    "School of Fish":            ("鱼群", 133884, 1),
    "Oily Blackmouth School":    ("黑口鱼群", 134304, 1),
    "Sagefish School":           ("鼠尾鱼群", 134315, 1),
    "Firefin Snapper School":    ("火鳞鳝鱼群", 134299, 75),
    "School of Deviate Fish":    ("变异鱼群", 134297, 50),
    "Greater Sagefish School":   ("大鼠尾鱼群", 134315, 150),
    "Stonescale Eel Swarm":      ("石鳞鳗群", 134317, 200),
    "Floating Wreckage":         ("漂浮的残骸", 133725, 150),
    "Floating Debris":           ("漂浮的碎片", 133725, 100),
    "School of Tastyfish":       ("可口鱼群", 134304, 1),
    "Oil Spill":                 ("油污", 134304, 1),
    "Patch of Elemental Water":  ("元素之水", 135861, 200),
}

PROF_BY_LINE = {
    182: "herbalism",
    186: "mining",
    356: "fishing",
}


def decode_b60_pair(s, idx):
    a = B60[s[idx]]
    b = B60[s[idx + 1]]
    return (a * 60.0 + b) / STEPS * 100.0


def parse_polestar_gather(path):
    with open(path, "r", encoding="utf-8") as f:
        txt = f.read()

    # Parse kinds
    kinds = []
    kinds_block = re.search(r"kinds\s*=\s*\{(.*?)\n\t\},", txt, re.S)
    if not kinds_block:
        raise RuntimeError("Could not parse kinds block")

    for m in re.finditer(r'\{\s*"([^"]+)",\s*(\d+),\s*(\d+)', kinds_block.group(1)):
        name, line, skill = m.group(1), int(m.group(2)), int(m.group(3))
        kinds.append((name, line, skill))

    # Parse maps
    maps = {}
    for m in re.finditer(r'\[(\d+)\]\s*=\s*"([^"]+)"', txt):
        map_id = int(m.group(1))
        payload = m.group(2)
        parts = payload.split(";")
        frame_type = parts[0]
        zone_nodes = {}
        for seg in parts[1:]:
            if ":" not in seg:
                continue
            k_str, coords = seg.split(":", 1)
            k_idx = int(k_str) - 1
            if k_idx < 0 or k_idx >= len(kinds):
                continue
            pts = []
            for i in range(0, len(coords) - 3, 4):
                x = decode_b60_pair(coords, i)
                y = decode_b60_pair(coords, i + 2)
                if 0.5 <= x <= 99.5 and 0.5 <= y <= 99.5:
                    pts.append((x, y))
            if pts:
                zone_nodes[k_idx] = pts
        if zone_nodes:
            maps[map_id] = (frame_type, zone_nodes)

    return kinds, maps


def cluster_points(points, min_dist=2.8, max_points=32):
    """Greedy spatial clustering so map pins & TSP loops stay crisp and balanced."""
    if not points:
        return []
    # Sort deterministically for reproducible output
    pts = sorted(points, key=lambda p: (round(p[0], 2), round(p[1], 2)))
    radius = min_dist
    while True:
        clusters = []
        r2 = radius * radius
        for x, y in pts:
            placed = False
            for c in clusters:
                dx = x - c[0]
                dy = y - c[1]
                if dx * dx + dy * dy <= r2:
                    n = c[2]
                    c[0] = (c[0] * n + x) / (n + 1)
                    c[1] = (c[1] * n + y) / (n + 1)
                    c[2] = n + 1
                    placed = True
                    break
            if not placed:
                clusters.append([x, y, 1])
        if len(clusters) <= max_points or radius >= 9.0:
            return [(round(c[0], 1), round(c[1], 1)) for c in clusters]
        radius += 0.8


def main():
    if not os.path.exists(POLESTAR_GATHER):
        print(f"ERROR: Source not found: {POLESTAR_GATHER}", file=sys.stderr)
        sys.exit(1)

    kinds, maps = parse_polestar_gather(POLESTAR_GATHER)

    # Assign compact numeric kind IDs (1..N)
    kind_entries = []
    for idx, (en_name, line_id, skill) in enumerate(kinds):
        prof = PROF_BY_LINE.get(line_id)
        if not prof:
            continue
        zh, icon, req = NODE_META.get(en_name, (en_name, 134400, skill))
        req = skill if skill > 0 else req
        kind_entries.append({
            "id": idx + 1,
            "en": en_name,
            "zh": zh,
            "prof": prof,
            "skill": req,
            "icon": icon,
        })

    kind_by_orig = {e["id"] - 1: e for e in kind_entries}

    # Build per-prof -> per-mapID -> list of {x, y, k}
    prof_maps = {"herbalism": {}, "mining": {}, "fishing": {}}
    total_nodes = 0

    for map_id, (_frame, zone_nodes) in sorted(maps.items()):
        for orig_k, pts in sorted(zone_nodes.items()):
            meta = kind_by_orig.get(orig_k)
            if not meta:
                continue
            prof = meta["prof"]
            # Slightly tighter clustering for rare high-skill nodes
            max_pts = 26 if prof == "fishing" else 30
            min_d = 3.2 if len(pts) > 40 else 2.4
            clustered = cluster_points(pts, min_dist=min_d, max_points=max_pts)
            if not clustered:
                continue
            zlist = prof_maps[prof].setdefault(map_id, [])
            for x, y in clustered:
                zlist.append((x, y, meta["id"]))
                total_nodes += 1

    # Write Lua module
    os.makedirs(os.path.dirname(OUT_LUA), exist_ok=True)
    UNDERWATER_NAMES = {"Stranglekelp"}
    with open(OUT_LUA, "w", encoding="utf-8") as f:
        f.write("-- CraftForge Data/GatherNodes.lua\n")
        f.write("-- Auto-generated by tools/build_gather_db.py (clustered Forever 1.60.1 gathering spawns).\n")
        f.write("-- Data attribution (GPL-3.0): QuestieDB / pfQuest / GatherMate2 community spawn data.\n\n")
        f.write("local _, ns = ...\n\n")
        f.write("local GatherNodes = {}\n")
        f.write("ns.GatherNodes = GatherNodes\n\n")

        f.write("-- Node kind metadata: [kindID] = { name, en, prof, skill, icon, underwater }\n")
        f.write("GatherNodes.Kinds = {\n")
        for e in kind_entries:
            en_esc = e["en"].replace('"', '\\"')
            zh_esc = e["zh"].replace('"', '\\"')
            uw = ", underwater = true" if e["en"] in UNDERWATER_NAMES else ""
            f.write(f'\t[{e["id"]}] = {{ name = "{zh_esc}", en = "{en_esc}", prof = "{e["prof"]}", skill = {e["skill"]}, icon = {e["icon"]}{uw} }},\n')
        f.write("}\n\n")

        f.write("-- Compact coordinate arrays: [prof][uiMapID] = { x1, y1, kind1, x2, y2, kind2, ... }\n")
        f.write("GatherNodes.ByProf = {\n")
        for prof in ("herbalism", "mining", "fishing"):
            f.write(f'\t["{prof}"] = {{\n')
            for map_id, items in sorted(prof_maps[prof].items()):
                flat = ",".join(f"{x},{y},{k}" for x, y, k in items)
                f.write(f"\t\t[{map_id}] = {{ {flat} }},\n")
            f.write("\t},\n")
        f.write("}\n\n")

        f.write("""-- Query nodes in a zone suitable for current skill (optionally include grey or underwater nodes)
function GatherNodes.GetForZone(prof, uiMapID, skill, includeGrey, includeUnderwater)
	local profTbl = GatherNodes.ByProf[prof]
	local raw = profTbl and profTbl[uiMapID]
	if not raw then return {} end
	skill = skill or 1
	local out = {}
	for i = 1, #raw, 3 do
		local x, y, k = raw[i], raw[i + 1], raw[i + 2]
		local kind = GatherNodes.Kinds[k]
		if kind and skill >= kind.skill and (includeUnderwater or not kind.underwater) then
			local delta = skill - kind.skill
			local color
			if delta < 25 then
				color = "orange"
			elseif delta < 50 then
				color = "yellow"
			elseif delta < 100 then
				color = "green"
			else
				color = "grey"
			end
			if includeGrey or color ~= "grey" or prof == "fishing" then
				out[#out + 1] = {
					x = x,
					y = y,
					kindID = k,
					name = kind.name,
					skill = kind.skill,
					icon = kind.icon,
					underwater = kind.underwater == true,
					color = color,
					weight = (color == "orange" and 3) or (color == "yellow" and 2) or (color == "green" and 1) or 0.5,
				}
			end
		end
	end
	return out
end
""")

    size_kb = os.path.getsize(OUT_LUA) / 1024.0
    print(f"Generated {OUT_LUA}: {len(kind_entries)} kinds, {total_nodes} clustered nodes across {len(maps)} zones ({size_kb:.1f} KB)")
    for prof in ("herbalism", "mining", "fishing"):
        zcnt = len(prof_maps[prof])
        ncnt = sum(len(v) for v in prof_maps[prof].values())
        print(f"  {prof}: {zcnt} zones, {ncnt} nodes")


if __name__ == "__main__":
    main()
