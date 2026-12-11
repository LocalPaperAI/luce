#!/bin/sh
# Complete rollback of luce
set -eu

DST="/rw_data/luce"

if [ -x "$DST/luce-stop.sh" ]; then
    "$DST/luce-stop.sh" || true
fi

if [ -e /etc/systemd/system/luce.service ] || \
   [ -L /etc/systemd/system/multi-user.target.wants/luce.service ]; then
    mount -o remount,rw / 2>/dev/null || true
    rm -f /etc/systemd/system/multi-user.target.wants/luce.service
    rm -f /etc/systemd/system/luce.service
    sync
    mount -o remount,ro / 2>/dev/null || true
fi

rm -rf "$DST"
echo "Rollback complete. System restored to stock state."
