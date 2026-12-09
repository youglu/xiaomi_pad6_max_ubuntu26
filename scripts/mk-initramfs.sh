#!/bin/bash
# 重建 yudi initramfs：arm64 静态 busybox + 全部内核模块 + 新 init。
# 注意：不能删除旧目录，每次用新目录名（内核对 rm 有限制）。
set -euo pipefail

SRC=/opt/src/linux-sm8450-liuqin
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
ROOT=${ROOT:-/opt/work/initramfs-root3}
KREL=6.17.0-rc1
BB=/opt/tools/bb/usr/bin/busybox
OUT=$WS/output/initramfs/yudi-initramfs.cpio.gz

mkdir -p "$ROOT"/bin "$ROOT"/dev "$ROOT"/proc "$ROOT"/sys "$ROOT"/run \
	"$ROOT"/tmp "$ROOT"/newroot "$ROOT"/lib/modules "$ROOT"/lib/firmware \
	"$ROOT"/etc

cp "$BB" "$ROOT/bin/busybox"
chmod 755 "$ROOT/bin/busybox"
ln -sf busybox "$ROOT/bin/sh"
cp "$WS/linux-yudi/initramfs/init" "$ROOT/init"
chmod 755 "$ROOT/init"

make -C "$SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
	INSTALL_MOD_PATH="$ROOT" modules_install >/tmp/modules_install.log 2>&1
echo "modules 安装完成: $(find "$ROOT/lib/modules" -name '*.ko' | wc -l) 个"
depmod -b "$ROOT" "$KREL"

cd "$ROOT"
find . | cpio -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$OUT"
ls -l "$OUT"
echo "== 内容抽查"
file bin/busybox | cut -c1-110
grep -c 'phy-qcom-qmp-combo\|usb_f_acm' lib/modules/$KREL/modules.dep
