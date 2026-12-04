# yudi Ubuntu 故障排查

按症状索引。每条都包含**证据来源**与**修复方法**，避免凭经验猜测。

## 1. 刷入后黑屏，USB 无设备，SSH 不通

**现象**：开机黑屏，电脑 `lsusb` 看不到设备，无法获取任何日志。

**根因**：initramfs 的模块目录名与内核 `kernelrelease` 不一致。内核按
`/lib/modules/$(uname -r)` 找模块，目录名不对时所有模块加载失败，包括
UFS、USB gadget、显示，于是连日志都没有。

**为什么会不一致**：提交 DTS 等改动会改变 git HEAD，`make kernelrelease`
随之变化；而 `Image.gz` 仍是旧 HEAD 构建的。重建 initramfs 时模块被装进
新版本目录。

**确认方法**：

```bash
# 运行中系统
uname -r
# 解包两个 initramfs 对比目录名
ls lib/modules/
# 检查模块实际 vermagic
modinfo -F vermagic lib/modules/*/kernel/drivers/gpu/drm/panel/panel-xiaomi-m80.ko
```

**修复**：

- 构建时显式指定 `KREL`（见 `docs/INSTALL-QUICKSTART.md` 4.3）
- 或基于**已验证 initramfs** 解包、只替换 `init` 脚本后重新打包

## 2. 有小米 logo，之后黑屏，没有企鹅/日志，但能进桌面

**根因**：DTS 的 `/chosen/bootargs` 硬编码了
`initcall_blacklist=simplefb_driver_init`，simplefb 驱动被禁用；同时
`earlycon=simplefb` 实际输出到无效地址（`I/O port 0x0`）。结果 msm/fbcon
接管前屏幕全黑。

**证据**：

```bash
dmesg | head -5
# 可见 Kernel command line 前半段来自 DTB，包含 initcall_blacklist
dmesg | grep -c "blacklisting initcall simplefb_driver_init"   # 1
dtc -I dtb -O dts <dtb> | grep bootargs
```

注意：DTB 的 `bootargs` 与 boot 镜像 cmdline 会**拼接**，且 DTB 部分在前。
只改 mkbootimg 的 `--cmdline` 无法移除 blacklist。

**修复**：从 DTS 的 `/chosen/bootargs` 删除 `initcall_blacklist=simplefb_driver_init`，
重新编译 DTB（v91 已做）。若 no 效果，检查是否还有第二处 cmdline 来源。

**另一个相关优化**：fbcon 接管时间取决于显示模块加载顺序。`init` 中显示段
应放在存储阶段之前（v89 已做），否则 fbcon 可能到 19 秒才出现。

## 3. 短按电源键直接关机，或完全无响应

**现象 A**：`loginctl` 日志 `Power key pressed short` 后 `gnome-shell:
Shutting down GNOME Shell`，系统关机。

**现象 B**：短按后既不待机也不关机（屏幕熄灭但系统 uptime 连续）。

**根因**：`gsd-media-keys` 注册了 `handle-power-key` 的 **block inhibitor**，
声称由它处理电源键；但 Wayland 会话下它抓不到按键（日志
`Failed to grab accelerator`）。结果 logind 的 `HandlePowerKey` 被屏蔽，
GSD 又没有真正执行动作。

**证据**：

```bash
systemd-inhibit --list | grep power-key
# gsd-media-keys ... handle-power-key ... block
journalctl -b | grep -i "Failed to grab accelerator"
```

**修复**（`scripts/install-device-config.sh` 自动完成）：

1. 禁用 `gsd-media-keys`：`ln -sf /dev/null /etc/systemd/user/org.gnome.SettingsDaemon.MediaKeys.service`
2. dconf 系统默认：`[org/gnome/settings-daemon/plugins/power] power-button-action='suspend'`
3. logind：`HandlePowerKey=suspend`、`HandlePowerKeyLongPress=poweroff`

**验证**：

```bash
journalctl -b | grep -E "PM: suspend (entry|exit)"
# 出现 "PM: suspend entry (deep)" 与 "PM: suspend exit" 即成功
```

**副作用**：音量键/媒体键失效。如需保留，需要另写轻量输入处理，且不要
恢复 gsd-media-keys 的电源键 inhibitor。

**如果日志出现 `Unit suspend.target is masked, refusing operation`**：说明
`suspend.target` 被 `systemctl mask` 过，执行
`systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target`
恢复。根分区已内置 `yudi-power-key-guard.service`，每次开机自动解除 mask、
恢复 logind/dconf 配置并禁用 gsd-media-keys；`install-device-config.sh`
会安装并启用它。

### 3.1 待机唤醒后屏幕停在日志

**现象**：短按电源键后系统进入 suspend，唤醒后屏幕没有回到桌面，而是停在
内核日志或 WARNING 栈。

**根因**：

- `fbcon` 仍绑定在 framebuffer 上，GNOME 无法拿回 DRM master；
- suspend 时 MSM DSI 关闭时钟会报
  `disp_cc_mdss_pclk1_clk status stuck at 'on'`、
  `disp_cc_mdss_byte1_intf_clk status stuck at 'on'` 等 WARNING，
  调用栈为 `dsi_link_clk_disable_6g` → `msm_dsi_host_power_off`。
  这是内核 DSI 时钟问题，不影响 suspend 本身，但会刷屏。

**临时恢复**：

```bash
loginctl unlock-session 1
echo 0 > /sys/class/vtconsole/vtcon1/bind
systemctl restart gdm    # 仍不恢复时
```

**固化**：`yudi-power-key-guard.service` 每次开机自动解绑 fbcon；根分区镜像
已内置该逻辑。

### 3.2 DSI 时钟 WARNING 修复尝试（失败记录，2026-12-03）

**尝试**：把 `dispcc-sm8450.c` 里 DSI1 的三个时钟
`disp_cc_mdss_pclk1_clk`、`disp_cc_mdss_byte1_clk`、
`disp_cc_mdss_byte1_intf_clk` 的 `halt_check` 从 `BRANCH_HALT` 改成
`BRANCH_HALT_VOTED`，想跳过 suspend 时的 halt 轮询。

**结果**：v95 镜像刷入后设备无法启动，USB 不枚举；回滚
`boot-yudi-v94-wifi.img` 后恢复。该补丁已撤销，不要直接重试。

**打包时还踩了两个坑**：

- v94 是 23M 的 raw boot 镜像，**没有 AVB footer**；不要给 boot 镜像加
  `avbtool add_hash_footer`，除非确认当前 bootloader 接受。
- v94 实际使用的 DTB/ramdisk 不是 `output/boot/yudi-abl.dtb` 和
  `output/initramfs/yudi-initramfs.cpio.gz` 的当前内容。必须从 v94 镜像
  解包复用：

```bash
python3 tools/aosp-mkbootimg/unpack_bootimg.py \
  --boot_img output/boot/boot-yudi-v94-wifi.img --out /tmp/v94
# v94: dtb 219540 字节 @0x11f00000, ramdisk 7990497 字节
```

**后续正确做法**：

1. 不要盲改 clock halt 检查；
2. 先通过 UART 或 pstore/ramoops 抓到失败启动的完整日志；
3. 确认是 DSI 时钟初始化卡死，还是内核/模块/打包问题；
4. 做最小补丁，并保留 v94 作为可回滚镜像。

当前结论：`status stuck at 'on'` 只是 suspend 时的 WARNING，不影响正常
使用；在拿到失败启动日志前，不建议继续改内核。

## 4. 开机瞬间满亮度，随后突然变暗

**根因**：早期调试时 initramfs 的 `init` 把背光直接写成 `max_brightness`，
之后 GNOME 接管再调到用户值。

**修复**：`init` 中改为中等亮度，例如：

```sh
SET=$((MAX / 2))
```

当前 v87/v89 使用此值。

## 5. 蓝牙没有 controller（hci0 RAW / unconfigured）

**根因**：WCN6855 的 NVM 默认 BD 地址未被编程，`btqca` 设置
`HCI_QUIRK_USE_BDADDR_PROPERTY`，要求 DTS 提供 `local-bd-address`；缺失时
controller 停在 `HCI_UNCONFIGURED`。

**修复**：DTS bluetooth 节点加入真实 MAC（小端 6 字节）：

```dts
local-bd-address = [ 12 13 8b 9c 1a f4 ];
```

详见 `docs/BLUETOOTH.md`。

## 6. 双系统切换被安全校验拒绝

**原因**：镜像库里的 boot 镜像与设备当前 boot_a 不匹配（例如重新打过 Magisk
补丁、或升级了 Ubuntu boot）。

**修复**：

```bash
# Ubuntu 侧更新镜像库
yudi-switch import-ubuntu <新 boot 镜像>
yudi-switch import-android <新 Android boot 镜像>
# Android 侧重装 Magisk 模块（内置兜底镜像）
bash scripts/build-magisk-module.sh
```

详见 `docs/DUALBOOT.md`。

## 7. 通用排查入口

- 内核日志落盘：initramfs 会把进度写入 `logfs` 分区（vfat）

```bash
mkdir -p /mnt/lf && mount -t vfat /dev/sda13 /mnt/lf
cat /mnt/lf/status.log; tail -100 /mnt/lf/dmesg.log
```

- 启动时间线：`systemd-analyze`、`dmesg | grep -E "display|msmdrmfb|Console: switching"`
- 待机验证：`journalctl -b | grep -E "PM: suspend|Power key"`

## 8. 刷入新内核后声音/电源/显示失效（模块版本不匹配）

**现象**（2026-12-04 实际发生）：刷入 v96 内核 `g2029d86a083b #10` 后，
`aplay -l` 为空，`lsmod` 看不到 `snd_soc_cs35l41` / `q6apm`，电源与显示相关
后期模块也未加载；Wi-Fi、蓝牙可能仍然正常。

**根因**：boot 镜像里的 kernelrelease 与 rootfs 的 `/lib/modules/<krel>` 不一致。
v94 的 rootfs 模块、音频 UCM、电源策略都装在 `g981bf1a945eb-dirty` 目录下；
v96 内核是 `g2029d86a083b`，rootfs 没有对应目录，只有 initramfs 内置模块能加载，
声音/电源等后期模块全部缺失。

**确认方法**：

```bash
uname -r
ls /lib/modules/
modinfo -F vermagic /lib/modules/$(uname -r)/kernel/sound/soc/codecs/snd-soc-cs35l41.ko
dmesg | grep -i -E "module.*(fail|mismatch)|disagrees about version"
```

**修复**：

- 首选：把 boot_a 回滚到与 rootfs 匹配的 v94 镜像（本次做法）。
- 或者：为当前 kernelrelease 重新编译并安装**全部**模块与 UCM，不能只刷内核。

**本次恢复记录（2026-12-04）**：

1. 只读备份当前 boot_a（`/dev/sde14`，192MiB）到
   `output/boot/boot_a-backup-g2029d-20261204.img`。
2. 将 `output/boot/boot_a-backup-before-v95.img`（完整 192MiB v94 分区镜像，
   前 23MiB 与 `boot-yudi-v94-wifi.img` sha256 一致）写入 `/dev/sde14`，
   写入后回读 sha256 一致。
3. 正常重启并验证：`uname -r` 为 `g981bf1a945eb-dirty`；DSI `2880x1800`
   连接；ktz8866 背光正常；`Xiaomi-Pad-6-Max` 声卡 + 8×CS35L41 +
   PipeWire Multichannel sink 正常；`wlp1s0` 已连接且 MAC 固定；
   `hci0` UP RUNNING；`pmic_pwrkey` 与 `deep` 休眠正常。
4. 源码工作区回到 v94 时代（2026-12-03 15:13）状态：
   `liuqin-6.17` commit `7f9bbd3ec`；恢复前的改动保存在
   `backup/pre-v94-20261204`（commit `f7ad182ee`）。
   v96 USB-C/DP 的脚本与文档改动保存在 `backup/v96-usbc-20261204`
   （commit `b02b133`）。

**注意**：

- 回滚要写**完整分区镜像**，不要只写 23MiB 的 boot 镜像后就假设尾部干净。
- 不要给 boot 镜像加 AVB footer（见第 3.2 节）。
- 只改 `boot_a`，不要动 userdata / vendor_boot / Android 分区。
