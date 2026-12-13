#!/system/bin/sh
# Runs synchronously during `on post-fs-data` (~4.0s), before init execs
# `/system/bin/surfaceflinger` (~4.8s).
#
# Important: `/data` is mounted `nosuid`, so bind-mounting an executable
# directly from `/data/adb/modules/...` onto `/system/bin/surfaceflinger`
# inherits `MNT_NOSUID` and triggers an SELinux `process2 { nosuid_transition }`
# denial when `init` transitions to `u:r:surfaceflinger:s0`.
# Staging into a `suid,exec` tmpfs (and remounting `ro,suid,exec`) matches
# `/system`'s mount flags and transitions cleanly under SELinux Enforcing.

MODDIR="${0%/*}"
LOG="$MODDIR/mount.log"
STAGE="/dev/.xr_60_90_unlock"

[ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && exit 0

{
    echo "=== xreal_60_90_unlock post-fs-data ($(date)) ==="

    # Ensure xr-hz and xr-dpin-watch CLIs are available on /data/adb/ksu/bin PATH
    if [ -d /data/adb/ksu/bin ] && [ -x "$MODDIR/system/bin/xr-hz" ]; then
        ln -sf "$MODDIR/system/bin/xr-hz" /data/adb/ksu/bin/xr-hz
        ln -sf "$MODDIR/system/bin/xr-dpin-watch" /data/adb/ksu/bin/xr-dpin-watch
    fi

    mkdir -p "$STAGE"
    umount "$STAGE" 2>/dev/null || true
    mount -t tmpfs -o size=24M,mode=0755,suid,exec tmpfs "$STAGE"

    # 1. Policy config unlock (enables refreshRateAdjustment so 60/72/90 Hz are exposed
    #    to DisplayManager, OpenXR xrEnumerateDisplayRefreshRatesFB, and DynamicPolicyManager)
    POLICY_OVERLAY="$MODDIR/files/runtime_policy_config.json"
    POLICY_STAGE="$STAGE/runtime_policy_config.json"
    POLICY_TARGET="/product/etc/xr/runtime_policy_config.json"
    if [ -f /product/etc/xr/runtime_policy_user_config.json ]; then
        echo "Metamodule overlay detected for runtime_policy_user_config.json; skipping policy bind mount"
    elif [ -f "$POLICY_OVERLAY" ] && [ -f "$POLICY_TARGET" ]; then
        cp -f "$POLICY_OVERLAY" "$POLICY_STAGE"
        chown 0:0 "$POLICY_STAGE"
        chmod 0644 "$POLICY_STAGE"
        chcon u:object_r:system_file:s0 "$POLICY_STAGE"
        mount --bind "$POLICY_STAGE" "$POLICY_TARGET"
        echo "Bind-mounted $POLICY_STAGE -> $POLICY_TARGET (rc=$?)"
    fi

    # 2. Patched libsurfaceflinger.so (lowers CPM RefreshRateSelector floor from 72.0f to 56.0f
    #    so 60.00 Hz is scored 1:1 for 30/60 fps media votes instead of clamped to >= 72.0f)
    LIB_OVERLAY="$MODDIR/system/lib64/libsurfaceflinger.so"
    LIB_STAGE="$STAGE/libsurfaceflinger.so"
    LIB_TARGET="/system/lib64/libsurfaceflinger.so"
    if [ -f "$LIB_OVERLAY" ] && [ -f "$LIB_TARGET" ]; then
        SRC_ID="$(stat -c '%d:%i' "$LIB_OVERLAY" 2>/dev/null || echo src)"
        DST_ID="$(stat -c '%d:%i' "$LIB_TARGET" 2>/dev/null || echo dst)"
        if [ "$SRC_ID" != "$DST_ID" ]; then
            cp -f "$LIB_OVERLAY" "$LIB_STAGE"
            chown 0:0 "$LIB_STAGE"
            chmod 0644 "$LIB_STAGE"
            chcon u:object_r:system_lib_file:s0 "$LIB_STAGE"
            mount --bind "$LIB_STAGE" "$LIB_TARGET"
            echo "Bind-mounted $LIB_STAGE -> $LIB_TARGET (rc=$?)"
        else
            echo "Metamodule overlay already active on $LIB_TARGET"
        fi
    fi

    # 3. Patched surfaceflinger (enables automatic 60 Hz media & FSM/explicit app vote matching)
    SF_OVERLAY="$MODDIR/system/bin/surfaceflinger"
    SF_STAGE="$STAGE/surfaceflinger"
    SF_TARGET="/system/bin/surfaceflinger"
    if [ -f "$SF_OVERLAY" ] && [ -f "$SF_TARGET" ]; then
        SRC_ID="$(stat -c '%d:%i' "$SF_OVERLAY" 2>/dev/null || echo src)"
        DST_ID="$(stat -c '%d:%i' "$SF_TARGET" 2>/dev/null || echo dst)"
        if [ "$SRC_ID" != "$DST_ID" ]; then
            cp -f "$SF_OVERLAY" "$SF_STAGE"
            chown 0:2000 "$SF_STAGE"
            chmod 0755 "$SF_STAGE"
            chcon u:object_r:surfaceflinger_exec:s0 "$SF_STAGE"
            mount --bind "$SF_STAGE" "$SF_TARGET"
            echo "Bind-mounted $SF_STAGE -> $SF_TARGET (rc=$?)"
        else
            echo "Metamodule overlay already active on $SF_TARGET"
        fi
    fi

    mount -o remount,ro,suid,exec "$STAGE" 2>/dev/null || true
} >"$LOG" 2>&1
