#!/bin/sh
# Runtime start script for luce (zero rootfs edits!)
# Uses tmpfs bind-mounts under /run/luce for:
#   - /etc/asound.conf (ALSA extplug PCM tap)
#   - /app/share/AppSetup/qml_eco3.0/main.qml (AppSetup modelUsm bridge)
#   - /app/share/AppHomeScreen/qml_*/component/QMenuPageNoDrag.qml (luce Home tile)
#   - /app/share/AppHomeScreen/qml_*/HomeScreen/QHMI_HomeScreenMain_Advanced.qml (LuceApp overlay)
# Includes post-boot overlay self-heal so late boot services (e.g. ioniqApp) never hide luce's tile.
set -eu

BASE="${LUCE_BASE:-/rw_data/luce}"
RUN="/run/luce"
MAIN_QML="/app/share/AppSetup/qml_eco3.0/main.qml"
ASOUND_CONF="/etc/asound.conf"

TAP_SO="$BASE/libasound_module_pcm_tap.so"
SNIPPET="$BASE/luce_bridge.snippet.qml"
PATCH_HOME="$BASE/patch_home_qml.sh"
DAEMON="$BASE/luced"

MODE="${LUCE_MODE:-}"
PROFILE="${LUCE_PROFILE:-}"
BRIGHT_SYNC="${LUCE_BRIGHT_SYNC:-}"
PORT="${LUCE_PORT:-8790}"

smack_open() {
    if command -v chsmack >/dev/null 2>&1; then
        chsmack -a "_" "$1" 2>/dev/null || true
    fi
}

reload_proc() {
    app="$1"
    if command -v pkill >/dev/null 2>&1; then
        pkill -TERM -x "$app" 2>/dev/null || true
    elif command -v pidof >/dev/null 2>&1; then
        pids="$(pidof "$app" 2>/dev/null || true)"
        [ -n "$pids" ] && kill -TERM $pids 2>/dev/null || true
    else
        killall -TERM "$app" 2>/dev/null || true
    fi
}

ensure_setup_bridge() {
    if [ ! -f "$MAIN_QML" ] || [ ! -f "$SNIPPET" ]; then
        return 1
    fi
    if grep -q "GEN5W_AMBIENT_SYNC_BRIDGE_START" "$MAIN_QML" 2>/dev/null; then
        return 1
    fi
    last_brace="$(grep -n '^[[:space:]]*}[[:space:]]*$' "$MAIN_QML" | tail -n 1 | cut -d: -f1)"
    [ -n "$last_brace" ] || return 1
    lineno=0
    : > "$RUN/main.qml.tmp"
    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        if [ "$lineno" -eq "$last_brace" ]; then
            cat "$SNIPPET" >> "$RUN/main.qml.tmp"
        fi
        printf '%s\n' "$line" >> "$RUN/main.qml.tmp"
    done < "$MAIN_QML"
    mv -f "$RUN/main.qml.tmp" "$RUN/main.qml"
    chmod 0644 "$RUN/main.qml"
    smack_open "$RUN/main.qml"
    mount --bind "$RUN/main.qml" "$MAIN_QML"
    : > "$RUN/mounted_setup"
    return 0
}

# Home may not have started yet. Prepare each installed theme in its own
# directory so a later theme change cannot reuse another layout's QML.
ensure_home_overlay() {
    changed=1
    for home in /app/share/AppHomeScreen/qml_eco3.0 /app/share/AppHomeScreen/qml_new2.0 /app/share/AppHomeScreen/qml_genesis; do
        [ -d "$home" ] || continue
        if mount_home_theme "$home" "$RUN/${home##*/}"; then changed=0; fi
    done
    return "$changed"
}

mount_home_theme() {
    HOME_MENU_QML="$1/component/QMenuPageNoDrag.qml"
    HOME_MAIN_QML="$1/HomeScreen/QHMI_HomeScreenMain_Advanced.qml"
    stage=$2
    if [ ! -x "$PATCH_HOME" ] || [ ! -f "$BASE/ui/LuceApp.qml" ] || [ ! -f "$HOME_MENU_QML" ] || [ ! -f "$HOME_MAIN_QML" ]; then
        return 1
    fi
    smack_open "$BASE/ui"
    smack_open "$BASE/ui/LuceApp.qml"
    for icon in "$BASE/ui"/icon_luce*.png; do smack_open "$icon"; done
    [ -f "$BASE/ui/cabin_bg.png" ] && smack_open "$BASE/ui/cabin_bg.png"
    [ -f "$BASE/ui/cabin_mask_upper.png" ] && smack_open "$BASE/ui/cabin_mask_upper.png"
    [ -f "$BASE/ui/cabin_mask_lower.png" ] && smack_open "$BASE/ui/cabin_mask_lower.png"

    if grep -q "LUCE_HOME_TILE_START" "$HOME_MENU_QML" 2>/dev/null && \
       grep -q "LUCE_HOME_LOADER_START" "$HOME_MAIN_QML" 2>/dev/null; then
        return 1
    fi
    mkdir -p "$stage"
    smack_open "$stage"
    if "$PATCH_HOME" "$HOME_MENU_QML" "$stage/QMenuPageNoDrag.qml.tmp" \
                     "$HOME_MAIN_QML" "$stage/QHMI_HomeScreenMain_Advanced.qml.tmp" \
                     "file://$BASE/ui"; then
        mv -f "$stage/QMenuPageNoDrag.qml.tmp" "$stage/QMenuPageNoDrag.qml"
        mv -f "$stage/QHMI_HomeScreenMain_Advanced.qml.tmp" "$stage/QHMI_HomeScreenMain_Advanced.qml"
        chmod 0644 "$stage/QMenuPageNoDrag.qml" "$stage/QHMI_HomeScreenMain_Advanced.qml"
        smack_open "$stage/QMenuPageNoDrag.qml"
        smack_open "$stage/QHMI_HomeScreenMain_Advanced.qml"
        mount --bind "$stage/QMenuPageNoDrag.qml" "$HOME_MENU_QML"
        mount --bind "$stage/QHMI_HomeScreenMain_Advanced.qml" "$HOME_MAIN_QML"
        if [ "$BASE" = /rw_data/luce ] && [ -f "$BASE/ui/HomeTiles.sh" ]; then
            sh "$BASE/ui/HomeTiles.sh" start "$1" ||
                echo "luce: keeping original tile on this Home layout" >&2
        fi
        : > "$RUN/mounted_home"
        return 0
    fi
    echo "luce: WARNING: HomeScreen QML patch skipped (anchor mismatch)" >&2
    return 1
}

mkdir -p "$RUN"
smack_open "$RUN"

# 1. Pre-create shared memory ring buffer with open Smack label
if [ ! -e /dev/shm/ambient_pcm_ring ]; then
    : > /dev/shm/ambient_pcm_ring
fi
chmod 0666 /dev/shm/ambient_pcm_ring 2>/dev/null || true
smack_open /dev/shm/ambient_pcm_ring

# 2. Runtime ALSA extplug overlay on /etc/asound.conf
if ! grep -q "LUCE_ALSA_TAP" "$ASOUND_CONF" 2>/dev/null; then
    HW_PCM="hw:0,2"
    if [ -r /proc/asound/pcm ] && ! grep -q "^00-02:" /proc/asound/pcm; then
        HW_PCM="hw:0,0"
    fi
    cp "$ASOUND_CONF" "$RUN/asound.conf"
    cat >> "$RUN/asound.conf" <<EOF

# === LUCE_ALSA_TAP ===
pcm_type.tap {
    lib "$TAP_SO"
}

pcm.main_48k_dmix {
    type dmix
    ipc_key 5678293
    ipc_key_add_uid 0
    slave {
        pcm "$HW_PCM"
        period_time 10000
        buffer_time 120000
        format S16_LE
        rate 48000
    }
}

pcm.!main_48k {
    type tap
    slave.pcm "main_48k_dmix"
}
EOF
    chmod 0644 "$RUN/asound.conf"
    smack_open "$RUN/asound.conf"
    mount --bind "$RUN/asound.conf" "$ASOUND_CONF"
    : > "$RUN/mounted_asound"
fi

# 3. Runtime AppSetup main.qml bridge overlay & HomeScreen QML overlay
ensure_setup_bridge || true
ensure_home_overlay || true

# 4. Start luced daemon
if [ -f "$RUN/luced.pid" ] && kill -0 "$(cat "$RUN/luced.pid")" 2>/dev/null; then
    echo "luced already running (pid $(cat "$RUN/luced.pid"))"
    exit 0
fi

smack_open "$TAP_SO"
smack_open "$DAEMON"

set -- --port "$PORT" --settings "$BASE/settings.conf"
[ -n "$MODE" ]        && set -- "$@" --mode "$MODE"
[ -n "$PROFILE" ]     && set -- "$@" --profile "$PROFILE"
[ -n "$BRIGHT_SYNC" ] && set -- "$@" --bright-sync "$BRIGHT_SYNC"

"$DAEMON" "$@" >> "$RUN/luced.log" 2>&1 &
DAEMON_PID=$!
echo "$DAEMON_PID" > "$RUN/luced.pid"

# 5. Background post-boot self-heal: if a late boot service (e.g. ioniqApp) over-mounts
#    HomeScreen or AppSetup QML a few seconds later without luce's block, layer luce back on top!
(
    for delay in 7 14; do
        sleep "$delay"
        [ -f "$RUN/luced.pid" ] && kill -0 "$(cat "$RUN/luced.pid" 2>/dev/null)" 2>/dev/null || exit 0
        if ensure_setup_bridge; then
            reload_proc AppSetup
        fi
        if ensure_home_overlay; then
            reload_proc AppHomeScreen
        fi
    done
) >/dev/null 2>&1 &

echo "luce started (pid $DAEMON_PID, port=$PORT, settings=$BASE/settings.conf)"
