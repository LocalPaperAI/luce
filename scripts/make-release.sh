#!/bin/sh
# Assemble a verified, checksummed release bundle in build/release/luce/
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
REL="$ROOT/build/release/luce"

if [ "${NO_BUILD:-0}" != "1" ]; then
    "$ROOT/scripts/build.sh"
fi

[ -f "$ROOT/dist/luced" ] || { echo "ERROR: dist/luced missing; run ./scripts/build.sh first" >&2; exit 1; }
[ -f "$ROOT/dist/libasound_module_pcm_tap.so" ] || { echo "ERROR: dist/libasound_module_pcm_tap.so missing" >&2; exit 1; }

rm -rf "$REL"
mkdir -p "$REL/ui" "$REL/systemd"

cp "$ROOT/dist/luced"                         "$REL/luced"
cp "$ROOT/dist/libasound_module_pcm_tap.so"   "$REL/libasound_module_pcm_tap.so"
cp "$ROOT/qml/luce_bridge.snippet.qml"        "$REL/luce_bridge.snippet.qml"
cp "$ROOT/scripts/patch_home_qml.sh"          "$REL/patch_home_qml.sh"
cp "$ROOT/scripts/luce-start.sh"              "$REL/luce-start.sh"
cp "$ROOT/scripts/luce-stop.sh"               "$REL/luce-stop.sh"
cp "$ROOT/systemd/luce.service"               "$REL/systemd/luce.service"
for asset in HomeTiles.sh HomeTiles.awk HomeLayout.js HomeLuce.js HomeTilePage.qml HomeTiles.qml; do
    cp "$ROOT/ui/$asset" "$REL/ui/$asset"
    chmod 0644 "$REL/ui/$asset"
done
cp "$ROOT/ui/LuceApp.qml"                     "$REL/ui/LuceApp.qml"
cp "$ROOT/ui/icon_luce.png"                   "$REL/ui/icon_luce.png"
cp "$ROOT/ui/cabin_bg.png"                    "$REL/ui/cabin_bg.png"
cp "$ROOT/ui/cabin_mask_upper.png"            "$REL/ui/cabin_mask_upper.png"
cp "$ROOT/ui/cabin_mask_lower.png"            "$REL/ui/cabin_mask_lower.png"

chmod 0755 "$REL/luced" "$REL/libasound_module_pcm_tap.so" \
           "$REL/patch_home_qml.sh" "$REL/luce-start.sh" "$REL/luce-stop.sh"
chmod 0644 "$REL/luce_bridge.snippet.qml" "$REL/systemd/luce.service" \
           "$REL/ui/LuceApp.qml" "$REL/ui/icon_luce.png" \
           "$REL/ui/cabin_bg.png" "$REL/ui/cabin_mask_upper.png" "$REL/ui/cabin_mask_lower.png"

(
    cd "$REL"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum luced libasound_module_pcm_tap.so luce_bridge.snippet.qml \
                  patch_home_qml.sh luce-start.sh luce-stop.sh \
                  systemd/luce.service ui/Home* ui/LuceApp.qml ui/icon_luce.png \
                  ui/cabin_bg.png ui/cabin_mask_upper.png ui/cabin_mask_lower.png > SHA256SUMS
    else
        shasum -a 256 luced libasound_module_pcm_tap.so luce_bridge.snippet.qml \
                      patch_home_qml.sh luce-start.sh luce-stop.sh \
                      systemd/luce.service ui/Home* ui/LuceApp.qml ui/icon_luce.png \
                      ui/cabin_bg.png ui/cabin_mask_upper.png ui/cabin_mask_lower.png > SHA256SUMS
    fi
)

echo "Release bundle ready: $REL"
cat "$REL/SHA256SUMS"
