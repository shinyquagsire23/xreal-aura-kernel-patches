#!/system/bin/sh
# Runs synchronously during `on post-fs-data` before `vendor.thermal-hal`
# (`android.hardware.thermal-service.aura`) starts, staging and bind-mounting the
# tuned `thermal_info_config.json` with its exact SELinux label.

MODDIR="${0%/*}"
LOG="$MODDIR/mount.log"
STAGE="/dev/.xr_fan_curve"
TARGET_JSON="/vendor/etc/thermal_info_config.json"
STOCK_JSON="$MODDIR/files/thermal_info_config.stock.json"
OUT_JSON="$MODDIR/files/thermal_info_config.json"
CFG_ENV="$MODDIR/config.env"
GEN_BIN="$MODDIR/system/bin/xr-fan-gen"

[ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && exit 0

{
    echo "=== xreal_fan_curve post-fs-data ($(date)) ==="

    if [ -d /data/adb/ksu/bin ] && [ -x "$MODDIR/system/bin/xr-fan" ]; then
        ln -sf "$MODDIR/system/bin/xr-fan" /data/adb/ksu/bin/xr-fan
    fi

    PROFILE="aggressive"
    if [ -f "$CFG_ENV" ]; then
        # shellcheck disable=SC1090
        . "$CFG_ENV"
    fi

    if [ ! -f "$STOCK_JSON" ] && [ -f "$TARGET_JSON" ]; then
        mkdir -p "$MODDIR/files"
        cp -f "$TARGET_JSON" "$STOCK_JSON"
    fi

    if [ -f "$STOCK_JSON" ] && [ -x "$GEN_BIN" ]; then
        "$GEN_BIN" "$STOCK_JSON" "$OUT_JSON" "$PROFILE"
    fi

    JSON_CTX="$(/system/bin/stat -c '%C' "$TARGET_JSON" 2>/dev/null || echo u:object_r:vendor_configs_file:s0)"

    mkdir -p "$STAGE"
    umount -l "$TARGET_JSON" 2>/dev/null || true
    umount -l "$STAGE" 2>/dev/null || true
    mount -t tmpfs -o size=1M,mode=0755 tmpfs "$STAGE"

    if [ -f "$OUT_JSON" ] && [ -f "$TARGET_JSON" ]; then
        cp -f "$OUT_JSON" "$STAGE/thermal_info_config.json"
        chown 0:0 "$STAGE/thermal_info_config.json"
        chmod 0644 "$STAGE/thermal_info_config.json"
        chcon "$JSON_CTX" "$STAGE/thermal_info_config.json" 2>/dev/null || true
        mount --bind "$STAGE/thermal_info_config.json" "$TARGET_JSON"
        echo "Bind-mounted $STAGE/thermal_info_config.json -> $TARGET_JSON (profile=$PROFILE, ctx=$JSON_CTX, rc=$?)"
    fi

    mount -o remount,ro "$STAGE" 2>/dev/null || true

    if [ -w /sys/devices/virtual/fan/max31760/speed_fixed_flag ]; then
        echo 0 > /sys/devices/virtual/fan/max31760/speed_fixed_flag 2>/dev/null || true
    fi

    if [ "$(getprop init.svc.vendor.thermal-hal)" = "running" ]; then
        stop vendor.thermal-hal 2>/dev/null || true
        start vendor.thermal-hal 2>/dev/null || true
        echo "Reloaded already-running vendor.thermal-hal"
    fi
} >"$LOG" 2>&1
