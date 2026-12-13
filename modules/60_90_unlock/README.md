# `60_90_unlock` — XREAL Aura 60 Hz & 90 Hz Refresh Rate Unlock (KernelSU Module)

Unlocks **60 Hz**, **72 Hz**, and **90 Hz** DisplayPort refresh rates on the **XREAL Aura Android XR Puck (`axrpuck`)** + **XREAL 1 Ultra** glasses, enables **OpenXR** `XR_FB_display_refresh_rate` selection (`60` / `72` / `90`), enables automatic **60 Hz media frame-rate matching** and **Wired Mirroring (DisplayPort-In / LT7911UXC) refresh-rate matching** (keeping **72 Hz** as the idle default), and installs an `xr-hz` CLI helper.

No proprietary binaries are stored in this repository — `customize.sh` patches the device's own `/system/bin/surfaceflinger`, `/system/lib64/libsurfaceflinger.so`, and `/product/etc/xr/runtime_policy_config.json` on-device at module installation time.

---

## Root Cause Summary

1. **DisplayPort Link Bandwidth (`msm_drm` + Qualcomm SDM HWC):**
   - Over 2-lane HBR2 (`20LR 2Ln` = `8.64 Gbps` effective capacity alongside USB3 SuperSpeed cameras), `msm_drm` drives `3840x1200` at **YUV 4:2:2 (`16 wire-bpp`)**, where **all three stock EDID modes already fit**:
     - **60 Hz:** `310.0 MHz` (`4.96 Gbps`)
     - **72 Hz:** `372.0 MHz` (`5.95 Gbps`)
     - **90 Hz:** `465.0 MHz` (`7.44 Gbps`)
2. **Mode Stripping in `SurfaceFlinger::loadDisplayModes` (`/product/etc/xr/runtime_policy_config.json`):**
   - On external display hotplug, `SurfaceFlinger::loadDisplayModes` calls `SFCallbacks::isRefreshRateAdjustmentPolicyEnabled()`, which queries `policies.refreshRateAdjustment.enabled` (defaulting to `policies.enableByDefault`).
   - Because both `/product/etc/xr/runtime_policy_config.json` and `/vendor/etc/xr/runtime_policy_vendor_config.json` set `"enableByDefault": false` and omit `"refreshRateAdjustment"`, `SurfaceFlinger` stripped out every EDID mode except `cpm.default_refresh_rate` (`72 Hz`) — even when `debugfs` `edid_override` was used — and disabled `DynamicRuntimePolicyManager`'s refresh-rate switcher.
3. **Hardcoded `72.0f` `RefreshRateSelector` Floor in `setDesiredDisplayModeSpecsInternal` (`/system/lib64/libsurfaceflinger.so`):**
   - Even when `DisplayModeDirector` in `system_server` sends `[0.0 Hz, inf Hz]`, `SurfaceFlinger::setDesiredDisplayModeSpecsInternal` (`+0x32d18c`) hardcoded `fmaxnm(minFps, 72.0f)` whenever `mCpmEnabled` was true, clamping `primaryRanges` and `appRequestRanges` to `[72.00 Hz, inf Hz]`. That excluded `60.00 Hz` from `RefreshRateSelector` scoring, causing 60 fps media votes to pick `90 Hz` (3:2) instead of `60 Hz` (1:1).
   - `customize.sh` lowers that immediate at `+0x32d18c` from `72.0f` (`0x42900000`) to `56.0f` (`0x42600000`), allowing `RefreshRateSelector` to score `{60 Hz, 72 Hz, 90 Hz}` cleanly.
4. **60 Hz Media Frame-Rate Matching Gates in `chooseRateAdjustmentConfig` (`/system/bin/surfaceflinger`):**
   - Even with `60 Hz` voted by `RefreshRateSelector`, `android::xrpolicy::chooseRateAdjustmentConfig` had two gates blocking 2D/media `60 Hz` switches:
     - `com.android.xr.flags.fixed_hsm_display_rate` (`+0x376fe0`, `b.eq` `72`) ignored `60 Hz` `Surface.setFrameRate()` votes from floating video windows in Home Space Mode (HSM).
     - `+0x3770cc` compared `app2dRateVote` against `61` (`cmp w2, #0x3d`), rejecting `60 Hz` votes.
   - `customize.sh` patches `+0x376fe0` (`b.eq` -> `b.ls` `<= 72`) and `+0x3770cc` (`cmp w2, #0x3c`) so:
     - **Idle XR Home & standard 2D scrolling in HSM (`NoVote` = `0`, transient scroll `Max` = `90`):** Stay rock-solid at **72 Hz** default with zero spurious DisplayPort mode switches (and **24 fps** cinema stays at **72 Hz** for exact 3:3 cadence).
     - **30 fps / 60 fps media playback (HSM floating windows & FSM fullscreen):** Automatically switches to **60 Hz**, and returns to **72 Hz** when playback stops.
     - **90 Hz OpenXR, FSM apps, & explicit `preferredDisplayModeId` requests:** Automatically switches to **90 Hz** (note: some VR streaming clients such as OpenVRLink hide `< 72 Hz` in their own UI even though OpenXR `xrEnumerateDisplayRefreshRatesFB` advertises `{60, 72, 90}`).
5. **Wired Mirroring / DisplayPort-In Refresh-Rate Matching (`xr-dpin-watch` + `service.sh`):**
   - `WiredMirrorGen3` (`com.google.android.apps.vr.wiredmirror`) receives `extra_refresh_rate` from `DisplayPortInManagerService` (fed by the `lt7911uxc` DP->CSI bridge) and stores it in `DisplayPortState.pb`, but never reads `fps` or calls `SurfaceControl.Transaction.setFrameRate(...)` (R8 even dead-code-eliminated `Mirroring.getFps()`).
   - `service.sh` starts an event-driven watcher (`xr-dpin-watch`, 0% idle CPU — blocks on `DisplayPortInManagerService` & `Camera2ClientBase` log events) that automatically matches the XREAL 1 Ultra refresh rate whenever `WiredMirror` holds Camera ID `5` open (`~30/60/120 fps` -> **60 Hz**, `~24/48/72 fps` -> **72 Hz**, `~45/90 fps` -> **90 Hz**) and restores **72 Hz** default as soon as `WiredMirror` pauses/closes or the DP-In cable is unplugged. Manual `xr-hz 60|72|90` pins always take precedence until `xr-hz auto`.

---

## Build & Install

```bash
cd modules/60_90_unlock
./build.sh

adb push 60_90_unlock.zip /data/local/tmp/
adb shell /data/adb/ksud module install /data/local/tmp/60_90_unlock.zip
adb reboot
```

Works out-of-the-box on **KernelSU v3.x** without requiring a separate `overlayfs` metamodule (stages into a read-only `suid,exec` `tmpfs` and bind-mounts during `post-fs-data` before `init` execs `/system/bin/surfaceflinger`), and is also compatible with metamodules.

---

## Runtime CLI (`xr-hz`)

Installed to `/data/adb/ksu/bin/xr-hz` (already on `adb shell`'s `PATH`):

```bash
adb shell xr-hz status   # Show current CPM, DisplayManager, and msm_drm DP refresh rate
adb shell xr-hz 90       # Force 90 Hz (3840x1200@90fps 465000Khz YUV422)
adb shell xr-hz 60       # Force 60 Hz (3840x1200@60fps 310000Khz YUV422)
adb shell xr-hz 72       # Force 72 Hz (3840x1200@72fps 372000Khz YUV422)
adb shell xr-hz auto     # Clear manual override (return to 72 Hz default + auto OpenXR/media switching)
```
