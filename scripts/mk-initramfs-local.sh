#!/bin/bash
# 本地（原生 Linux）构建 yudi initramfs：modules_install → 裁剪依赖闭包 → cpio。
# 取代 WSL 时代的 mk-initramfs-slim.sh（其 FULL 树已随旧环境丢失）。
#
# 用法: scripts/mk-initramfs-local.sh [init 文件名，默认 init]
set -euo pipefail

ROOT=${ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd)}
SRC=$ROOT/linux-sm8450-yudi
# 模块目录名必须与已编译 Image 的 kernelrelease 一致。
# 提交 DTS 等改动会改变 git HEAD，从而改变 make kernelrelease；
# 若 Image 是旧 HEAD 构建的，必须显式指定 KREL，否则内核找不到模块
# （表现为开机黑屏、USB 无设备）。可用 strings Image.gz 查出版本号。
KREL=${KREL:-$(make -s -C "$SRC" kernelrelease ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- 2>/dev/null | tail -1)}
STAGE=/tmp/yudi-initramfs-$$
OUT=${OUT:-$ROOT/output/initramfs/yudi-initramfs.cpio.gz}
BUSYBOX=${BUSYBOX:-/run/media/youg/diskE1/roms/yudi/ubuntu/rootfs/usr/bin/busybox}

# 需要的模块（依赖闭包自动补齐）
NEED="phy-snps-eusb2 phy-qcom-qmp-combo phy-qcom-qmp-ufs phy-qcom-qmp-pcie phy-qcom-eusb2-repeater phy-qcom-i2c-eusb2-repeater ufs_qcom pwrseq-core pwrseq-qcom-wcn pci-pwrctrl-core pci-pwrctrl-pwrseq
libarc4 rfkill cfg80211 mac80211 mhi mhi-pci-generic qrtr qrtr-mhi ath11k ath11k_pci
michael_mic cmac ccm gcm ctr
libcomposite u_serial usb_f_acm usb_f_rndis
msm gpucc-sm8450 panel-xiaomi-m80 ktz8866 backlight gpi spi-geni-qcom novatek-nt36532-spi
i2c-qcom-geni spi-geni-qcom
pmic_glink qcom_battmgr qcom_pmic_typec ucsi ps5169
qcom-spmi-adc5 qcom-spmi-temp-alarm
rtc-pm8xxx"

echo "== modules_install -> $STAGE (kernelrelease=$KREL)"
make -C "$SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
     INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install >/dev/null

FULL=$STAGE
SLIM=$STAGE-slim

: > "$STAGE/need.txt"
for m in $NEED; do
	modprobe -d "$FULL" -S "$KREL" --show-depends "$m" 2>/dev/null |
		awk '/^insmod/ {print $2}' >> "$STAGE/need.txt" || true
done
sort -u "$STAGE/need.txt" -o "$STAGE/need.txt"
echo "依赖闭包: $(wc -l < "$STAGE/need.txt") 个模块"

mkdir -p "$SLIM"/{bin,dev,proc,sys,run,tmp,newroot,etc} "$SLIM/lib/modules/$KREL"
cp "$BUSYBOX" "$SLIM/bin/busybox"
chmod 755 "$SLIM/bin/busybox"
file -b "$SLIM/bin/busybox" | grep -q "ARM aarch64.*statically" || {
	echo "error: busybox 不是 arm64 静态二进制" >&2; exit 1; }
ln -sf busybox "$SLIM/bin/sh"
cp "$ROOT/linux-yudi/initramfs/${1:-init}" "$SLIM/init"
chmod 755 "$SLIM/init"

# GPU 固件（a730_sqe.fw / a730_zap.mbn，从设备 /vendor/firmware 提取）
if [ -d "$ROOT/linux-yudi/initramfs/firmware" ]; then
	mkdir -p "$SLIM/lib/firmware"
	cp -r "$ROOT/linux-yudi/initramfs/firmware/." "$SLIM/lib/firmware/"
fi

MODDIR=$SLIM/lib/modules/$KREL
while read -r ko; do
	rel=${ko#"$FULL/lib/modules/$KREL/"}
	mkdir -p "$MODDIR/$(dirname "$rel")"
	cp "$ko" "$MODDIR/$rel"
done < "$STAGE/need.txt"
for f in modules.builtin modules.builtin.modinfo modules.alias modules.order; do
	[ -e "$FULL/lib/modules/$KREL/$f" ] && cp "$FULL/lib/modules/$KREL/$f" "$MODDIR/$f"
done
depmod -b "$SLIM" "$KREL"

mkdir -p "$(dirname "$OUT")"
cd "$SLIM"
find . | cpio -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$OUT"
cd /
rm -rf "$STAGE" "$SLIM"

echo "== 产物: $OUT ($(stat -c %s "$OUT") bytes)"
echo "== 模块数: $(find "$MODDIR/kernel" -name '*.ko' | wc -l)"
grep -E 'phy-qcom-qmp-combo|usb_f_acm|panel-xiaomi-m80' "$MODDIR/modules.dep" | cut -d: -f1
