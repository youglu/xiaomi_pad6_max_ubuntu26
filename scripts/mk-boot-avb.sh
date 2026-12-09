#!/bin/bash
# Build a boot image that matches the stock structure: page size 4096,
# padded to the partition size and carrying an AVB hash footer (algorithm NONE,
# i.e. unsigned -- accepted when verification is disabled).
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/boot
AVBTOOL="python3 /opt/tools/avb/avbtool.py"
PART_SIZE=201326592      # boot partition 0xC000000
IMG=$OUT/boot-yudi-v4-avb.img

mkbootimg \
	--header_version 4 \
	--pagesize 4096 \
	--kernel "$SRC/arch/arm64/boot/Image.gz" \
	--ramdisk "$OUT/../initramfs/yudi-initramfs.cpio.gz" \
	--cmdline "console=ttyMSM0,115200n8 earlycon=qcom_geni,0x99c000 root=/dev/ram0 rw panic=10" \
	--output "$IMG"

$AVBTOOL add_hash_footer \
	--image "$IMG" \
	--partition_name boot \
	--partition_size $PART_SIZE \
	--algorithm NONE \
	--rollback_index 0

ls -l "$IMG"
python3 "$WS/scripts/stockimg-info.py" "$IMG"
