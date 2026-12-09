#!/bin/bash
# v2 boot 镜像（DTB 放在 legacy dtb 字段，dtb_offset 0x01f00000）+ AVB hash footer。
# 与 liuqin 参考实现一致：ABL 会从 boot 分区取 DTB，再套用 dtbo 的 stock overlay。
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/boot
IMG=${IMG:-$OUT/boot-yudi-v2-sink.img}
DTB=${DTB:-/opt/work/yudi-abl/input.dtb}
CMDLINE=${CMDLINE:-"console=tty0 rootwait panic=10"}

mkbootimg \
	--header_version 2 \
	--pagesize 4096 \
	--base 0 \
	--kernel_offset 0x00008000 \
	--ramdisk_offset 0x01000000 \
	--tags_offset 0x00000100 \
	--dtb_offset 0x01f00000 \
	--kernel "$SRC/arch/arm64/boot/Image.gz" \
	--ramdisk "$WS/output/initramfs/yudi-initramfs.cpio.gz" \
	--dtb "$DTB" \
	--cmdline "$CMDLINE" \
	--output "$IMG"

python3 /opt/tools/avb/avbtool.py add_hash_footer \
	--image "$IMG" \
	--partition_name boot \
	--partition_size 201326592 \
	--algorithm NONE \
	--rollback_index 0

ls -l "$IMG"
python3 "$WS/scripts/stockimg-info.py" "$IMG"
