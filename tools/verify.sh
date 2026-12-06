#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/tigerio/Workspaces/wowaddons/CraftForge"
ADDON="$ROOT/CraftForge"

echo "==> 1. Checking TOC file references..."
while IFS= read -r line; do
    line="${line//$'\r'/}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    rel="${line//\\//}"
    if [[ ! -f "$ADDON/$rel" ]]; then
        echo "ERROR: Missing file listed in CraftForge.toc: $rel"
        exit 1
    fi
done < "$ADDON/CraftForge.toc"
echo "    All TOC files exist."

echo "==> 2. LuaJIT (Lua 5.1) syntax verification across all .lua files..."
count=0
while IFS= read -r lua_file; do
    luajit -bl "$lua_file" > /dev/null
    count=$((count + 1))
done < <(find "$ADDON" -name "*.lua" | sort)
echo "    Syntax OK for $count Lua files."

echo "==> 2.5. Zero-Tofu Glyph Audit (no broken zhCN Unicode UI symbols)..."
python3 - <<'EOF'
import glob, sys
BAD = ["−", "▾", "▶", "✓", "★", "»", "→", "–", "○", "●"]
hits = []
for path in sorted(glob.glob("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/**/*.lua", recursive=True)):
    with open(path, encoding="utf-8") as f:
        for i, line in enumerate(f, 1):
            code = line.split("--", 1)[0]
            for ch in BAD:
                if ch in code:
                    hits.append((path, i, ch, code.strip()[:80]))
if hits:
    for h in hits:
        print(f"TOFU RISK {h[0]}:{h[1]} [{h[2]}] -> {h[3]}")
    sys.exit(1)
print("    Zero tofu glyphs found across all Lua files.")
EOF

echo "==> 2.6. Layout Anchor Conflict Audit (D-01 regression gate)..."
python3 - <<'EOF'
import glob, re, sys
# Detect any element anchored TOPLEFT to prev BOTTOMLEFT AND TOPRIGHT with non-zero hardcoded Y offset
bad = []
for path in sorted(glob.glob("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/**/*.lua", recursive=True)):
    with open(path, encoding="utf-8") as f:
        lines = f.readlines()
    for i in range(len(lines) - 1):
        a, b = lines[i], lines[i + 1]
        if 'SetPoint("TOPLEFT"' in a and '"BOTTOMLEFT"' in a and 'SetPoint("TOPRIGHT"' in b:
            m = re.search(r',\s*(-?\d+)\s*\)', b)
            if m and int(m.group(1)) <= -20:
                bad.append((path, i + 2, b.strip()))
if bad:
    for p, ln, txt in bad:
        print(f"ANCHOR CONFLICT {p}:{ln} -> {txt}")
    sys.exit(1)
print("    Zero conflicting TOPLEFT+TOPRIGHT vertical anchors.")
EOF

echo "==> 2.7. User Manual vs Code Parity Audit (C-02 / U-02 regression gate)..."
python3 - <<'EOF'
import glob, re, sys
manual = open("/Users/tigerio/Workspaces/wowaddons/CraftForge/docs/USER_MANUAL.md", encoding="utf-8").read()
init_lua = open("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/Core/Init.lua", encoding="utf-8").read()
lua_all = "\n".join(open(p, encoding="utf-8").read() for p in sorted(glob.glob("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/**/*.lua", recursive=True)))
# Extract every `/cf <subcmd>` documented in USER_MANUAL.md
doc_cmds = sorted(set(re.findall(r"`/cf\s+([a-z]+)", manual)))
assert len(doc_cmds) >= 9, f"Expected >=9 /cf commands in manual, got {doc_cmds}"
missing = [c for c in doc_cmds if f'cmd == "{c}"' not in init_lua]
if missing:
    print(f"MANUAL-CODE MISMATCH: undocumented/unhandled slash cmds: {missing}")
    sys.exit(1)
promised_buttons = [
    "材料总览", "选区路线", "全步总览", "设置", "带我去拍卖师", "带我去材料商",
    "去拍卖行", "去材料商", "路线：智能省金", "扫描本专业物价",
    "范围：当前阶段", "范围：全程300", "仅当前专业", "合并全专业", "含银行:开",
    "搜索下一缺口", "导出至 Auctionator 购物清单", "一键买齐材料", "学必需配方",
    "打开专业并定位配方", "换个采集区", "继续自由采集刷金", "恢复已跳过步骤",
    "鱼群巡逻环线", "首选推荐", "距你最近", "安全", "高危",
]
miss_btn = [b for b in promised_buttons if b not in lua_all]
if miss_btn:
    print(f"MANUAL-UI MISMATCH: promised buttons missing from Lua: {miss_btn}")
    sys.exit(1)
print(f"    All {len(doc_cmds)} /cf commands & {len(promised_buttons)} manual UI labels verified 100% aligned.")
EOF

echo "==> 2.8. CraftForge Brand Independence & Obsidian Forge Palette Audit..."
python3 - <<'EOF'
import glob, sys
bad = []
for path in sorted(glob.glob("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/**/*", recursive=True)):
    if not path.endswith((".lua", ".toc")):
        continue
    txt = open(path, encoding="utf-8").read()
    for token in ("ProfStar", "星途", "CreateCircleBadge"):
        if token in txt:
            bad.append((path, token))
if bad:
    for p, t in bad:
        print(f"BRAND LEFTOVER {p}: {t}")
    sys.exit(1)
theme = open("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/Core/Theme.lua", encoding="utf-8").read()
assert "CraftForgeShoppingRibbon" in open("/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/UI/ActionCard.lua", encoding="utf-8").read()
assert "AddLeftAccentBar" in theme and "#171412" in theme and "#E08E45" in theme and "#42D4C4" in theme
print("    Brand 100% independent (0 ProfStar/circle-badge leftovers) & Obsidian Forge palette verified.")
EOF

echo "==> 3. Running automated unit test suite..."
luajit "$ROOT/tests/run_tests.lua"

echo "==> 4. Running full UI, Drawer, Companions, WorldMap & Minimap smoke test..."
luajit "$ROOT/tests/smoke_ui.lua"

echo "==> All checks passed!"
