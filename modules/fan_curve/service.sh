#!/system/bin/sh
# Runs asynchronously at KernelSU `late_start` service stage.
# Ensures `vendor.thermal-hal` loaded our bind-mounted thermal_info_config.json
# even if `class hal` launched before `post-fs-data` finished mounting.

MODDIR="${0%/*}"
LOG="$MODDIR/mount.log"
CFG_ENV="$MODDIR/config.env"
OUT_JSON="$MODDIR/files/thermal_info_config.json"

[ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && exit 0

until [ "$(getprop sys.boot_completed)" = "1" ]; do
    /system/bin/sleep 2
done

PROFILE="aggressive"
if [ -f "$CFG_ENV" ]; then
    # shellcheck disable=SC1090
    . "$CFG_ENV"
fi

{
    echo "=== xreal_fan_curve late_start ($(date)) ==="
    EXPECTED_VER="$(awk -F'"' '/"Version"/{print $4; exit}' "$OUT_JSON" 2>/dev/null)"
    LIVE_VER="$(dumpsys android.hardware.thermal.IThermal/default 2>/dev/null | awk '/Thermal-Info Version:/{print $3; exit}')"
    if [ -n "$EXPECTED_VER" ] && [ "$LIVE_VER" != "$EXPECTED_VER" ]; then
        echo "Thermal HAL had version '$LIVE_VER' != '$EXPECTED_VER'; restarting vendor.thermal-hal..."
        stop vendor.thermal-hal 2>/dev/null || true
        /system/bin/sleep 1
        start vendor.thermal-hal 2>/dev/null || true
    else
        echo "Thermal HAL active with expected version: $LIVE_VER (profile=$PROFILE)"
    fi
} >>"$LOG" 2>&1
