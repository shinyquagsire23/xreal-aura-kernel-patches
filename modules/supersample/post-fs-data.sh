#!/system/bin/sh
# Runs synchronously during `on post-fs-data` before init starts `android.hardware.xr-service`
# and `surfaceflinger` / `cpm`.
# Stages the patched `android.hardware.xr-service` and `niobe_device_config.json` into an
# executable read-only `suid` tmpfs with their exact SELinux labels and bind-mounts them.

MODDIR="${0%/*}"
LOG="$MODDIR/mount.log"
STAGE="/dev/.xr_supersample"
TARGET_JSON="/vendor/etc/xr/niobe_device_config.json"
TARGET_HAL="/system/bin/hw/android.hardware.xr-service"
STOCK_JSON="$MODDIR/files/niobe_device_config.stock.json"
OUT_JSON="$MODDIR/files/niobe_device_config.json"
OUT_HAL="$MODDIR/files/android.hardware.xr-service"
CFG_ENV="$MODDIR/config.env"
GEN_BIN="$MODDIR/system/bin/xr-ss-gen"

[ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && exit 0

aniso_to_enum() {
    case "$1" in
        0|0x|1|1x|off|none|enum:0) echo 0 ;;
        2|2x|enum:1)               echo 1 ;;
        4|4x|enum:2)               echo 2 ;;
        8|8x|enum:3)               echo 3 ;;
        16|16x|enum:4)             echo 4 ;;
        *)                         echo 3 ;;
    esac
}

scale_to_bp() {
    awk -v s="$1" 'BEGIN {
        if (s + 0 <= 0) { print 0; exit }
        printf "%d\n", int((s + 0.0) * 10000.0 + 0.5)
    }'
}

{
    echo "=== xreal_supersample post-fs-data ($(date)) ==="

    if [ -d /data/adb/ksu/bin ] && [ -x "$MODDIR/system/bin/xr-ss" ]; then
        ln -sf "$MODDIR/system/bin/xr-ss" /data/adb/ksu/bin/xr-ss
    fi

    SCALE="1.333333"
    ANISO="8"
    if [ -f "$CFG_ENV" ]; then
        # shellcheck disable=SC1090
        . "$CFG_ENV"
    fi
    ANISO_ENUM="$(aniso_to_enum "$ANISO")"
    BP="$(scale_to_bp "$SCALE")"

    if [ ! -f "$STOCK_JSON" ] && [ -f "$TARGET_JSON" ]; then
        mkdir -p "$MODDIR/files"
        cp -f "$TARGET_JSON" "$STOCK_JSON"
    fi

    if [ -f "$STOCK_JSON" ] && [ -x "$GEN_BIN" ]; then
        "$GEN_BIN" "$STOCK_JSON" "$OUT_JSON" "$SCALE" "$ANISO"
    fi

    JSON_CTX="$(/system/bin/stat -c '%C' "$TARGET_JSON" 2>/dev/null || echo u:object_r:vendor_configs_file:s0)"
    HAL_CTX="$(/system/bin/stat -c '%C' "$TARGET_HAL" 2>/dev/null || echo u:object_r:xrheadset_exec:s0)"

    mkdir -p "$STAGE"
    umount -l "$TARGET_JSON" 2>/dev/null || true
    umount -l "$TARGET_HAL" 2>/dev/null || true
    umount -l "$STAGE" 2>/dev/null || true
    mount -t tmpfs -o size=4M,mode=0755,suid,exec tmpfs "$STAGE"

    if [ -f "$OUT_JSON" ] && [ -f "$TARGET_JSON" ]; then
        cp -f "$OUT_JSON" "$STAGE/niobe_device_config.json"
        chown 0:0 "$STAGE/niobe_device_config.json"
        chmod 0644 "$STAGE/niobe_device_config.json"
        chcon "$JSON_CTX" "$STAGE/niobe_device_config.json" 2>/dev/null || true
        mount --bind "$STAGE/niobe_device_config.json" "$TARGET_JSON"
        echo "Bind-mounted $STAGE/niobe_device_config.json -> $TARGET_JSON (rc=$?)"
    fi

    if [ -f "$OUT_HAL" ] && [ -f "$TARGET_HAL" ]; then
        cp -f "$OUT_HAL" "$STAGE/android.hardware.xr-service"
        chown 0:2000 "$STAGE/android.hardware.xr-service"
        chmod 0755 "$STAGE/android.hardware.xr-service"
        chcon "$HAL_CTX" "$STAGE/android.hardware.xr-service" 2>/dev/null || true
        mount --bind "$STAGE/android.hardware.xr-service" "$TARGET_HAL"
        echo "Bind-mounted $STAGE/android.hardware.xr-service -> $TARGET_HAL (rc=$?, ctx=$HAL_CTX)"
    fi

    mount -o remount,ro,suid,exec "$STAGE" 2>/dev/null || true

    if command -v resetprop >/dev/null 2>&1; then
        resetprop -n xr.headset_hal.supersample_bp "$BP" || true
        resetprop -n compositor.anisotropic_filter "$ANISO_ENUM" || true
    else
        setprop xr.headset_hal.supersample_bp "$BP" 2>/dev/null || true
        setprop compositor.anisotropic_filter "$ANISO_ENUM" 2>/dev/null || true
    fi
    echo "Configured scale=$SCALE (bp=$BP), aniso=${ANISO}x (enum=$ANISO_ENUM)"
} >"$LOG" 2>&1
