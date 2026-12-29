#!/bin/sh
# Clean stop + original color restore + unmount luce's own runtime bind-mounts
set -eu

BASE="${LUCE_BASE:-/rw_data/luce}"
RUN="/run/luce"
ASOUND_CONF="/etc/asound.conf"
PORT="${LUCE_PORT:-8790}"

# 1. Request clean restore of user's original OEM ambient color before stopping
#    Uses luced --send-off directly (zero curl/wget dependency on real car!).
if [ -f "$RUN/luced.pid" ] && kill -0 "$(cat "$RUN/luced.pid")" 2>/dev/null; then
    if [ -x "$BASE/luced" ]; then
        "$BASE/luced" --port "$PORT" --send-off >/dev/null 2>&1 || true
    elif command -v wget >/dev/null 2>&1; then
        wget -qO- "http://127.0.0.1:$PORT/mode?set=off" >/dev/null 2>&1 || true
    elif command -v curl >/dev/null 2>&1; then
        curl -s "http://127.0.0.1:$PORT/mode?set=off" >/dev/null 2>&1 || true
    fi
    sleep 1
    kill -TERM "$(cat "$RUN/luced.pid")" 2>/dev/null || true
    sleep 1
    kill -KILL "$(cat "$RUN/luced.pid")" 2>/dev/null || true
    rm -f "$RUN/luced.pid"
fi

# 2. Unmount ONLY the top layer that contains luce's markers (preserves underlying ioniqApp mounts!)
for home in /app/share/AppHomeScreen/qml_eco3.0 /app/share/AppHomeScreen/qml_new2.0 /app/share/AppHomeScreen/qml_genesis; do
    [ -d "$home" ] || continue
    HOME_MENU_QML="$home/component/QMenuPageNoDrag.qml"
    HOME_MAIN_QML="$home/HomeScreen/QHMI_HomeScreenMain_Advanced.qml"
    if [ -f "$BASE/ui/HomeTiles.sh" ]; then
        sh "$BASE/ui/HomeTiles.sh" stop "$home" || echo "luce: Home tile cleanup failed" >&2
    fi
    if grep -q "LUCE_HOME_LOADER_START" "$HOME_MAIN_QML" 2>/dev/null; then
        umount "$HOME_MAIN_QML" 2>/dev/null || umount -l "$HOME_MAIN_QML" 2>/dev/null || true
    fi
    if grep -q "LUCE_HOME_TILE_START" "$HOME_MENU_QML" 2>/dev/null; then
        umount "$HOME_MENU_QML" 2>/dev/null || umount -l "$HOME_MENU_QML" 2>/dev/null || true
    fi
done
for setup_qml in /app/share/AppSetup/qml_eco3.0/main.qml /app/share/AppSetup/qml_new2.0/main.qml /app/share/AppSetup/qml_genesis/main.qml; do
    if grep -q "GEN5W_AMBIENT_SYNC_BRIDGE_START" "$setup_qml" 2>/dev/null; then
        umount "$setup_qml" 2>/dev/null || umount -l "$setup_qml" 2>/dev/null || true
    fi
done
if grep -q "LUCE_ALSA_TAP" "$ASOUND_CONF" 2>/dev/null; then
    umount "$ASOUND_CONF" 2>/dev/null || umount -l "$ASOUND_CONF" 2>/dev/null || true
fi

rm -f /dev/shm/ambient_pcm_ring
rm -rf "$RUN"
echo "luce stopped cleanly."
