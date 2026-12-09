#!/bin/bash
# Build a vendor_boot image carrying the yudi mainline DTB (Android 13 layout).
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/boot
DTB=$SRC/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb

mkdir -p "$OUT"
: > /tmp/empty-ramdisk

mkbootimg \
	--header_version 4 \
	--vendor_boot "$OUT/vendor_boot-yudi.img" \
	--vendor_ramdisk /tmp/empty-ramdisk \
	--dtb "$DTB" \
	--vendor_cmdline "androidboot.hardware=qcom" \
	--output "$OUT/vendor_boot-yudi.img"

ls -l "$OUT/vendor_boot-yudi.img"
