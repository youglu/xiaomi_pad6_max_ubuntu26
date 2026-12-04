# Xiaomi Pad 6 Max 14 (yudi) — Ubuntu 26.04 Mainline 移植

把 [xiaomipad-6pro-mainline](https://github.com/yzddmr6/xiaomipad-6pro-mainline)（Xiaomi Pad 6 Pro / liuqin）的
Ubuntu 26.04 + Mainline Linux 方案，移植到 **Xiaomi Pad 6 Max 14（yudi，SM8475）**。

- 设备代号：`yudi`
- SoC：Qualcomm Snapdragon 8+ Gen 1（SM8475）
- 屏幕：14 英寸 2880×1800 120Hz
- 存储 / 内存：UFS 3.1 / LPDDR5X

本仓库只包含 **源码改动、构建脚本、调试工具与文档**，不包含内核镜像、boot 镜像、
厂商固件与任何设备专属数据（MAC / 序列号 / 校准数据）。

## 当前状态（2026-12-04）

| 功能 | 状态 | 说明 |
|---|---|---|
| 内核启动 | ✅ | Linux 6.17.0-rc1（liuqin-6.17 @ `ed0dad5d2`）+ yudi 适配 |
| 显示 | ✅ | DRM/MSM + `panel-xiaomi-m80`，2880×1800@120Hz，DSC |
| 背光 | ✅ | ktz8866（含 ABL 遗留 PWM_EN 位清理）；开机中等亮度 |
| GPU | ✅ | Adreno 730，freedreno/msm 硬件加速 |
| 触摸 | ✅ | Novatek NT36532 on SPI4；坐标转置已固化进驱动（v67） |
| Wi-Fi | ✅ | WCN6855（ath11k，PCIe）；厂商 HSP2.0 固件 + 本机 BDF，5G 已修复（-20 dBm / 2401 Mbps） |
| 蓝牙 | ✅ | WCN6855，DTS `local-bd-address` 修复后 controller 正常 |
| USB 控制台 | ✅ | USB gadget ACM（`/dev/ttyACM0`） |
| USB-C 键鼠（OTG host） | 🟡 | v96 改为 OTG 双角色，待实测 |
| USB-C 外接屏（DP Alt Mode） | 🟡 | v96 修正 sm8475 PHY 参数并接入 PS5169 retimer，待实测 |
| GDM / GNOME / Wayland | ✅ | Ubuntu 26.04 登录界面与桌面 |
| 电源键 / 合盖待机 | ✅ | 短按待机、再按唤醒；合盖待机、开盖唤醒 |
| Suspend | ✅ | s2idle 与 deep 均验证可唤醒 |
| 双系统切换 | ✅ | Ubuntu 桌面图标 ↔ Android Magisk 模块“操作”按钮 |
| 音频 | ✅ | 8× CS35L43（TERTIARY TDM 4×32bit）；ALSA 与 PipeWire 均可用，左右声道分离 |
| 传感器 / 自动旋转 | ❓ | iio-sensor-proxy 未启用 |
| 手写笔 | ❓ | 输入设备可枚举，坐标映射待实测 |
| 摄像头 | ❓ | 未验证 |

> ✅ = 实机验证通过；🟡 = 已实现/已构建，待实机验证；❓ = 尚未验证，不代表可用。

> **当前运行版本（2026-12-04 恢复）**：`boot_a` 为
> `boot-yudi-v94-wifi.img`（`6.17.0-rc1-g981bf1a945eb-dirty #9`），与 rootfs
> 的 `/lib/modules/g981bf1a945eb-dirty`、音频 UCM 完全匹配。
> v96 的 USB-C OTG/DP 改动未启用，保存在分支 `backup/v96-usbc-20261204`。
> 若刷入新内核后出现声音/电源/显示失效，见
> [docs/TROUBLESHOOTING.md 第 8 节](docs/TROUBLESHOOTING.md#8-刷入新内核后声音电源显示失效模块版本不匹配)。

## 按场景查阅

- **第一次使用 / 新手入门（推荐先看）**：[docs/BEGINNER-GUIDE.md](docs/BEGINNER-GUIDE.md)
- **从零刷入另一台设备**：[docs/INSTALL-QUICKSTART.md](docs/INSTALL-QUICKSTART.md)
- **遇到黑屏/电源键/蓝牙等问题**：[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)
- **Android ↔ Ubuntu 双系统**：[docs/DUALBOOT.md](docs/DUALBOOT.md)
- **蓝牙 BD 地址**：[docs/BLUETOOTH.md](docs/BLUETOOTH.md)
- **扬声器无声 / 左右声道 / UCM**：[docs/AUDIO-config.md](docs/AUDIO-config.md)
- **网络固定 MAC/IP**：[docs/NETWORK-config.md](docs/NETWORK-config.md)
- **5G 弱信号修复（固件/BDF/MAC）**：[docs/NETWORK-config.md](docs/NETWORK-config.md#5g-弱信号修复wcn6855厂商-hsp20-固件--本机-bdf)

## 仓库结构

```
docs/           硬件差异、驱动映射、移植计划、面板规格等分析文档
kernel/patches/ 相对 liuqin-6.17 内核树的完整补丁
kernel/files/   改动/新增的完整源文件（便于直接阅读）
kernel/config/  yudi 内核配置片段（在 liuqin 配置基础上合并）
rootfs/         initramfs init 脚本、触摸 udev 规则
scripts/        构建脚本（initramfs、ABL 可用 DTB）
tools/          触摸事件抓取、可视化、串口调试工具
```

## 关键改动摘要

- **DTS**：`arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dts`
- **面板驱动**：`drivers/gpu/drm/panel/panel-xiaomi-m80.c`（双 DSI + DSC）
- **触摸驱动**：`drivers/input/touchscreen/novatek-nt36532-spi.c`
  - 与面板共用 TDDI die，面板 prepare 后重新下发 RAM 固件（drm_panel_follower）
  - **坐标转置**：传感器坐标系相对面板旋转 90°（实机验证：A/D 正常、B/C 互换），
    驱动内 `nvt_rotate_xy()` 完成转置与双轴量程换算（2880×1800）
- **背光**：`drivers/video/backlight/ktz8866.c`
- **UFS/USB/PHY**：主线节点适配（见补丁）

## 构建

前置：aarch64 交叉编译器、`dtc`、`fdtoverlay`、`cpio`、Python 3。

1. 内核（在 liuqin-6.17 树上应用补丁后）：

```bash
git -C linux-6.17 apply kernel/patches/0001-yudi-sm8475-mainline-support.patch
# 合并 kernel/config/yudi.config 后编译
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)" Image.gz
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- qcom/sm8475-xiaomi-yudi.dtb
```

2. ABL 可用的 DTB（需要原厂 vendor_boot 提取 label）：

```bash
scripts/mk-yudi-abl-dtb.sh           # 输出 output/boot/yudi-abl.dtb
```

3. initramfs（含所需模块与固件）：

```bash
scripts/mk-initramfs-local.sh
```

4. boot 镜像（header v2 + AVB hash footer，`algorithm NONE`）：

```bash
python3 tools/aosp-mkbootimg/mkbootimg.py \
  --header_version 2 --pagesize 4096 --base 0 \
  --kernel_offset 0x00008000 --ramdisk_offset 0x01000000 --tags_offset 0x00000100 \
  --kernel linux-6.17/arch/arm64/boot/Image.gz \
  --ramdisk output/initramfs/yudi-initramfs.cpio.gz \
  --dtb output/boot/yudi-abl.dtb --dtb_offset 0x01f00000 \
  --cmdline "earlycon=simplefb keep_bootcon console=tty0 console=ttyGS0,115200 initcall_blacklist=simplefb_driver_init ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused rootwait panic=0" \
  --output output/boot/boot-yudi.img
python3 tools/avb/avbtool.py add_hash_footer --image output/boot/boot-yudi.img \
  --partition_name boot --partition_size 201326592 --algorithm NONE --rollback_index 0
```

> `tools/aosp-mkbootimg` 与 `tools/avb/avbtool.py` 来自 AOSP / AVB 工具，未包含在本仓库中，
> 请自行获取。

## 刷入与回滚

- 目标分区：`boot_a`（192 MiB）
- 刷入前必须备份现有 `boot_a`，并保留原厂 boot 镜像
- 进入 fastboot：关机后按住 **电源 + 音量减**

```bash
fastboot flash boot_a output/boot/boot-yudi.img
fastboot reboot
```

回滚：`fastboot flash boot_a <原厂或上一版 boot 镜像>`

**本项目不涉及** GPT、userdata、persist、modem、vbmeta、super 等分区的修改。

## 双系统切换（Android ↔ Ubuntu）

两台系统都从 slot A 启动，切换 = 把目标系统 boot 镜像写入 `boot_a` 并回读校验后
重启。Ubuntu 用桌面“重启到 Android”图标，Android 用 Magisk 模块
`yudi_boot_ubuntu` 的“操作”按钮。安装、使用、镜像更新与安全机制详见
[docs/DUALBOOT.md](docs/DUALBOOT.md)。

## 蓝牙（BD 地址问题）

WCN6855 的 NVM 默认地址未被编程时，`hci0` 会停留在 `DOWN RAW`。修复方式是在
DTS bluetooth 节点提供真实 `local-bd-address`，详见
[docs/BLUETOOTH.md](docs/BLUETOOTH.md)。

## 调试工具

- `tools/evcap.py`：抓取 `/dev/input/event0` 原始多点触摸事件
- `tools/touchviz.py`：在桌面会话中全屏显示四角标记与触摸实际落点（需在真实会话运行）
- `tools/serial_cmd.py`：通过 USB ACM 串口控制台执行命令（无网络时可用）

## 触摸坐标问题（已修复）

现象：点击位置与手指位置错位，A/D 角正常而 B/C 互换，即 X/Y 被转置。

定位过程：在真实桌面会话里用 `touchviz.py` 采集四角落点，确认是**纯转置**；
内核原始事件中纵向滑动表现为 Y 轴变化，进一步证实传感器坐标系相对面板旋转 90°。

修复：驱动内按下面公式换算（`abs_x_max=2880`、`abs_y_max=1800`）：

```
screen_x = raw_y * abs_x_max / abs_y_max
screen_y = abs_y_max - raw_x * abs_y_max / abs_x_max
```

同时移除 DTS 中的 `touchscreen-inverted-x`，避免重复翻转。

## 致谢

- [yzddmr6/xiaomipad-6pro-mainline](https://github.com/yzddmr6/xiaomipad-6pro-mainline)
- [sm8450-mainline/fdt](https://github.com/sm8450-mainline/fdt)
- [MiCode/Xiaomi_Kernel_OpenSource](https://github.com/MiCode/Xiaomi_Kernel_OpenSource)（`yudi-t-oss`）

## 免责声明

本项目仅供学习研究。刷机有风险，可能导致设备无法启动；所有操作需自行评估并承担后果。
仓库不包含任何厂商专有固件或设备唯一数据。
