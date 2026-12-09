#!/bin/bash
# Enter the yudi arm64 rootfs with the pseudo filesystems mounted.
# Usage: bash scripts/rootfs-chroot.sh "<command>"
set -uo pipefail

ROOT=${ROOT:-/opt/src/rootfs/yudi}
CMD=${1:-/bin/bash}

mkdir -p "$ROOT"/{dev,dev/pts,proc,sys,run}
mountpoint -q "$ROOT/proc" || mount -t proc proc "$ROOT/proc"
mountpoint -q "$ROOT/sys"  || mount -t sysfs sys "$ROOT/sys"
mountpoint -q "$ROOT/dev"  || mount --bind /dev "$ROOT/dev"
mountpoint -q "$ROOT/dev/pts" || mount --bind /dev/pts "$ROOT/dev/pts"
mountpoint -q "$ROOT/run"  || mount -t tmpfs tmpfs "$ROOT/run"
cp /etc/resolv.conf "$ROOT/etc/resolv.conf" 2>/dev/null || true

if [ ! -s "$ROOT/etc/machine-id" ]; then
	printf '%s\n' "$(cat /proc/sys/kernel/random/uuid | tr -d '-')" > "$ROOT/etc/machine-id"
fi

if ! chroot "$ROOT" test -r /proc/version; then
	echo "ERROR: /proc not visible inside chroot" >&2
	exit 1
fi

exec chroot "$ROOT" /bin/bash -c "$CMD"
