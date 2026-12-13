#!/system/bin/sh
umount -l /system/bin/hw/android.hardware.xr-service 2>/dev/null || true
umount -l /vendor/etc/xr/niobe_device_config.json 2>/dev/null || true
umount -l /dev/.xr_supersample 2>/dev/null || true
rm -rf /dev/.xr_supersample
rm -f /data/adb/ksu/bin/xr-ss
