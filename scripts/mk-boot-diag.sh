#!/bin/bash
# 组装 yudi 诊断 boot 镜像：主线内核 + stock capep dtb-03(带 simplefb overlay) + 我们的 initramfs。
#
# 目的：拿到第一个能看见的日志通道。
#   真机实验已证实 stock dtb-03 会让 ABL 正常初始化显示并画出 Logo，
#   而主线内核在同一 DT 下死挂 —— 加上 simplefb earlycon 后，死挂点
#   之前的所有内核输出都会直接画在屏幕上。
#
# 必须在有 mkbootimg / avbtool 的环境运行（WSL2）。
#
# 用法:
#   scripts/mk-boot-diag.sh
#
# 环境变量：
#   SRC        内核树，默认 /opt/src/linux-sm8450-liuqin
#   WS         工作区，默认 /mnt/d/mobile_flush/xiaomipad6max/ubuntu
#   DTB        诊断 DTB，默认 $WS/output/boot/dtb-03-diag.dtb
#   RAMDISK    initramfs，默认 $WS/output/initramfs/yudi-initramfs.cpio.gz
#   OUT        输出镜像，默认 $WS/output/boot/boot-yudi-diag.img
#
# 本脚本只生成镜像，绝不执行 fastboot flash。写入 boot 分区需另行审批。
set -euo pipefail

ROOT=${ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd)}
SRC=${SRC:-$ROOT/linux-sm8450-yudi}
WS=${WS:-$ROOT}
DTB=${DTB:-$WS/output/boot/dtb-03-diag.dtb}
RAMDISK=${RAMDISK:-$WS/output/initramfs/yudi-initramfs.cpio.gz}
OUT=${OUT:-$WS/output/boot/boot-yudi-diag.img}
MKBOOTIMG=${MKBOOTIMG:-$WS/tools/aosp-mkbootimg/mkbootimg.py}
AVBTOOL=${AVBTOOL:-$WS/tools/avb/avbtool.py}
PARTITION_SIZE=${PARTITION_SIZE:-201326592}   # boot 分区 192 MiB
# NO_DTB=1：不向 boot 镜像写 DTB，迫使 ABL 使用 vendor_boot 的基础 DTB + dtbo。
# 2026-11-29 推论：ABL 把 boot 分区 DTB 原样传给内核但不套 dtbo，缺 overlay 节点
# 导致内核在 parse_early_param() 之前就死 —— v4 实验（无 DTB）是唯一跑到 panic 的组合。
NO_DTB=${NO_DTB:-0}

# cmdline 必须与 DT 里的 /chosen/bootargs 完全一致，直接从 overlay 产物读取，
# 避免两处各写一份导致漂移（liuqin 的 build-bootimg.sh 在漂移时直接 fail）。
CMDLINE_FILE="${DTB%.dtb}.cmdline"
if [ ! -s "$CMDLINE_FILE" ]; then
    echo "error: missing $CMDLINE_FILE —— 先运行 scripts/mk-diag-boot.sh" >&2
    exit 1
fi
CMDLINE=$(cat "$CMDLINE_FILE")

for input in "$RAMDISK" "$SRC/arch/arm64/boot/Image.gz"; do
    [ -r "$input" ] || { echo "error: required input unavailable: $input" >&2; exit 1; }
done
if [ "$NO_DTB" = 0 ]; then
    [ -r "$DTB" ] || { echo "error: required input unavailable: $DTB" >&2; exit 1; }
    DTB_ARG=(--dtb "$DTB" --dtb_offset 0x01f00000)
else
    DTB_ARG=()
fi

# 内核必须把 simplefb earlycon 编译进去（=y）。=m 或 not set 都拿不到早期日志，
# 而这正是本镜像的唯一目的，所以在此断言而不是等到真机上发现屏幕空白。
KCFG="$SRC/.config"
if [ -r "$KCFG" ]; then
    if ! grep -q '^CONFIG_SERIAL_EARLYCON_SIMPLEFB=y' "$KCFG"; then
        echo "error: 内核未启用 CONFIG_SERIAL_EARLYCON_SIMPLEFB=y" >&2
        echo "       earlycon=simplefb 会静默无效，屏幕仍然全黑。" >&2
        echo "       先执行: scripts/apply-config.sh（或手动合并 linux-yudi/config/yudi.config）" >&2
        echo "       然后重编内核。设 SKIP_KCFG_CHECK=1 可跳过本检查。" >&2
        [ "${SKIP_KCFG_CHECK:-0}" = 1 ] || exit 1
    fi
fi

python3 "$MKBOOTIMG" \
    --header_version 2 \
    --pagesize 4096 \
    --base 0 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x01000000 \
    --tags_offset 0x00000100 \
    --kernel "$SRC/arch/arm64/boot/Image.gz" \
    --ramdisk "$RAMDISK" \
    "${DTB_ARG[@]}" \
    --cmdline "$CMDLINE" \
    --output "$OUT"

python3 "$AVBTOOL" add_hash_footer \
    --image "$OUT" \
    --partition_name boot \
    --partition_size "$PARTITION_SIZE" \
    --algorithm NONE \
    --rollback_index 0

echo "diag boot image: $OUT ($(stat -c %s "$OUT") bytes)"
echo "  dtb    : $DTB"
echo "  cmdline: $CMDLINE"
echo
echo "下一步（需用户明确批准后执行）："
echo "  fastboot flash boot_a $OUT"
echo "恢复方式：fastboot flash boot_a <原厂 boot 镜像>（原厂包 /run/media/youg/diskE1/roms/yudi/yudi_images_mui14.tgz）"
