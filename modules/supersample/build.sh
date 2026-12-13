#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_ZIP="${1:-$SCRIPT_DIR/supersample.zip}"

chmod 0755 \
    "$SCRIPT_DIR/customize.sh" \
    "$SCRIPT_DIR/post-fs-data.sh" \
    "$SCRIPT_DIR/service.sh" \
    "$SCRIPT_DIR/action.sh" \
    "$SCRIPT_DIR/uninstall.sh" \
    "$SCRIPT_DIR/system/bin/xr-ss" \
    "$SCRIPT_DIR/system/bin/xr-ss-gen" \
    "$SCRIPT_DIR/system/bin/xr-ss-patch-hal"

rm -f "$OUT_ZIP"
(
    cd "$SCRIPT_DIR"
    zip -r9 "$OUT_ZIP" \
        module.prop \
        config.env \
        customize.sh \
        post-fs-data.sh \
        service.sh \
        action.sh \
        uninstall.sh \
        system \
        -x "*.DS_Store"
)

echo "Built KernelSU module: $OUT_ZIP"
