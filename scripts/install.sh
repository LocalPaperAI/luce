#!/bin/sh
# Install luce into /rw_data/luce (zero rootfs edits by default!)
# Pass --enable-systemd to also install & enable systemd unit (starts before AppManager on boot).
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

mkdir -p "$DST"
cp "$SRC/dist/luced" "$DST/luced"
cp "$SRC/dist/libasound_module_pcm_tap.so" "$DST/libasound_module_pcm_tap.so"
cp "$SRC/qml/luce_bridge.snippet.qml" "$DST/luce_bridge.snippet.qml"
cp "$SRC/scripts/luce-start.sh" "$DST/luce-start.sh"
cp "$SRC/scripts/luce-stop.sh" "$DST/luce-stop.sh"
chmod 0755 "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
           "$DST/luce-start.sh" "$DST/luce-stop.sh"
chmod 0644 "$DST/luce_bridge.snippet.qml"

if command -v chsmack >/dev/null 2>&1; then
    chsmack -a "_" "$DST" "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
                   "$DST/luce_bridge.snippet.qml" "$DST/luce-start.sh" \
                   "$DST/luce-stop.sh" 2>/dev/null || true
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
echo "(If AppSetup is already running, restart AppSetup once or reboot so it loads the bind-mounted QML bridge.)"
