#!/bin/sh
# LUCE_USB_PAYLOAD — Fail-closed offline USB installer / uninstaller for luce on Gen5W_L.
# Chains any preserved payload.prev.sh (e.g. addioCable / ioniqApp) automatically.
set -u

USB_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
LOG="$USB_DIR/LUCE-INSTALL.log"
DST="/rw_data/luce"

log() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'luce')" "$*" >> "$LOG"
}

run_prev_payload() {
    if [ -f "$USB_DIR/payload.prev.sh" ]; then
        log "Chaining preserved payload.prev.sh..."
        /bin/sh "$USB_DIR/payload.prev.sh" >> "$LOG" 2>&1 || true
    fi
}

# 1. Rollback / Uninstall marker
if [ -f "$USB_DIR/uninstall-luce" ]; then
    log "=== luce USB UNINSTALL ==="
    if [ -x "$DST/luce-stop.sh" ]; then
        "$DST/luce-stop.sh" >> "$LOG" 2>&1 || true
    fi
    if [ -e /etc/systemd/system/luce.service ] || [ -L /etc/systemd/system/multi-user.target.wants/luce.service ]; then
        mount -o remount,rw / 2>/dev/null || true
        rm -f /etc/systemd/system/multi-user.target.wants/luce.service /etc/systemd/system/luce.service
        systemctl daemon-reload 2>/dev/null || true
        sync
        mount -o remount,ro / 2>/dev/null || true
    fi
    rm -rf "$DST"
    kill -TERM $(pidof AppSetup) $(pidof AppHomeScreen) 2>/dev/null || true
    mv "$USB_DIR/uninstall-luce" "$USB_DIR/uninstall-luce.done" 2>/dev/null || true
    sync
    log "Uninstall complete."
    run_prev_payload
    exit 0
fi

# 2. Install marker (with or without systemd autostart)
ENABLE_SYSTEMD=1
MARKER=""
if [ -f "$USB_DIR/deploy-luce" ]; then
    MARKER="$USB_DIR/deploy-luce"
    ENABLE_SYSTEMD=1
elif [ -f "$USB_DIR/deploy-luce-nosystemd" ]; then
    MARKER="$USB_DIR/deploy-luce-nosystemd"
    ENABLE_SYSTEMD=0
else
    run_prev_payload
    exit 0
fi

log "=== luce USB INSTALL (systemd=$ENABLE_SYSTEMD) ==="

# Fail-closed preflight checks
ARCH="$(uname -m 2>/dev/null || echo unknown)"
if [ "$ARCH" != "x86_64" ]; then
    log "FAIL: unsupported arch '$ARCH' (need x86_64 Gen5W_L)"
    exit 1
fi
if [ ! -d /rw_data ] || [ ! -w /rw_data ]; then
    log "FAIL: /rw_data is not writable"
    exit 1
fi
if [ ! -f /app/share/AppSetup/qml_eco3.0/main.qml ] || [ ! -f /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml ]; then
    log "FAIL: expected Gen5W_L eco3.0 QML files not found"
    exit 1
fi
if [ ! -f "$USB_DIR/luce/SHA256SUMS" ]; then
    log "FAIL: $USB_DIR/luce/SHA256SUMS missing"
    exit 1
fi

# Verify checksums before touching anything on the head unit
if ! (cd "$USB_DIR/luce" && sha256sum -c SHA256SUMS >> "$LOG" 2>&1); then
    log "FAIL: SHA256SUMS verification failed — aborting with zero changes"
    exit 1
fi

# Stop any running instance (preserving existing /rw_data/luce/settings.conf)
if [ -x "$DST/luce-stop.sh" ]; then
    "$DST/luce-stop.sh" >> "$LOG" 2>&1 || true
fi

mkdir -p "$DST/ui"
cp "$USB_DIR/luce/luced"                       "$DST/luced"
cp "$USB_DIR/luce/libasound_module_pcm_tap.so" "$DST/libasound_module_pcm_tap.so"
cp "$USB_DIR/luce/luce_bridge.snippet.qml"     "$DST/luce_bridge.snippet.qml"
cp "$USB_DIR/luce/patch_home_qml.sh"           "$DST/patch_home_qml.sh"
cp "$USB_DIR/luce/luce-start.sh"               "$DST/luce-start.sh"
cp "$USB_DIR/luce/luce-stop.sh"                "$DST/luce-stop.sh"
cp "$USB_DIR/luce/ui/LuceApp.qml"              "$DST/ui/LuceApp.qml"
cp "$USB_DIR/luce/ui/icon_luce.png"            "$DST/ui/icon_luce.png"
cp "$USB_DIR/luce/ui/cabin_bg.png"             "$DST/ui/cabin_bg.png"
cp "$USB_DIR/luce/ui/cabin_mask_upper.png"     "$DST/ui/cabin_mask_upper.png"
cp "$USB_DIR/luce/ui/cabin_mask_lower.png"     "$DST/ui/cabin_mask_lower.png"

chmod 0755 "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
           "$DST/patch_home_qml.sh" "$DST/luce-start.sh" "$DST/luce-stop.sh"
chmod 0644 "$DST/luce_bridge.snippet.qml" "$DST/ui/LuceApp.qml" "$DST/ui/icon_luce.png" \
           "$DST/ui/cabin_bg.png" "$DST/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_lower.png"

if command -v chsmack >/dev/null 2>&1; then
    chsmack -a "_" "$DST" "$DST/ui" \
                   "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
                   "$DST/luce_bridge.snippet.qml" "$DST/patch_home_qml.sh" \
                   "$DST/luce-start.sh" "$DST/luce-stop.sh" \
                   "$DST/ui/LuceApp.qml" "$DST/ui/icon_luce.png" \
                   "$DST/ui/cabin_bg.png" "$DST/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_lower.png" 2>/dev/null || true
fi

if [ "$ENABLE_SYSTEMD" -eq 1 ]; then
    mount -o remount,rw / 2>/dev/null || true
    cp "$USB_DIR/luce/systemd/luce.service" /etc/systemd/system/luce.service
    ln -sf /etc/systemd/system/luce.service /etc/systemd/system/multi-user.target.wants/luce.service
    systemctl daemon-reload 2>/dev/null || true
    sync
    mount -o remount,ro / 2>/dev/null || true
    log "Installed and enabled luce.service."
fi

"$DST/luce-start.sh" >> "$LOG" 2>&1 || true
kill -TERM $(pidof AppSetup) $(pidof AppHomeScreen) 2>/dev/null || true
mv "$MARKER" "${MARKER}.done" 2>/dev/null || true
sync
log "Install succeeded!"
run_prev_payload
exit 0
