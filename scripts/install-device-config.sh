#!/bin/bash
# 部署 yudi 电源键 / 合盖策略（通过 USB 网络 SSH，无需刷机）。
#
# 用法:
#   scripts/install-device-config.sh
#   DEV=root@192.168.42.2 scripts/install-device-config.sh
#
# 做四件事：
#   1. 安装 logind 策略：短按电源键=待机、长按=关机、合盖=待机
#   2. 写入 GNOME dconf 系统默认值：power-button-action='suspend'
#   3. 禁用 gsd-media-keys：它在 Wayland 下持有 handle-power-key 的 block
#      inhibitor 却抓不到按键，导致电源键行为异常（关机或无响应）
#   4. 安装扬声器 UCM 与 libcanberra-pulse（GNOME 声音设置 Test 按钮依赖）
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
DEV=${DEV:-root@192.168.42.2}
SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)

echo "== 检查设备连接 $DEV"
"${SSH[@]}" "$DEV" true

echo "== 上传 /etc 配置覆盖"
tar -C "$ROOT/device/ubuntu" -czf - etc | "${SSH[@]}" "$DEV" 'tar -C / -xzf -'

echo "== 修正 systemd unit 权限"
"${SSH[@]}" "$DEV" 'chmod 644 /etc/systemd/system/yudi-*.service 2>/dev/null || true'

echo "== 上传电源键守卫脚本"
tar -C "$ROOT/device/ubuntu" -czf - usr/local/sbin/yudi-power-key-guard \
	| "${SSH[@]}" "$DEV" 'tar -C / -xzf -'

echo "== 上传 ALSA UCM（扬声器）"
tar -C "$ROOT/device/ubuntu" -czf - usr/share/alsa | "${SSH[@]}" "$DEV" 'tar -C / -xzf -'

echo "== 确保 libcanberra-pulse（GNOME 声音设置 Test 按钮依赖）"
"${SSH[@]}" "$DEV" \
	'dpkg -s libcanberra-pulse >/dev/null 2>&1 || apt-get install -y --no-install-recommends libcanberra-pulse'

echo "== 应用 dconf 系统默认值"
"${SSH[@]}" "$DEV" 'dconf update'

echo "== 禁用 gsd-media-keys 并停止当前用户实例"
"${SSH[@]}" "$DEV" '
	set -e
	mkdir -p /etc/systemd/user
	ln -sf /dev/null /etc/systemd/user/org.gnome.SettingsDaemon.MediaKeys.service
	for s in $(loginctl list-sessions --no-legend | awk "{print \$1}"); do
		u=$(loginctl show-session "$s" -p Name --value 2>/dev/null || true)
		[ -n "$u" ] || continue
		uid=$(id -u "$u" 2>/dev/null) || continue
		sudo -u "$u" XDG_RUNTIME_DIR=/run/user/$uid \
			systemctl --user stop org.gnome.SettingsDaemon.MediaKeys.service \
			2>/dev/null || true
	done
'

echo "== 确保 suspend / sleep 相关 target 未被 mask"
"${SSH[@]}" "$DEV" \
	'systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target >/dev/null 2>&1 || true'

echo "== 安装并启用电源键守卫（开机自动恢复策略）"
"${SSH[@]}" "$DEV" '
	set -e
	chmod 755 /usr/local/sbin/yudi-power-key-guard
	systemctl daemon-reload
	systemctl enable --now yudi-power-key-guard.service
'

echo "== 重启 logind"
"${SSH[@]}" "$DEV" 'systemctl restart systemd-logind'

echo "== 验证"
"${SSH[@]}" "$DEV" '
	busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
		org.freedesktop.login1.Manager HandlePowerKey HandleLidSwitch
	echo -n "handle-power-key inhibitors: "
	systemd-inhibit --list 2>/dev/null | grep -c "handle-power-key" || true
'
echo "== 完成。短按电源键=待机/唤醒，长按=关机，合盖=待机。"
echo "   注意：gsd-media-keys 被禁用后音量键/媒体键失效。"
