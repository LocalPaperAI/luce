#!/bin/sh
# Install luce (daemon + ALSA tap + AppSetup bridge + native HomeScreen UI) into /rw_data/luce.
# Zero rootfs edits by default! Pass --enable-systemd to enable boot service.
set -eu

SRC="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
DST="/rw_data/luce"
ENABLE_SYSTEMD=0

for arg in "$@"; do
    case "$arg" in
        --enable-systemd) ENABLE_SYSTEMD=1 ;;
        *) echo "Unknown arg: $arg" >&2; exit 1 ;;
    esac
done

mkdir -p "$DST/ui"
cp "$SRC/dist/luced" "$DST/luced"
cp "$SRC/dist/libasound_module_pcm_tap.so" "$DST/libasound_module_pcm_tap.so"
cp "$SRC/qml/luce_bridge.snippet.qml" "$DST/luce_bridge.snippet.qml"
cp "$SRC/scripts/patch_home_qml.sh" "$DST/patch_home_qml.sh"
cp "$SRC/scripts/luce-start.sh" "$DST/luce-start.sh"
cp "$SRC/scripts/luce-stop.sh" "$DST/luce-stop.sh"
for asset in HomeTiles.sh HomeTiles.awk HomeLayout.js HomeLuce.js HomeTilePage.qml HomeTiles.qml; do
    cp "$SRC/ui/$asset" "$DST/ui/$asset"
    chmod 0644 "$DST/ui/$asset"
done
cp "$SRC/ui/LuceApp.qml" "$DST/ui/LuceApp.qml"
cp "$SRC/ui/icon_luce.png" "$DST/ui/icon_luce.png"
cp "$SRC/ui/cabin_bg.png" "$DST/ui/cabin_bg.png"
cp "$SRC/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_upper.png"
cp "$SRC/ui/cabin_mask_lower.png" "$DST/ui/cabin_mask_lower.png"

chmod 0755 "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
           "$DST/patch_home_qml.sh" "$DST/luce-start.sh" "$DST/luce-stop.sh"
chmod 0644 "$DST/luce_bridge.snippet.qml" "$DST/ui/LuceApp.qml" "$DST/ui/icon_luce.png" \
           "$DST/ui/cabin_bg.png" "$DST/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_lower.png"

if command -v chsmack >/dev/null 2>&1; then
    chsmack -a "_" "$DST" "$DST/ui" \
                   "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
                   "$DST/luce_bridge.snippet.qml" "$DST/patch_home_qml.sh" \
                   "$DST/luce-start.sh" "$DST/luce-stop.sh" \
                   "$DST/ui"/Home* "$DST/ui/LuceApp.qml" "$DST/ui/icon_luce.png" \
                   "$DST/ui/cabin_bg.png" "$DST/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_lower.png" 2>/dev/null || true
fi

if [ "$ENABLE_SYSTEMD" -eq 1 ]; then
    mount -o remount,rw / 2>/dev/null || true
    cp "$SRC/systemd/luce.service" /etc/systemd/system/luce.service
    ln -sf /etc/systemd/system/luce.service \
           /etc/systemd/system/multi-user.target.wants/luce.service
    sync
    mount -o remount,ro / 2>/dev/null || true
    echo "Installed systemd service (starts before AppManager on next boot)."
fi

echo "Installed luce to $DST."
echo "Start manually now with: $DST/luce-start.sh"
echo "(If AppSetup/AppHomeScreen are already running, restart them once or reboot to load the bind-mounted QML.)"
