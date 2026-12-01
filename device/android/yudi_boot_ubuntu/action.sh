#!/system/bin/sh
# yudi_boot_ubuntu —— Android -> Ubuntu 一键切换
#
# 由 Magisk 管理器中本模块的“操作”按钮执行（也可在终端运行
# sh /data/adb/modules/yudi_boot_ubuntu/action.sh）。
#
# 流程：读取 Ubuntu boot 镜像 → SHA256 校验 → 确认 boot_a 当前是已知的
# Android 镜像 → 写入 → 回读比对 → 失败回滚 → 重启。任何一步失败都不重启。
set -u

MODDIR=${0%/*}
MNT=/mnt/yudi-switch
BOOT=/dev/block/by-name/boot_a
LOG="$MODDIR/switch.log"

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$LOG" 2>/dev/null; }
say() { printf '%s\n' "$*"; log "$*"; }
die() { printf '错误: %s\n' "$*" >&2; log "die: $*"; exit 1; }

[ "$(id -u)" = 0 ] || die "需要 root 权限"
[ -b "$BOOT" ] || die "找不到 boot_a 分区"

BOOT_BYTES=$(blockdev --getsize64 "$BOOT" 2>/dev/null) || die "无法读取 boot_a 大小"

u32_at() { # <file> <offset>
	set -- $(dd if="$1" bs=1 skip="$2" count=4 2>/dev/null | od -An -tu1)
	[ "$#" = 4 ] || return 1
	printf '%s\n' "$(($1 + $2 * 256 + $3 * 65536 + $4 * 16777216))"
}

# Ubuntu: header v2/page 4096/header 1660/带 DTB；Android: v3(1580) 或 v4(1584)
classify() {
	c_magic=$(dd if="$1" bs=8 count=1 2>/dev/null)
	[ "$c_magic" = "ANDROID!" ] || { echo unknown; return 0; }
	c_ver=$(u32_at "$1" 40) || { echo unknown; return 0; }
	c_kernel=$(u32_at "$1" 8) || { echo unknown; return 0; }
	[ "${c_kernel:-0}" -gt 0 ] || { echo unknown; return 0; }
	case $c_ver in
	2)
		c_page=$(u32_at "$1" 36) || c_page=
		c_head=$(u32_at "$1" 1644) || c_head=
		c_dtb=$(u32_at "$1" 1648) || c_dtb=0
		if [ "$c_page" = 4096 ] && [ "$c_head" = 1660 ] && [ "${c_dtb:-0}" -gt 0 ]; then
			echo ubuntu; return 0
		fi
		;;
	3|4)
		c_head=$(u32_at "$1" 20) || c_head=
		if { [ "$c_ver" = 3 ] && [ "$c_head" = 1580 ]; } ||
		   { [ "$c_ver" = 4 ] && [ "$c_head" = 1584 ]; }; then
			echo android; return 0
		fi
		;;
	esac
	echo unknown
}

sha_of_file() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
sha_of_boot() {
	dd if="$BOOT" bs=1048576 count=$((BOOT_BYTES / 1048576)) 2>/dev/null |
		sha256sum | cut -d' ' -f1
}

# 镜像库：优先使用 yudi-root 上的（与 Ubuntu 侧共用），失败则用模块内置
STORE=
if mkdir -p "$MNT" 2>/dev/null &&
   mount -t ext4 -o ro,noload /dev/block/by-name/yudi-root "$MNT" 2>/dev/null; then
	STORE=$MNT
	MOUNTED=1
	say "镜像库: yudi-root (/var/lib/yudi-switch)"
else
	STORE=$MODDIR/images
	MOUNTED=0
	say "镜像库: 模块内置 $STORE"
fi

UB_IMG=$STORE/ubuntu/boot.img
AN_IMG=$STORE/android/boot.img
[ -f "$UB_IMG" ] || UB_IMG=$MODDIR/images/ubuntu/boot.img
[ -f "$AN_IMG" ] || AN_IMG=$MODDIR/images/android/boot.img
[ -f "$UB_IMG" ] || die "找不到 Ubuntu boot 镜像"
[ -f "$AN_IMG" ] || die "找不到 Android boot 镜像"

check_sum() { # <image> <sums file>
	[ -f "$2" ] || return 0
	want=$(awk 'NF >= 2 { print $1; exit }' "$2" 2>/dev/null)
	[ -n "$want" ] || return 0
	got=$(sha_of_file "$1")
	[ "$want" = "$got" ] || die "$(basename "$1") SHA256 校验失败"
}
check_sum "$UB_IMG" "$(dirname "$UB_IMG")/SHA256SUMS"
check_sum "$AN_IMG" "$(dirname "$AN_IMG")/SHA256SUMS"

[ "$(stat -c %s "$UB_IMG")" = "$BOOT_BYTES" ] || die "Ubuntu 镜像大小与 boot_a 不一致"
[ "$(stat -c %s "$AN_IMG")" = "$BOOT_BYTES" ] || die "Android 镜像大小与 boot_a 不一致"
[ "$(classify "$UB_IMG")" = ubuntu ] || die "Ubuntu 镜像类型识别失败"
[ "$(classify "$AN_IMG")" = android ] || die "Android 镜像类型识别失败"

say "读取 boot_a 当前内容 ..."
LIVE=$(sha_of_boot)
UB_SHA=$(sha_of_file "$UB_IMG")
AN_SHA=$(sha_of_file "$AN_IMG")

if [ "$LIVE" = "$UB_SHA" ]; then
	say "boot_a 已经是 Ubuntu，无需切换"
	[ "$MOUNTED" = 1 ] && umount "$MNT" 2>/dev/null
	exit 0
fi
if [ "$LIVE" != "$AN_SHA" ]; then
	die "boot_a 当前内容不是已知的 Android 镜像（可能被手动刷写）。请先从 Ubuntu 侧 import-android 更新镜像库"
fi

RO_WAS=$(blockdev --getro "$BOOT" 2>/dev/null)
[ "$RO_WAS" = 1 ] && blockdev --setrw "$BOOT" 2>/dev/null
[ "$(blockdev --getro "$BOOT" 2>/dev/null)" = 0 ] || die "boot_a 仍为只读，无法写入"

say "写入 Ubuntu boot 到 boot_a ..."
if ! dd if="$UB_IMG" of="$BOOT" bs=1048576 conv=notrunc 2>/dev/null; then
	say "写入失败，回滚 Android 镜像"
	dd if="$AN_IMG" of="$BOOT" bs=1048576 conv=notrunc 2>/dev/null
	sync
	die "写入失败，未重启"
fi
sync

if [ "$(sha_of_boot)" != "$UB_SHA" ]; then
	say "回读校验失败，回滚 Android 镜像"
	dd if="$AN_IMG" of="$BOOT" bs=1048576 conv=notrunc 2>/dev/null
	sync
	die "回读校验失败，未重启"
fi

[ "$RO_WAS" = 1 ] && blockdev --setro "$BOOT" 2>/dev/null
[ "$MOUNTED" = 1 ] && umount "$MNT" 2>/dev/null

log "switch android -> ubuntu done, rebooting"
say "校验通过，正在重启到 Ubuntu"
sync
reboot
