#!/bin/bash
# Step 1/2: locate avbtool and decode the stock vendor ramdisk (lz4 legacy).
set -uo pipefail

ROM=/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/yudi_images_V14.0.6.0.TMHCNXM_13.0/images
AVB=/tmp/android_external_avb-lineage-21.0
cd /tmp

echo "== avb repo tree"
ls -l "$AVB" | head -15
find "$AVB" -maxdepth 1 -type f | head -10

echo "== ramdisk slice"
dd if="$ROM/vendor_boot.img" bs=4096 skip=1 count=8 of=/tmp/rd.raw status=none
for opt in "" "--legacy"; do
	echo "-- lz4 -d $opt"
	lz4 -d -f $opt /tmp/rd.raw /tmp/rd.cpio 2>&1 | tail -1
	if [ -s /tmp/rd.cpio ] && file /tmp/rd.cpio | grep -q 'cpio'; then
		echo "decoded with: '$opt'"
		cpio -itv < /tmp/rd.cpio 2>/dev/null | head -15
		break
	fi
done
file /tmp/rd.cpio
