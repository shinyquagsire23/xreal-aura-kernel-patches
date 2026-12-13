#!/system/bin/sh
service call window 9 i32 0 >/dev/null 2>&1 || true
service call window 14 i32 0 i32 0 >/dev/null 2>&1 || true
if command -v resetprop >/dev/null 2>&1; then
    resetprop -n ro.sf.lcd_density 240 2>/dev/null || true
    resetprop -n ix.sysui.foveation_level 1 2>/dev/null || true
    resetprop -n ix.sysui.msaa_sample_count 0 2>/dev/null || true
fi
umount -l /system/bin/hw/android.hardware.xr-service 2>/dev/null || true
umount -l /vendor/etc/xr/niobe_device_config.json 2>/dev/null || true
umount -l /dev/.xr_supersample 2>/dev/null || true
rm -rf /dev/.xr_supersample
rm -f /data/adb/ksu/bin/xr-ss
