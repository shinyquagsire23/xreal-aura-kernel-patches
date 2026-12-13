#!/system/bin/sh
if [ -f /dev/.xr_60_90_unlock_state/watcher.pid ]; then
    kill "$(cat /dev/.xr_60_90_unlock_state/watcher.pid 2>/dev/null)" 2>/dev/null || true
fi
rm -rf /dev/.xr_60_90_unlock_state
rm -f /data/adb/ksu/bin/xr-hz /data/adb/ksu/bin/xr-dpin-watch
