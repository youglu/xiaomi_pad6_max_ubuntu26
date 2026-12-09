#!/bin/bash
# Patch the stock vendor_boot in place: replace the DTB at 0x14F2000 with the
# yudi mainline DTB and re-add an unsigned AVB hash footer.
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/boot
STOCK=/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img
DTB=$SRC/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb
IMG=$OUT/vendor_boot-yudi-patched.img

DTB_OFF=0x14F2000        # from the layout analysis
DTB_MAX=480776
AVB0_OFF=0x1B1A000       # old vbmeta block, dropped before re-signing
PART_SIZE=100663296

DTB_SIZE=$(stat -c%s "$DTB")
if [ "$DTB_SIZE" -gt "$DTB_MAX" ]; then
	echo "DTB too large: $DTB_SIZE > $DTB_MAX"
	exit 1
fi

head -c $((AVB0_OFF)) "$STOCK" > "$IMG"
dd if="$DTB" of="$IMG" bs=1 seek=$((DTB_OFF)) conv=notrunc status=none
# zero the remainder of the original dtb slot
dd if=/dev/zero of="$IMG" bs=1 seek=$((DTB_OFF + DTB_SIZE)) \
	count=$((DTB_MAX - DTB_SIZE)) conv=notrunc status=none

python3 /opt/tools/avb/avbtool.py add_hash_footer \
	--image "$IMG" \
	--partition_name vendor_boot \
	--partition_size $PART_SIZE \
	--algorithm NONE \
	--rollback_index 0

echo "dtb size: $DTB_SIZE"
ls -l "$IMG"
python3 "$WS/scripts/stockimg-info.py" "$IMG"
