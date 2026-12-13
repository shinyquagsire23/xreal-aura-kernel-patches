#!/system/bin/sh
# KernelSU install-time customization for 60_90_unlock.
# Generates patched runtime_policy_config.json and patches the device's own
# /system/bin/surfaceflinger and /system/lib64/libsurfaceflinger.so in-place
# inside $MODPATH (no proprietary blobs checked into git).

SKIPUNZIP=0

ui_print "- Preparing XREAL Aura 60Hz/90Hz unlock + 60Hz media matching..."

mkdir -p \
    "$MODPATH/files" \
    "$MODPATH/system/bin" \
    "$MODPATH/system/lib64" \
    "$MODPATH/system/product/etc/xr"

read_hex() {
    dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null | xxd -p | tr -d '\n '
}

# ---------------------------------------------------------------------------
# 1. Build standalone bind-mount copy of /product/etc/xr/runtime_policy_config.json
#    (used when no overlayfs metamodule is installed to expose runtime_policy_user_config.json)
# ---------------------------------------------------------------------------
SRC_POLICY="/product/etc/xr/runtime_policy_config.json"
DST_POLICY="$MODPATH/files/runtime_policy_config.json"

if [ ! -f "$SRC_POLICY" ]; then
    abort "! Missing $SRC_POLICY (is this an Android XR / XREAL Aura build?)"
fi

if grep -q '"refreshRateAdjustment"' "$SRC_POLICY"; then
    ui_print "- Policy config already contains refreshRateAdjustment (re-install); copying"
    cp -f "$SRC_POLICY" "$DST_POLICY"
else
    awk '
    {
        print $0
        if (!done && $0 ~ /"enableByDefault"/) {
            print "    \"refreshRateAdjustment\": {"
            print "      \"enabled\": true"
            print "    },"
            done = 1
        }
    }
    END {
        if (!done) exit 1
    }' "$SRC_POLICY" > "$DST_POLICY" || abort "! Failed to inject refreshRateAdjustment into $SRC_POLICY"
fi

grep -q '"refreshRateAdjustment"' "$DST_POLICY" || abort "! Policy verification failed"

# ---------------------------------------------------------------------------
# 2. Patch /system/bin/surfaceflinger -> $MODPATH/system/bin/surfaceflinger
#    In android::xrpolicy::chooseRateAdjustmentConfig(Context const&):
#      a) +0x376fe0: 540007a0 (b.eq +0xf4)      -> 54000769 (b.ls +0xec)
#         Allows <= 72 Hz media votes (e.g. 30/60 fps video -> 60 Hz) in floating
#         Home Space Mode (HSM) windows while still ignoring transient 90 Hz
#         2D scroll/animation bumps in HSM (FSM, explicit preferredDisplayModeId,
#         and OpenXR still freely select 90 Hz).
#      b) +0x3770cc: 7100f45f (cmp w2, #0x3d)   -> 7100f05f (cmp w2, #0x3c)
#         Lowers the 2D/media vote floor from 61 Hz to 60 Hz so 30/60 fps media
#         votes switch the display to 60 Hz (while idle NoVote=0 stays at 72 Hz).
# ---------------------------------------------------------------------------
SF_SRC="/system/bin/surfaceflinger"
SF_DST="$MODPATH/system/bin/surfaceflinger"

[ -f "$SF_SRC" ] || abort "! Missing $SF_SRC"
cp -f "$SF_SRC" "$SF_DST" || abort "! Failed to copy $SF_SRC"

# Fast path: known axrpuck offsets (0x376fc0 = 3633088, 0x3770cc = 3633356)
OFF1=3633088
OFF2=3633356

H1_STOCK="68164139620a41392808003568424039e807003468b24439a80700355f200171a0070054"
H1_V1="68164139620a41394100001468424039e807003468b24439a80700355f200171a0070054"
H1_V2="68164139620a41392808003568424039e807003468b24439a80700355f20017169070054"

H2_STOCK="5ff4007163000054"
H2_V2="5ff0007163000054"

H1="$(read_hex "$SF_DST" "$OFF1" 36)"
H2="$(read_hex "$SF_DST" "$OFF2" 8)"

if [ "$H1" != "$H1_STOCK" ] && [ "$H1" != "$H1_V1" ] && [ "$H1" != "$H1_V2" ]; then
    ui_print "- Known offset shifted; scanning surfaceflinger for chooseRateAdjustmentConfig signature..."
    HEX_DUMP="$TMPDIR/sf.hex"
    xxd -p -c 32 "$SF_DST" > "$HEX_DUMP"
    FOUND="$(awk '
    {
        prev = buf
        buf = prev $0
        idx1 = index(buf, "68424039e807003468b24439a80700355f200171")
        if (idx1 > 0 && off1 == "") {
            off1 = ((NR - 2) * 32) + int((idx1 - 1) / 2) - 12
        }
        idx2 = index(buf, "5ff4007163000054e10313aa")
        if (idx2 == 0) idx2 = index(buf, "5ff0007163000054e10313aa")
        if (idx2 > 0 && off2 == "") {
            off2 = ((NR - 2) * 32) + int((idx2 - 1) / 2)
        }
        buf = $0
    }
    END {
        if (off1 != "" && off2 != "") printf "%d %d\n", off1, off2
    }' "$HEX_DUMP")"
    rm -f "$HEX_DUMP"
    [ -n "$FOUND" ] || abort "! Could not locate chooseRateAdjustmentConfig signature in surfaceflinger"
    OFF1="${FOUND% *}"
    OFF2="${FOUND#* }"
    H1="$(read_hex "$SF_DST" "$OFF1" 36)"
    H2="$(read_hex "$SF_DST" "$OFF2" 8)"
fi

DELTA=$((OFF2 - (OFF1 + 32)))
if [ "$DELTA" -ne 236 ]; then
    abort "! Unexpected branch displacement ($DELTA != 236) between $((OFF1 + 32)) and $OFF2"
fi

if [ "$H1" = "$H1_V2" ] && [ "$H2" = "$H2_V2" ]; then
    ui_print "- surfaceflinger already contains v2 60Hz media matching patch"
elif { [ "$H1" = "$H1_STOCK" ] || [ "$H1" = "$H1_V1" ]; } && { [ "$H2" = "$H2_STOCK" ] || [ "$H2" = "$H2_V2" ]; }; then
    ui_print "- Patching surfaceflinger at offsets $((OFF1 + 32)) and $OFF2..."
    if [ "$H1" = "$H1_V1" ]; then
        printf '\x28\x08\x00\x35' | dd of="$SF_DST" bs=1 seek="$((OFF1 + 8))" conv=notrunc 2>/dev/null
    fi
    printf '\x69\x07\x00\x54' | dd of="$SF_DST" bs=1 seek="$((OFF1 + 32))" conv=notrunc 2>/dev/null
    printf '\x5f\xf0\x00\x71' | dd of="$SF_DST" bs=1 seek="$OFF2" conv=notrunc 2>/dev/null
else
    abort "! Unexpected surfaceflinger bytes at $OFF1 ($H1) or $OFF2 ($H2)"
fi

V1="$(read_hex "$SF_DST" "$OFF1" 36)"
V2="$(read_hex "$SF_DST" "$OFF2" 8)"
if [ "$V1" != "$H1_V2" ] || [ "$V2" != "$H2_V2" ]; then
    abort "! surfaceflinger post-patch verification failed ($V1 / $V2)"
fi
ui_print "- Verified patched surfaceflinger instructions cleanly"

# ---------------------------------------------------------------------------
# 3. Patch /system/lib64/libsurfaceflinger.so -> $MODPATH/system/lib64/libsurfaceflinger.so
#    In android::SurfaceFlinger::setDesiredDisplayModeSpecsInternal:
#      +0x32d18c: 52a8520f (mov w15, #0x42900000 = 72.0f)
#              -> 52a84c0f (mov w15, #0x42600000 = 56.0f)
#    Stock libsurfaceflinger.so hardcodes a 72.0f minimum refresh-rate clamp
#    when mCpmEnabled is true, clamping DisplayModeDirector's [0.0, inf] range
#    to [72.0, inf] and excluding 60.00 Hz from RefreshRateSelector scoring.
#    Lowering this floor to 56.0f allows RefreshRateSelector to score 60.00 Hz
#    1:1 for 30/60 fps media votes instead of falling back to 90.00 Hz (3:2).
# ---------------------------------------------------------------------------
LIB_SRC="/system/lib64/libsurfaceflinger.so"
LIB_DST="$MODPATH/system/lib64/libsurfaceflinger.so"

[ -f "$LIB_SRC" ] || abort "! Missing $LIB_SRC"
cp -f "$LIB_SRC" "$LIB_DST" || abort "! Failed to copy $LIB_SRC"

# Fast path: known axrpuck offset (0x32d188 = 3330440)
LIB_OFF=3330440
LIB_STOCK="010400340f52a852e401271e0f658d52"
LIB_V2="010400340f4ca852e401271e0f658d52"

LH="$(read_hex "$LIB_DST" "$LIB_OFF" 16)"
if [ "$LH" != "$LIB_STOCK" ] && [ "$LH" != "$LIB_V2" ]; then
    ui_print "- Known offset shifted; scanning libsurfaceflinger.so for 72.0f clamp signature..."
    HEX_DUMP="$TMPDIR/libsf.hex"
    xxd -p -c 32 "$LIB_DST" > "$HEX_DUMP"
    LIB_OFF="$(awk '
    {
        prev = buf
        buf = prev $0
        idx = index(buf, "010400340f52a852e401271e0f658d52")
        if (idx == 0) idx = index(buf, "010400340f4ca852e401271e0f658d52")
        if (idx > 0 && off == "") {
            off = ((NR - 2) * 32) + int((idx - 1) / 2)
        }
        buf = $0
    }
    END {
        if (off != "") printf "%d\n", off
    }' "$HEX_DUMP")"
    rm -f "$HEX_DUMP"
    [ -n "$LIB_OFF" ] || abort "! Could not locate 72.0f clamp signature in libsurfaceflinger.so"
    LH="$(read_hex "$LIB_DST" "$LIB_OFF" 16)"
fi

if [ "$LH" = "$LIB_V2" ]; then
    ui_print "- libsurfaceflinger.so already contains 56.0f floor patch"
elif [ "$LH" = "$LIB_STOCK" ]; then
    ui_print "- Patching libsurfaceflinger.so at offset $((LIB_OFF + 4))..."
    printf '\x0f\x4c\xa8\x52' | dd of="$LIB_DST" bs=1 seek="$((LIB_OFF + 4))" conv=notrunc 2>/dev/null
else
    abort "! Unexpected libsurfaceflinger.so bytes at $LIB_OFF ($LH)"
fi

LV="$(read_hex "$LIB_DST" "$LIB_OFF" 16)"
if [ "$LV" != "$LIB_V2" ]; then
    abort "! libsurfaceflinger.so post-patch verification failed ($LV)"
fi
ui_print "- Verified patched libsurfaceflinger.so instruction cleanly"

# ---------------------------------------------------------------------------
# 4. Permissions, SELinux contexts, and KSU PATH symlink for xr-hz
# ---------------------------------------------------------------------------
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$DST_POLICY" 0 0 0644 u:object_r:system_file:s0
set_perm "$MODPATH/system/product/etc/xr/runtime_policy_user_config.json" 0 0 0644 u:object_r:system_file:s0
set_perm "$SF_DST" 0 2000 0755 u:object_r:surfaceflinger_exec:s0
set_perm "$LIB_DST" 0 0 0644 u:object_r:system_lib_file:s0
set_perm "$MODPATH/system/bin/xr-hz" 0 2000 0755 u:object_r:system_file:s0
set_perm "$MODPATH/system/bin/xr-dpin-watch" 0 2000 0755 u:object_r:system_file:s0
set_perm "$MODPATH/service.sh" 0 0 0755 u:object_r:system_file:s0

if [ -d /data/adb/ksu/bin ]; then
    ln -sf /data/adb/modules/xreal_60_90_unlock/system/bin/xr-hz /data/adb/ksu/bin/xr-hz
    ln -sf /data/adb/modules/xreal_60_90_unlock/system/bin/xr-dpin-watch /data/adb/ksu/bin/xr-dpin-watch
fi

ui_print "- Installed 60_90_unlock! Reboot to activate."
