#!/system/bin/sh
# Runs asynchronously at KernelSU `late_start` service stage.
# Waits for boot + CPM service readiness, then launches the event-driven
# DisplayPort-In (LT7911UXC + WiredMirror) refresh-rate auto-matcher.

MODDIR="${0%/*}"
LOG="$MODDIR/dpin.log"

[ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && exit 0

until [ "$(getprop sys.boot_completed)" = "1" ] && service check cpm 2>/dev/null | grep -q "found"; do
    sleep 2
done

exec "$MODDIR/system/bin/xr-dpin-watch" >>"$LOG" 2>&1
