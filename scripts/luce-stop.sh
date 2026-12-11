#!/bin/sh
# Clean stop + original color restore + unmount all runtime bind-mounts
set -eu

RUN="/run/luce"
MAIN_QML="/app/share/AppSetup/qml_eco3.0/main.qml"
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

# 2. Unmount runtime bind-mounts
if grep -q " $MAIN_QML " /proc/mounts 2>/dev/null; then
    umount "$MAIN_QML" 2>/dev/null || umount -l "$MAIN_QML" 2>/dev/null || true
fi
if grep -q " $ASOUND_CONF " /proc/mounts 2>/dev/null; then
    umount "$ASOUND_CONF" 2>/dev/null || umount -l "$ASOUND_CONF" 2>/dev/null || true
fi

rm -f /dev/shm/ambient_pcm_ring
rm -rf "$RUN"
echo "luce stopped cleanly."
