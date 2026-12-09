#!/bin/bash
# 从已安装全部模块的根目录裁剪出最小模块集，重新打包 initramfs。
set -euo pipefail

FULL=/opt/work/initramfs-root3
SLIM=${SLIM:-/opt/work/initramfs-slim1}
KREL=6.17.0-rc1
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
OUT=$WS/output/initramfs/yudi-initramfs.cpio.gz

# 需要的模块（不存在会被跳过）
NEED="phy-qcom-qmp-combo phy-qcom-qmp-ufs phy-qcom-eusb2-repeater ufs_qcom
libcomposite u_serial usb_f_acm
msm panel-novatek-nt36532 ktz8866 backlight
i2c-qcom-geni spi-geni-qcom
pmic_glink qcom_battmgr qcom_pmic_typec ucsi
qcom-spmi-adc5 qcom-spmi-temp-alarm"

: > /tmp/need-paths.txt
for m in $NEED; do
	modprobe -d "$FULL" -S "$KREL" --show-depends "$m" 2>/dev/null |
		awk '/^insmod/ {print $2}' >> /tmp/need-paths.txt || true
done
sort -u /tmp/need-paths.txt -o /tmp/need-paths.txt
echo "依赖闭包: $(wc -l < /tmp/need-paths.txt) 个模块"

mkdir -p "$SLIM"/bin "$SLIM"/dev "$SLIM"/proc "$SLIM"/sys "$SLIM"/run \
	"$SLIM"/tmp "$SLIM"/newroot "$SLIM"/lib/modules "$SLIM"/etc
cp "$FULL/bin/busybox" "$SLIM/bin/busybox"
chmod 755 "$SLIM/bin/busybox"
ln -sf busybox "$SLIM/bin/sh"
cp "$WS/linux-yudi/initramfs/${INIT_NAME:-init}" "$SLIM/init"
chmod 755 "$SLIM/init"

MODDIR=$SLIM/lib/modules/$KREL
mkdir -p "$MODDIR"
while read -r ko; do
	rel=${ko#"$FULL/lib/modules/$KREL/"}
	mkdir -p "$MODDIR/$(dirname "$rel")"
	cp "$ko" "$MODDIR/$rel"
done < /tmp/need-paths.txt
for f in modules.builtin modules.builtin.modinfo modules.alias modules.order; do
	[ -e "$FULL/lib/modules/$KREL/$f" ] && cp "$FULL/lib/modules/$KREL/$f" "$MODDIR/$f"
done
depmod -b "$SLIM" "$KREL"

cd "$SLIM"
find . | cpio -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$OUT"
ls -l "$OUT"
echo "== 模块数: $(find "$MODDIR/kernel" -name '*.ko' | wc -l)"
echo "== busybox: $(file -b bin/busybox | cut -c1-40)"
grep -E 'phy-qcom-qmp-combo|usb_f_acm|panel-novatek' "$MODDIR/modules.dep" | cut -d: -f1
