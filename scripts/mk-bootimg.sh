#!/bin/bash
# Build the yudi rescue initramfs and boot.img inside WSL2.
# Usage: bash /mnt/d/mobile_flush/xiaomipad6max/ubuntu/scripts/mk-bootimg.sh
set -euo pipefail

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output
STAMP=$(date +%Y%m%d-%H%M%S)
STAGE=/opt/stage/initramfs-$STAMP
CROSS=aarch64-linux-gnu-
ARCH=arm64

KVER=$(make -s -C "$SRC" ARCH=$ARCH kernelrelease)
echo "== kernel release: $KVER"

echo "== installing modules into staging"
make -C "$SRC" ARCH=$ARCH CROSS_COMPILE=$CROSS INSTALL_MOD_PATH="$STAGE" \
	INSTALL_MOD_STRIP=1 modules_install > /dev/null

# Keep only what the rescue image needs: DRM/MSM + panel + backlight + input,
# USB-C stack, power/regulator, and the Qualcomm platform glue they depend on.
python3 "$WS/scripts/prune-modules.py" "$STAGE"

depmod -b "$STAGE" "$KVER"

echo "== staging module count: $(find "$STAGE/lib/modules" -name '*.ko' | wc -l)"

mkdir -p "$STAGE/bin" "$STAGE/dev" "$STAGE/proc" "$STAGE/sys" "$STAGE/run"
cp /bin/busybox "$STAGE/bin/busybox"
cp "$WS/linux-yudi/initramfs/init" "$STAGE/init"
chmod +x "$STAGE/init"

echo "== packing initramfs"
( cd "$STAGE" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 > /tmp/yudi-initramfs.cpio.gz )
ls -l /tmp/yudi-initramfs.cpio.gz

mkdir -p "$OUT/initramfs" "$OUT/boot"
cp /tmp/yudi-initramfs.cpio.gz "$OUT/initramfs/"

# Header v4 matches the stock GKI boot image layout; the ramdisk is separate
# from vendor_boot, which keeps this image bootable via `fastboot boot`.
mkbootimg \
	--header_version 4 \
	--kernel "$SRC/arch/arm64/boot/Image.gz" \
	--ramdisk /tmp/yudi-initramfs.cpio.gz \
	--cmdline "console=ttyMSM0,115200n8 earlycon root=/dev/ram0 rw panic=10" \
	--output "$OUT/boot/boot-yudi-rescue.img"

ls -l "$OUT/boot/boot-yudi-rescue.img"

# Header v2 variant with the yudi DTB appended. `fastboot boot` on devices with
# a separate vendor_boot partition normally takes the DTB from vendor_boot, so
# this variant keeps the image self contained for the first boot test.
mkbootimg \
	--header_version 2 \
	--kernel "$SRC/arch/arm64/boot/Image.gz" \
	--ramdisk /tmp/yudi-initramfs.cpio.gz \
	--dtb "$SRC/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb" \
	--cmdline "console=ttyMSM0,115200n8 earlycon root=/dev/ram0 rw panic=10" \
	--output "$OUT/boot/boot-yudi-rescue-dtb.img"

ls -l "$OUT/boot/boot-yudi-rescue-dtb.img"
echo "== done"
