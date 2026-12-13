# `supersample` — XREAL Aura Eye-Buffer Supersampling & Anisotropic Filtering (KernelSU Module)

Enables **eye-buffer supersampling** (default **`1.33x` = `2560x1600` per eye / `5120x1600` stereo**, configurable at runtime via `xr-ss` up to `1.50x` = `2880x1800`/eye and beyond) and **`8x` hardware anisotropic texture filtering** across **SpaceFlinger** (Home Space 2D windows & Wired Mirroring), **CPM**, and **OpenXR** on the **XREAL Aura Android XR Puck (`axrpuck`)** + **XREAL 1 Ultra** glasses.

Completely independent of (and conflict-free alongside) `60_90_unlock`. No proprietary binaries are stored in git — `customize.sh` backs up and patches the device's own `/system/bin/hw/android.hardware.xr-service` and `/vendor/etc/xr/niobe_device_config.json` on-device.

---

## Root Cause & Architecture

1. **Stock `1.0x` Eye-Buffer Allocation (`1920x1200` per eye) & Headset HAL Override:**
   - Stock `/vendor/etc/xr/niobe_device_config.json` configures `recommended_application_width: 3840`, `recommended_application_height: 1200`, and `max_application_width/height: 3840x1200` (`1920x1200` per eye).
   - Even if `niobe_device_config.json` or `cpm.application_resolution` is modified on its own, when the XREAL 1 Ultra glasses connect over USB-C, `/system/bin/hw/android.hardware.xr-service` (`IXrHeadsetHal`) pushes `HeadsetProperties` to `surfaceflinger` (`CPM::onHeadsetConfigUpdated` at `0x201070`), which unconditionally overwrites `recommended_application_width/height`, `max_application_width/height`, and OpenXR `recommended/max_outer/inner_*` back to `3840x1200` / `1619x1869`!
   - Rendering `SpaceFlinger`'s `STEREO_PROJECTION` swapchain at `1.0x` (`1920x1200`/eye) and warping twice (`CPM` reprojection + the XREAL 1 Ultra's onboard X1 Late-Stage Reprojection / optical distortion warp) causes visible stair-stepping ("roping") on straight and slightly tilted window edges.
2. **Anisotropic Filtering Disabled (`0`) & Enum Pitfall (`0..4`):**
   - Stock `niobe_device_config.json` omits `anisotropic_filter` (defaulting to `0` = bilinear only).
   - In `/system/lib64/libvulkan_compositor.so`, `Layer::AnisotropicFilter` (`SamplerCache` float table at `0xcb2658`) is a **5-entry enum (`0..4`)** mapping to `{0.0f (Off), 2.0f (2x), 4.0f (4x), 8.0f (8x), 16.0f (16x)}` — passing a raw sample count like `8` hits `w1 >= 5`, returns a null `VkSampler`, and aborts `surfaceflinger` (`"Forgot to bind tex!"`). `xr-ss` and `xr-ss-gen` automatically map human sample counts (`0, 2, 4, 8, 16`) to the valid enum `0..4` (`8x` -> enum `3`).
3. **What `xreal_supersample` Patches On-Device:**
   - Injects a 340-byte AArch64 scaling hook into `/system/bin/hw/android.hardware.xr-service` (`0x3b8d0 -> 0xa01d0` inside `HeadsetCompositorConfig`'s copy constructor) controlled dynamically by system property `xr.headset_hal.supersample_bp` (basis points: `13333` = `1.3333x`, `15000` = `1.50x`, `12500` = `1.25x`, `10000` = `1.00x`, `0` = `off`), while keeping physical DisplayPort scanout (`compositor_width/height`) at `3840x1200`.
   - Scales OpenXR `recommended_application_width/height` and `recommended_outer/inner_*` to **`1.33x`** by default (`2560x1600` per eye = `5120x1600` stereo, quad `2160x2492`, exact 64-pixel Adreno UBWC tile alignment) and unlocks `max_application_width/height` and `max_outer/inner_*` to at least **`1.50x`** (`2880x1800`/eye = `5760x1800` stereo, quad `2430x2804`). Note that `SpaceFlinger` allocates its Home Space `STEREO_PROJECTION` buffer directly at `max_application_width/2 x max_application_height` (`2880x1800`/eye = `2.25x` pixel density by default, or higher if `<scale> > 1.5`).
   - Enables **`8x` hardware anisotropic filtering** (`"anisotropic_filter": 3`).
   - Verified GPU overhead on SXR2330P (Adreno) in Home Space at `2880x1800`/eye @ 72 Hz: `~0.71 ms` average compositor GPU time (out of a `13.89 ms` 72 Hz / `11.11 ms` 90 Hz frame budget) with zero dropped frames.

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
adb shell xr-ss status             # Show preset, live CPM eye config, live SpaceFlinger buffer, FPS, & GPU time
adb shell xr-ss 1.33 --restart     # 1.33x (2560x1600/eye, default sweet spot) + restart XR stack
adb shell xr-ss 1.5 --restart      # 1.50x (2880x1800/eye, 2.25x pixels) + restart XR stack
adb shell xr-ss 1.25 --restart     # 1.25x (2400x1500/eye, 1.56x pixels) + restart XR stack
adb shell xr-ss 1.0 --restart      # 1.00x (1920x1200/eye, keeps max 2880x1800 unlocked + 8x aniso)
adb shell xr-ss off --restart      # Revert completely to stock 1920x1200/eye & 0x aniso without uninstalling
```

*(Omit `--restart` if you prefer to apply on the next `adb reboot` without restarting the running XR session.)*
