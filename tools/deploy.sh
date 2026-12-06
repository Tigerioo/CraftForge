#!/usr/bin/env bash
set -euo pipefail

SRC="/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge"
DST_ADDONS="/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
DST="$DST_ADDONS/CraftForge"
BACKUP_ROOT="/Users/tigerio/Workspaces/wowaddons/CraftForge/.backups"

if [[ ! -d "$DST_ADDONS" ]]; then
    echo "ERROR: Target _forever_ AddOns directory not found: $DST_ADDONS"
    exit 1
fi

# Always run verification before deploying
bash "/Users/tigerio/Workspaces/wowaddons/CraftForge/tools/verify.sh"

# Archive & remove legacy ProfStar folder if present (avoids double-loading conflict after full rename)
LEGACY_DST="$DST_ADDONS/ProfStar"
if [[ -d "$LEGACY_DST" ]]; then
    ts="$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$BACKUP_ROOT"
    cp -R "$LEGACY_DST" "$BACKUP_ROOT/ProfStar_legacy_$ts"
    rm -rf "$LEGACY_DST"
    echo "==> Archived legacy ProfStar addon to $BACKUP_ROOT/ProfStar_legacy_$ts and removed from AddOns/"
fi

# Backup existing target if present
if [[ -d "$DST" ]]; then
    ts="$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$BACKUP_ROOT"
    cp -R "$DST" "$BACKUP_ROOT/CraftForge_$ts"
    echo "==> Backed up existing addon to $BACKUP_ROOT/CraftForge_$ts"
fi

echo "==> Syncing $SRC -> $DST"
rsync -a --delete --exclude=".DS_Store" "$SRC/" "$DST/"

echo "==> Verifying synced files..."
diff -rq --exclude=".DS_Store" "$SRC" "$DST"
echo "==> Deploy complete! Restart WoW: Forever once to enable CraftForge (thereafter /reload works)."
