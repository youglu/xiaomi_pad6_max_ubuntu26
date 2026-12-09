#!/bin/bash
# Rebuild vendor_boot with a proper structure:
#   - header v4, page size 4096
#   - stock vendor ramdisk (recompressed as LZ4 legacy)
#   - dtb section carrying the yudi mainline DTB
#   - AVB hash footer, padded to the 96 MB vendor_boot partition
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/boot
DTB=$SRC/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb
CPIO=/opt/tools/stock-vendor-ramdisk.cpio
RD=/opt/tools/stock-vendor-ramdisk.lz4
IMG=$OUT/vendor_boot-yudi-avb.img
PART_SIZE=100663296     # vendor_boot partition 0x6000000

# Recompress the stock ramdisk as LZ4 legacy, the format ABL expects.
if [ ! -f "$RD" ]; then
	lz4 -l -12 -f "$CPIO" "$RD" >/dev/null
fi

mkbootimg \
	--header_version 4 \
	--pagesize 4096 \
	--vendor_ramdisk "$RD" \
	--dtb "$DTB" \
	--vendor_cmdline "androidboot.hardware=qcom" \
	--vendor_boot "$IMG"

python3 /opt/tools/avb/avbtool.py add_hash_footer \
	--image "$IMG" \
	--partition_name vendor_boot \
	--partition_size $PART_SIZE \
	--algorithm NONE \
	--rollback_index 0

ls -l "$IMG"
python3 "$WS/scripts/stockimg-info.py" "$IMG"
