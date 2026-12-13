#!/system/bin/sh
# KernelSU install-time customization for fan_curve (id=xreal_fan_curve).
# Captures pristine stock /vendor/etc/thermal_info_config.json and generates the
# proactive skin + direct CPU/GPU junction MAX31760 fan curve config on-device.

SKIPUNZIP=0

ui_print "- Preparing XREAL Aura Aggressive Puck Fan Curve..."

mkdir -p "$MODPATH/files" "$MODPATH/system/bin"

TARGET_JSON="/vendor/etc/thermal_info_config.json"
PREV_MOD="/data/adb/modules/xreal_fan_curve"
STOCK_JSON="$MODPATH/files/thermal_info_config.stock.json"
OUT_JSON="$MODPATH/files/thermal_info_config.json"

[ -f "$TARGET_JSON" ] || abort "! Missing $TARGET_JSON"

if [ -f "$PREV_MOD/config.env" ]; then
    ui_print "- Preserving existing fan profile from $PREV_MOD/config.env"
    cp -f "$PREV_MOD/config.env" "$MODPATH/config.env"
fi

if [ -f "$PREV_MOD/files/thermal_info_config.stock.json" ]; then
    cp -f "$PREV_MOD/files/thermal_info_config.stock.json" "$STOCK_JSON"
else
    WAS_MOUNTED="0"
    if grep -q " $TARGET_JSON " /proc/mounts 2>/dev/null; then
        WAS_MOUNTED="1"
        umount -l "$TARGET_JSON" 2>/dev/null || true
    fi
    cp -f "$TARGET_JSON" "$STOCK_JSON" || abort "! Failed to back up stock $TARGET_JSON"
    if [ "$WAS_MOUNTED" = "1" ] && [ -f /dev/.xr_fan_curve/thermal_info_config.json ]; then
        mount --bind /dev/.xr_fan_curve/thermal_info_config.json "$TARGET_JSON" 2>/dev/null || true
    fi
fi

chmod 0755 \
    "$MODPATH/customize.sh" \
    "$MODPATH/post-fs-data.sh" \
    "$MODPATH/service.sh" \
    "$MODPATH/action.sh" \
    "$MODPATH/uninstall.sh" \
    "$MODPATH/system/bin/xr-fan" \
    "$MODPATH/system/bin/xr-fan-gen"

PROFILE="aggressive"
if [ -f "$MODPATH/config.env" ]; then
    # shellcheck disable=SC1090
    . "$MODPATH/config.env"
fi

"$MODPATH/system/bin/xr-fan-gen" "$STOCK_JSON" "$OUT_JSON" "$PROFILE" \
    || abort "! Failed to generate $PROFILE thermal_info_config.json"

grep -q '"fan-max31760-rpm"' "$OUT_JSON" || abort "! Generated thermal config validation failed"
VER="$(awk -F'"' '/"Version"/{print $4; exit}' "$OUT_JSON")"
ui_print "- Generated fan profile: $PROFILE ($VER)"

JSON_CTX="$(/system/bin/stat -c '%C' "$TARGET_JSON" 2>/dev/null || echo u:object_r:vendor_configs_file:s0)"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$STOCK_JSON" 0 0 0644 "$JSON_CTX"
set_perm "$OUT_JSON" 0 0 0644 "$JSON_CTX"
set_perm "$MODPATH/system/bin/xr-fan" 0 2000 0755 u:object_r:system_file:s0
set_perm "$MODPATH/system/bin/xr-fan-gen" 0 2000 0755 u:object_r:system_file:s0

if [ -d /data/adb/ksu/bin ]; then
    ln -sf /data/adb/modules/xreal_fan_curve/system/bin/xr-fan /data/adb/ksu/bin/xr-fan
fi

ui_print "- Installed xreal_fan_curve! Run 'xr-fan status' or 'xr-fan aggressive|balanced|turbo|max|stock' anytime."
