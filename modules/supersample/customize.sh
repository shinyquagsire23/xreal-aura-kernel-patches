#!/system/bin/sh
# KernelSU install-time customization for supersample (id=xreal_supersample).
# Captures the device's pristine stock /vendor/etc/xr/niobe_device_config.json and
# /system/bin/hw/android.hardware.xr-service, patches HeadsetCompositorConfig scaling
# into android.hardware.xr-service, and generates the eye-buffer + 2D panel config.

SKIPUNZIP=0

ui_print "- Preparing XREAL Aura Eye-Buffer & 2D Panel Supersampling..."

mkdir -p "$MODPATH/files" "$MODPATH/system/bin"

TARGET_JSON="/vendor/etc/xr/niobe_device_config.json"
TARGET_HAL="/system/bin/hw/android.hardware.xr-service"
PREV_MOD="/data/adb/modules/xreal_supersample"

STOCK_JSON="$MODPATH/files/niobe_device_config.stock.json"
OUT_JSON="$MODPATH/files/niobe_device_config.json"
STOCK_HAL="$MODPATH/files/android.hardware.xr-service.stock"
OUT_HAL="$MODPATH/files/android.hardware.xr-service"

[ -f "$TARGET_JSON" ] || abort "! Missing $TARGET_JSON (is this an XREAL Aura / niobe build?)"
[ -f "$TARGET_HAL" ] || abort "! Missing $TARGET_HAL"

# Preserve user's previously chosen scale/aniso across module upgrades if present,
# backfilling new v1.1+ fields (PANEL_2D, MSAA) if upgrading from v1.0.
if [ -f "$PREV_MOD/config.env" ]; then
    ui_print "- Preserving existing supersampling preset from $PREV_MOD/config.env"
    cp -f "$PREV_MOD/config.env" "$MODPATH/config.env"
    grep -q '^PANEL_2D=' "$MODPATH/config.env" 2>/dev/null || echo 'PANEL_2D="1"' >> "$MODPATH/config.env"
    grep -q '^MSAA=' "$MODPATH/config.env" 2>/dev/null || echo 'MSAA="4"' >> "$MODPATH/config.env"
fi

# Capture genuine unmounted stock niobe_device_config.json
if [ -f "$PREV_MOD/files/niobe_device_config.stock.json" ]; then
    cp -f "$PREV_MOD/files/niobe_device_config.stock.json" "$STOCK_JSON"
else
    WAS_JSON_MOUNTED="0"
    if grep -q " $TARGET_JSON " /proc/mounts 2>/dev/null; then
        WAS_JSON_MOUNTED="1"
        umount -l "$TARGET_JSON" 2>/dev/null || true
    fi
    cp -f "$TARGET_JSON" "$STOCK_JSON" || abort "! Failed to back up stock $TARGET_JSON"
    if [ "$WAS_JSON_MOUNTED" = "1" ] && [ -f /dev/.xr_supersample/niobe_device_config.json ]; then
        mount --bind /dev/.xr_supersample/niobe_device_config.json "$TARGET_JSON" 2>/dev/null || true
    fi
fi

# Capture genuine unmounted stock android.hardware.xr-service
HAL_CTX="$(/system/bin/stat -c '%C' "$TARGET_HAL" 2>/dev/null || echo u:object_r:xrheadset_exec:s0)"
if [ -f "$PREV_MOD/files/android.hardware.xr-service.stock" ]; then
    cp -f "$PREV_MOD/files/android.hardware.xr-service.stock" "$STOCK_HAL"
else
    WAS_HAL_MOUNTED="0"
    if grep -q " $TARGET_HAL " /proc/mounts 2>/dev/null; then
        WAS_HAL_MOUNTED="1"
        umount -l "$TARGET_HAL" 2>/dev/null || true
    fi
    HAL_CTX="$(/system/bin/stat -c '%C' "$TARGET_HAL" 2>/dev/null || echo u:object_r:xrheadset_exec:s0)"
    cp -f "$TARGET_HAL" "$STOCK_HAL" || abort "! Failed to back up stock $TARGET_HAL"
    if [ "$WAS_HAL_MOUNTED" = "1" ] && [ -f /dev/.xr_supersample/android.hardware.xr-service ]; then
        mount --bind /dev/.xr_supersample/android.hardware.xr-service "$TARGET_HAL" 2>/dev/null || true
    fi
fi

chmod 0755 "$MODPATH/system/bin/xr-ss-gen" "$MODPATH/system/bin/xr-ss-patch-hal" "$MODPATH/system/bin/xr-ss" "$MODPATH/service.sh" "$MODPATH/post-fs-data.sh"

ui_print "- Patching HeadsetCompositorConfig scaling hook into android.hardware.xr-service..."
"$MODPATH/system/bin/xr-ss-patch-hal" "$STOCK_HAL" "$OUT_HAL" \
    || abort "! Failed to patch android.hardware.xr-service"

SCALE="1.333333"
LABEL="1.33x (2560x1600/eye)"
ANISO="8"
PANEL_2D="1"
MSAA="4"
if [ -f "$MODPATH/config.env" ]; then
    # shellcheck disable=SC1090
    . "$MODPATH/config.env"
fi

"$MODPATH/system/bin/xr-ss-gen" "$STOCK_JSON" "$OUT_JSON" "$SCALE" "$ANISO" \
    || abort "! Failed to generate supersampled niobe_device_config.json"

grep -q '"recommended_application_width"' "$OUT_JSON" || abort "! Generated config validation failed"
REC_W="$(awk -F'[:,]' '/"recommended_application_width"/{gsub(/[^0-9]/,"",$2); print $2; exit}' "$OUT_JSON")"
REC_H="$(awk -F'[:,]' '/"recommended_application_height"/{gsub(/[^0-9]/,"",$2); print $2; exit}' "$OUT_JSON")"
PANEL_DPI="$(awk -v s="$SCALE" -v p="$PANEL_2D" 'BEGIN {
    if (p + 0 <= 0 || s + 0 <= 1.0) { print 240; exit }
    dpi = int(((240.0 * (s + 0.0)) + 2.0) / 4.0) * 4
    if (dpi < 240) dpi = 240
    if (dpi > 480) dpi = 480
    print dpi
}')"
ui_print "- Eye-buffer config : $((REC_W / 2))x${REC_H}/eye (${REC_W}x${REC_H} stereo), aniso=${ANISO}x"
ui_print "- 2D panel config   : $((PANEL_DPI * 8))x$((PANEL_DPI * 5)) @ ${PANEL_DPI} dpi, SysUI MSAA=${MSAA}x, foveation=off"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$STOCK_JSON" 0 0 0644 u:object_r:vendor_configs_file:s0
set_perm "$OUT_JSON" 0 0 0644 u:object_r:vendor_configs_file:s0
set_perm "$STOCK_HAL" 0 2000 0755 "$HAL_CTX"
set_perm "$OUT_HAL" 0 2000 0755 "$HAL_CTX"
set_perm "$MODPATH/system/bin/xr-ss" 0 2000 0755 u:object_r:system_file:s0
set_perm "$MODPATH/system/bin/xr-ss-gen" 0 2000 0755 u:object_r:system_file:s0
set_perm "$MODPATH/system/bin/xr-ss-patch-hal" 0 2000 0755 u:object_r:system_file:s0

if [ -d /data/adb/ksu/bin ]; then
    ln -sf /data/adb/modules/xreal_supersample/system/bin/xr-ss /data/adb/ksu/bin/xr-ss
fi

# Pre-seed Display 0 forced size/density in display_settings.xml via IWindowManager
# (integer Binder RPC works cleanly from u:r:su:s0) so the very next boot starts
# system_server and XrSystemUI directly at the target 2D panel DPI.
if service check window 2>/dev/null | grep -q "found"; then
    if [ "$PANEL_2D" != "0" ] && [ "$PANEL_DPI" -gt 240 ]; then
        service call window 8 i32 0 i32 "$((PANEL_DPI * 8))" i32 "$((PANEL_DPI * 5))" >/dev/null 2>&1 || true
        service call window 13 i32 0 i32 "$PANEL_DPI" i32 0 >/dev/null 2>&1 || true
    else
        service call window 9 i32 0 >/dev/null 2>&1 || true
        service call window 14 i32 0 i32 0 >/dev/null 2>&1 || true
    fi
fi

ui_print "- Installed xreal_supersample! Reboot (or run 'xr-ss --restart') to activate."
