# `fan_curve` — XREAL Aura Aggressive Puck Fan Curve (KernelSU Module)

Replaces the sluggish outer-shell-only fan curve on the **XREAL Aura Android XR Puck (`axrpuck`)** with **proactive skin + direct CPU/GPU junction MAX31760 fan curves** so sustained 90 Hz and supersampled XR workloads stay ahead of the `42.5°C–43.0°C` thermal throttling trip points.

Hot-swappable live in `< 2 seconds` via `xr-fan` without rebooting. Completely independent of `60_90_unlock` and `supersample`, with zero proprietary vendor files stored in git (`customize.sh` captures and transforms `/vendor/etc/thermal_info_config.json` on-device).

---

## Why the Stock Fan Curve Lags Under Load

The puck uses an Analog Devices **MAX31760** closed-loop I2C fan controller (`/sys/devices/virtual/fan/max31760/target_rpm` & `speed_tc1`, rated up to **14,000 RPM**), driven by `/vendor/bin/hw/android.hardware.thermal-service.aura` from `/vendor/etc/thermal_info_config.json`.

In the stock config (`aura_gen3_dvt_0818-fan-14000rpm`):
1. **Outer-Shell Only (`VIRTUAL-SKIN`) + 10-Second Polling:** `VIRTUAL-SKIN-FAN-RPM` and `VIRTUAL-SKIN-FAN` only monitor `VIRTUAL-SKIN` (an outer-casing linear estimate weighted 86% on shell thermistor `sys-therm-7`) every `10,000 ms`, ignoring SoC `CPU0..5` and `GPU0..7` junction sensors completely.
2. **Throttles Before Hitting Full Fan Speed:** Stock fan thresholds are `[35, 38, 40, 42, 44, 46] °C` -> `[5000, 6500, 8000, 11000, 13000, 14000] RPM` (`[20, 30, 40, 60, 80, 100] %`). Meanwhile, `VIRTUAL-SKIN-CHARGE` (`42.5°C`), `VIRTUAL-SKIN-GPU` (`43.0°C`), `VIRTUAL-SKIN-CPU2` (`43.0°C`), and `VIRTUAL-SKIN-CPU0` (`43.5°C`) start throttling battery, GPU, and CPU clocks while the fan is still only at **60% (`11,000 RPM`)**!

---

## Fan Profiles (`xr-fan`)

All non-stock profiles add direct **`VIRTUAL-SOC-FAN-RPM` / `VIRTUAL-SOC-FAN`** virtual sensors watching `MAX(CPU0..5, GPU0..7)` alongside lowered `VIRTUAL-SKIN` thresholds (the Thermal HAL takes the higher vote of Skin vs. SoC) and cut polling delay from `10s` down to `1.5s–3.0s`:

| Profile | `VIRTUAL-SKIN` Steps (°C) | Direct SoC `CPU/GPU` Steps (°C) | Fan RPM Steps (`target_rpm`) | Poll |
| :--- | :--- | :--- | :--- | :--- |
| **`aggressive`** *(default)* | `30 / 33 / 35.5 / 38 / 40 / 41.5` | `43 / 48 / 53 / 58 / 63 / 68` | `6000 / 8000 / 10000 / 12000 / 13200 / 14000` | `2.0s` |
| **`balanced`** | `32 / 35 / 37.5 / 39.5 / 41 / 42.5` | `46 / 52 / 58 / 64 / 70 / 76` | `5500 / 7500 / 9500 / 11500 / 13000 / 14000` | `3.0s` |
| **`turbo`** *(performance)* | `26 / 30 / 33 / 35.5 / 37.5 / 39` | `38 / 43 / 47 / 51 / 55 / 58` | `7500 / 9500 / 11500 / 12800 / 13500 / 14000` | `1.5s` |
| **`max`** | `>= 15°C` | `>= 20°C` | Constant `14,000 RPM (100%)` | `2.0s` |
| **`stock`** | `35 / 38 / 40 / 42 / 44 / 46` | *(none)* | `5000 / 6500 / 8000 / 11000 / 13000 / 14000` | `10.0s` |

---

## Build & Install

```bash
cd modules/fan_curve
./build.sh

adb push fan_curve.zip /data/local/tmp/
adb shell /data/adb/ksud module install /data/local/tmp/fan_curve.zip
adb reboot   # or run 'adb shell /data/adb/modules/xreal_fan_curve/system/bin/xr-fan aggressive' to activate immediately!
```

---

## Runtime CLI (`xr-fan`)

Installed to `/data/adb/ksu/bin/xr-fan` (takes effect immediately with no reboot required):

```bash
adb shell xr-fan status        # Show active profile, live RPM, target RPM, PWM %, & Skin/CPU/GPU temps
adb shell xr-fan aggressive    # Default proactive curve for 90Hz + supersampling (14k RPM by 41.5C skin / 68C SoC)
adb shell xr-fan balanced      # Moderate boost (14k RPM by 42.5C skin / 76C SoC)
adb shell xr-fan turbo         # Maximum headroom curve (14k RPM by 39C skin / 58C SoC)
adb shell xr-fan max           # Pin fan to 100% (14,000 RPM) continuously
adb shell xr-fan stock         # Revert live to stock XREAL fan curve without uninstalling
```
