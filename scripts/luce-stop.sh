#!/bin/sh
# Clean stop + original color restore + unmount all runtime bind-mounts
set -eu

RUN="/run/luce"
MAIN_QML="/app/share/AppSetup/qml_eco3.0/main.qml"
HOME_MENU_QML="/app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml"
HOME_MAIN_QML="/app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml"
ASOUND_CONF="/etc/asound.conf"
PORT="${LUCE_PORT:-8790}"

# 1. Request clean restore of user's original ambient color before stopping
if [ -f "$RUN/luced.pid" ] && kill -0 "$(cat "$RUN/luced.pid")" 2>/dev/null; then
    if command -v wget >/dev/null 2>&1; then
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

# 2. Unmount runtime bind-mounts created by luce (only if backed by /run/luce)
for target in "$HOME_MAIN_QML" "$HOME_MENU_QML" "$MAIN_QML" "$ASOUND_CONF"; do
    if grep -q " $target " /proc/mounts 2>/dev/null; then
        umount "$target" 2>/dev/null || umount -l "$target" 2>/dev/null || true
    fi
done

rm -f /dev/shm/ambient_pcm_ring
rm -rf "$RUN"
echo "luce stopped cleanly."
