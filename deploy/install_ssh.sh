#!/usr/bin/env bash
# install_ssh.sh - 1-command SSH install, live update (~3s, no reboot), or uninstall for luce.
#
# Usage:
#   ./deploy/install_ssh.sh [options] <user>@<unit-ip>
#
# Options:
#   --port <N>        SSH port (default: 2222, or $SSH_PORT)
#   --no-systemd      Install to /rw_data/luce only (zero rootfs edits; manual start)
#   --no-build        Reuse existing build/release/luce without rebuilding
#   --uninstall       Clean rollback: restore colors, unmount overlays, remove /rw_data/luce
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="install"
ENABLE_SYSTEMD=1
NO_BUILD=0
PORT="${SSH_PORT:-2222}"

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall)  MODE="uninstall"; shift ;;
        --no-systemd) ENABLE_SYSTEMD=0; shift ;;
        --no-build)   NO_BUILD=1; shift ;;
        --port)       PORT="${2:?missing port}"; shift 2 ;;
        -h|--help)    sed -n '2,12p' "$0"; exit 0 ;;
        *)            break ;;
    esac
done

TARGET="${1:-${IONIQ6_TARGET:-}}"
if [ -z "$TARGET" ]; then
    echo "Usage: $0 [--port 2222] [--no-systemd] [--no-build] [--uninstall] <user>@<unit-ip>" >&2
    exit 1
fi

SSH_OPTS=(-p "$PORT" -o ConnectTimeout=10)

if [ "$MODE" = "uninstall" ]; then
    echo "[luce] Uninstalling from $TARGET (port $PORT)..."
    ssh "${SSH_OPTS[@]}" "$TARGET" 'sh -s' <<'EOF'
set -u
if [ -x /rw_data/luce/luce-stop.sh ]; then
    /rw_data/luce/luce-stop.sh || true
fi
if [ -e /etc/systemd/system/luce.service ] || [ -L /etc/systemd/system/multi-user.target.wants/luce.service ]; then
    mount -o remount,rw / 2>/dev/null || true
    rm -f /etc/systemd/system/multi-user.target.wants/luce.service /etc/systemd/system/luce.service
    systemctl daemon-reload 2>/dev/null || true
    sync
    mount -o remount,ro / 2>/dev/null || true
fi
rm -rf /rw_data/luce
kill -TERM $(pidof AppSetup) $(pidof AppHomeScreen) 2>/dev/null || true
sync
echo "[luce] Uninstalled cleanly. Stock state restored."
EOF
    exit 0
fi

if [ "$NO_BUILD" -eq 0 ] || [ ! -f "$ROOT/build/release/luce/SHA256SUMS" ]; then
    NO_BUILD="$NO_BUILD" "$ROOT/scripts/make-release.sh"
fi

echo "[luce] Running preflight check on $TARGET:$PORT..."
ssh "${SSH_OPTS[@]}" "$TARGET" 'sh -s' <<'EOF'
set -eu
arch="$(uname -m)"
[ "$arch" = "x86_64" ] || { echo "FAIL: unsupported arch $arch (need x86_64)" >&2; exit 1; }
[ -d /rw_data ] && [ -w /rw_data ] || { echo "FAIL: /rw_data is not writable" >&2; exit 1; }
has_setup=0
for f in /app/share/AppSetup/qml_eco3.0/main.qml /app/share/AppSetup/qml_new2.0/main.qml /app/share/AppSetup/qml_genesis/main.qml; do
    [ -f "$f" ] && has_setup=1
done
has_home=0
for f in /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml /app/share/AppHomeScreen/qml_new2.0/component/QMenuPageNoDrag.qml /app/share/AppHomeScreen/qml_genesis/component/QMenuPageNoDrag.qml; do
    [ -f "$f" ] && has_home=1
done
[ "$has_setup" = 1 ] || { echo "FAIL: AppSetup QML not found" >&2; exit 1; }
[ "$has_home" = 1 ] || { echo "FAIL: AppHomeScreen QML not found" >&2; exit 1; }
echo "Preflight OK (x86_64 Gen5W_L, /rw_data writable)."
EOF

echo "[luce] Uploading verified release bundle..."
tar -C "$ROOT/build/release/luce" -cf - . | ssh "${SSH_OPTS[@]}" "$TARGET" "sh -s $ENABLE_SYSTEMD" <<'EOF'
set -eu
ENABLE_SYSTEMD="$1"
STAGE="/tmp/luce-stage"
DST="/rw_data/luce"

rm -rf "$STAGE"
mkdir -p "$STAGE"
tar -C "$STAGE" -xf -

echo "[luce] Verifying SHA256SUMS on unit..."
(cd "$STAGE" && sha256sum -c SHA256SUMS)

# Stop previous luce cleanly (preserving any existing /rw_data/luce/settings.conf)
if [ -x "$DST/luce-stop.sh" ]; then
    "$DST/luce-stop.sh" || true
fi

mkdir -p "$DST/ui"
cp "$STAGE/luced"                       "$DST/luced"
cp "$STAGE/libasound_module_pcm_tap.so" "$DST/libasound_module_pcm_tap.so"
cp "$STAGE/luce_bridge.snippet.qml"     "$DST/luce_bridge.snippet.qml"
cp "$STAGE/patch_home_qml.sh"           "$DST/patch_home_qml.sh"
cp "$STAGE/luce-start.sh"               "$DST/luce-start.sh"
cp "$STAGE/luce-stop.sh"                "$DST/luce-stop.sh"
for asset in HomeTiles.sh HomeTiles.awk HomeLayout.js HomeLuce.js HomeTilePage.qml HomeTiles.qml; do
    cp "$STAGE/ui/$asset" "$DST/ui/$asset"
    chmod 0644 "$DST/ui/$asset"
done
cp "$STAGE/ui/LuceApp.qml"              "$DST/ui/LuceApp.qml"
cp "$STAGE/ui"/icon_luce*.png "$DST/ui/"
cp "$STAGE/ui/cabin_bg.png"             "$DST/ui/cabin_bg.png"
cp "$STAGE/ui/cabin_mask_upper.png"     "$DST/ui/cabin_mask_upper.png"
cp "$STAGE/ui/cabin_mask_lower.png"     "$DST/ui/cabin_mask_lower.png"

chmod 0755 "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
           "$DST/patch_home_qml.sh" "$DST/luce-start.sh" "$DST/luce-stop.sh"
chmod 0644 "$DST/luce_bridge.snippet.qml" "$DST/ui/LuceApp.qml" "$DST/ui"/icon_luce*.png \
           "$DST/ui/cabin_bg.png" "$DST/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_lower.png"

if command -v chsmack >/dev/null 2>&1; then
    chsmack -a "_" "$DST" "$DST/ui" \
                   "$DST/luced" "$DST/libasound_module_pcm_tap.so" \
                   "$DST/luce_bridge.snippet.qml" "$DST/patch_home_qml.sh" \
                   "$DST/luce-start.sh" "$DST/luce-stop.sh" \
                   "$DST/ui"/Home* "$DST/ui/LuceApp.qml" "$DST/ui"/icon_luce*.png \
                   "$DST/ui/cabin_bg.png" "$DST/ui/cabin_mask_upper.png" "$DST/ui/cabin_mask_lower.png" 2>/dev/null || true
fi

if [ "$ENABLE_SYSTEMD" = "1" ]; then
    mount -o remount,rw / 2>/dev/null || true
    cp "$STAGE/systemd/luce.service" /etc/systemd/system/luce.service
    ln -sf /etc/systemd/system/luce.service /etc/systemd/system/multi-user.target.wants/luce.service
    systemctl daemon-reload 2>/dev/null || true
    sync
    mount -o remount,ro / 2>/dev/null || true
    echo "[luce] Enabled luce.service (auto-starts at boot)."
fi

rm -rf "$STAGE"
"$DST/luce-start.sh"
kill -TERM $(pidof AppSetup) $(pidof AppHomeScreen) 2>/dev/null || true
sync
echo "[luce] Install complete! Tap the 'luce' icon on the last Home Screen page."
EOF
