#!/system/bin/sh
# Runs asynchronously at KernelSU `late_start` service stage.
# Uses direct IWindowManager integer Binder transactions (8/9 = set/clearForcedDisplaySize,
# 13/14 = set/clearForcedDisplayDensityForUser) which work from KernelSU's u:r:su:s0
# domain without passing shell pipe FDs.

MODDIR="${0%/*}"
LOG="$MODDIR/mount.log"
CFG_ENV="$MODDIR/config.env"

[ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && exit 0

until [ "$(getprop sys.boot_completed)" = "1" ] && service check window 2>/dev/null | grep -q "found"; do
    /system/bin/sleep 2
done

SCALE="1.333333"
PANEL_2D="1"
if [ -f "$CFG_ENV" ]; then
    # shellcheck disable=SC1090
    . "$CFG_ENV"
fi

get_disp0_override() {
    dumpsys display 2>/dev/null | awk '
    /mOverrideDisplayInfo=DisplayInfo\{"HDMI Screen", displayId 0/ {
        sub(/\r$/, "")
        sz = ""; dpi = ""
        if (match($0, /real [0-9]+ x [0-9]+/)) {
            s = substr($0, RSTART + 5, RLENGTH - 5)
            gsub(/ /, "", s)
            sz = s
        }
        if (match($0, /density [0-9]+/)) {
            dpi = substr($0, RSTART + 8, RLENGTH - 8)
        }
        print sz "|" dpi
        exit
    }'
}

{
    echo "=== xreal_supersample late_start ($(date)) ==="
    CUR_INFO="$(get_disp0_override)"
    CUR_SZ="${CUR_INFO%|*}"
    CUR_DPI="${CUR_INFO#*|}"

    if awk -v s="$SCALE" -v p="$PANEL_2D" 'BEGIN { exit !(p + 0 > 0 && s + 0 > 1.0) }'; then
        PANEL_DPI="$(awk -v s="$SCALE" 'BEGIN {
            dpi = int(((240.0 * (s + 0.0)) + 2.0) / 4.0) * 4
            if (dpi < 240) dpi = 240
            if (dpi > 480) dpi = 480
            print dpi
        }')"
        PANEL_W=$((PANEL_DPI * 8))
        PANEL_H=$((PANEL_DPI * 5))
        TARGET_SZ="${PANEL_W}x${PANEL_H}"

        if [ "$CUR_SZ" != "$TARGET_SZ" ]; then
            service call window 8 i32 0 i32 "$PANEL_W" i32 "$PANEL_H" >/dev/null 2>&1 || true
            echo "Set Display 0 forced size -> $TARGET_SZ (was $CUR_SZ)"
        else
            echo "Display 0 size already $TARGET_SZ"
        fi

        if [ "$CUR_DPI" != "$PANEL_DPI" ]; then
            service call window 13 i32 0 i32 "$PANEL_DPI" i32 0 >/dev/null 2>&1 || true
            echo "Set Display 0 forced density -> $PANEL_DPI (was $CUR_DPI)"
        else
            echo "Display 0 density already $PANEL_DPI"
        fi
    else
        if [ -n "$CUR_SZ" ] && [ "$CUR_SZ" != "1920x1200" ]; then
            service call window 9 i32 0 >/dev/null 2>&1 || true
            echo "Cleared Display 0 forced size (was $CUR_SZ)"
        fi
        if [ -n "$CUR_DPI" ] && [ "$CUR_DPI" != "213" ]; then
            service call window 14 i32 0 i32 0 >/dev/null 2>&1 || true
            echo "Cleared Display 0 forced density (was $CUR_DPI)"
        fi
    fi
} >>"$LOG" 2>&1
