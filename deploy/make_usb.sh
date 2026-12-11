#!/usr/bin/env bash
# make_usb.sh — Prepare a FAT32/exFAT USB stick for offline install or rollback of luce.
# Coexists cleanly with addioCable-HyundaiCarplay and ioniqApp on the same stick
# (preserves any existing non-luce payload.sh as payload.prev.sh and chains it automatically).
#
# Usage:
#   ./deploy/make_usb.sh /Volumes/<STICK>
#   ./deploy/make_usb.sh --no-systemd /Volumes/<STICK>
#   ./deploy/make_usb.sh --uninstall /Volumes/<STICK>
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="install"
NO_SYSTEMD=0
NO_BUILD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall)  MODE="uninstall"; shift ;;
        --no-systemd) NO_SYSTEMD=1; shift ;;
        --no-build)   NO_BUILD=1; shift ;;
        -h|--help)    sed -n '2,10p' "$0"; exit 0 ;;
        *)            break ;;
    esac
done

VOL="${1:?Usage: $0 [--uninstall|--no-systemd|--no-build] /Volumes/<STICK>}"
[ -d "$VOL" ] || { echo "ERROR: not a directory: $VOL" >&2; exit 1; }
[ -w "$VOL" ] || { echo "ERROR: not writable: $VOL" >&2; exit 1; }

# Preserve any existing non-luce payload.sh (e.g. addioCable / ioniqApp)
if [ -f "$VOL/payload.sh" ] && ! grep -q "LUCE_USB_PAYLOAD" "$VOL/payload.sh" 2>/dev/null; then
    cp -p "$VOL/payload.sh" "$VOL/payload.prev.sh"
    echo "[luce] Preserved existing payload.sh -> payload.prev.sh (chained automatically)."
fi

rm -f "$VOL/deploy-luce" "$VOL/deploy-luce.done" \
      "$VOL/deploy-luce-nosystemd" "$VOL/deploy-luce-nosystemd.done" \
      "$VOL/uninstall-luce" "$VOL/uninstall-luce.done"

COPYFILE_DISABLE=1 cp -X "$ROOT/deploy/payload.sh" "$VOL/payload.sh" 2>/dev/null || cp "$ROOT/deploy/payload.sh" "$VOL/payload.sh"

if [ "$MODE" = "uninstall" ]; then
    printf 'uninstall\n' > "$VOL/uninstall-luce"
    rm -f "$VOL/._uninstall-luce" "$VOL/._payload.sh" 2>/dev/null || true
    sync
    echo "[luce] USB rollback armed on $VOL. Insert in parked car, wait ~10s, unplug."
    exit 0
fi

if [ "$NO_BUILD" -eq 0 ] || [ ! -f "$ROOT/build/release/luce/SHA256SUMS" ]; then
    NO_BUILD="$NO_BUILD" "$ROOT/scripts/make-release.sh"
fi

rm -rf "$VOL/luce"
COPYFILE_DISABLE=1 cp -RX "$ROOT/build/release/luce" "$VOL/luce" 2>/dev/null || cp -R "$ROOT/build/release/luce" "$VOL/luce"
find "$VOL/luce" -name '._*' -delete 2>/dev/null || true

if [ "$NO_SYSTEMD" -eq 1 ]; then
    printf 'install-nosystemd\n' > "$VOL/deploy-luce-nosystemd"
else
    printf 'install\n' > "$VOL/deploy-luce"
fi
rm -f "$VOL/._deploy-luce"* "$VOL/._payload.sh" 2>/dev/null || true
sync

echo "[luce] USB installer armed on $VOL."
echo "       Insert stick in parked car (IGN/ACC on), wait ~10s, unplug — no reboot required."
