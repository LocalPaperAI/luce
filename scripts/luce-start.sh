#!/bin/sh
# Runtime start script for luce (zero rootfs edits!)
# Uses tmpfs bind-mounts under /run/luce for:
#   - /etc/asound.conf (ALSA extplug PCM tap)
#   - /app/share/AppSetup/qml_eco3.0/main.qml (AppSetup modelUsm bridge)
#   - /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml (luce Home tile)
#   - /app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml (LuceApp overlay)
set -eu

BASE="${LUCE_BASE:-/rw_data/luce}"
RUN="/run/luce"
MAIN_QML="/app/share/AppSetup/qml_eco3.0/main.qml"
HOME_MENU_QML="/app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml"
HOME_MAIN_QML="/app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml"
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

mkdir -p "$RUN"
smack_open "$RUN"

# 1. Pre-create shared memory ring buffer with open Smack label
if [ ! -e /dev/shm/ambient_pcm_ring ]; then
    : > /dev/shm/ambient_pcm_ring
fi
chmod 0666 /dev/shm/ambient_pcm_ring 2>/dev/null || true
smack_open /dev/shm/ambient_pcm_ring

# 2. Runtime ALSA extplug overlay on /etc/asound.conf
if ! grep -q " $ASOUND_CONF " /proc/mounts 2>/dev/null; then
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
fi

# 3. Runtime AppSetup main.qml bridge overlay
if [ -f "$MAIN_QML" ] && [ -f "$SNIPPET" ] && ! grep -q " $MAIN_QML " /proc/mounts 2>/dev/null; then
    if ! grep -q "GEN5W_AMBIENT_SYNC_BRIDGE_START" "$MAIN_QML"; then
        awk '
            { lines[NR] = $0 }
            END {
                last_brace = NR
                for (i = NR; i >= 1; i--) {
                    if (lines[i] ~ /^[[:space:]]*\}[[:space:]]*$/) {
                        last_brace = i
                        break
                    }
                }
                for (i = 1; i < last_brace; i++) print lines[i]
                while ((getline s < "'"$SNIPPET"'") > 0) print s
                for (i = last_brace; i <= NR; i++) print lines[i]
            }
        ' "$MAIN_QML" > "$RUN/main.qml"
        chmod 0644 "$RUN/main.qml"
        smack_open "$RUN/main.qml"
        mount --bind "$RUN/main.qml" "$MAIN_QML"
    fi
fi

# 4. Runtime HomeScreen QML overlay (adds native "luce" tile & LuceApp.qml 1920x720 UI)
if [ -x "$PATCH_HOME" ] && [ -f "$BASE/ui/LuceApp.qml" ] && [ -f "$HOME_MENU_QML" ] && [ -f "$HOME_MAIN_QML" ]; then
    smack_open "$BASE/ui"
    smack_open "$BASE/ui/LuceApp.qml"
    smack_open "$BASE/ui/icon_luce.png"
    [ -f "$BASE/ui/cabin_bg.png" ] && smack_open "$BASE/ui/cabin_bg.png"
    [ -f "$BASE/ui/cabin_mask_upper.png" ] && smack_open "$BASE/ui/cabin_mask_upper.png"
    [ -f "$BASE/ui/cabin_mask_lower.png" ] && smack_open "$BASE/ui/cabin_mask_lower.png"
    if ! grep -q "LUCE_HOME_TILE_START" "$HOME_MENU_QML" || ! grep -q "LUCE_HOME_LOADER_START" "$HOME_MAIN_QML"; then
        if "$PATCH_HOME" "$HOME_MENU_QML" "$RUN/QMenuPageNoDrag.qml" \
                         "$HOME_MAIN_QML" "$RUN/QHMI_HomeScreenMain_Advanced.qml" \
                         "file://$BASE/ui"; then
            chmod 0644 "$RUN/QMenuPageNoDrag.qml" "$RUN/QHMI_HomeScreenMain_Advanced.qml"
            smack_open "$RUN/QMenuPageNoDrag.qml"
            smack_open "$RUN/QHMI_HomeScreenMain_Advanced.qml"
            mount --bind "$RUN/QMenuPageNoDrag.qml" "$HOME_MENU_QML"
            mount --bind "$RUN/QHMI_HomeScreenMain_Advanced.qml" "$HOME_MAIN_QML"
        else
            echo "luce: WARNING: HomeScreen QML patch skipped (anchor mismatch)" >&2
        fi
    fi
fi

# 5. Start luced daemon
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
echo $! > "$RUN/luced.pid"
echo "luce started (pid $!, port=$PORT, settings=$BASE/settings.conf)"
