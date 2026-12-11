#!/bin/sh
# Cross-compile luce (libasound_module_pcm_tap.so + luced) for Hyundai IONIQ 6 Gen5W_L
# Target: x86_64-linux-gnu, GLIBC <= 2.25, baseline x86-64 (Apollo Lake SSE4.2, NO AVX/AVX2)
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
OUT="$ROOT/dist"
SYSROOT="${GEN5W_SYSROOT:-/tmp/gen5w-sysroot}"

mkdir -p "$OUT"

if ! command -v zig >/dev/null 2>&1; then
    echo "ERROR: zig not found (need zig cc for x86_64-linux-gnu.2.25 cross-compilation)" >&2
    exit 1
fi

if [ ! -f "$SYSROOT/lib/libasound.so.2" ] || [ ! -f "$SYSROOT/lib/libdbus-1.so.3" ]; then
    echo "ERROR: Target stub libraries missing in $SYSROOT/lib" >&2
    echo "Copy /usr/lib/libasound.so.2.0.0 -> $SYSROOT/lib/libasound.so.2" >&2
    echo "and  /usr/lib/libdbus-1.so.3.8.13 -> $SYSROOT/lib/libdbus-1.so.3" >&2
    exit 1
fi

ln -sf libasound.so.2 "$SYSROOT/lib/libasound.so"
ln -sf libdbus-1.so.3 "$SYSROOT/lib/libdbus-1.so"

CFLAGS="-target x86_64-linux-gnu.2.25 -mcpu=x86_64 -O2 -Wall -Wextra -I$ROOT/include"

echo "[1/3] Building libasound_module_pcm_tap.so (x86_64, glibc 2.25, no AVX)..."
zig cc $CFLAGS -shared -fPIC \
    -o "$OUT/libasound_module_pcm_tap.so" \
    "$ROOT/src/pcm_tap.c" \
    -L"$SYSROOT/lib" -lasound -Wl,-soname,libasound_module_pcm_tap.so

echo "[2/3] Building luced (x86_64, glibc 2.25, no AVX)..."
zig cc $CFLAGS \
    -o "$OUT/luced" \
    "$ROOT/src/luced.c" \
    -L"$SYSROOT/lib" -ldbus-1 -lm -lpthread

echo "[3/3] Verifying ABI (max GLIBC <= 2.25, zero AVX/AVX2)..."
for bin in "$OUT/libasound_module_pcm_tap.so" "$OUT/luced"; do
    echo "  -> $(basename "$bin") ($(wc -c < "$bin" | tr -d ' ') bytes)"
    if command -v objdump >/dev/null 2>&1; then
        avx_hits="$(objdump -d "$bin" | grep -E '\b(ymm|zmm|vmov|vadd|vmul|vxor|vpadd)' | head -n 5 || true)"
        if [ -n "$avx_hits" ]; then
            echo "ERROR: AVX/AVX2 instructions detected in $bin!" >&2
            echo "$avx_hits" >&2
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
