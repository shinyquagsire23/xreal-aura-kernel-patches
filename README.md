# xreal-aura-kernel-patches

Build recipe, patches, and packaging tools for XREAL Aura kernel with KernelSU (`v3.3.1`) integration.

**THESE INSTRUCTIONS ARE PROVIDED AS-IS WITH NO WARRANTY**.

---

## Prerequisites

- **Linux host** (e.g., Ubuntu 22.04 / 24.04) with **Git LFS** (`git-lfs`), Clang/LLVM 17+ (`LLVM=1`), kernel build dependencies, Python 3, and Android platform-tools:
  ```sh
  sudo apt-get update
  sudo apt-get install -y git git-lfs python3 bc bison flex libssl-dev libelf-dev dwarves \
    clang-17 lld-17 llvm-17 adb fastboot
  git lfs install
  ```
  *(If `clang` 17+ is already your default `clang`, omit the `export PATH=/usr/lib/llvm-17/bin:$PATH` line below.)*
- An XREAL Aura with this fingerprint:  `androidxr/axros/axrpuck:14/UXP4.261012.001.O5/16646113:user/release-keys`
- **Unlocked bootloader** on the XREAL Aura Puck (`axrpuck`). Commands below target slot `b` (`boot_b`); check `fastboot getvar current-slot` first and substitute `a` / `boot_a` if your active slot is `a`.

### Unlocking the Bootloader

**This part is sketchy, follow the instructions exactly.**

**THIS WILL ALSO WIPE YOUR DEVICE SO BACK UP YOUR STUFF.**

 - Unlock Developer Settings (tap build number 7 times)
 - In Developer Settings, enable OEM unlocking
 - `adb reboot bootloader`
 - `fastboot flashing unlock`
 - `fastboot reboot`
 - **The device will no longer boot, do not panic! It needs to be factory reset.**
 - Let the device idle for about 5 minutes. It should eventually settle on a blinking white light.
 - Press Vol Down -> Home/Power -> Vol Down -> Home/Power on the puck.
 - The device will reboot into the first-time setup

---

## Step 1 — Fetch Sources & Apply Patches

```sh
# 1. Clone this repository (requires git-lfs for stock_bins/boot_b.img.gz) and export its path
git lfs install
git clone https://github.com/maxamillion/xreal-aura-kernel-patches.git
cd xreal-aura-kernel-patches
git lfs pull
export PATCH_REPO="$(pwd)"
mkdir -p work && cd work

# 2. Shallow-fetch the kernel sources
mkdir kp && cd kp
git init
git remote add origin https://git.codelinaro.org/clo/la/kernel/qcom.git
git fetch --filter=blob:none --depth=1 origin 566af981067275305a247f6ba7ed1756ef8f7320
git checkout -f FETCH_HEAD

# 3. Apply the required base GKI fixup patch
git apply "$PATCH_REPO/patches/0001-axrpuck-gki-module-crc-and-localversion.patch"

# 4a. [Recommended: KernelSU + SELinux Enforcing] Apply KernelSU integration & link KernelSU v3.3.1
#     Note: Keep KernelSU in a separate git directory outside kp/ and do NOT use --depth=1 here,
#     because KernelSU's Kbuild uses `git rev-list --count HEAD` (2680 -> v32680) to match the Manager APK.
git apply "$PATCH_REPO/patches/0003-axrpuck-kernelsu-integration.patch"
git clone --filter=blob:none -b v3.3.1 https://github.com/tiann/KernelSU.git ../KernelSU
ln -sfn ../../KernelSU/kernel drivers/kernelsu

# 4b. [Alternative: Non-KernelSU debug kernel] Skip 4a above, and optionally apply permissive SELinux for dmesg:
# git apply "$PATCH_REPO/patches/0002-axrpuck-debug-selinux-permissive.patch"
```

---

## Step 2 — Configure & Build the Kernel

Stock `vmlinux` is a **lean GKI kernel** (`CONFIG_ARCH_NIOBE` must remain unset; all Qualcomm SoC/GPU/audio/Wi-Fi/USB support loads dynamically from the 382 on-device `.ko` modules). To satisfy the bootloader's fixed `AVB0` footer at `0x21FD000`, `arch/arm64/boot/Image` **must be `<= 35,633,664` bytes (`0x21FC000`)**. If it's not, the device will get stuck in `bootloader`/ABL.

```sh
cd "$PATCH_REPO/work/kp"
export PATH=/usr/lib/llvm-17/bin:$PATH

# 1. Extract the stock lean GKI .config directly from stock boot_b.img.gz
scripts/extract-ikconfig "$PATCH_REPO/stock_bins/boot_b.img.gz" > .config

# 2. Generate the GKI KMI symbol allowlist and enable symbol trimming
cat android/abi_gki_aarch64 android/abi_gki_aarch64_* 2>/dev/null \
  | grep -E '^[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]*$' \
  | awk '{print $1}' | sort -u > abi_symbollist.raw

scripts/config --set-str LOCALVERSION "" -e LOCALVERSION_AUTO
scripts/config --enable TRIM_UNUSED_KSYMS --set-str UNUSED_KSYMS_WHITELIST abi_symbollist.raw
scripts/config --set-val LOG_BUF_SHIFT 16

# Enable built-in KernelSU (skip if you skipped Step 1.4a)
scripts/config --enable KSU --disable KSU_DEBUG

# 3. Finalize config, verify exact kernelrelease string, and build Image
rm -f include/config/kernel.release
make ARCH=arm64 LLVM=1 olddefconfig
test "$(make -s ARCH=arm64 LLVM=1 kernelrelease)" = "6.1.162-android14-11-maybe-dirty"

make -j"$(nproc)" ARCH=arm64 LLVM=1 Image

# Sanity check: Image must be <= 35,633,664 bytes (~35,015,168 B with KernelSU)
stat -c '%s bytes (max 35633664)' arch/arm64/boot/Image
```

---

## Step 3 — Package & Flash

```sh
cd "$PATCH_REPO"

# 1. Package Image with the stock boot header and dual-position AVB0 footer
python3 scripts/package_boot.py \
  work/kp/arch/arm64/boot/Image \
  boot-custom-avb.img \
  stock_bins/boot_b.img.gz

# 2. Wake the puck before requesting bootloader (plain `adb reboot bootloader` can no-op during doze)
adb shell 'input keyevent KEYCODE_WAKEUP'
adb shell 'reboot bootloader'

# 3. Reset the A/B retry counter (MANDATORY on every flash) and flash boot_b
fastboot --set-active=b
fastboot flash boot_b boot-custom-avb.img
fastboot reboot
```

> **Important Bootloader Notes:**
> - **Always run `fastboot --set-active=b` before flashing:** Failed/incomplete boots decrement `slot-retry-count:b` (7 tries). Once it hits `0`, ABL marks `slot-unbootable:b:yes` and drops straight to fastboot even if a good image is flashed afterward.

(if your boot slot is A, use slot A)

---

## Step 4 — Post-Flash Verification & KernelSU Setup

```sh
adb wait-for-device
adb shell 'uname -r'                   # 6.1.162-android14-11-maybe-dirty
adb shell 'getenforce'                 # Enforcing (or Permissive if patch 0002 was applied)
adb shell 'getprop sys.boot_completed' # 1 (~21-32s)
adb shell 'ip -br link show eth0'      # eth0 UP (USB-C CDC-NCM link to XREAL Aura glasses)
```

### KernelSU Manager (`v3.3.1`) Setup
1. Install the matching official **KernelSU Manager `v3.3.1`** APK (`me.weishu.kernelsu`, `versionCode=32680`) from [KernelSU Releases](https://github.com/tiann/KernelSU/releases/tag/v3.3.1):
   ```sh
   adb install -r KernelSU_v3.3.1_32680-release.apk
   ```
2. Open **KernelSU** inside the XR launcher so it initializes `/data/adb/ksud` and `/data/adb/ksu/lib/libadbroot.so`.
3. **To enable `adb shell su`:** In **KernelSU** → **Superuser** → top-right menu → **Show system apps** → enable **`Shell`** (`com.android.shell`), then test `adb shell su -c id`.
4. **To enable `adb root` (`adbd` running as `uid=0`):** In **KernelSU** → **Settings** → enable **ADB Root**, then restart `adbd` (`adb shell su -c 'stop adbd && start adbd'` or reboot).

### Optional: Building KernelSU as an External LKM (`kernelsu.ko`)
If you built the kernel *without* built-in `CONFIG_KSU=y` (`0001` + `0003` applied, `CONFIG_KSU` unset in `.config`), you can also compile a standalone `android14-6.1_kernelsu.ko` LKM against `work/kp` and validate all `kallsyms` references against `vmlinux`:

```sh
cd "$PATCH_REPO/work/kp"
export PATH=/usr/lib/llvm-17/bin:$PATH

make ARCH=arm64 LLVM=1 modules_prepare
make -C "$PWD" M="$PATCH_REPO/work/KernelSU/kernel" src="$PATCH_REPO/work/KernelSU/kernel" \
  ARCH=arm64 LLVM=1 CONFIG_KSU=m -j"$(nproc)" modules

cc "$PATCH_REPO/work/KernelSU/kernel/tools/check_symbol.c" -o check_symbol
./check_symbol "$PATCH_REPO/work/KernelSU/kernel/kernelsu.ko" vmlinux
llvm-strip-17 -d "$PATCH_REPO/work/KernelSU/kernel/kernelsu.ko" -o android14-6.1_kernelsu.ko
```


## Emergency Recovery to Stock

If any flashed kernel fails to boot or drops to fastboot (purple blinking light):

1. Hold **Power + Volume-Up** until the puck light goes dark
1. Quickly switch to holding **Power + Volume-Down** until fastboot is up (purple blinking)
2. Decompress `stock_bins/boot_b.img.gz`, reset the A/B retry counter, and flash stock `boot_b.img`:
   ```sh
   cd "$PATCH_REPO"
   gunzip -k -f stock_bins/boot_b.img.gz
   fastboot --set-active=b
   fastboot flash boot_b stock_bins/boot_b.img
   fastboot reboot
   ```
(if your boot slot is A, use slot A)

---

## Repository Contents

- `patches/0001-axrpuck-gki-module-crc-and-localversion.patch` — **(Required)**
  - Disables GKI `MODULE_SIG_PROTECT` symbol enforcement in `kernel/module/gki_module.c` while keeping `CONFIG_MODULE_SIG_PROTECT=y` (freeing ~542 KiB of `.rodata`), allowing all **382** stock `/system_dlkm` and `/vendor_dlkm` modules to load — including `rfkill.ko` (required for SLIMbus audio & boot completion) and `mii.ko` → `usbnet.ko` → `cdc_ether.ko` → `cdc_ncm.ko` (required for the USB-C `eth0` link used by `FramesProtocol` gRPC clock sync and XR head tracking).
  - Bypasses `MODVERSIONS` symbol-CRC rejection in `kernel/module/version.c` as a safety net against minor config perturbations.
  - Sets `scripts/setlocalversion` to emit `-android14-11-maybe-dirty` so `uname -r` matches `6.1.162-android14-11-maybe-dirty`.
- `patches/0002-axrpuck-debug-selinux-permissive.patch` — **(Optional, debug only)**
  - Forces permissive SELinux (`security/selinux/include/security.h`) so unprivileged `adb exec-out dmesg` works during non-rooted bring-up. **Omit this patch when building with KernelSU** so Android runs in stock `SELinux Enforcing` mode.
- `patches/0003-axrpuck-kernelsu-integration.patch` — **(Optional, for KernelSU)**
  - Hooks `drivers/kernelsu/` into `drivers/Makefile` and `drivers/Kconfig` for built-in `CONFIG_KSU=y`, and exempts `kernelsu` from `check_exports()` in `scripts/mod/modpost.c` so external LKM (`kernelsu.ko`) builds also work.
- `scripts/package_boot.py` — Wraps `arch/arm64/boot/Image` (`<= 35,633,664` bytes) with the stock `boot_img_hdr_v4` header and writes the required stock `AVB0` vbmeta footer at both `page_align(0x1000 + kernel_size)` and fixed offset `0x21FD000`.
- `stock_bins/boot_b.img.gz` — Compressed stock `axrpuck` `boot_b` partition image (**tracked via Git LFS**), used directly for `.config` extraction and `AVB0` packaging, and uncompressed on demand if emergency stock recovery is ever needed.
