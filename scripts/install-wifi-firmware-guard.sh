#!/usr/bin/env bash
# 部署 WCN6855 厂商固件保护（校验 / 自愈）。
#
# 作用：把 5G 校准所需的本机厂商固件登记为参考副本，并安装
#       systemd 开机自检与 APT 钩子；此后任何 linux-firmware 升级或
#       手动拷贝覆盖，都会自动还原回厂商版本。
#
# 前置条件：设备 /lib/firmware/ath11k/WCN6855/hw2.0 已是本机厂商固件
#           （部署方法见 docs/NETWORK-config.md「5G 弱信号修复」）。
#
# 用法:
#   scripts/install-wifi-firmware-guard.sh
#   DEV=root@192.168.9.170 scripts/install-wifi-firmware-guard.sh
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
DEV=${DEV:-root@192.168.9.170}
SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)

# 厂商固件（HSP2.0.c2 / 本机 BDF / regdb_xiaomi）压缩文件的 sha256
AMSS=11fe95222c8d7985ab3a102527efa3e0c5cddedce8c00c531ef8c525bb1d3143
M3=3475ffceaac7bd6f172d9c54767f95764ccc9195f4a62a84607d339dc9916dff
BOARD=7b1030b07c5e2e686c9957e7c20fe4d6f891921b3929be065dd1185f738fa0f7
REGDB=eb7fdfa7b4d35d11ef53604f5f5281a360d55646d7ed377a1d0a0290938ac9b5

echo "== 检查设备连接 $DEV"
"${SSH[@]}" "$DEV" true

echo "== 校验设备固件并建立参考副本"
"${SSH[@]}" "$DEV" "bash -s -- $AMSS $M3 $BOARD $REGDB" <<'EOF'
set -e
FW=/lib/firmware/ath11k/WCN6855/hw2.0
REF=/usr/local/lib/yudi-wifi-firmware

check() {
	if ! printf '%s  %s\n' "$2" "$FW/$1" | sha256sum -c - >/dev/null 2>&1; then
		echo "ERROR: $FW/$1 不是本机厂商版本，请先按 docs/NETWORK-config.md 部署固件" >&2
		exit 1
	fi
}
check amss.bin.zst "$1"
check m3.bin.zst "$2"
check board-2.bin.zst "$3"
check regdb.bin.zst "$4"

install -d -m 755 "$REF"
for f in amss.bin.zst m3.bin.zst board-2.bin.zst regdb.bin.zst; do
	cp -f "$FW/$f" "$REF/$f"
done
echo "reference copies: $(ls "$REF" | tr '\n' ' ')"
EOF

echo "== 上传脚本 / APT 钩子 / systemd 服务"
tar -C "$ROOT/device/ubuntu" -czf - \
	usr/local/sbin/yudi-wifi-firmware-guard \
	etc/apt/apt.conf.d/99-yudi-wifi-firmware \
	etc/systemd/system/yudi-wifi-firmware-guard.service \
	| "${SSH[@]}" "$DEV" 'tar -C / -xzf -'

echo "== 启用开机自检并立即执行一次"
"${SSH[@]}" "$DEV" '
	set -e
	chmod 755 /usr/local/sbin/yudi-wifi-firmware-guard
	systemctl daemon-reload
	systemctl enable --now yudi-wifi-firmware-guard.service
	/usr/local/sbin/yudi-wifi-firmware-guard
	echo "service: $(systemctl is-enabled yudi-wifi-firmware-guard.service)"
	apt-config dump | grep -q yudi-wifi-firmware-guard && echo "apt hook: OK"
'

echo "完成"
