#!/bin/bash
# 等待设备进入 fastboot 后刷入 boot_a 并重启。
#
# 用法: scripts/flash-boot.sh <boot.img> [boot_a|boot_b]
# 注意: 刷入前请先备份原 boot 分区，确认可回滚。
set -euo pipefail

IMG=${1:?用法: $0 <boot.img> [boot_a|boot_b]}
SLOT=${2:-boot_a}
EXPECT=${EXPECT_SIZE:-201326592}   # 192 MiB

[ -f "$IMG" ] || { echo "镜像不存在: $IMG"; exit 1; }
SIZE=$(stat -c%s "$IMG")
if [ "$SIZE" -ne "$EXPECT" ]; then
    echo "警告: 镜像大小 $SIZE 与分区大小 $EXPECT 不一致"
    read -r -p "继续? [y/N] " a; [ "$a" = y ] || exit 1
fi

echo "等待 fastboot 设备..."
until fastboot devices 2>/dev/null | grep -q fastboot; do sleep 1; done

echo "刷入 $IMG -> $SLOT"
fastboot flash "$SLOT" "$IMG"
fastboot reboot
echo "完成"
