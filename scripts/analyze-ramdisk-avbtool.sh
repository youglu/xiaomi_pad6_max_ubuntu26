#!/bin/bash
# Analyse the stock vendor ramdisk and try to obtain avbtool.
set -uo pipefail

ROM=/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/yudi_images_V14.0.6.0.TMHCNXM_13.0/images
cd /tmp

echo "== vendor ramdisk"
dd if="$ROM/vendor_boot.img" bs=4096 skip=1 count=8 of=vb-rd.img status=none
lz4 -d -f vb-rd.img vb-rd.cpio 2>&1 | tail -2
file vb-rd.cpio
cpio -itv < vb-rd.cpio 2>/dev/null | head -15

echo "== avbtool"
for u in \
	https://raw.githubusercontent.com/cfig/Android_boot_image_editor/master/tools/avbtool/avbtool.py \
	https://raw.githubusercontent.com/aosp-mirror/platform_external_avb/master/avbtool \
	https://raw.githubusercontent.com/LineageOS/android_external_avb/lineage-21.0/avbtool
do
	echo "trying $u"
	if curl -sSL --max-time 30 -o /tmp/avbtool.py "$u"; then
		if head -2 /tmp/avbtool.py | grep -q 'python'; then
			echo "OK: $(wc -l < /tmp/avbtool.py) lines"
			break
		fi
	fi
done
ls -l /tmp/avbtool.py 2>/dev/null
