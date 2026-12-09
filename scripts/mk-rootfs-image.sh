#!/bin/bash
# Pack the yudi rootfs directory into a raw ext4 image (no loop device needed).
# Usage: bash scripts/mk-rootfs-image.sh [size]
set -uo pipefail

ROOT=${ROOT:-/opt/src/rootfs/yudi}
SIZE=${1:-8G}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/rootfs
IMG=$OUT/ubuntu-26.04-yudi-rootfs.img

# Detach the chroot pseudo filesystems; mke2fs must only see real files.
for m in "$ROOT/dev/pts" "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" "$ROOT/run"; do
	if mountpoint -q "$m"; then umount -l "$m" || true; fi
done
if mount | grep -q " $ROOT/"; then
	echo "ERROR: rootfs still has mounts:" >&2
	mount | grep " $ROOT/" >&2
	exit 1
fi

mkdir -p "$OUT"
truncate -s "$SIZE" "$IMG"
mke2fs -q -F -t ext4 -L yudi-root -m 0 -d "$ROOT" "$IMG"

dumpe2fs -h "$IMG" 2>/dev/null | grep -E 'Block count|Free blocks|Block size'
ls -l "$IMG"
