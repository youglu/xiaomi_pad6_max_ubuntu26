#!/bin/bash
# Fetch avbtool via codeload (raw.githubusercontent is blocked) and locate the
# lz4 vendor ramdisk inside the stock vendor_boot image.
set -uo pipefail

ROM=/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/yudi_images_V14.0.6.0.TMHCNXM_13.0/images
cd /tmp

echo "== fetch avb tools"
curl -sSL --max-time 120 -o /tmp/avb.tar.gz \
	https://codeload.github.com/LineageOS/android_external_avb/tar.gz/refs/heads/lineage-21.0
ls -l /tmp/avb.tar.gz
tar -xzf /tmp/avb.tar.gz -C /tmp 2>/dev/null
find /tmp -maxdepth 2 -name 'avbtool' -type f | head -3

echo "== locate lz4 magic in vendor_boot"
python3 - <<'EOF'
data = open("/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img", "rb").read(200000)
magic = b"\x02\x21\x4c\x18"
offs = []
i = data.find(magic)
while i != -1 and len(offs) < 5:
    offs.append(i)
    i = data.find(magic, i + 1)
print("lz4 offsets:", offs)
EOF
