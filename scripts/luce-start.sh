#!/bin/sh
# Runtime start script for luce (zero rootfs edits!)
# Uses tmpfs bind-mounts under /run/luce for ALSA tap & AppSetup QML bridge.
set -eu

BASE="${LUCE_BASE:-/rw_data/luce}"
RUN="/run/luce"
MAIN_QML="/app/share/AppSetup/qml_eco3.0/main.qml"
ASOUND_CONF="/etc/asound.conf"
TAP_SO="$BASE/libasound_module_pcm_tap.so"
SNIPPET="$BASE/luce_bridge.snippet.qml"
DAEMON="$BASE/luced"

MODE="${LUCE_MODE:-dual}"
PROFILE="${LUCE_PROFILE:-safe}"
BRIGHT_SYNC="${LUCE_BRIGHT_SYNC:-0}"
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

# 2. Generate runtime /run/luce/asound.conf and bind-mount over /etc/asound.conf
if ! grep -q " $ASOUND_CONF " /proc/mounts 2>/dev/null; then
    HW_PCM="hw:0,2"
    if [ -r /proc/asound/pcm ] && ! grep -q "^00-02:" /proc/asound/pcm; then
        # VM fallback: Dummy card exposes hw:0,0 instead of car DSP hw:0,2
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

# 3. Patch AppSetup main.qml into tmpfs and bind-mount (zero rootfs writes!)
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

# 4. Start luced daemon
if [ -f "$RUN/luced.pid" ] && kill -0 "$(cat "$RUN/luced.pid")" 2>/dev/null; then
    echo "luced already running (pid $(cat "$RUN/luced.pid"))"
    exit 0
fi

smack_open "$TAP_SO"
smack_open "$DAEMON"

"$DAEMON" \
    --mode "$MODE" \
    --profile "$PROFILE" \
    --bright-sync "$BRIGHT_SYNC" \
    --port "$PORT" \
    >> "$RUN/luced.log" 2>&1 &
echo $! > "$RUN/luced.pid"
echo "luce started (pid $!, mode=$MODE, profile=$PROFILE, port=$PORT)"
