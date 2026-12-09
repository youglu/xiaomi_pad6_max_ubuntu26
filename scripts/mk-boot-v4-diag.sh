#!/bin/bash
# v4 boot 镜像：本机工具链版（替代 WSL 时代的 mk-boot-avb.sh）。
# 11-26 实测结论：本机 BL 只接受 header v4 + AVB footer + 填满 192MB 的 boot；
# v4 无 DTB 字段，DTB 由 vendor_boot 提供 —— 与 vendor_boot 注入实验配套。
set -euo pipefail

ROOT=${ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd)}
SRC=${SRC:-$ROOT/linux-sm8450-yudi}
OUT=${OUT:-$ROOT/output/boot/boot-yudi-v4-diag.img}
MKBOOTIMG=${MKBOOTIMG:-$ROOT/tools/aosp-mkbootimg/mkbootimg.py}
AVBTOOL=${AVBTOOL:-python3 $ROOT/tools/avb/avbtool.py}
RAMDISK=${RAMDISK:-$ROOT/output/initramfs/yudi-initramfs.cpio.gz}
PART_SIZE=201326592      # boot 分区 192 MiB

# 与 vendor_boot 注入的 diag DTB bootargs 一致（ABL 会拼接 DT bootargs + 此处）。
CMDLINE="earlycon=simplefb keep_bootcon console=drm_log console=tty0 initcall_blacklist=simplefb_driver_init initcall_debug ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused rootwait panic=0 panic_on_oops=1 hung_task_panic=1 softlockup_panic=1 watchdog_thresh=5 nokaslr kpti=0"

[ -r "$SRC/arch/arm64/boot/Image.gz" ] || { echo "error: Image.gz missing" >&2; exit 1; }
[ -r "$RAMDISK" ] || { echo "error: ramdisk missing" >&2; exit 1; }

# 与 11-26 已验证可被 BL 接受的 mk-boot-avb.sh 完全同构（v4 + kernel + ramdisk）
python3 "$MKBOOTIMG" \
	--header_version 4 \
	--pagesize 4096 \
	--kernel "$SRC/arch/arm64/boot/Image.gz" \
	--ramdisk "$RAMDISK" \
	--cmdline "$CMDLINE" \
	--output "$OUT"

$AVBTOOL add_hash_footer \
	--image "$OUT" \
	--partition_name boot \
	--partition_size $PART_SIZE \
	--algorithm NONE \
	--rollback_index 0

# 填满分区（11-26 结论：必须填满，否则 BL 拒绝）
truncate -s $PART_SIZE "$OUT"

ls -l "$OUT"
echo "cmdline: $CMDLINE"
