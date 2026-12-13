#!/system/bin/sh
umount -l /vendor/etc/thermal_info_config.json 2>/dev/null || true
umount -l /dev/.xr_fan_curve 2>/dev/null || true
rm -rf /dev/.xr_fan_curve
rm -f /data/adb/ksu/bin/xr-fan
if [ -w /sys/devices/virtual/fan/max31760/speed_fixed_flag ]; then
    echo 0 > /sys/devices/virtual/fan/max31760/speed_fixed_flag 2>/dev/null || true
fi
if [ "$(getprop init.svc.vendor.thermal-hal)" = "running" ]; then
    stop vendor.thermal-hal 2>/dev/null || true
    start vendor.thermal-hal 2>/dev/null || true
fi
