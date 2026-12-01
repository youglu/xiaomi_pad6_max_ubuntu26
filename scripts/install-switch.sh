#!/bin/bash
# 把 Ubuntu 端切换脚本与镜像库部署到 yudi（通过 USB 网络 SSH）。
#
# 用法:
#   scripts/install-switch.sh
#   DEV=root@192.168.42.2 UB=<ubuntu-boot.img> AN=<android-boot.img> scripts/install-switch.sh
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
DEV=${DEV:-root@192.168.42.2}
UB=${UB:-$ROOT/../output/boot/boot-yudi-v84-btaddr.img}
AN=${AN:-/run/media/youg/diskE1/yudi_bl_backup/boot_a.img}
SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)
SCP=(scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)

[ -f "$UB" ] || { echo "缺少 Ubuntu boot 镜像: $UB" >&2; exit 1; }
[ -f "$AN" ] || { echo "缺少 Android boot 镜像: $AN" >&2; exit 1; }

echo "== 检查设备连接 $DEV"
"${SSH[@]}" "$DEV" true

echo "== 上传切换脚本与桌面项"
"${SCP[@]}" "$ROOT/device/ubuntu/usr/local/sbin/yudi-switch" "$DEV:/tmp/yudi-switch"
"${SCP[@]}" "$ROOT/device/ubuntu/usr/local/share/applications/yudi-reboot-to-android.desktop" \
	"$DEV:/tmp/yudi-reboot-to-android.desktop"

echo "== 安装到 /usr/local 并创建镜像库目录"
"${SSH[@]}" "$DEV" '
	set -e
	install -m 755 /tmp/yudi-switch /usr/local/sbin/yudi-switch
	mkdir -p /usr/local/share/applications
	install -m 644 /tmp/yudi-reboot-to-android.desktop /usr/local/share/applications/
	mkdir -p /var/lib/yudi-switch/ubuntu /var/lib/yudi-switch/android
	update-desktop-database /usr/local/share/applications 2>/dev/null || true
	echo "rootfs 可用空间:"; df -h / | tail -1
'

echo "== 上传镜像（$UB -> ubuntu, $AN -> android）"
"${SSH[@]}" "$DEV" 'cat > /var/lib/yudi-switch/ubuntu/boot.img' <"$UB"
"${SSH[@]}" "$DEV" 'cat > /var/lib/yudi-switch/android/boot.img' <"$AN"

echo "== 生成 SHA256SUMS 并检查状态"
"${SSH[@]}" "$DEV" '
	set -e
	cd /var/lib/yudi-switch/ubuntu && sha256sum boot.img > SHA256SUMS
	cd /var/lib/yudi-switch/android && sha256sum boot.img > SHA256SUMS
	/usr/local/sbin/yudi-switch status
	ls -l /var/lib/yudi-switch/*/boot.img
'

echo "== 完成。桌面搜索“重启到 Android”即可使用。"
