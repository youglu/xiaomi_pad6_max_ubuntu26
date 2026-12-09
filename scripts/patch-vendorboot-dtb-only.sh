#!/bin/bash
# Variant: patch only the DTB bytes inside the stock vendor_boot and keep the
# original AVB footer untouched (verification is disabled, so ABL should not
# compare the hashtree).
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/boot
STOCK=/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img
DTB=$SRC/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb
IMG=$OUT/vendor_boot-yudi-dtbonly.img

cp "$STOCK" "$IMG"
DTB_SIZE=$(stat -c%s "$DTB")
dd if="$DTB" of="$IMG" bs=1 seek=$((0x14F2000)) conv=notrunc status=none
dd if=/dev/zero of="$IMG" bs=1 seek=$((0x14F2000 + DTB_SIZE)) \
	count=$((480776 - DTB_SIZE)) conv=notrunc status=none

echo "dtb: $DTB_SIZE bytes at 0x14F2000, stock footer kept"
ls -l "$IMG"
