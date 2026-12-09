# yudi 刷入 Ubuntu 26.04 快速指南

面向**另一台同型号设备**（Xiaomi Pad 6 Max 14，codename `yudi`，SM8475）快速复现。
按本文顺序执行即可，每一步都有验证方法。

## 0. 版本与文件

当前验证可用的基线镜像：

| 版本 | 文件 | 大小 | 说明 |
|---|---|---|---|
| v89 | `output/boot/boot-yudi-v89-display2-slim.img` | 22.4 MB | **推荐基线**：背光 1/2、显示提前、蓝牙地址已修 |
| v89 | `output/boot/boot-yudi-v89-display2-full.img` | 192 MiB | 完整分区大小版本，USB 传输不稳时可用 |
| v84 | `output/boot/boot-yudi-v84-btaddr.img` | 192 MiB | 仅蓝牙 BD 地址修复的版本 |
| v91 | `output/boot/boot-yudi-v91-simplefb-slim.img` | 22.4 MB | 实验版：启用 simplefb 早期日志，未完整验证 |

对应 DTB：`output/boot/yudi-abl-v84.dtb`（v87/v89 使用，内容一致）。

```bash
sha256sum output/boot/boot-yudi-v89-display2-slim.img
# bf3053cbe16a268b4a7306a70ba7bcdb8fe7a5ef2c02677d90f305565086defd
```

> 只恢复/升级 Ubuntu 时**只刷 `boot_a`**，不需要动任何其他分区。
> 分区方案一经建立，后续换镜像都不需要重新分区。

## 1. 前置条件

- Bootloader 已解锁，`fastboot devices` 能识别
- 保持原厂 Android 可恢复：分区前必须完整备份（见第 2 节）
- 构建环境：`aarch64-linux-gnu-` 工具链、`dtc`、`cpio`、`python3`、`fastboot`

## 2. 备份（只做一次，务必执行）

在 Android root 下备份到外部存储：

```bash
# 分区表与 boot 相关分区
sgdisk --backup=/sdcard/gpt-backup.bin /dev/block/sda
dd if=/dev/block/by-name/boot_a        of=/sdcard/boot_a-orig.img
dd if=/dev/block/by-name/vendor_boot_a of=/sdcard/vendor_boot_a-orig.img
dd if=/dev/block/by-name/vbmeta_a      of=/sdcard/vbmeta_a-orig.img
```

把文件拷到电脑保存。本项目的等价备份在 `output/recovery/`（GPT）与
`/run/media/youg/diskE1/yudi_bl_backup/`（boot 相关）。

## 3. 分区：新增 yudi-root

Ubuntu rootfs 放在独立分区，不受 Android 分区影响。

本机布局（参照 `output/recovery/gpt-head-new.bin`）：

| 分区 | 原厂 | 修改后 |
|---|---|---|
| userdata | 28476 MiB | 27323 MiB（缩小 1152 MiB） |
| yudi-root | 无 | 1152 MiB，ext4，`/dev/block/sda36` |

两种做法：

**A. 固件版本相同（V14.0.6.0.TMHCNXM）**：直接写入本项目已生成的 GPT 备份，
再用 `sgdisk -p /dev/block/sda` 确认第 36 分区存在且为 1152 MiB：

```bash
# 主 GPT 在磁盘开头，备份 GPT 在磁盘末尾，写入前后都要核对分区表
dd if=gpt-head-new.bin of=/dev/block/sda bs=512 seek=0 conv=fsync
# 尾部偏移 = 磁盘总扇区数 - (gpt-tail-new.bin 大小 / 512)，用 blockdev --getsz 计算
```

**B. 固件版本不同**：用 `sgdisk` 手工缩小 userdata 并新建分区，分区名必须是
`yudi-root`，大小 1152 MiB。

之后格式化并放入 rootfs：

```bash
mkfs.ext4 -L yudi-root /dev/block/sda36
mount /dev/block/sda36 /mnt
tar -C /mnt -xf ubuntu-rootfs.tar.gz
```

> GPT 是破坏性操作。执行前确认恢复镜像可用，并保持 Android 的 `super`、
> `super`、`persist`、`modem` 分区不动。

## 4. 构建

### 4.1 内核

```bash
cd linux-sm8450-yudi
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- Image.gz
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- modules
```

### 4.2 DTB

```bash
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- qcom/sm8475-xiaomi-yudi.dtb
cd ..
bash scripts/mk-yudi-abl-dtb.sh output/boot/yudi-abl-new.dtb
```

### 4.3 initramfs（最容易踩坑的一步）

**模块目录名必须与 Image 的 kernelrelease 完全一致**。提交 DTS 会改变 git HEAD，
进而改变 `make kernelrelease`；若 Image 是旧 HEAD 构建的，必须显式传 `KREL`：

```bash
# 从已运行系统取（最可靠）
KREL=$(ssh root@192.168.42.2 uname -r)

# 首次构建、无运行系统时，从已有模块的 vermagic 取
KREL=$(modinfo -F vermagic <某个已有 .ko> | awk '{print $1}')

OUT=output/initramfs/yudi-initramfs-new.cpio.gz \
KREL="$KREL" bash scripts/mk-initramfs-local.sh
```

若 KREL 不对，内核启动后找不到任何模块：**黑屏、USB 无设备、无日志**。

### 4.4 boot 镜像

```bash
python3 tools/aosp-mkbootimg/mkbootimg.py --header_version 2 \
  --base 0x00000000 \
  --kernel linux-sm8450-yudi/arch/arm64/boot/Image.gz \
  --ramdisk output/initramfs/yudi-initramfs-new.cpio.gz \
  --dtb output/boot/yudi-abl-new.dtb \
  --kernel_offset 0x8000 --ramdisk_offset 0x01000000 \
  --tags_offset 0x100 --dtb_offset 0x01f00000 --pagesize 4096 \
  --cmdline "earlycon=simplefb keep_bootcon console=tty0 console=ttyGS0,115200 ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused rootwait panic=0" \
  --output output/boot/boot-yudi-new.img
```

注意：

- **不要**在 cmdline 或 DTS 的 `/chosen/bootargs` 里加 `initcall_blacklist=simplefb_driver_init`，否则早期显示全黑（见 `docs/TROUBLESHOOTING.md`）
- DTB 的 `/chosen/bootargs` 优先级高于 boot 镜像 cmdline，两者都会生效（拼接）

## 5. 刷入

```bash
fastboot flash boot_a output/boot/boot-yudi-v89-display2-slim.img
fastboot reboot
```

- 只刷 `boot_a`，不要刷 `boot_b`、`vendor_boot`、`vbmeta`
- 22 MB 的 slim 镜像只需几秒；若出现 `SendBuffer() Protocol error`，换 USB 口并重新进 fastboot
- 回滚：`fastboot flash boot_a <原厂 boot 备份>`

## 6. 首次启动验证

SSH 登录（rootfs 已配置 USB 网卡固定 IP `192.168.42.2`，见 `NETWORK-config.md`）：

```bash
ssh root@192.168.42.2
uname -r                 # 确认内核版本
cat /sys/class/drm/card0-DSI-1/status   # connected
cat /sys/class/backlight/*/brightness   # 背光有值
dmesg | grep -c "PM: suspend"           # 后续待机测试用
```

逐项确认：显示、触摸、Wi-Fi、蓝牙（`hciconfig` / `btmgmt info` 应有 controller）、电量。

## 7. 系统配置

### 7.1 网络（固定 MAC/IP）

见 `docs/NETWORK-config.md`。ath11k 每次开机生成的永久 MAC 会变，必须把 Wi-Fi
连接的 `cloned-mac-address` 写死为字面量。

### 7.2 电源键 / 合盖

```bash
DEV=root@192.168.42.2 scripts/install-device-config.sh
```

脚本完成三件事：

1. logind：短按电源键=待机、长按=关机、合盖=待机
2. dconf：`power-button-action='suspend'`
3. 禁用 `gsd-media-keys`（它持有 `handle-power-key` 的 block inhibitor 却抓不到按键）

验证：

```bash
busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
  org.freedesktop.login1.Manager HandlePowerKey        # s "suspend"
systemd-inhibit --list | grep -c handle-power-key      # 0
```

短按电源键后日志应出现 `PM: suspend entry (deep)`，再按出现 `PM: suspend exit`。

### 7.3 双系统切换

```bash
DEV=root@192.168.42.2 scripts/install-switch.sh
bash scripts/build-magisk-module.sh
```

详见 `docs/DUALBOOT.md`。

## 8. 常见问题

见 `docs/TROUBLESHOOTING.md`，覆盖：

- 黑屏且 USB 无设备 → initramfs 模块版本不匹配
- 黑屏但能进桌面 → DTB bootargs 强制禁用 simplefb / 显示初始化太晚
- 按电源键关机或无响应 → `gsd-media-keys` inhibitor
- 开机满亮度 → initramfs 里残留的调光调试代码
- 蓝牙无 controller → 缺少 `local-bd-address`
