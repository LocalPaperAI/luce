#!/bin/sh
# Cross-compile luce (libasound_module_pcm_tap.so + luced) for Hyundai / Kia Gen5W_L
# Target: x86_64-linux-gnu, GLIBC <= 2.25, Silvermont/Apollo Lake (no AVX/BMI/LZCNT)
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
OUT="$ROOT/dist"
SYSROOT="${GEN5W_SYSROOT:-/tmp/gen5w-sysroot}"
STUB_DIR=""

cleanup_stubs() {
    if [ -n "$STUB_DIR" ] && [ -d "$STUB_DIR" ]; then
        rm -rf "$STUB_DIR"
    fi
}
trap cleanup_stubs EXIT

mkdir -p "$OUT"

if ! command -v zig >/dev/null 2>&1; then
    echo "ERROR: zig not found (need zig cc for x86_64-linux-gnu.2.25 cross-compilation)" >&2
    exit 1
fi

CFLAGS="-target x86_64-linux-gnu.2.25 -mcpu=x86_64 -mno-avx -mno-avx2 -mno-bmi -mno-bmi2 -mno-lzcnt -O2 -Wall -Wextra -I$ROOT/include"

if [ -f "$SYSROOT/lib/libasound.so.2" ] && [ -f "$SYSROOT/lib/libdbus-1.so.3" ]; then
    LINK_LIBDIR="$SYSROOT/lib"
    ln -sf libasound.so.2 "$LINK_LIBDIR/libasound.so"
    ln -sf libdbus-1.so.3 "$LINK_LIBDIR/libdbus-1.so"
else
    STUB_DIR="/tmp/luce-link-stubs.$$"
    mkdir -p "$STUB_DIR"
    LINK_LIBDIR="$STUB_DIR"
    echo "[0/3] Generating clean-room ALSA + D-Bus link stubs (no sysroot required)..."
    cat > "$STUB_DIR/asound_stub.c" <<'EOF'
void snd_pcm_extplug_create(void) {}
void snd_pcm_extplug_delete(void) {}
void snd_pcm_extplug_set_param_list(void) {}
void snd_pcm_extplug_set_param_minmax(void) {}
void snd_pcm_extplug_set_slave_param_list(void) {}
void snd_pcm_extplug_set_slave_param_minmax(void) {}
void snd_pcm_extplug_set_param_link(void) {}
void snd_pcm_areas_copy(void) {}
void snd_config_iterator_first(void) {}
void snd_config_iterator_next(void) {}
void snd_config_iterator_end(void) {}
void snd_config_iterator_entry(void) {}
void snd_config_get_id(void) {}
EOF
    cat > "$STUB_DIR/asound.map" <<'EOF'
ALSA_0.9 {
    global:
        snd_pcm_extplug_create;
        snd_pcm_extplug_delete;
        snd_pcm_extplug_set_param_list;
        snd_pcm_extplug_set_param_minmax;
        snd_pcm_extplug_set_slave_param_list;
        snd_pcm_extplug_set_slave_param_minmax;
        snd_pcm_extplug_set_param_link;
        snd_pcm_areas_copy;
        snd_config_iterator_first;
        snd_config_iterator_next;
        snd_config_iterator_end;
        snd_config_iterator_entry;
        snd_config_get_id;
    local: *;
};
EOF
    cat > "$STUB_DIR/dbus_stub.c" <<'EOF'
void dbus_error_init(void) {}
void dbus_error_free(void) {}
void dbus_error_is_set(void) {}
void dbus_bus_get(void) {}
void dbus_bus_add_match(void) {}
void dbus_connection_flush(void) {}
void dbus_connection_read_write(void) {}
void dbus_connection_pop_message(void) {}
void dbus_connection_unref(void) {}
void dbus_message_is_signal(void) {}
void dbus_message_unref(void) {}
void dbus_message_iter_init(void) {}
void dbus_message_iter_get_arg_type(void) {}
void dbus_message_iter_get_element_type(void) {}
void dbus_message_iter_recurse(void) {}
void dbus_message_iter_get_fixed_array(void) {}
void dbus_message_iter_get_basic(void) {}
void dbus_message_iter_next(void) {}
EOF
    zig cc -target x86_64-linux-gnu.2.25 -mcpu=x86_64 -shared -fPIC \
        "$STUB_DIR/asound_stub.c" \
        -Wl,-soname,libasound.so.2 -Wl,--version-script="$STUB_DIR/asound.map" \
        -o "$STUB_DIR/libasound.so.2"
    ln -sf libasound.so.2 "$STUB_DIR/libasound.so"

    zig cc -target x86_64-linux-gnu.2.25 -mcpu=x86_64 -shared -fPIC \
        "$STUB_DIR/dbus_stub.c" \
        -Wl,-soname,libdbus-1.so.3 \
        -o "$STUB_DIR/libdbus-1.so.3"
    ln -sf libdbus-1.so.3 "$STUB_DIR/libdbus-1.so"
fi

echo "[1/3] Building libasound_module_pcm_tap.so (x86_64, glibc 2.25, Silvermont ABI)..."
zig cc $CFLAGS -shared -fPIC \
    -o "$OUT/libasound_module_pcm_tap.so" \
    "$ROOT/src/pcm_tap.c" \
    -L"$LINK_LIBDIR" -lasound -Wl,-soname,libasound_module_pcm_tap.so

echo "[2/3] Building luced (x86_64, glibc 2.25, Silvermont ABI)..."
zig cc $CFLAGS \
    -o "$OUT/luced" \
    "$ROOT/src/luced.c" \
    -L"$LINK_LIBDIR" -ldbus-1 -lm -lpthread

echo "[3/3] Verifying ABI (max GLIBC <= 2.25, zero fstat, zero AVX/BMI/LZCNT)..."
OBJDUMP=""
if command -v objdump >/dev/null 2>&1; then
    OBJDUMP="objdump"
elif command -v xcrun >/dev/null 2>&1 && xcrun -f objdump >/dev/null 2>&1; then
    OBJDUMP="xcrun objdump"
fi

for bin in "$OUT/libasound_module_pcm_tap.so" "$OUT/luced"; do
    echo "  -> $(basename "$bin") ($(wc -c < "$bin" | tr -d ' ') bytes)"
    if [ -n "$OBJDUMP" ]; then
        isa_hits="$($OBJDUMP -d "$bin" | grep -iE '\b(ymm|zmm|vmov|vadd|vmul|vxor|vpadd|andn|bextr|blsi|blsmsk|blsr|bzhi|mulx|pdep|pext|rorx|sarx|shlx|shrx|lzcnt|tzcnt)\b' | head -n 5 || true)"
        if [ -n "$isa_hits" ]; then
            echo "ERROR: Forbidden AVX/BMI/LZCNT instructions detected in $bin!" >&2
            echo "$isa_hits" >&2
            exit 1
        fi
        stat_hits="$($OBJDUMP -T "$bin" | grep -E '\b(fstat|__fxstat|stat|__xstat|lstat|__lxstat)\b' || true)"
        if [ -n "$stat_hits" ]; then
            echo "ERROR: Forbidden stat/fstat symbol detected in $bin!" >&2
            echo "$stat_hits" >&2
            exit 1
        fi
    fi
    python3 - "$bin" <<'PY'
import re, sys
data = open(sys.argv[1], "rb").read()
vers = sorted(set(re.findall(rb"GLIBC_([0-9]+\.[0-9]+(?:\.[0-9]+)?)", data)),
              key=lambda v: [int(x) for x in v.split(b".")])
bad = [v.decode() for v in vers if [int(x) for x in v.split(b".")[:2]] > [2, 25]]
print("     GLIBC refs:", ", ".join(v.decode() for v in vers) or "none")
if bad:
    print("ERROR: GLIBC > 2.25 detected:", bad, file=sys.stderr)
    sys.exit(1)
PY
done

echo "Build + ABI verification PASSED: $OUT"
