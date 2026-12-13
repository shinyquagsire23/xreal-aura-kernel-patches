# `supersample` — XREAL Aura Eye-Buffer & 2D Panel Supersampling (KernelSU Module)

Enables **eye-buffer supersampling** (default **`1.33x` = `2560x1600` per eye / `5120x1600` stereo**, configurable via `xr-ss` up to `1.50x` = `2880x1800`/eye and beyond), **`8x` hardware anisotropic texture filtering**, **lockstep high-DPI 2D app & Home Menu panel rendering** (`320 dpi` / `2560x1600` at `1.33x`, `360 dpi` / `2880x1800` at `1.50x`), **`4x` SpaceFlinger Impress MSAA**, and **SysUI defoveation** across **SpaceFlinger**, **CPM**, and **OpenXR** on the **XREAL Aura Android XR Puck (`axrpuck`)** + **XREAL 1 Ultra** glasses.

Completely independent of (and conflict-free alongside) `60_90_unlock` and `fan_curve`. No proprietary binaries are stored in git — `customize.sh` backs up and patches the device's own `/system/bin/hw/android.hardware.xr-service` and `/vendor/etc/xr/niobe_device_config.json` on-device.

---

## Root Cause & Architecture

1. **Stock `1.0x` Eye-Buffer Allocation (`1920x1200` per eye) & Headset HAL Override:**
   - Stock `/vendor/etc/xr/niobe_device_config.json` configures `recommended_application_width: 3840`, `recommended_application_height: 1200`, and `max_application_width/height: 3840x1200` (`1920x1200` per eye).
   - Even if `niobe_device_config.json` or `cpm.application_resolution` is modified on its own, when the XREAL 1 Ultra glasses connect over USB-C, `/system/bin/hw/android.hardware.xr-service` (`IXrHeadsetHal`) pushes `HeadsetProperties` to `surfaceflinger` (`CPM::onHeadsetConfigUpdated` at `0x201070`), which unconditionally overwrites `recommended_application_width/height`, `max_application_width/height`, and OpenXR `recommended/max_outer/inner_*` back to `3840x1200` / `1619x1869`.
2. **Anisotropic Filtering Disabled (`0`) & Enum Pitfall (`0..4`):**
   - Stock `niobe_device_config.json` omits `anisotropic_filter` (defaulting to `0` = bilinear only).
   - In `/system/lib64/libvulkan_compositor.so`, `Layer::AnisotropicFilter` (`SamplerCache` float table at `0xcb2658`) is a **5-entry enum (`0..4`)** mapping to `{0.0f (Off), 2.0f (2x), 4.0f (4x), 8.0f (8x), 16.0f (16x)}` — passing a raw sample count like `8` hits `w1 >= 5`, returns a null `VkSampler`, and aborts `surfaceflinger` (`"Forgot to bind tex!"`). `xr-ss` and `xr-ss-gen` map sample counts (`0, 2, 4, 8, 16`) to the valid enum `0..4` (`8x` -> enum `3`).
3. **Why 2D Android Apps & the Home Menu Still Looked Soft on Stock `240 / 213 dpi`:**
   - Unlike OpenXR apps (which render straight into the `2560x1600` or `2880x1800` per-eye swapchain), `SpaceFlinger` (`XrSystemUI.apk` + Impress engine) rasterizes 2D Android apps and Home Menu panels into offscreen 2D `SurfaceControl` buffers first and projects them onto 3D quads:
     - Even though `/vendor/build.prop` declares `vendor.display.lcd_density=320`, `/system` overrides `ro.sf.lcd_density=240` (`1.5 px/dp`) and Display 0 runs at `1920x1200 @ 213 dpi` (`1.33 px/dp`). As a result, freeform 2D apps (`1010dp x 568dp`) render into **`1515x852` (~852p)** buffers and Home Menu panels render into **`1437px`**-wide buffers before being upscaled across the ~40+ PPD XREAL 1 Ultra FOV.
     - Inside `XrSystemUI.apk` (`com.android.systemui.xr.util.Flags`), `ix.sysui.foveation_level` defaults to `"1"` (`FoveationLevel.LOW`) even without eye tracking, and `ix.sysui.msaa_sample_count` defaults to `"0"` (no MSAA on projected 2D panel quads).
   - Because `com.android.systemui.xr.ui.DisplayMetrics.getPixelsPerMeter()` (`1700.0 * (DENSITY_DEVICE_STABLE / 160.0f)`) automatically scales `SpaceFlingerCpmSubgraph.rootNode`'s `pixelsPerMeter` by `ro.sf.lcd_density / 160`, scaling `ro.sf.lcd_density` and Display 0's `wm size` / `wm density` **in lockstep** (`2560x1600 @ 320 dpi` at `1.33x`, `2880x1800 @ 360 dpi` at `1.50x`) preserves the exact `1280dp x 800dp` layout and physical 3D panel dimensions in meters while boosting every 2D app and Home Menu texture buffer by **2.25x–2.86x total pixels**!
4. **What `xreal_supersample` Configures On-Device:**
   - Injects a 340-byte AArch64 scaling hook into `/system/bin/hw/android.hardware.xr-service` (`0x3b8d0 -> 0xa01d0`) controlled dynamically by `xr.headset_hal.supersample_bp`, while keeping physical DisplayPort scanout (`compositor_width/height`) at `3840x1200`.
   - Scales OpenXR `recommended_*` to `1.33x` (`2560x1600`/eye) by default and unlocks `max_*` (used by `SpaceFlinger`'s stereo eye buffer) to at least `1.50x` (`2880x1800`/eye), with **`8x` hardware anisotropic filtering** (`enum 3`).
   - Scales `ro.sf.lcd_density` + Display 0 `wm size` / `wm density` in lockstep (`320 dpi` / `2560x1600` at `1.33x`, `360 dpi` / `2880x1800` at `1.50x`), sets `ix.sysui.foveation_level=0` (`FoveationLevel.OFF_DEFAULT`), and sets `ix.sysui.msaa_sample_count=4` (`4x` MSAA).

---

## Build & Install

```bash
cd modules/supersample
./build.sh

adb push supersample.zip /data/local/tmp/
adb shell /data/adb/ksud module install /data/local/tmp/supersample.zip
adb reboot
```

---

## Runtime CLI (`xr-ss`)

Installed to `/data/adb/ksu/bin/xr-ss` (already on `adb shell`'s `PATH`):

```bash
adb shell xr-ss status                   # Show preset, 2D panel DPI/canvas, live CPM eye config, FPS, & GPU time
adb shell xr-ss 1.33 --restart           # 1.33x (2560x1600/eye + 320 dpi 2D panels, default) + restart XR stack
adb shell xr-ss 1.5 --restart            # 1.50x (2880x1800/eye + 360 dpi 2D panels) + restart XR stack
adb shell xr-ss 1.25 --restart           # 1.25x (2400x1500/eye + 300 dpi 2D panels) + restart XR stack
adb shell xr-ss 1.5 --no-2d --restart    # 1.50x eye-buffer only, keeping stock 240 dpi 2D panels
adb shell xr-ss 1.0 --restart            # 1.00x (1920x1200/eye, keeps max 2880x1800 unlocked + 8x aniso)
adb shell xr-ss off --restart            # Revert completely to stock 1920x1200/eye, 240 dpi, & 0x aniso
```

*(A full `adb reboot` is recommended when changing presets so Zygote and all 2D apps re-initialize `DENSITY_DEVICE_STABLE` cleanly, though `--restart` also restarts Zygote/SurfaceFlinger in place.)*
