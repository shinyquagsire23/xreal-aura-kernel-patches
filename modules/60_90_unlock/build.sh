#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_ZIP="${1:-$SCRIPT_DIR/60_90_unlock.zip}"

chmod 0755 \
    "$SCRIPT_DIR/customize.sh" \
    "$SCRIPT_DIR/post-fs-data.sh" \
    "$SCRIPT_DIR/service.sh" \
    "$SCRIPT_DIR/action.sh" \
    "$SCRIPT_DIR/uninstall.sh" \
    "$SCRIPT_DIR/system/bin/xr-hz" \
    "$SCRIPT_DIR/system/bin/xr-dpin-watch"

rm -f "$OUT_ZIP"
(
    cd "$SCRIPT_DIR"
    zip -r9 "$OUT_ZIP" \
        module.prop \
        customize.sh \
        post-fs-data.sh \
        service.sh \
        action.sh \
        uninstall.sh \
        system \
        -x "*.DS_Store"
)

echo "Built KernelSU module: $OUT_ZIP"
