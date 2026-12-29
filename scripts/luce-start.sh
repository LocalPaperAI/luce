#!/bin/sh
# Runtime start script for luce (zero rootfs edits!)
# Uses tmpfs bind-mounts under /run/luce for:
#   - /etc/asound.conf (ALSA extplug PCM tap, opt-out via no_alsa_tap or alsa_tap=0)
#   - /app/share/AppSetup/qml_*/main.qml (AppSetup modelUsm bridge)
#   - /app/share/AppHomeScreen/qml_*/component/QMenuPageNoDrag.qml (luce Home tile)
#   - /app/share/AppHomeScreen/qml_*/HomeScreen/QHMI_HomeScreenMain_Advanced.qml (LuceApp overlay)
# Includes post-boot overlay self-heal so late boot services (e.g. ioniqApp) never hide luce's tile.
set -eu

BASE="${LUCE_BASE:-/rw_data/luce}"
RUN="/run/luce"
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

smack_star() {
    if command -v chsmack >/dev/null 2>&1; then
        chsmack -a "*" "$1" 2>/dev/null || true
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

ensure_shm_ring() {
    if [ ! -e /dev/shm/ambient_pcm_ring ]; then
        : > /dev/shm/ambient_pcm_ring
    fi
    chmod 0666 /dev/shm/ambient_pcm_ring 2>/dev/null || true
    smack_star /dev/shm/ambient_pcm_ring
}

enable_alsa_tap() {
    mkdir -p "$RUN"
    smack_open "$RUN"
    ensure_shm_ring
    if grep -q "LUCE_ALSA_TAP" "$ASOUND_CONF" 2>/dev/null; then
        return 0
    fi
    [ -r "$ASOUND_CONF" ] || return 1
    [ -f "$TAP_SO" ] || return 1
    smack_open "$TAP_SO"
    sed 's/^pcm\.main_48k[[:space:]]*{/pcm.luce_orig_main_48k {/' "$ASOUND_CONF" > "$RUN/asound.conf.tmp"
    if ! grep -q '^pcm\.luce_orig_main_48k' "$RUN/asound.conf.tmp" 2>/dev/null; then
        rm -f "$RUN/asound.conf.tmp"
        echo "luce: WARNING: stock pcm.main_48k not found in $ASOUND_CONF; skipping ALSA tap" >&2
        return 1
    fi
    if [ -r /proc/asound/pcm ] && grep -q "Dummy PCM" /proc/asound/pcm 2>/dev/null; then
        sed 's/"hw:0,2"/"hw:0,0"/g' "$RUN/asound.conf.tmp" > "$RUN/asound.conf.vm"
        mv -f "$RUN/asound.conf.vm" "$RUN/asound.conf.tmp"
    fi
    cat >> "$RUN/asound.conf.tmp" <<EOF

# === LUCE_ALSA_TAP ===
pcm_type.tap {
    lib "$TAP_SO"
}

pcm.main_48k {
    type tap
    slave.pcm "luce_orig_main_48k"
}
EOF
    mv -f "$RUN/asound.conf.tmp" "$RUN/asound.conf"
    chmod 0644 "$RUN/asound.conf"
    smack_open "$RUN/asound.conf"
    mount --bind "$RUN/asound.conf" "$ASOUND_CONF"
    : > "$RUN/mounted_asound"
    return 0
}

disable_alsa_tap() {
    if grep -q "LUCE_ALSA_TAP" "$ASOUND_CONF" 2>/dev/null; then
        umount "$ASOUND_CONF" 2>/dev/null || umount -l "$ASOUND_CONF" 2>/dev/null || true
    fi
    rm -f "$RUN/mounted_asound" "$RUN/asound.conf" "$RUN/asound.conf.tmp"
    return 0
}

case "${1:-}" in
    --alsa-tap-on)
        enable_alsa_tap || true
        exit 0
        ;;
    --alsa-tap-off)
        disable_alsa_tap
        exit 0
        ;;
esac

patch_setup_theme() {
    MAIN_QML="$1/main.qml"
    theme="${1##*/}"
    if [ ! -f "$MAIN_QML" ] || [ ! -f "$SNIPPET" ]; then
        return 1
    fi
    if grep -q "GEN5W_AMBIENT_SYNC_BRIDGE_START" "$MAIN_QML" 2>/dev/null; then
        return 1
    fi
    last_brace="$(grep -n '^[[:space:]]*}[[:space:]]*$' "$MAIN_QML" | tail -n 1 | cut -d: -f1)"
    [ -n "$last_brace" ] || return 1
    lineno=0
    : > "$RUN/setup_${theme}.qml.tmp"
    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        if [ "$lineno" -eq "$last_brace" ]; then
            cat "$SNIPPET" >> "$RUN/setup_${theme}.qml.tmp"
        fi
        printf '%s\n' "$line" >> "$RUN/setup_${theme}.qml.tmp"
    done < "$MAIN_QML"
    mv -f "$RUN/setup_${theme}.qml.tmp" "$RUN/setup_${theme}.qml"
    chmod 0644 "$RUN/setup_${theme}.qml"
    smack_open "$RUN/setup_${theme}.qml"
    mount --bind "$RUN/setup_${theme}.qml" "$MAIN_QML"
    : > "$RUN/mounted_setup"
    return 0
}

ensure_setup_bridge() {
    changed=1
    for setup_dir in /app/share/AppSetup/qml_eco3.0 /app/share/AppSetup/qml_new2.0 /app/share/AppSetup/qml_genesis; do
        [ -d "$setup_dir" ] || continue
        if patch_setup_theme "$setup_dir"; then changed=0; fi
    done
    return "$changed"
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

# 1. Pre-create shared memory ring buffer with open Smack label (*)
ensure_shm_ring

# 2. Runtime ALSA extplug overlay on /etc/asound.conf (unless disabled by user)
ALSA_TAP_WANTED=1
if [ -e "$BASE/no_alsa_tap" ]; then
    ALSA_TAP_WANTED=0
elif [ -f "$BASE/settings.conf" ] && grep -q '^alsa_tap=0$' "$BASE/settings.conf" 2>/dev/null; then
    ALSA_TAP_WANTED=0
fi
if [ "$ALSA_TAP_WANTED" -eq 1 ]; then
    enable_alsa_tap || true
else
    disable_alsa_tap
fi

# 3. Wait briefly for ioniqApp's boot mounts if ioniqapp.service is enabled so luce stacks cleanly on top
if [ -e /etc/systemd/system/multi-user.target.wants/ioniqapp.service ] && [ ! -d /run/ioniqapp ]; then
    for _ in 1 2 3 4 5; do
        [ -d /run/ioniqapp ] && break
        sleep 1
    done
fi

# 4. Runtime AppSetup main.qml bridge overlay & HomeScreen QML overlay
ensure_setup_bridge || true
ensure_home_overlay || true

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
DAEMON_PID=$!
echo "$DAEMON_PID" > "$RUN/luced.pid"

# 6. Background post-boot self-heal: if a late boot service (e.g. ioniqApp) over-mounts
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

echo "luce started (pid $DAEMON_PID, port=$PORT, alsa_tap=$ALSA_TAP_WANTED, settings=$BASE/settings.conf)"
